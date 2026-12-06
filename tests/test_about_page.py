import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPOSITORY = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class AboutPageTests(unittest.TestCase):
    def load_about(self, system_info_qml, payload, assertion_js, script_delay=0.0, layout_cache=None):
        with tempfile.TemporaryDirectory(prefix="about-qml-") as directory:
            root = Path(directory)
            for name in ("modules", "assets", "translations", "GlobalStates.qml"):
                (root / name).symlink_to(REPOSITORY / name)

            scripts_system = root / "scripts/system"
            scripts_system.mkdir(parents=True)
            (scripts_system / "system_info.py").write_text(
                "import time\n"
                f"if {script_delay} > 0: time.sleep({script_delay})\n"
                f"print({json.dumps(json.dumps(payload))})\n"
            )

            services = root / "services"
            services.mkdir()
            for service in (REPOSITORY / "services").iterdir():
                if service.name not in ("Idle.qml", "SystemInfo.qml", "Updates.qml", "Battery.qml", "DateTime.qml"):
                    (services / service.name).symlink_to(service)

            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")
            (services / "SystemInfo.qml").write_text(system_info_qml)
            (services / "Updates.qml").write_text(
                'pragma Singleton\nimport Quickshell\nSingleton {\n'
                '    property bool checking: false\n'
                '    property int count: 3\n'
                '    property int pacmanCount: 2\n'
                '    property int aurCount: 1\n'
                '    property int flatpakCount: 0\n'
                '    function refresh() {}\n'
                '}\n'
            )
            (services / "Battery.qml").write_text(
                'pragma Singleton\nimport Quickshell\nSingleton {\n'
                '    property bool available: true\n'
                '    property real percentage: 0.85\n'
                '    property real health: 96\n'
                '    property int chargeCycles: 42\n'
                '}\n'
            )
            (services / "DateTime.qml").write_text(
                'pragma Singleton\nimport Quickshell\nSingleton {\n'
                '    property string uptime: "1h 23m"\n'
                '}\n'
            )

            config = root / "config"
            (config / "qssettings").mkdir(parents=True)
            (config / "niri/qssettings").mkdir(parents=True)
            (config / "qssettings/config.json").write_text(json.dumps({"wellbeing": {"enable": False}}))
            cache = root / "cache"
            (cache / "quickshell").mkdir(parents=True)
            if layout_cache is not None:
                (cache / "quickshell/about_layout.json").write_text(json.dumps(layout_cache))

            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Controls
import QtQuick.Window
import Quickshell
ShellRoot {
    Window {
        id: win
        visible: true
        width: 900
        height: 500
        property real initialHeight: -1
        Loader {
            id: loader
            anchors.fill: parent
            source: "modules/ii/settings/pages/About.qml"
        }
        Timer {
            interval: 50
            running: true
            repeat: false
            onTriggered: {
                if (loader.item && !loader.item.hasLoaded)
                    win.initialHeight = loader.item.contentHeight;
            }
        }
        Timer {
            id: assertTimer
            interval: 50
            running: true
            repeat: true
            onTriggered: {
                const page = loader.item;
                if (!page || page.refreshing || page.cpu === "")
                    return;
                assertTimer.stop();
                function check(cond, msg) {
                    if (!cond) console.error("ASSERTION_FAILED", msg);
                }
                function collectTexts(item, out) {
                    if (!item) return;
                    if (item.visible && typeof item.text === "string" && item.text.length > 0)
                        out.push(item.text);
                    if (!item.children) return;
                    for (let i = 0; i < item.children.length; i++)
                        collectTexts(item.children[i], out);
                }
                function collectSections(item, out) {
                    if (!item) return;
                    if (item.settingsSearchSection === true && item.title)
                        out.push(item.title);
                    if (!item.children) return;
                    for (let i = 0; i < item.children.length; i++)
                        collectSections(item.children[i], out);
                }
                check(!!page, "About page loaded");
                const texts = [];
                const sections = [];
                collectTexts(page, texts);
                collectSections(page, sections);
''' + assertion_js + '''
            }
        }
        Timer { interval: 4000; running: true; onTriggered: Qt.quit() }
    }
}
''')
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", XDG_CONFIG_HOME=str(config),
                       XDG_STATE_HOME=str(root / "state"), XDG_DATA_HOME=str(root / "data"),
                       XDG_CACHE_HOME=str(root / "cache"))
            result = subprocess.run(["qs", "-p", str(root)], capture_output=True, text=True,
                                    timeout=10, env=env)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("ABOUT_TEST_DONE", output, output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Error loading configuration"):
                self.assertNotIn(error, output, output)

    def test_system_info_service_stays_lightweight(self):
        source = (REPOSITORY / "services/SystemInfo.qml").read_text()
        for prop in ("property string cpu", "property string gpu", "property string memory", "property string disk", "collectProc"):
            self.assertNotIn(prop, source)

    def test_hybrid_gpu_and_categorized_sections_render(self):
        mock_sysinfo = '''pragma Singleton
