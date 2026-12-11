import os
from pathlib import Path
import shutil
import re
import subprocess
import tempfile
import unittest
import datetime
import json


REPOSITORY = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class FeatureComponentTests(unittest.TestCase):
    def load_components(self, paths, interaction="", niri_config="", shell_config=None, env=None):
        with tempfile.TemporaryDirectory(prefix="feature-qml-") as directory:
            root = Path(directory)
            for name in ("modules", "scripts", "assets", "translations", "GlobalStates.qml"):
                (root / name).symlink_to(REPOSITORY / name)
            services = root / "services"
            services.mkdir()
            for service in (REPOSITORY / "services").iterdir():
                if service.name != "Idle.qml" and not (service.name == "Network.qml"
                        and "modules/ii/bar/NetworkSpeedPopup.qml" in paths):
                    (services / service.name).symlink_to(service)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")
            if "modules/ii/bar/NetworkSpeedPopup.qml" in paths:
                (services / "Network.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    property bool ethernet: false
    property string wifiStatus: "connected"
    property var active: null
    property string networkName: "Test Wi-Fi"
    property int networkStrength: 100
    property string materialSymbol: "wifi"
    property string networkInterface: "wlan0"
    property string ipAddress: "192.0.2.10"
    property string publicIpAddress: "198.51.100.10"
    property string gateway: "192.0.2.1"
    property string macAddress: "02:00:00:00:00:01"
}
''')
            config = root / "config"
            (config / "qssettings").mkdir(parents=True)
            (config / "niri/qssettings").mkdir(parents=True)
            if niri_config:
                parts = config / "niri/config.d"
                parts.mkdir()
                (parts / "custom.kdl").write_text(niri_config)
                (config / "niri/config.kdl").write_text('include "config.d/custom.kdl"')
            (config / "qssettings/config.json").write_text(json.dumps(
                {"wellbeing": {"enable": False}, **(shell_config or {})}))
            (config / "qssettings/screentime.json").write_text(json.dumps({"version": 1, "days": [
                {"date": datetime.date.today().isoformat(), "active": 3600, "apps": {"kitty": 3600}}]}))
            for name in ("RemovableDrivePopup", "NetworkSpeedPopup"):
                source_path = f"modules/ii/bar/{name}.qml"
                if source_path not in paths:
                    continue
                # Offscreen Qt has no layer-window backend; keep the real popup contents.
                popup = "import qs.modules.ii.bar\n" + (REPOSITORY / source_path).read_text().replace("StyledPopup {", """Item {
    property bool active: false
    property bool dismissOnOutsideClick
    signal dismissRequested()
    property QtObject contentComponent: QtObject {
        function createObject(parent) {
            const content = root.children[0];
            content.parent = parent;
            return content;
        }
    }
""", 1)
                fixture_path = f"{name}Fixture.qml"
                (root / fixture_path).write_text(popup)
                paths = [fixture_path if path == source_path else path for path in paths]
            lock_surface = "modules/ii/lock/LockSurface.qml"
            if lock_surface in paths:
                # Offscreen Qt cannot create the tray's layer popup; keep the lock UI intact.
                source = (REPOSITORY / lock_surface).read_text().replace("Bar.SysTray {", '''Item {
            property bool showSeparator
            property bool showOverflowMenu
            property var pinnedItems
''', 1)
                (root / "LockSurface.qml").write_text("import qs.modules.ii.lock\n" + source)
                paths = ["LockSurface.qml" if path == lock_surface else path for path in paths]
            loaders = "\n".join('Loader { id: loader' + str(index) + '; '
                + ('width: item ? item.implicitWidth : 0; height: item ? item.implicitHeight : 0;' if path.endswith(("ScreenTimeWidget.qml", "DesktopPets.qml")) else 'anchors.fill: parent;')
                + ' Component.onCompleted: setSource("' + path + '", '
                + ('{screenWidth: 1920, screenHeight: 1080, scaledScreenWidth: 1920, scaledScreenHeight: 1080, wallpaperScale: 1, x: 0, y: 0}'
                   if path.endswith(("ScreenTimeWidget.qml", "ClockWidget.qml", "CustomTextWidget.qml", "DesktopPets.qml")) else '{context: fixtureContext}'
                   if path.endswith("LockSurface.qml") else '{partition: {device: "/dev/ui-test", label: "USMAN", size: 42948624384, filesystem: "exfat", mountPoint: "", total: null}}'
                   if path.endswith("DrivePartitionRow.qml") else '{}')
                + '); onLoaded: { console.log("LOADED", source); '
                + ('item.show = true;' if path.endswith("Dialog.qml") and "sidebarRight" in path else '') + '} }' for index, path in enumerate(paths))
            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtTest
import Quickshell
import qs.modules.ii.sidebarRight.drives
import qs.modules.ii.sidebarRight.screentime
import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.clock
import qs.modules.ii.background.widgets.ducky
import qs.modules.ii.bar
import qs.modules.ii.lock
import qs.modules.common.panels.lock
import qs.services
import qs.modules.common
import qs
ShellRoot {
    Window {
        id: fixtureWindow
        visible: true
        width: 980
        height: 800
''' + ('LockContext { id: fixtureContext }\n' if any(path.endswith("LockSurface.qml") for path in paths) else '') + loaders + interaction + '''
    }
    Timer { interval: 1200; running: true; onTriggered: Qt.quit() }
}
''')
            result = subprocess.run(["qs", "-p", str(root)], capture_output=True, text=True,
                                    timeout=10, env=dict(os.environ, QT_QPA_PLATFORM="offscreen",
                                    XDG_CONFIG_HOME=str(config), XDG_CACHE_HOME=str(root / "cache"),
                                    XDG_STATE_HOME=str(root / "state"),
                                    NIRI_SOCKET="", **(env or {})))
            output = re.sub(r"\x1b\[[0-9;]*m", "", result.stdout + result.stderr)
            output = "\n".join(line for line in output.splitlines() if "@modules/common/widgets/GroupedList.qml" not in line)
            self.assertEqual(result.returncode, 0, output)
            self.assertEqual(output.count("qml: LOADED"), len(paths), output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Cannot assign", "is not a type", "is unavailable", "FAIL!"):
                self.assertNotIn(error, output)
            if niri_config:
                self.assertFalse((config / "niri/qssettings/shell.kdl").exists(), output)
            return output

    def test_wifi_sharing_components_load(self):
        self.load_components(["modules/ii/settings/pages/network/WifiQrDialog.qml",
                              "modules/ii/settings/pages/network/WifiConfig.qml",
                               "modules/ii/settings/pages/network/WifiProfileEditor.qml"])

    def test_screen_projection_controls_and_quick_tile(self):
        self.load_components([
            "modules/ii/sidebarRight/screenProject/ScreenProjectDialog.qml",
            "modules/ii/sidebarRight/quickToggles/AndroidQuickPanel.qml",
        ], '''
        function check(condition, message) {
            if (!condition) console.error("ASSERTION_FAILED", message);
        }
        function findItem(item, predicate) {
            if (predicate(item)) return item;
            for (const child of item.children || []) {
                const found = findItem(child, predicate);
                if (found) return found;
            }
            return null;
        }
        TestCase {
            name: "ScreenProjectionControls"
            when: fixtureWindow.visible
            function test_controls() {
                wait(100);
                ScreenProject.outputs = [{name: "eDP-1", label: "Laptop", enabled: true},
                    {name: "HDMI-A-1", label: "TV", enabled: false}];
                ScreenProject.sourceName = "eDP-1";
                ScreenProject.targetName = "HDMI-A-1";
                wait(50);
                const dialog = loader0.item;
                for (const key of ["internal", "duplicate", "extend", "external"]) {
                    const choice = fixtureWindow.findItem(dialog, item => item.modelData?.key === key);
                    fixtureWindow.check(!!choice && choice.enabled, key + " is available with two displays");
                }
                ScreenProject.secondsRemaining = 15;
                wait(20);
                const keep = fixtureWindow.findItem(dialog, item => item.buttonText === "Keep changes");
                fixtureWindow.check(!!keep && keep.visible, "Confirmation is in the fixed footer");
                keep.clicked();
                fixtureWindow.check(!ScreenProject.confirming, "Keep ends the countdown");
                ScreenProject.outputs = [{name: "eDP-1", label: "Laptop", enabled: true}];
                wait(20);
                for (const key of ["duplicate", "extend", "external"]) {
                    const choice = fixtureWindow.findItem(dialog, item => item.modelData?.key === key);
                    fixtureWindow.check(!choice.enabled, key + " is disabled without a second display");
                }
                const tile = fixtureWindow.findItem(loader1.item, item => item.buttonData?.type === "screenProject");
                fixtureWindow.check(!!tile && tile.name === "Project", "Project quick tile is registered");
                tile.clicked();
                fixtureWindow.check(GlobalStates.requestedSidebarDialog === "screenproject", "Tile opens the projection sheet");
            }
        }
''', shell_config={"sidebar": {"quickToggles": {"android": {"toggles": [{"type": "screenProject", "size": 1}]}}}})

    def test_buttons_keep_hover_neutral_and_preserve_click_and_focus_feedback(self):
        output = self.load_components([
            "modules/common/widgets/RippleButton.qml",
            "modules/common/widgets/GroupButton.qml",
            "modules/common/widgets/ConfigSwitch.qml",
            "modules/common/widgets/StyledSpinBox.qml",
            "modules/common/widgets/StyledRadioButton.qml",
            "modules/common/widgets/StyledComboBox.qml",
            "modules/common/widgets/StyledComboBoxSearch.qml",
        ], '''
        function check(condition, message) {
            if (!condition) console.error("ASSERTION_FAILED", message);
        }
        TestCase {
            name: "ButtonFeedback"
            when: fixtureWindow.visible
            function exerciseFeedback() {
                wait(50);
                const loaders = [loader0, loader1, loader2, loader3, loader4, loader5, loader6];
                for (const loader of loaders) {
                    fixtureWindow.check(loader.status === Loader.Ready, "control loaded");
                    loader.visible = false;
                    loader.anchors.fill = undefined;
                    loader.width = 220;
                    loader.height = 60;
                }
                const button = loader0.item;
                const group = loader1.item;
                button.colBackground = Appearance.colors.colLayer1;
                button.colBackgroundHover = Appearance.colors.colError;
                group.colBackground = Appearance.colors.colLayer1;
                group.colBackgroundHover = Appearance.colors.colError;
                group.bounce = false;
                for (const loader of loaders) {
                    const control = loader.item;
                    loader.visible = true;
                    mouseMove(fixtureWindow.contentItem, 500, 300);
                    wait(20);
                    const background = control.background || control.contentItem.children[0].children[1];
                    const baseColor = background.color;
                    const baseOpacity = background.opacity;
                    mouseMove(control, 100, 30);
                    wait(30);
                    fixtureWindow.check(control.hovered, loader.source + " receives hover events");
                    fixtureWindow.check(Qt.colorEqual(background.color, baseColor) && background.opacity === baseOpacity,
                        loader.source + " hover stays neutral");
                    control.forceActiveFocus(Qt.TabFocusReason);
                    fixtureWindow.check(control.visualFocus, loader.source + " remains keyboard focusable");
                    loader.visible = false;
                }
                loader0.visible = true;
                button.toggled = true;
                fixtureWindow.check(Qt.colorEqual(button.buttonColor, button.colBackgroundToggled), "selected color is preserved");
                button.forceActiveFocus(Qt.TabFocusReason);
                fixtureWindow.check(button.background.border.width === 2, "keyboard focus border is preserved");
                mousePress(button, 100, 30);
                fixtureWindow.check(button.down, "button responds to press");
                fixtureWindow.check(button.background.children[0].opacity === 1, "press starts the ripple");
                mouseRelease(button, 100, 30);
                fixtureWindow.check(!button.down, "button releases");
                loader0.visible = false;
                loader1.visible = true;
                mousePress(group, 100, 30);
                fixtureWindow.check(Qt.colorEqual(group.color, group.colBackgroundActive), "group press color is preserved");
                mouseRelease(group, 100, 30);
                group.toggled = true;
                mousePress(group, 100, 30);
                fixtureWindow.check(Qt.colorEqual(group.color, group.colBackgroundToggledActive), "selected group press color is preserved");
                mouseRelease(group, 100, 30);
                loader1.visible = false;
                loader2.visible = true;
                const toggle = loader2.item;
                const before = toggle.checked;
                mouseClick(toggle, 100, 30);
                fixtureWindow.check(toggle.checked === !before, "settings row still toggles");
                loader2.visible = false;
                loader3.visible = true;
                const spin = loader3.item;
                const value = spin.value;
                mouseClick(spin.up.indicator, 15, 15);
                fixtureWindow.check(spin.value === value + 1, "spin button still increments");
                const layer = Qt.createComponent("modules/common/widgets/StateLayer.qml").createObject(fixtureWindow.contentItem);
                fixtureWindow.check(layer.opacity === 0, "hover state layer is invisible");
                layer.state = 1;
                fixtureWindow.check(layer.opacity === 0.1, "focus state layer is preserved");
                layer.state = 2;
                fixtureWindow.check(layer.opacity === 0.1, "press state layer is preserved");
                layer.state = 3;
                fixtureWindow.check(layer.opacity === 0.16, "drag state layer is preserved");
                layer.destroy();
                console.log("BUTTON_FEEDBACK_TEST_DONE");
                Qt.quit();
            }
            function test_feedback() {
                try {
                    exerciseFeedback();
                } catch (error) {
                    console.error("ASSERTION_FAILED", error, error.stack);
                    Qt.quit();
                }
            }
        }
''')
        self.assertIn("BUTTON_FEEDBACK_TEST_DONE", output)

    def test_ethernet_components_load(self):
        self.load_components(["modules/ii/settings/pages/network/EthernetConfig.qml",
                              "modules/ii/settings/pages/network/EthernetProfileEditor.qml"])

    def test_lock_clock_reuses_desktop_styles_and_shared_settings(self):
        self.load_components(["modules/ii/lock/LockSurface.qml",
                              "modules/ii/background/widgets/clock/ClockWidget.qml"], '''
        property int step: 0
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function clockContent(node) {
            if ("resolvedClockColor" in node) return node;
            for (const child of node.children || []) {
                const found = fixtureWindow.clockContent(child);
                if (found) return found;
            }
            return null;
        }
        Timer {
            interval: 130; running: true; repeat: true
            onTriggered: {
                const entry = Config.options.background.widgets.clock;
                const lock = fixtureWindow.clockContent(loader0.item);
                const desktop = fixtureWindow.clockContent(loader1.item);
                if (fixtureWindow.step === 0) {
                    fixtureWindow.check(!!lock && !!desktop, "both surfaces load shared clock visuals");
                    entry.style = "pixel";
                    entry.styleLocked = "pixel";
                    entry.pixel.orientation = "vertical";
                } else if (fixtureWindow.step === 1) {
                    const pixel = lock.children[2].item;
                    fixtureWindow.check(lock.clockStyle === "pixel" && desktop.clockStyle === "pixel", "pixel style is shared");
                    fixtureWindow.check(pixel.glyphTopLeft === DateTime.digitH0, "lock uses the actual pixel clock");
                    fixtureWindow.check(pixel.implicitWidth === 260 && pixel.implicitHeight === 290, "vertical pixel clock keeps 2x2 proportions");
                    fixtureWindow.check(Qt.colorEqual(pixel.tintSoft, Appearance.m3colors.m3primaryFixed)
                        && Qt.colorEqual(pixel.tintBold, Appearance.m3colors.m3primaryFixedDim),
                        "pixel clock uses fixed pastel primary tones");
                    entry.pixel.orientation = "horizontal";
                } else if (fixtureWindow.step === 2) {
                    fixtureWindow.check(lock.children[2].item.implicitWidth === 420, "lock respects horizontal pixel orientation");
                    fixtureWindow.check(lock.implicitWidth === desktop.implicitWidth && lock.implicitHeight === desktop.implicitHeight,
                        "matching styles have matching dimensions");
                    entry.styleLocked = "digital";
                    entry.digital.vertical = true;
                    entry.digital.font.size = 120;
                    entry.color = "tertiary";
                } else if (fixtureWindow.step === 3) {
                    fixtureWindow.check(lock.clockStyle === "digital" && desktop.clockStyle === "pixel", "locked style is independent");
                    const digital = lock.children[1].item;
                    fixtureWindow.check(digital.isVertical && digital.children[0].font.pixelSize === 120, "lock respects digital layout and font");
                    fixtureWindow.check(digital.colText === Appearance.colors.colTertiary, "lock resolves the configured color token");
                    entry.styleLocked = "cookie";
                    entry.cookie.sides = 10;
                } else if (fixtureWindow.step === 4) {
                    fixtureWindow.check(lock.clockStyle === "cookie" && !!lock.children[0].item, "lock loads the actual cookie clock");
                    fixtureWindow.check(desktop.clockStyle === "pixel", "locked style changes do not change the desktop");
                    fixtureWindow.check(!("draggable" in lock), "lock visuals cannot drag or save desktop placement");
                    entry.styleLocked = "cardinal";
                    entry.style = "bubble";
                } else if (fixtureWindow.step === 5) {
                    fixtureWindow.check(lock.clockStyle === "cardinal" && !!lock.children[3].item, "lock loads cardinal clock style");
                    fixtureWindow.check(desktop.clockStyle === "bubble" && !!desktop.children[4].item, "desktop loads bubble clock style");
                    entry.styleLocked = "orbit";
                } else {
                    fixtureWindow.check(lock.clockStyle === "orbit" && !!lock.children[5].item, "lock loads orbit clock style");
                    stop();
                }
                fixtureWindow.step++;
            }
        }
''')

    def test_lock_clock_visibility_and_bounds(self):
        self.load_components(["modules/ii/lock/LockSurface.qml",
                              "modules/ii/background/widgets/clock/ClockWidget.qml"], '''
        property int step: 0
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function clockContent(node) {
            if ("resolvedClockColor" in node) return node;
            for (const child of node.children || []) {
                const found = fixtureWindow.clockContent(child);
                if (found) return found;
            }
            return null;
        }
        Timer {
            interval: 150; running: true; repeat: true
            onTriggered: {
                const entry = Config.options.background.widgets.clock;
                const lock = fixtureWindow.clockContent(loader0.item);
                const desktop = fixtureWindow.clockContent(loader1.item);
                if (fixtureWindow.step === 0) {
                    fixtureWindow.check(!!lock, "lock clock is enabled by default");
                    fixtureWindow.check(loader1.item.placementStrategy === "free", "desktop clock is placed by dragging");
                    entry.disableOnLock = true;
                } else if (fixtureWindow.step === 1) {
                    fixtureWindow.check(!lock, "disableOnLock unloads the lock clock");
                    fixtureWindow.check(!!desktop && entry.enable, "disabling the lock clock leaves the desktop enabled");
                    entry.disableOnLock = false;
                    entry.styleLocked = "digital";
                    entry.digital.font.size = 700;
                    entry.digital.vertical = true;
                    loader0.item.width = 480;
                    loader0.item.height = 480;
                } else if (fixtureWindow.step === 2) {
                    fixtureWindow.check(!!lock, "turning the switch off restores the clock");
                    const clockLoader = lock.parent;
                    const area = clockLoader.parent;
                    fixtureWindow.check(clockLoader.width * clockLoader.scale <= area.width + 1, "large clock fits horizontally");
                    fixtureWindow.check(clockLoader.height * clockLoader.scale <= area.height + 1, "large clock stays above the unlock controls");
                    fixtureWindow.check(entry.x === 60 && entry.y === 144, "lock layout leaves saved desktop placement unchanged");
                    entry.enable = false;
                } else if (fixtureWindow.step === 3) {
                    fixtureWindow.check(!lock, "global clock disable also unloads the lock clock");
                    entry.enable = true;
                } else {
                    fixtureWindow.check(!!lock, "global clock enable restores the lock clock");
                    stop();
                }
                fixtureWindow.step++;
            }
        }
''')

    def test_clock_settings_include_locked_styles_and_lock_disable(self):
        self.load_components(["modules/ii/settings/pages/desktop/ClockConfig.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function descendants(node, found, visited) {
            if (visited.has(node)) return;
            visited.add(node);
            found.push(node);
            for (const child of [...(node.children || []), ...(node.data || [])]) descendants(child, found, visited);
        }
        Timer {
            interval: 700; running: true
            onTriggered: {
                const entry = Config.options.background.widgets.clock;
                entry.style = "digital";
                entry.styleLocked = "pixel";
                const nodes = [];
                fixtureWindow.descendants(loader0.item, nodes, new Set());
                const section = nodes.find(node => "stylePresent" in node);
                const toggle = nodes.find(node => "checkable" in node && node.text === "Disable for lock screen");
                const lockedStyle = nodes.find(node => "options" in node && node.text === "Clock style (locked)");
                const orientation = nodes.find(node => "options" in node && node.text === "Pixel clock orientation");
                fixtureWindow.check(!!toggle && !toggle.checked, "lock disable switch defaults off");
                fixtureWindow.check(section.pixelPresent && orientation.visible, "pixel settings appear for a locked-only pixel style");
                toggle.click();
                fixtureWindow.check(entry.disableOnLock && entry.enable, "switch saves only the lock disable preference");
                fixtureWindow.check(!lockedStyle.enabled && !section.pixelPresent, "disabled lock-only style is not treated as active");
                fixtureWindow.check(section.digitalPresent, "desktop style settings remain available");
                entry.disableOnLock = false;
                fixtureWindow.check(!toggle.checked && lockedStyle.enabled && section.pixelPresent, "external changes preserve control bindings");
                const desktopStyle = nodes.find(node => "options" in node && node.text === "Clock style");
                const values = Array.from({ length: desktopStyle.options.length }, (_, i) => desktopStyle.options[i].value);
                fixtureWindow.check(["cardinal", "bubble", "orbit"].every(v => values.includes(v)),
                    "clock settings expose the three new clock styles");
            }
        }
''')

    def test_desktop_text_restores_bundled_font_without_opening_settings(self):
        self.load_components(["modules/ii/background/widgets/customtext/CustomTextWidget.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        FontInfo {
            id: renderedFont
            font: loader0.item ? loader0.item.children.find(child => "textFormat" in child).font : Qt.font({})
        }
        Timer {
            interval: 700; running: true
            onTriggered: {
                const entry = Config.options.background.widgets.customText;
                fixtureWindow.check(Config.ready && entry.fontFamily === "Pacifico", "saved font is restored");
                fixtureWindow.check(Qt.fontFamilies().includes("Pacifico"), "bundled font is registered without Settings");
                fixtureWindow.check(renderedFont.family === "Pacifico", "text renders in the saved font, not a fallback");
            }
        }
''', shell_config={"background": {"widgets": {"customText": {
            "enable": True, "fontFamily": "Pacifico", "color": "primary"}}}})

    def test_desktop_text_custom_fonts_and_manual_colors(self):
        self.load_components(["modules/ii/settings/pages/desktop/WidgetsConfig.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function descendants(node, found, visited) {
            if (visited.has(node)) return;
            visited.add(node);
            found.push(node);
            for (const child of [...(node.children || []), ...(node.data || [])]) descendants(child, found, visited);
        }
        Timer {
            interval: 700; running: true
            onTriggered: {
                const entry = Config.options.background.widgets.customText;
                entry.enable = true;
                const nodes = [];
                fixtureWindow.descendants(loader0.item, nodes, new Set());
                const fonts = nodes.find(node => "options" in node && node.options.some(option => option.displayName === "Custom"));
                const otherFont = nodes.find(node => "searchable" in node && node.text === "Other font");
                const autoColors = nodes.find(node => "checkable" in node && node.text === "Automatic colors");
                const colors = nodes.find(node => "options" in node && node.text === "Color");
                fixtureWindow.check(!otherFont.visible, "preset fonts hide the custom dropdown");
                fonts.selected("");
                fixtureWindow.check(entry.useCustomFont && otherFont.visible, "Custom reveals the dropdown");
                fixtureWindow.check(entry.fontFamily === "Caveat", "entering Custom preserves the font");
                fixtureWindow.check(otherFont.searchable && otherFont.previewFont, "dropdown supports search and font previews");
                fixtureWindow.check(Fonts.installedFamilies.every(family => otherFont.model.some(item => item.value === family)), "dropdown lists every installed font");
                const installed = Fonts.installedFamilies.find(family => !Fonts.handwritingFamilies.includes(family));
                fixtureWindow.check(!!installed, "an installed non-preset font is available");
                otherFont.comboBox.activated(otherFont.model.findIndex(item => item.value === installed));
                fixtureWindow.check(entry.fontFamily === installed && fonts.currentValue === "", "installed font selection stays Custom");
                otherFont.selected("Caveat");
                fixtureWindow.check(entry.useCustomFont && otherFont.visible && fonts.currentValue === "", "a bundled font can also be selected in Custom mode");
                fonts.selected("Pacifico");
                fixtureWindow.check(!entry.useCustomFont && !otherFont.visible && entry.fontFamily === "Pacifico", "preset selection exits Custom mode");
                entry.fontFamily = "Previously configured font";
                fixtureWindow.check(otherFont.visible && fonts.currentValue === "", "legacy custom fonts open in Custom mode");
                fixtureWindow.check(otherFont.model.some(item => item.value === entry.fontFamily), "unavailable saved fonts are preserved");
                fixtureWindow.check(autoColors.checked && !colors.visible, "automatic colors hide manual choices");
                autoColors.click();
                fixtureWindow.check(!autoColors.checked && colors.visible && entry.color === "primary", "turning off automatic colors enables a manual color");
                colors.selected("tertiary");
                fixtureWindow.check(entry.color === "tertiary" && colors.visible, "manual color selection is saved");
                autoColors.click();
                fixtureWindow.check(autoColors.checked && !colors.visible && entry.color === "", "automatic colors clear the manual selection");
                entry.color = "secondary";
                fixtureWindow.check(!autoColors.checked && colors.visible, "external color changes retain the switch binding");
                entry.color = "";
                fixtureWindow.check(autoColors.checked && !colors.visible, "external automatic colors hide manual choices again");
            }
        }
''')

    def test_window_rule_components_load(self):
        self.load_components(["modules/ii/settings/pages/compositor/WindowRuleEditorDialog.qml",
                              "modules/ii/settings/pages/compositor/WindowRulesConfig.qml"])

    def test_custom_window_rules_are_visible_with_full_advanced_configuration(self):
        self.load_components(["modules/ii/settings/pages/compositor/WindowRulesConfig.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function descendants(node, found, visited) {
            if (visited.has(node)) return;
            visited.add(node);
            found.push(node);
            for (const child of [...(node.children || []), ...(node.data || [])]) descendants(child, found, visited);
        }
        Timer {
            interval: 700; running: true
            onTriggered: {
                fixtureWindow.check(NiriConfig.externalWindowRules.length === 1, "custom rule is discovered");
                const nodes = [];
                fixtureWindow.descendants(loader0.item, nodes, new Set());
                const rule = nodes.find(node => typeof node.text === "string" && node.text.includes("background-effect"));
                fixtureWindow.check(!!rule && rule.visible, "full advanced rule is displayed");
                fixtureWindow.check(rule.text.includes('exclude title="secret"'), "exclusions stay intact");
                const empty = nodes.find(node => node.text === "No window rules yet");
                fixtureWindow.check(!empty.visible, "custom rules suppress the empty state");
            }
        }
''', niri_config='window-rule { match app-id=r#"^org\\.example$"#; match app-id="kitty"; exclude title="secret"; background-effect { blur true; }; }')

    def test_niri_pages_do_not_save_clamped_or_rounded_custom_values_on_load(self):
        self.load_components([
            "modules/ii/settings/pages/input/NiriPointerConfig.qml",
            "modules/ii/settings/pages/input/NiriKeyboardConfig.qml",
            "modules/ii/settings/pages/compositor/NiriLayoutConfig.qml",
            "modules/ii/settings/pages/style/WindowsEffectsConfig.qml",
            "modules/ii/settings/pages/style/IconThemesConfig.qml",
        ], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        Timer {
            interval: 700; running: true
            onTriggered: {
                fixtureWindow.check(NiriConfig.ready, "niri settings loaded");
                fixtureWindow.check(NiriConfig.options.decoration.border.width === 1.5, "fractional border is not rounded on load");
                fixtureWindow.check(NiriConfig.options.input.repeatDelay === 1500, "repeat delay outside UI range is preserved");
                fixtureWindow.check(NiriConfig.options.cursor.size === 80, "cursor size outside UI range is preserved");
                fixtureWindow.check(NiriConfig.options.cursor.theme === "custom-theme", "niri cursor theme is authoritative");
                fixtureWindow.check(NiriConfig.options.decoration.blur.noise === 0.2345, "noise is not rounded on load");
                fixtureWindow.check(Object.keys(NiriConfig.pendingChanges).length === 0, "loading settings queues no changes");
            }
        }
''', niri_config='''input { keyboard { repeat-delay 1500; repeat-rate 120; }; mouse { natural-scroll; accel-speed 0.45; }; }
layout { border { on; width 1.5; }; default-column-width { fixed 1000; }; }
blur { passes 10; noise 0.2345; }
cursor { xcursor-theme "custom-theme"; xcursor-size 80; }
animations { slowdown 0.75; }''')

    def test_storage_components_load(self):
        self.load_components(["modules/ii/sidebarRight/drives/DrivesDialog.qml"])

    def test_wellbeing_components_load_with_usage(self):
        self.load_components(["modules/ii/sidebarRight/screentime/ScreenTimeDialog.qml",
                              "modules/ii/settings/pages/system/WellbeingConfig.qml",
                              "modules/ii/background/widgets/screentime/ScreenTimeWidget.qml"])

    def test_wellbeing_navigation_and_limit_changes(self):
        self.load_components(["modules/ii/sidebarRight/screentime/AppLimitSheet.qml",
                              "modules/ii/sidebarRight/screentime/WeeklyChart.qml",
                              "modules/ii/sidebarRight/screentime/AppUsageList.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        Timer {
            interval: 400; running: true
            onTriggered: {
                fixtureWindow.check(Config.ready, "settings are ready before changes");
                loader0.item.presentFor("kitty");
                loader0.item.setLimit(75);
                fixtureWindow.check(ScreenTime.appLimits.kitty === 75, "app duration saves");
                loader0.item.presentFor("kitty");
                loader0.item.setLimit(0);
                fixtureWindow.check(!("kitty" in ScreenTime.appLimits), "zero duration removes the limit");
                loader0.item.presentFor("");
                loader0.item.setLimit(120);
                fixtureWindow.check(Config.options.wellbeing.dailyLimit === 120, "global duration saves separately");
                loader1.item.selectedDate = ScreenTime.todayKey;
                loader1.item.weekOffset = -1;
                fixtureWindow.check(loader1.item.selectedDate === "", "week navigation clears day selection");
                fixtureWindow.check(loader1.item.week.length === 7, "previous week remains complete");
                loader1.item.weekOffset = 0;
                const findBars = (node, list) => {
                    if ("normalizedRatio" in node) list.push(node);
                    for (const child of node.children || []) findBars(child, list);
                };
                const barsBefore = [];
                findBars(loader1.item, barsBefore);
                fixtureWindow.check(barsBefore.length === 7, "weekly chart instantiates 7 bar items");
                ScreenTime.days = [{date: ScreenTime.todayKey, active: 3660, apps: {kitty: 3660}}];
                const barsAfter = [];
                findBars(loader1.item, barsAfter);
                fixtureWindow.check(barsBefore.every((bar, index) => bar === barsAfter[index]),
                    "updating ScreenTime.days keeps bar delegates alive instead of dropping and bouncing");
                loader2.item.days = ScreenTime.days;
                fixtureWindow.check(loader2.item.apps[0].appId === "kitty", "usage list receives the tracked application");
            }
        }
''')

    def test_wellbeing_settings_page_layout_and_chart_bounds(self):
        self.load_components(["modules/ii/settings/pages/system/WellbeingConfig.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function descendants(node, found, visited) {
            if (visited.has(node)) return;
            visited.add(node);
            found.push(node);
            for (const child of [...(node.children || []), ...(node.data || [])]) descendants(child, found, visited);
        }
        Timer {
            interval: 400; running: true
            onTriggered: {
                const page = loader0.item;
                fixtureWindow.check(page.wideLayout === true, "wide settings window uses two-column overview layout");
                const nodes = [];
                fixtureWindow.descendants(page, nodes, new Set());
                const chart = nodes.find(node => "weekOffset" in node && "maxChartWidth" in node);
                fixtureWindow.check(!!chart, "settings page renders WeeklyChart");
                fixtureWindow.check(chart.width <= 520, "weekly chart avoids excessive wide spacing");
                const apps = {};
                for (let i = 0; i < 10; i++) apps["app" + i] = 120 * (10 - i);
                ScreenTime.days = [{date: ScreenTime.todayKey, active: 6600, apps: apps}];
                Config.options.wellbeing.dailyLimit = 60;
                ScreenTime.setAppLimit("app0", 15);
                Qt.callLater(() => {
                    fixtureWindow.check(page.apps.length === 10, "all tracked apps are aggregated");
                    fixtureWindow.check(page.visibleApps.length === 8, "initial settings list caps at 8 rows without clipping");
                    page.showAllApps = true;
                    fixtureWindow.check(page.visibleApps.length === 10, "showAllApps reveals remaining apps");
                    fixtureWindow.check(page.appLimitEntries.length === 1 && page.appLimitEntries[0] === "app0",
                        "per-app limit entry is listed");
                });
            }
        }
''')

    def test_desktop_wellbeing_is_interactive_without_opening_quick_settings(self):
        self.load_components(["modules/ii/background/widgets/screentime/ScreenTimeWidget.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function checkDivider(divider) {
            const left = divider.mapToItem(divider.parent, 0, 0).x;
            fixtureWindow.check(divider.width > 0 && left >= 0 && left + divider.width <= divider.parent.width,
                "header divider stays within the content width");
        }
        function descendants(node, found, visited) {
            if (visited.has(node)) return;
            visited.add(node);
            found.push(node);
            for (const child of [...(node.children || []), ...(node.data || [])]) descendants(child, found, visited);
        }
        Timer {
            interval: 400; running: true
            onTriggered: {
                const nodes = [];
                fixtureWindow.descendants(loader0.item, nodes, new Set());
                const tips = nodes.filter(node => "extraVisibleCondition" in node);
                fixtureWindow.check(tips.length >= 7, "chart tooltips are instantiated");
                fixtureWindow.check(tips.every(tip => !tip.visible), "tooltips stay hidden while the chart is not hovered");
                const content = nodes.find(node => "desktop" in node && "period" in node);
                fixtureWindow.check(!!content, "desktop hosts the shared detailed wellbeing content");
                const chart = nodes.find(node => "weekOffset" in node && "maxChartWidth" in node);
                const axisLabel = nodes.find(node => "text" in node && node.text === ScreenTime.formatTime(chart.axis.top));
                fixtureWindow.check(!axisLabel.visible, "desktop chart does not reserve the time axis");
                const divider = content.parent.children.find(node => node.implicitHeight === 1);
                fixtureWindow.checkDivider(divider);
                const limits = nodes.find(node => "presentFor" in node);
                limits.presentFor("kitty");
                fixtureWindow.check(GlobalStates.desktopWidgetKeyboardFocus, "desktop limit editor requests keyboard focus");
                limits.setLimit(45);
                fixtureWindow.check(ScreenTime.appLimits.kitty === 45, "desktop app limit is editable");
                fixtureWindow.check(!GlobalStates.desktopWidgetKeyboardFocus, "closing the editor releases keyboard focus");
                GlobalStates.sidebarRightOpen = false;
                loader0.item.clicked(null);
                fixtureWindow.check(!GlobalStates.sidebarRightOpen, "clicking the desktop card does not open quick settings");
                fixtureWindow.check(loader0.item.height < 500, "sparse usage does not leave a tall empty card");
                const footer = nodes.find(node => node.buttonText === Translation.tr("Daily limit"));
                const usage = nodes.find(node => "limitRequested" in node && "apps" in node);
                fixtureWindow.check(usage.height <= 75, "sparse usage fits without blank list space");
                fixtureWindow.check(footer.mapToItem(loader0.item, 0, 0).y + footer.height <= loader0.item.height,
                    "portrait limit controls fit inside the card");
                Config.options.background.widgets.screentime.sizeMode = "1x4";
                Qt.callLater(() => {
                    fixtureWindow.check(loader0.item.width === 480, "wide card keeps a compact width");
                    fixtureWindow.checkDivider(divider);
                    fixtureWindow.check(footer.mapToItem(loader0.item, 0, 0).y + footer.height <= loader0.item.height,
                        "wide limit controls fit inside the card too");
                });
            }
        }
''')

    def test_desktop_wellbeing_caps_long_app_lists(self):
        self.load_components(["modules/ii/background/widgets/screentime/ScreenTimeWidget.qml"], '''
        property var usageList
        property var footer
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function findItems(node) {
            if ("limitRequested" in node && "apps" in node) fixtureWindow.usageList = node;
            if (node.buttonText === Translation.tr("Daily limit")) fixtureWindow.footer = node;
            for (const child of node.children || []) fixtureWindow.findItems(child);
        }
        Timer {
            interval: 300; running: true
            onTriggered: {
                const apps = {};
                for (let i = 0; i < 10; i++) apps["app" + i] = 60 * (10 - i);
                ScreenTime.days = [{date: ScreenTime.todayKey, active: 3300, apps: apps}];
            }
        }
        Timer {
            interval: 700; running: true
            onTriggered: {
                fixtureWindow.findItems(loader0.item);
                const usageList = fixtureWindow.usageList;
                const footer = fixtureWindow.footer;
                fixtureWindow.check(usageList.count === 10, "all apps remain accessible in the compact card");
                fixtureWindow.check(usageList.height <= 144, "long usage lists have a bounded viewport");
                fixtureWindow.check(usageList.contentHeight > usageList.height, "long lists scroll instead of growing the card");
                fixtureWindow.check(loader0.item.height < 550, "busy usage still keeps the card compact");
                fixtureWindow.check(footer.mapToItem(loader0.item, 0, 0).y + footer.height <= loader0.item.height,
                    "daily limit controls fit below a long list");
                ScreenTime.days = [];
            }
        }
        Timer {
            interval: 1000; running: true
            onTriggered: {
                const usageList = fixtureWindow.usageList;
                fixtureWindow.check(usageList.count === 0, "empty history clears the app list");
                fixtureWindow.check(loader0.item.height < 500, "empty usage shrinks back to the compact height");
                fixtureWindow.check(usageList.height >= 70, "empty state retains enough room for its message");
            }
        }
''')

    def test_network_popup_details_are_compact_and_skip_empty_values(self):
        self.load_components(["modules/ii/bar/NetworkSpeedPopup.qml"], '''
        property var popupContent
        property var details
        property var rows
        property real fullHeight
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        Timer {
            interval: 200; running: true
            onTriggered: {
                const content = loader0.item.contentComponent.createObject(fixtureWindow.contentItem);
                content.width = Qt.binding(() => content.implicitWidth);
                content.height = Qt.binding(() => content.implicitHeight);
                fixtureWindow.popupContent = content;
                fixtureWindow.details = content.children[2];
                fixtureWindow.rows = [...fixtureWindow.details.children[0].children];
            }
        }
        Timer {
            interval: 400; running: true
            onTriggered: {
                const content = fixtureWindow.popupContent;
                const details = fixtureWindow.details;
                const layout = details.children[0];
                const rows = fixtureWindow.rows;
                fixtureWindow.check(rows.length === 5, "all network detail rows are present");
                fixtureWindow.check(details.height < 200, "details do not reserve 64 pixels per row");
                fixtureWindow.check(content.height < 350, "popup fits its compact content");
                fixtureWindow.check(layout.x === 8 && layout.y === 8, "detail card keeps its inset");
                for (let i = 1; i < rows.length; i++) {
                    const gap = rows[i].y - rows[i - 1].y - rows[i - 1].height;
                    fixtureWindow.check(Math.abs(gap - 8) < 1, "detail rows have only a small gap");
                }
                fixtureWindow.fullHeight = content.height;
                Network.publicIpAddress = "";
            }
        }
        Timer {
            interval: 600; running: true
            onTriggered: {
                fixtureWindow.check(!fixtureWindow.rows[2].visible, "unavailable public IP is hidden");
                fixtureWindow.check(fixtureWindow.popupContent.height < fixtureWindow.fullHeight - 20,
                    "hidden values leave no empty row");
                Network.networkInterface = "";
                Network.ipAddress = "";
                Network.gateway = "";
                Network.macAddress = "";
            }
        }
        Timer {
            interval: 800; running: true
            onTriggered: {
                fixtureWindow.check(!fixtureWindow.details.visible, "empty details card is hidden");
                fixtureWindow.check(fixtureWindow.popupContent.height < fixtureWindow.fullHeight - 100,
                    "disconnected popup shrinks");
                fixtureWindow.popupContent.destroy();
            }
        }
''')

    def test_storage_manager_switches_inside_the_popup(self):
        self.load_components(["modules/ii/bar/RemovableDrivePopup.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function findButton(node, text) {
            if (node.buttonText === text) return node;
            for (const child of node.children || []) {
                const found = fixtureWindow.findButton(child, text);
                if (found) return found;
            }
            return null;
        }
        Timer {
            interval: 400; running: true
            onTriggered: {
                const content = loader0.item.contentComponent.createObject(fixtureWindow.contentItem);
                content.width = Qt.binding(() => content.implicitWidth);
                content.height = Qt.binding(() => content.implicitHeight);
                GlobalStates.sidebarRightOpen = false;
                fixtureWindow.check(content.width === 340, "removable view has a stable width");
                const layout = content.children[0];
                fixtureWindow.check(layout.x === 12 && layout.y === 12, "popup content has an extra inset on top and left");
                fixtureWindow.check(layout.width === content.width - 24, "popup content stays inset from the right border");
                fixtureWindow.check(content.implicitHeight === layout.implicitHeight + 24, "popup keeps bottom padding too");
                Drives.lastError = "Drive operation failed: " + "x".repeat(200);
                fixtureWindow.check(content.implicitWidth === 340, "long errors cannot stretch the popup");
                const button = fixtureWindow.findButton(content, Translation.tr("Storage manager"));
                fixtureWindow.check(!!button, "popup exposes the storage manager button");
                button.clicked();
                fixtureWindow.check(loader0.item.showStorageManager, "button switches the popup to storage details");
                fixtureWindow.check(content.implicitWidth === 420, "storage view provides more room inside the dropdown");
                fixtureWindow.check(!GlobalStates.sidebarRightOpen, "storage details do not open quick settings");
                Qt.callLater(() => {
                    fixtureWindow.check(layout.width === content.width - 24, "storage manager preserves the inset too");
                    button.clicked();
                    fixtureWindow.check(!loader0.item.showStorageManager, "back returns to removable devices");
                    content.destroy();
                });
            }
        }
''')

    def test_storage_rows_distinguish_mountable_and_mounted_volumes(self):
        self.load_components(["modules/ii/sidebarRight/drives/DrivePartitionRow.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        Timer {
            interval: 400; running: true
            onTriggered: {
                const row = loader0.item;
                row.width = 316;
                row.height = Qt.binding(() => row.implicitHeight);
                row.partition = {device: "/dev/ui-test", label: "USMAN", size: 42948624384,
                    filesystem: "exfat", mountPoint: "", total: null, used: null, free: null, usage: 0};
                const action = row.children[0].children.find(child => "materialIcon" in child);
                fixtureWindow.check(!row.mounted && row.canMount, "detected volume is not assumed to be mounted");
                fixtureWindow.check(action.visible && action.mainText === Translation.tr("Mount"), "unmounted volume offers an explicit mount action");
                row.partition = Object.assign({}, row.partition, {mountPoint: "/media/USMAN", total: 100, used: 30, free: 70, usage: 0.3});
                fixtureWindow.check(row.mounted && action.materialIcon === "eject" && action.mainText === "", "mounted volume offers unmount instead");
                row.partition = Object.assign({}, row.partition, {mountPoint: "", filesystem: "crypto_LUKS", total: null});
                fixtureWindow.check(!row.canMount && !action.visible, "encrypted volume does not offer an unsupported mount action");
            }
        }
''')

    def test_desktop_pet_presets_custom_gifs_and_thought_cloud(self):
        self.load_components(["modules/ii/background/widgets/ducky/DesktopPets.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function descendants(node, found, visited) {
            if (!node || typeof node !== "object" || visited.has(node)) return;
            visited.add(node);
            found.push(node);
            if (node.children && node.children.length !== undefined) {
                for (let i = 0; i < node.children.length; i++) fixtureWindow.descendants(node.children[i], found, visited);
            }
            if (node.data && node.data.length !== undefined) {
                for (let i = 0; i < node.data.length; i++) fixtureWindow.descendants(node.data[i], found, visited);
            }
        }
        property real initialHeight: 0
        TestCase { id: ev; when: false }
        Timer {
            interval: 300; running: true
            onTriggered: {
                const widget = loader0.item;
                const catalog = widget.petCatalog;
                const entry = Config.options.background.widgets.ducky;
                fixtureWindow.check(catalog.builtInPets.length >= 3, "curated built-in pets are registered");
                fixtureWindow.check(catalog.builtInPets.some(p => p.id === "bongo-cat"), "Bongo Cat preset is present");
                fixtureWindow.check(catalog.builtInPets.some(p => p.id === "anime-girl"), "Anime Girl preset is present");
                fixtureWindow.check(widget.currentPet.id === "psyduck", "widget defaults to Psyduck");

                entry.pet = "bongo-cat";
                fixtureWindow.check(widget.currentPet.id === "bongo-cat", "switching preset updates currentPet");
                fixtureWindow.check(widget.speechText.includes("Tap"), "Bongo Cat uses its preset thought text");

                entry.pet = "custom:missing-pet.gif";
                fixtureWindow.check(widget.currentPet.id === "psyduck", "missing custom GIF falls back to Psyduck");

                entry.thoughtText = "Mem %ram%%";
                fixtureWindow.check(/^Mem \\d+%$/.test(widget.speechText), "custom thought text formats %ram%");

                const nodes = [];
                fixtureWindow.descendants(widget, nodes, new Set());
                const animImg = nodes.find(n => n && typeof n.playing === "boolean" && "currentFrame" in n);
                fixtureWindow.check(!!animImg && String(animImg.source).endsWith("psyduck.gif"), "AnimatedImage renders the active GIF");

                // Clicking the GIF triggers petCount; dragging the GIF moves the widget without petting.
                const gifCenterX = widget.width / 2;
                const gifCenterY = widget.height - 60;
                const petsBeforeClick = widget.petCount;
                ev.mouseClick(widget, gifCenterX, gifCenterY);
                fixtureWindow.check(widget.petCount === petsBeforeClick + 1, "clicking the GIF triggers petCount");

                const startX = widget.x;
                const startY = widget.y;
                const petsBeforeDrag = widget.petCount;
                ev.mousePress(widget, gifCenterX, gifCenterY);
                ev.mouseMove(widget, gifCenterX + 48, gifCenterY + 36);
                ev.mouseMove(widget, gifCenterX + 84, gifCenterY + 60);
                ev.mouseRelease(widget, gifCenterX + 84, gifCenterY + 60);
                fixtureWindow.check(widget.x > startX && widget.y > startY, "holding and dragging the GIF moves the widget");
                fixtureWindow.check(widget.petCount === petsBeforeDrag, "dragging the GIF does not trigger petCount");

                fixtureWindow.initialHeight = widget.implicitHeight;
                entry.showThoughtCloud = false;

                const sampleAsset = "file://" + catalog.assetsDir + "/bongo-cat.gif";
                catalog.importCustomGif(sampleAsset);
            }
        }
        Timer {
            interval: 800; running: true
            onTriggered: {
                const widget = loader0.item;
                const catalog = widget.petCatalog;
                const entry = Config.options.background.widgets.ducky;
                fixtureWindow.check(widget.implicitHeight < fixtureWindow.initialHeight, "hiding thought cloud shrinks 2x2 widget height");
                fixtureWindow.check(widget.edgeOverflow > 0, "DesktopPets permits corner tucking past transparent GIF margins");
                const cornerX = widget.scaledScreenWidth - widget.width + 20;
                const cornerY = widget.scaledScreenHeight - widget.height + 20;
                entry.x = cornerX;
                entry.y = cornerY;
                fixtureWindow.check(widget.targetX === cornerX && widget.targetY === cornerY, "corner placement does not bounce back inside transparent margin");
                fixtureWindow.check(catalog.customPets.length === 1, "imported custom GIF appears in customPets");
                fixtureWindow.check(entry.pet === "custom:bongo-cat.gif", "imported custom GIF becomes active");
                fixtureWindow.check(widget.currentPet.isCustom === true, "widget switches to imported custom GIF");

                catalog.removeCustomGif("custom:bongo-cat.gif");
            }
        }
        Timer {
            interval: 1100; running: true
            onTriggered: {
                const catalog = loader0.item.petCatalog;
                fixtureWindow.check(catalog.customPets.length === 0, "removed custom GIF disappears from customPets");
                fixtureWindow.check(Config.options.background.widgets.ducky.pet === "psyduck", "removing active custom GIF resets to Psyduck");
            }
        }
''', shell_config={"background": {"widgets": {"ducky": {"enable": True, "x": 48, "y": 44}}}})

    def test_desktop_pet_settings_previews_and_controls(self):
        self.load_components(["modules/ii/settings/pages/desktop/WidgetsConfig.qml"], '''
        function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
        function descendants(node, found, visited) {
            if (!node || typeof node !== "object" || visited.has(node)) return;
            visited.add(node);
            found.push(node);
            if (node.children && node.children.length !== undefined) {
                for (let i = 0; i < node.children.length; i++) fixtureWindow.descendants(node.children[i], found, visited);
            }
            if (node.data && node.data.length !== undefined) {
                for (let i = 0; i < node.data.length; i++) fixtureWindow.descendants(node.data[i], found, visited);
            }
        }
        Timer {
            interval: 700; running: true
            onTriggered: {
                const entry = Config.options.background.widgets.ducky;
                entry.enable = true;
                const nodes = [];
                fixtureWindow.descendants(loader0.item, nodes, new Set());

                const petSection = nodes.find(n => n && n.title === "Desktop Pet");
                fixtureWindow.check(!!petSection && petSection.visible, "Desktop Pet settings section becomes visible when enabled");

                const catalog = nodes.find(n => n && "builtInPets" in n && "pickerScriptPath" in n);
                fixtureWindow.check(!!catalog && catalog.pickerScriptPath.endsWith("scripts/pets/pick-gif.py"), "PetCatalog configures system file picker helper");

                const addBtn = nodes.find(n => n && n.mainText === "Add GIF");
                fixtureWindow.check(!!addBtn, "Add GIF button is present in settings");

                const previews = nodes.filter(n => n && typeof n.playing === "boolean" && "currentFrame" in n);
                fixtureWindow.check(previews.length >= catalog.builtInPets.length, "live AnimatedImage preview exists for each animation");

                const animeCard = nodes.find(n => n && n.modelData && n.modelData.id === "anime-girl" && n.children && n.children.length > 0);
                const animeBtn = animeCard ? animeCard.children[0] : null;
                fixtureWindow.check(!!animeBtn, "Anime Girl preview card button exists");
                animeBtn.clicked();
                fixtureWindow.check(entry.pet === "anime-girl", "clicking a preview card selects that animation");

                const layoutArray = nodes.find(n => n && "options" in n && n.options.some(o => o.value === "1x4"));
                fixtureWindow.check(!!layoutArray, "layout mode selector is present");
                layoutArray.selected("1x4");
                fixtureWindow.check(entry.sizeMode === "1x4", "selecting Wide updates sizeMode");

                const cloudSwitch = nodes.find(n => n && "checkable" in n && n.text === "Show thought cloud");
                const thoughtInput = nodes.find(n => n && "textArea" in n && n.text === "Thought cloud text");
                fixtureWindow.check(!!cloudSwitch && !!thoughtInput && thoughtInput.visible, "thought cloud controls are visible initially");
                cloudSwitch.click();
                fixtureWindow.check(!entry.showThoughtCloud && !thoughtInput.visible, "turning off thought cloud hides the text input");
            }
        }
''')

    def test_desktop_pet_system_file_picker_script(self):
        import importlib.util
        from unittest import mock

        spec = importlib.util.spec_from_file_location("pick_gif", REPOSITORY / "scripts/pets/pick-gif.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)

        with mock.patch.object(module, "pick_via_portal", return_value=(True, "/home/test/pet.gif")):
            self.assertEqual(module.main(), 0)

        with mock.patch.object(module, "pick_via_portal", return_value=(True, "")):
            self.assertEqual(module.main(), 1)

        with mock.patch.object(module, "pick_via_portal", return_value=(False, "")):
            self.assertEqual(module.main(), 2)

    def test_cursor_themes_discover_local_system_symlinks_and_refresh(self):
        with tempfile.TemporaryDirectory(prefix="cursor-themes-") as theme_dir:
            base = Path(theme_dir)
            fake_home = base / "home"
            xdg_data_home = base / "xdg_data_home"
            sys_share = base / "sys_share"
            target = base / "external_cursor"

            (fake_home / ".icons/LocalDotCursor/cursors").mkdir(parents=True)
            (fake_home / ".icons/LocalDotCursor/index.theme").write_text("[Icon Theme]\nName=LocalDotCursor\nInherits=hicolor\n")
            (xdg_data_home / "icons/RealIconTheme/16x16/apps").mkdir(parents=True)
            (xdg_data_home / "icons/RealIconTheme/index.theme").write_text("[Icon Theme]\nName=RealIconTheme\nDirectories=16x16/apps\n")
            (xdg_data_home / "icons/Xdg Space Cursor/cursors").mkdir(parents=True)
            (target / "cursors").mkdir(parents=True)
            (fake_home / ".icons/SymlinkedCursor").symlink_to(target)
            (sys_share / "icons/SystemXdgCursor/cursors").mkdir(parents=True)
            (sys_share / "icons/default/cursors").mkdir(parents=True)
            (sys_share / "themes/Emacs/gtk-3.0").mkdir(parents=True)
            (sys_share / "themes/Emacs/gtk-3.0/gtk-keys.css").write_text("")
            (sys_share / "themes/RealGtkTheme/gtk-3.0").mkdir(parents=True)
            (sys_share / "themes/RealGtkTheme/gtk-3.0/gtk.css").write_text("")

            delayed_theme = fake_home / ".icons/NewlyInstalledCursor/cursors"

            output = self.load_components(
                ["modules/ii/settings/pages/style/IconThemesConfig.qml", "modules/common/widgets/ConfigComboBox.qml"],
                '''
                function check(condition, message) { if (!condition) console.error("ASSERTION_FAILED", message); }
                function findCombo(node, title) {
                    if (!node || typeof node !== "object") return null;
                    if (node.text === title && "comboBox" in node) return node;
                    for (const child of (node.children || [])) {
                        const hit = findCombo(child, title);
                        if (hit) return hit;
                    }
                    for (const child of (node.data || [])) {
                        const hit = findCombo(child, title);
                        if (hit) return hit;
                    }
                    return null;
                }
                property var dynamicThemes: ["Alpha", "Beta"]
                property string dynamicValue: "Alpha"
                property int stage: 0
                Timer {
                    interval: 200; repeat: true; running: true
                    onTriggered: {
                        const themes = Array.from(SystemTheming.cursorThemes);
                        const icons = Array.from(SystemTheming.iconThemes);
                        const gtks = Array.from(SystemTheming.gtkThemes);
                        if (fixtureWindow.stage === 0 && NiriConfig.ready && themes.includes("LocalDotCursor")) {
                            fixtureWindow.check(icons.includes("RealIconTheme"), "real icon theme with Directories= is listed");
                            fixtureWindow.check(!icons.includes("LocalDotCursor"), "cursor-only theme is excluded from iconThemes");
                            fixtureWindow.check(!icons.includes("SystemXdgCursor"), "cursor-only theme without index.theme is excluded from iconThemes");
                            fixtureWindow.check(gtks.includes("RealGtkTheme"), "real GTK theme is listed");
                            fixtureWindow.check(!gtks.includes("Emacs"), "key-only theme Emacs is excluded from gtkThemes");
                            const gtkRow = fixtureWindow.findCombo(loader0.item, "GTK theme");
                            fixtureWindow.check(!!gtkRow, "GTK theme combo row exists");
                            fixtureWindow.check(gtkRow.model[0].value === "default" && gtkRow.model[0].displayName === "Default",
                                "Default matugen entry is first in GTK theme combo");
                            fixtureWindow.check(gtkRow.model[1].value === "Adwaita" && gtkRow.model[1].displayName === "Adwaita",
                                "Adwaita entry appears in GTK theme combo");
                            fixtureWindow.check(themes.includes("Xdg Space Cursor"), "xdg data home cursor with spaces is listed");
                            fixtureWindow.check(themes.includes("SymlinkedCursor"), "symlinked local cursor is listed");
                            fixtureWindow.check(themes.includes("SystemXdgCursor"), "XDG_DATA_DIRS cursor is listed");
                            fixtureWindow.check(!themes.includes("default"), "default directory is not duplicated");
                            const comboRow = fixtureWindow.findCombo(loader0.item, "Cursor theme");
                            fixtureWindow.check(!!comboRow, "cursor theme combo row exists");
                            fixtureWindow.check(comboRow.model.some(item => item.value === "SymlinkedCursor"),
                                "symlinked cursor appears in combo model");
                            fixtureWindow.check(comboRow.comboBox.displayText === "LocalDotCursor",
                                "initial niri cursor theme is selected");

                            const preserveCombo = loader1.item;
                            preserveCombo.visible = false;
                            preserveCombo.model = Qt.binding(() => [{ displayName: "Default", value: "default" }]
                                .concat(fixtureWindow.dynamicThemes.map(t => ({ displayName: t, value: t }))));
                            preserveCombo.currentValue = Qt.binding(() => fixtureWindow.dynamicValue);
                            preserveCombo.selected.connect(newValue => fixtureWindow.dynamicValue = newValue);
                            preserveCombo.comboBox.currentIndex = 2;
                            preserveCombo.comboBox.activated(2);
                            fixtureWindow.dynamicThemes = ["Alpha", "Beta", "Gamma"];
                            fixtureWindow.check(preserveCombo.comboBox.displayText === "Beta",
                                "combo preserves selected theme when model refreshes");

                            Quickshell.execDetached(["mkdir", "-p", ''' + json.dumps(str(delayed_theme)) + ''']);
                            fixtureWindow.stage = 1;
                            loader0.item.visible = false;
                        } else if (fixtureWindow.stage === 1) {
                            fixtureWindow.stage = 2;
                            loader0.item.visible = true;
                        } else if (fixtureWindow.stage === 2 && themes.includes("NewlyInstalledCursor")) {
                            const comboRow = fixtureWindow.findCombo(loader0.item, "Cursor theme");
                            fixtureWindow.check(comboRow.model.some(item => item.value === "NewlyInstalledCursor"),
                                "newly installed cursor appears after returning to page");
                            fixtureWindow.stage = 3;
                            console.log("CURSOR_TEST_DONE");
                            Qt.quit();
                        }
                    }
                }
                ''',
                niri_config='cursor { xcursor-theme "LocalDotCursor"; xcursor-size 24; }',
                env={
                    "HOME": str(fake_home),
                    "XDG_DATA_HOME": str(xdg_data_home),
                    "XDG_DATA_DIRS": str(sys_share),
                },
            )
            self.assertIn("CURSOR_TEST_DONE", output)

    def test_set_gtk_theme_script_handles_default_adwaita_and_custom(self):
        with tempfile.TemporaryDirectory(prefix="gtk-theme-script-") as tmp:
            root = Path(tmp)
            fake_home = root / "home"
            config_home = root / "config"
            fake_bin = root / "bin"
            (fake_home).mkdir()
            (config_home / "gtk-3.0").mkdir(parents=True)
            (config_home / "gtk-4.0").mkdir(parents=True)
            fake_bin.mkdir()

            gsettings_log = root / "gsettings.log"
            gsettings_bin = fake_bin / "gsettings"
            gsettings_bin.write_text(f'''#!/usr/bin/env bash
if [[ "$1" == "get" && "$3" == "color-scheme" ]]; then
    echo "'prefer-dark'"
    exit 0
fi
printf '%s\\n' "$*" >> "{gsettings_log}"
''')
            gsettings_bin.chmod(0o755)

            env = dict(
                os.environ,
                HOME=str(fake_home),
                XDG_CONFIG_HOME=str(config_home),
                XDG_DATA_HOME=str(root / "data"),
                PATH=f"{fake_bin}:{os.environ.get('PATH', '')}",
            )

            matugen_css = "/*\n * GTK Main stylesheet\n * Generated with Matugen\n */\n@import \"colors.css\";\n"
            custom_css = "/* user custom css */\n"
            (config_home / "gtk-3.0/gtk.css").write_text(matugen_css)
            (config_home / "gtk-4.0/gtk.css").write_text(custom_css)

            script = REPOSITORY / "scripts/theming/set-gtk-theme.sh"
            subprocess.run(["bash", str(script), "default"], check=True, env=env)
            self.assertTrue((config_home / "gtk-3.0/gtk.css").exists())
            gtk3_ini = (config_home / "gtk-3.0/settings.ini").read_text()
            self.assertIn("gtk-theme-name=Adwaita", gtk3_ini)
            self.assertIn("gtk-application-prefer-dark-theme=1", gtk3_ini)

            subprocess.run(["bash", str(script), "Adwaita"], check=True, env=env)
            self.assertFalse((config_home / "gtk-3.0/gtk.css").exists())
            self.assertTrue((config_home / "gtk-4.0/gtk.css").exists())
            gtk4_ini = (config_home / "gtk-4.0/settings.ini").read_text()
            self.assertIn("gtk-theme-name=Adwaita", gtk4_ini)
            self.assertIn("gtk-application-prefer-dark-theme=1", gtk4_ini)

            subprocess.run(["bash", str(script), "cachyos-nord"], check=True, env=env)
            self.assertIn("gtk-theme-name=cachyos-nord", (config_home / "gtk-3.0/settings.ini").read_text())
            self.assertIn('gtk-theme-name="cachyos-nord"', (fake_home / ".gtkrc-2.0").read_text())

            (root / "data/themes/adw-gtk3-dark").mkdir(parents=True)
            subprocess.run(["bash", str(script), "default"], check=True, env=env)
            self.assertIn("gtk-theme-name=adw-gtk3-dark", (config_home / "gtk-3.0/settings.ini").read_text())
