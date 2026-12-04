import configparser
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


REPOSITORY = Path(__file__).resolve().parents[1]
SET_ICON_THEME = REPOSITORY / "scripts/theming/set-icon-theme.sh"
RESOLVE_ICONS = REPOSITORY / "scripts/apps/resolve-icons.py"


class IconResolutionTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="icon-resolution-")
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.home = self.root / "home"
        self.config = self.root / "config"
        self.data = self.root / "data"
        self.sys_data = self.root / "sysdata"
        for p in (self.home, self.config, self.data, self.sys_data):
            p.mkdir(parents=True)
        self.env = dict(
            os.environ,
            HOME=str(self.home),
            XDG_CONFIG_HOME=str(self.config),
            XDG_DATA_HOME=str(self.data),
            XDG_DATA_DIRS=str(self.sys_data),
        )

    def test_set_icon_theme_updates_qt5ct_and_qt6ct_preserving_sections(self):
        for name in ("qt5ct", "qt6ct"):
            conf_dir = self.config / name
            conf_dir.mkdir(parents=True)
            (conf_dir / f"{name}.conf").write_text(
                "[Appearance]\ncolor_scheme_path=/tmp/Matugen.colors\ncustom_palette=true\nstyle=Fusion\n\n"
                "[Troubleshooting]\nforce_raster_widgets=1\n"
            )

        res = subprocess.run(
            ["bash", str(SET_ICON_THEME), "Papirus"],
            env=self.env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, res.stderr)

        for name in ("qt5ct", "qt6ct"):
            cp = configparser.ConfigParser(interpolation=None)
            cp.optionxform = str
            cp.read(self.config / name / f"{name}.conf")
            self.assertEqual(cp.get("Appearance", "icon_theme"), "Papirus")
            self.assertEqual(cp.get("Appearance", "color_scheme_path"), "/tmp/Matugen.colors")
            self.assertEqual(cp.get("Appearance", "style"), "Fusion")
            self.assertEqual(cp.get("Troubleshooting", "force_raster_widgets"), "1")

    def test_resolve_icons_follows_theme_inheritance_hicolor_and_pixmaps(self):
        # Create Papirus -> inherits breeze -> hicolor
        papirus = self.sys_data / "icons/Papirus"
        (papirus / "48x48/apps").mkdir(parents=True)
        (papirus / "64x64/apps").mkdir(parents=True)
        (papirus / "index.theme").write_text(
            "[Icon Theme]\nName=Papirus\nInherits=breeze,hicolor\n"
            "Directories=48x48/apps,64x64/apps\n"
        )
        (papirus / "48x48/apps/kdeconnect.svg").write_text("<svg/>")
        (papirus / "64x64/apps/kdeconnect.svg").write_text("<svg/>")
        (papirus / "48x48/apps/hwloc.png").write_text("png")

        breeze = self.sys_data / "icons/breeze"
        (breeze / "48x48/apps").mkdir(parents=True)
        (breeze / "index.theme").write_text(
            "[Icon Theme]\nName=Breeze\nInherits=hicolor\nDirectories=48x48/apps\n"
        )
        (breeze / "48x48/apps/breeze-only.svg").write_text("<svg/>")

        hicolor = self.sys_data / "icons/hicolor"
        (hicolor / "scalable/apps").mkdir(parents=True)
        (hicolor / "index.theme").write_text(
            "[Icon Theme]\nName=Hicolor\nDirectories=scalable/apps\n"
        )
        (hicolor / "scalable/apps/kdeconnect.svg").write_text("<svg/>")
        (hicolor / "scalable/apps/newly-installed.svg").write_text("<svg/>")

        pixmaps = self.sys_data / "pixmaps"
        pixmaps.mkdir(parents=True)
        (pixmaps / "legacy-app.png").write_text("png")

        abs_icon = self.root / "custom.svg"
        abs_icon.write_text("<svg/>")

        payload = json.dumps([
            "kdeconnect",
            "hwloc",
            "breeze-only",
            "newly-installed",
            "legacy-app.png",
            str(abs_icon),
            "does-not-exist",
        ])
        res = subprocess.run(
            ["python3", str(RESOLVE_ICONS), "--theme", "Papirus"],
            input=payload,
            env=self.env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        resolved = json.loads(res.stdout)

        # Prefers active theme (and larger 64x64 over 48x48) over hicolor
        self.assertEqual(resolved["kdeconnect"], str(papirus / "64x64/apps/kdeconnect.svg"))
        self.assertEqual(resolved["hwloc"], str(papirus / "48x48/apps/hwloc.png"))
        self.assertEqual(resolved["breeze-only"], str(breeze / "48x48/apps/breeze-only.svg"))
        self.assertEqual(resolved["newly-installed"], str(hicolor / "scalable/apps/newly-installed.svg"))
        self.assertEqual(resolved["legacy-app.png"], str(pixmaps / "legacy-app.png"))
        self.assertEqual(resolved[str(abs_icon)], str(abs_icon))
        self.assertNotIn("does-not-exist", resolved)

    def test_resolve_icons_reads_theme_from_qt6ct_conf_when_not_passed(self):
        (self.config / "qt6ct").mkdir(parents=True)
        (self.config / "qt6ct/qt6ct.conf").write_text("[Appearance]\nicon_theme=CustomTheme\n")

        custom = self.data / "icons/CustomTheme/scalable/apps"
        custom.mkdir(parents=True)
        (self.data / "icons/CustomTheme/index.theme").write_text(
            "[Icon Theme]\nName=CustomTheme\nDirectories=scalable/apps\n"
        )
        (custom / "my-app.svg").write_text("<svg/>")

        res = subprocess.run(
            ["python3", str(RESOLVE_ICONS)],
            input="my-app\n",
            env=self.env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(json.loads(res.stdout), {"my-app": str(custom / "my-app.svg")})


if __name__ == "__main__":
    unittest.main()