import Quickshell
Singleton {
    property string distroName: "CachyOS"
    property string distroId: "cachyos"
    property string distroIcon: "cachyos-symbolic"
    property string logo: "cachyos"
    property string username: "alice"
    property string hostname: "victus"
    property string desktopEnvironment: "niri"
    property string windowingSystem: "Wayland"
    function refreshHostname() {}
}
'''
        payload = {
            "deviceVendor": "HP",
            "deviceModel": "Victus by HP Gaming Laptop 15-fa2xxx",
            "deviceDisplayName": "Victus by HP Gaming Laptop 15-fa2xxx",
            "boardName": "8DCD",
            "biosVersion": "F.07",
            "biosDate": "03/04/2026",
            "kernelVersion": "7.3.7-2-cachyos",
            "architecture": "x86_64",
            "osBuildId": "rolling",
            "cpu": "13th Gen Intel® Core™ i5-13420H",
            "cpuDetails": "8 cores · 12 threads · up to 4.60 GHz",
            "gpus": [
                {"name": "Intel UHD Graphics (Raptor Lake-P)", "vendor": "Intel", "driver": "i915", "role": "Integrated", "pciSlot": "0000:00:02.0", "vram": "", "primary": True},
                {"name": "NVIDIA GeForce RTX 3050 6GB Laptop GPU", "vendor": "NVIDIA", "driver": "nvidia", "role": "Discrete", "pciSlot": "0000:01:00.0", "vram": "", "primary": False},
            ],
            "gpu": "Intel UHD Graphics (Raptor Lake-P)",
            "memory": "5.2 GiB / 15.2 GiB",
            "swap": "0 B / 6.0 GiB",
            "disk": "139.3 GiB / 472.9 GiB",
            "diskDetails": "btrfs · /dev/nvme0n1p2 · 30% used",
            "shell": "zsh",
            "shellVersion": "zsh 5.9.2",
            "compositorVersion": "niri 26.04",
            "quickshellVersion": "Quickshell 0.3.2",
            "packages": "1021 pacman, 38 fp",
            "installAge": "27 days",
            "installDate": "2026-11-09",
        }
        assertions = '''
            check(sections.indexOf("Hardware") >= 0, "Hardware section present");
            check(sections.indexOf("Software") >= 0, "Software section present");
            check(texts.indexOf("CachyOS") >= 0, "Distro name shown");
            check(texts.indexOf("Victus by HP Gaming Laptop 15-fa2xxx") >= 0, "Model name shown");
            check(texts.some(t => t.includes("7.3.7-2-cachyos")), "Kernel version shown");
            check(texts.indexOf("GPU (Integrated)") >= 0, "Integrated GPU label shown");
            check(texts.indexOf("Intel UHD Graphics (Raptor Lake-P)") >= 0, "Integrated GPU model shown");
            check(texts.indexOf("GPU (Discrete)") >= 0, "Discrete GPU label shown");
            check(texts.indexOf("NVIDIA GeForce RTX 3050 6GB Laptop GPU") >= 0, "Discrete GPU model shown");
            check(texts.indexOf("Driver: nvidia") >= 0, "Discrete GPU driver shown");
            check(texts.indexOf("13th Gen Intel® Core™ i5-13420H") >= 0, "CPU shown");
            check(texts.indexOf("5.2 GiB / 15.2 GiB") >= 0, "Memory shown");
            check(texts.indexOf("139.3 GiB / 472.9 GiB") >= 0, "Storage shown");
            check(texts.indexOf("zsh 5.9.2") >= 0, "Shell shown");
            check(texts.indexOf("1021 pacman, 38 fp") >= 0, "Packages shown");
            check(texts.indexOf("3 available") >= 0, "Updates shown");
            check(texts.indexOf("1h 23m") >= 0, "Uptime shown");
            page.goTo("Software");
            scrollCheckTimer.start();
        }
    }
    Timer {
        id: scrollCheckTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (loader.item.contentY <= 0)
                console.error("ASSERTION_FAILED", "goTo scrolls to Software section");
            console.log("ABOUT_TEST_DONE");
            Qt.quit();
        }
    }
    Timer {
        interval: 0
        running: false
        onTriggered: {
'''
        self.load_about(mock_sysinfo, payload, assertions)

    def test_single_gpu_uses_plain_gpu_label(self):
        mock_sysinfo = '''pragma Singleton
import Quickshell
Singleton {
    property string distroName: "Arch Linux"
    property string distroId: "arch"
    property string distroIcon: "arch-symbolic"
    property string logo: "archlinux-logo"
    property string username: "bob"
    property string hostname: "workstation"
    property string desktopEnvironment: "niri"
    property string windowingSystem: "Wayland"
    function refreshHostname() {}
}
'''
        payload = {
            "deviceVendor": "",
            "deviceModel": "",
            "deviceDisplayName": "",
            "boardName": "",
            "biosVersion": "",
            "biosDate": "",
            "kernelVersion": "6.14.0-arch1-1",
            "architecture": "x86_64",
            "osBuildId": "",
            "cpu": "AMD Ryzen 7 7800X3D",
            "cpuDetails": "8 cores · 16 threads",
            "gpus": [
                {"name": "AMD Radeon RX 7900 XT", "vendor": "AMD", "driver": "amdgpu", "role": "", "pciSlot": "0000:03:00.0", "vram": "20.0 GiB", "primary": True}
            ],
            "gpu": "AMD Radeon RX 7900 XT",
            "memory": "8.0 GiB / 32.0 GiB",
            "swap": "",
            "disk": "120.0 GiB / 1.0 TiB",
            "diskDetails": "ext4 · /dev/nvme0n1p2 · 12% used",
            "shell": "fish",
            "shellVersion": "fish 4.0.0",
            "compositorVersion": "niri 26.04",
            "quickshellVersion": "Quickshell 0.3.2",
            "packages": "800 pacman",
            "installAge": "100 days",
            "installDate": "2026-08-01",
        }
        assertions = '''
            check(texts.indexOf("GPU") >= 0, "Single GPU uses plain GPU label");
            check(texts.indexOf("AMD Radeon RX 7900 XT") >= 0, "Single GPU model shown");
            check(texts.indexOf("Driver: amdgpu · VRAM: 20.0 GiB") >= 0, "GPU driver and VRAM shown");
            console.log("ABOUT_TEST_DONE");
            Qt.quit();
'''
        self.load_about(mock_sysinfo, payload, assertions)

    def test_async_subtitle_population_does_not_overlap(self):
        mock_sysinfo = '''pragma Singleton
import Quickshell
Singleton {
    property string distroName: "CachyOS"
    property string distroId: "cachyos"
    property string distroIcon: "cachyos-symbolic"
    property string logo: "cachyos"
    property string username: "alice"
    property string hostname: "victus"
    property string desktopEnvironment: "niri"
    property string windowingSystem: "Wayland"
    function refreshHostname() {}
}
'''
        payload = {
            "deviceVendor": "HP",
            "deviceModel": "Victus 15",
            "deviceDisplayName": "Victus 15",
            "boardName": "8DCD",
            "biosVersion": "F.07",
            "biosDate": "03/04/2026",
            "kernelVersion": "7.3.7-2-cachyos",
            "architecture": "x86_64",
            "osBuildId": "rolling",
            "cpu": "13th Gen Intel® Core™ i5-13420H",
            "cpuDetails": "8 cores · 12 threads · up to 4.60 GHz",
            "gpus": [
                {"name": "Intel UHD Graphics (Raptor Lake-P)", "vendor": "Intel", "driver": "i915", "role": "Integrated", "pciSlot": "0000:00:02.0", "vram": "", "primary": True},
                {"name": "NVIDIA GeForce RTX 3050 6GB Laptop GPU", "vendor": "NVIDIA", "driver": "nvidia", "role": "Discrete", "pciSlot": "0000:01:00.0", "vram": "", "primary": False},
            ],
            "gpu": "Intel UHD Graphics (Raptor Lake-P)",
            "memory": "5.8 GiB / 15.2 GiB",
            "swap": "0 B / 6.0 GiB",
            "disk": "139.3 GiB / 472.9 GiB",
            "diskDetails": "btrfs · /dev/nvme0n1p2 · 30% used",
            "shell": "zsh",
            "shellVersion": "zsh 5.9.2",
            "compositorVersion": "niri 26.04",
            "quickshellVersion": "Quickshell 0.3.2",
            "packages": "1021 pacman",
            "installAge": "27 days",
            "installDate": "2026-11-09",
        }
        assertions = '''
            overlapCheckTimer.start();
        }
    }
    Timer {
        id: overlapCheckTimer
        interval: 250
        repeat: false
        onTriggered: {
            function findCards(item, out) {
                if (!item) return;
                if (typeof item.label === "string" && typeof item.value === "string" && typeof item.subtitle === "string")
                    out.push(item);
                if (!item.children) return;
                for (let i = 0; i < item.children.length; i++)
                    findCards(item.children[i], out);
            }
            function collectTextItems(item, out) {
                if (!item) return;
                if (item.visible && typeof item.text === "string" && item.text.length > 0 && typeof item.font === "object")
                    out.push(item);
                if (!item.children) return;
                for (let i = 0; i < item.children.length; i++)
                    collectTextItems(item.children[i], out);
            }
            const cards = [];
            findCards(loader.item, cards);
            if (cards.length < 5)
                console.error("ASSERTION_FAILED", "expected cards after async load, got " + cards.length);
            for (const card of cards) {
                const items = [];
                collectTextItems(card, items);
                const lbl = items.find(t => t.text === card.label);
                const val = items.find(t => t.text === card.value);
                const sub = card.subtitle ? items.find(t => t.text === card.subtitle) : null;
                if (!lbl || !val) {
                    console.error("ASSERTION_FAILED", "missing label/value for " + card.label);
                    continue;
                }
                if (val.y < lbl.y + lbl.height)
                    console.error("ASSERTION_FAILED", "value overlaps label in " + card.label + ": val.y=" + val.y + " lbl.y=" + lbl.y + " lbl.h=" + lbl.height);
                if (sub && sub.y < val.y + val.height)
                    console.error("ASSERTION_FAILED", "subtitle overlaps value in " + card.label + ": sub.y=" + sub.y + " val.y=" + val.y + " val.h=" + val.height);
            }
            console.log("ABOUT_TEST_DONE");
            Qt.quit();
        }
    }
    Timer {
        interval: 0
        running: false
        onTriggered: {
'''
        self.load_about(mock_sysinfo, payload, assertions, script_delay=0.1)

    def test_no_layout_shift_while_loading(self):
        mock_sysinfo = '''pragma Singleton
import Quickshell
Singleton {
    property string distroName: "CachyOS"
    property string distroId: "cachyos"
    property string distroIcon: "cachyos-symbolic"
    property string logo: "cachyos"
    property string username: "alice"
    property string hostname: "victus"
    property string desktopEnvironment: "niri"
    property string windowingSystem: "Wayland"
    function refreshHostname() {}
}
'''
        payload = {
            "deviceVendor": "HP",
            "deviceModel": "Victus by HP Gaming Laptop 15-fa2xxx",
            "deviceDisplayName": "Victus by HP Gaming Laptop 15-fa2xxx",
            "boardName": "8DCD",
            "biosVersion": "F.07",
            "biosDate": "03/04/2026",
            "kernelVersion": "7.3.7-2-cachyos",
            "architecture": "x86_64",
            "osBuildId": "rolling",
            "cpu": "13th Gen Intel® Core™ i5-13420H",
            "cpuDetails": "8 cores · 12 threads · up to 4.60 GHz",
            "gpus": [
                {"name": "Intel UHD Graphics (Raptor Lake-P)", "vendor": "Intel", "driver": "i915", "role": "Integrated", "pciSlot": "0000:00:02.0", "vram": "", "primary": True},
                {"name": "NVIDIA GeForce RTX 3050 6GB Laptop GPU", "vendor": "NVIDIA", "driver": "nvidia", "role": "Discrete", "pciSlot": "0000:01:00.0", "vram": "", "primary": False},
            ],
            "gpu": "Intel UHD Graphics (Raptor Lake-P)",
            "memory": "5.8 GiB / 15.2 GiB",
            "swap": "0 B / 6.0 GiB",
            "disk": "139.3 GiB / 472.9 GiB",
            "diskDetails": "btrfs · /dev/nvme0n1p2 · 30% used",
            "shell": "zsh",
            "shellVersion": "zsh 5.9.2",
            "compositorVersion": "niri 26.04",
            "quickshellVersion": "Quickshell 0.3.2",
            "packages": "1021 pacman, 38 fp",
            "installAge": "27 days",
            "installDate": "2026-11-09",
        }
        assertions = '''
            check(win.initialHeight > 0, "initial contentHeight captured while loading");
            check(page.contentHeight === win.initialHeight,
                "contentHeight stayed stable from loading to loaded: initial=" + win.initialHeight + " final=" + page.contentHeight);
            console.log("ABOUT_TEST_DONE");
            Qt.quit();
'''
        self.load_about(mock_sysinfo, payload, assertions, script_delay=0.35, layout_cache={"gpuCount": 2})


if __name__ == "__main__":
    unittest.main()
