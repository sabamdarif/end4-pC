import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


REPOSITORY = Path(__file__).resolve().parents[1]
GENERATE_SCRIPT = REPOSITORY / "scripts/emoji/generate_db.py"
DB_PATH = REPOSITORY / "assets/emoji/emoji-db.json"


def load_generator_module():
    spec = importlib.util.spec_from_file_location("emoji_generate_db", GENERATE_SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class EmojiDatabaseGeneratorTests(unittest.TestCase):
    def test_merge_openmoji_and_unicode_collapses_skin_tones(self):
        gen = load_generator_module()
        openmoji_sample = [
            {
                "emoji": "😀",
                "hexcode": "1F600",
                "group": "smileys-emotion",
                "subgroups": "face-smiling",
                "annotation": "grinning face",
                "tags": "face, grin",
                "openmoji_tags": "happy, smile",
                "skintone": "",
                "skintone_combination": "",
            },
            {
                "emoji": "👋",
                "hexcode": "1F44B",
                "group": "people-body",
                "subgroups": "hand-fingers-open",
                "annotation": "waving hand",
                "tags": "hand, wave",
                "openmoji_tags": "hello, bye",
                "skintone": "",
                "skintone_combination": "",
            },
            {
                "emoji": "👋🏻",
                "hexcode": "1F44B-1F3FB",
                "group": "people-body",
                "subgroups": "hand-fingers-open",
                "annotation": "waving hand: light skin tone",
                "tags": "",
                "openmoji_tags": "",
                "skintone": "1",
                "skintone_combination": "single",
            },
            {
                "emoji": "👋🏼",
                "hexcode": "1F44B-1F3FC",
                "group": "people-body",
                "subgroups": "hand-fingers-open",
                "annotation": "waving hand: medium-light skin tone",
                "tags": "",
                "openmoji_tags": "",
                "skintone": "2",
                "skintone_combination": "single",
            },
            {
                "emoji": "👋🏽",
                "hexcode": "1F44B-1F3FD",
                "group": "people-body",
                "subgroups": "hand-fingers-open",
                "annotation": "waving hand: medium skin tone",
                "tags": "",
                "openmoji_tags": "",
                "skintone": "3",
                "skintone_combination": "single",
            },
            {
                "emoji": "👋🏾",
                "hexcode": "1F44B-1F3FE",
                "group": "people-body",
                "subgroups": "hand-fingers-open",
                "annotation": "waving hand: medium-dark skin tone",
                "tags": "",
                "openmoji_tags": "",
                "skintone": "4",
                "skintone_combination": "single",
            },
            {
                "emoji": "👋🏿",
                "hexcode": "1F44B-1F3FF",
                "group": "people-body",
                "subgroups": "hand-fingers-open",
                "annotation": "waving hand: dark skin tone",
                "tags": "",
                "openmoji_tags": "",
                "skintone": "5",
                "skintone_combination": "single",
            },
            {
                "emoji": "👩🏻‍🤝‍👨🏿",
                "hexcode": "1F469-1F3FB-200D-1F91D-200D-1F468-1F3FF",
                "group": "people-body",
                "subgroups": "family",
                "annotation": "woman and man holding hands: light, dark",
                "tags": "",
                "openmoji_tags": "",
                "skintone": "1,5",
                "skintone_combination": "multiple",
            },
            {
                "emoji": "\uE000",
                "hexcode": "E000",
                "group": "extras-openmoji",
                "subgroups": "brand",
                "annotation": "custom pua icon",
                "tags": "custom",
                "openmoji_tags": "",
                "skintone": "",
                "skintone_combination": "",
            },
        ]
        unicode_text = "\n".join([
            "# group: Smileys & Emotion",
            "# subgroup: face-smiling",
            "1F600 ; fully-qualified # 😀 E1.0 grinning face",
            "# group: People & Body",
            "# subgroup: hand-fingers-open",
            "1F44B ; fully-qualified # 👋 E0.6 waving hand",
            "1F44B 1F3FB ; fully-qualified # 👋🏻 E1.0 waving hand: light skin tone",
            "1F44B 1F3FC ; fully-qualified # 👋🏼 E1.0 waving hand: medium-light skin tone",
            "1F44B 1F3FD ; fully-qualified # 👋🏽 E1.0 waving hand: medium skin tone",
            "1F44B 1F3FE ; fully-qualified # 👋🏾 E1.0 waving hand: medium-dark skin tone",
            "1F44B 1F3FF ; fully-qualified # 👋🏿 E1.0 waving hand: dark skin tone",
            "# group: Symbols",
            "# subgroup: geometric",
            "1F7E5 ; fully-qualified # 🟥 E12.0 red square",
        ])

        with tempfile.TemporaryDirectory(prefix="emoji-gen-") as tmp:
            root = Path(tmp)
            om_path = root / "openmoji.json"
            uc_path = root / "emoji-test.txt"
            out_path = root / "emoji-db.json"
            om_path.write_text(json.dumps(openmoji_sample), encoding="utf-8")
            uc_path.write_text(unicode_text, encoding="utf-8")

            subprocess.run(
                [
                    "python3",
                    str(GENERATE_SCRIPT),
                    "--openmoji-file",
                    str(om_path),
                    "--unicode-file",
                    str(uc_path),
                    "--no-font-check",
                    "--output",
                    str(out_path),
                ],
                check=True,
                capture_output=True,
                text=True,
            )

            db = json.loads(out_path.read_text(encoding="utf-8"))
            emojis = {item["e"]: item for item in db["emojis"]}
            self.assertEqual(set(emojis.keys()), {"😀", "👋", "🟥"})
            self.assertIn("happy", emojis["😀"]["k"])
            self.assertEqual(emojis["👋"]["s"], ["👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"])
            self.assertEqual(emojis["🟥"]["c"], "symbols")
            self.assertEqual(emojis["🟥"]["n"], "Red square")

    @unittest.skipUnless(Path("/usr/share/fonts/noto/NotoColorEmoji.ttf").exists(), "NotoColorEmoji.ttf is required")
    def test_noto_font_coverage_checks_ligatures_and_pua(self):
        gen = load_generator_module()
        cov = gen.NotoFontCoverage(Path("/usr/share/fonts/noto/NotoColorEmoji.ttf"))
        self.assertTrue(cov.supports("😀"))
        self.assertTrue(cov.supports("🇺🇸"))
        self.assertTrue(cov.supports("👋🏻"))
        self.assertTrue(cov.supports("❤️‍🔥"))
        self.assertFalse(cov.supports("\uE000"))

    def test_bundled_database_schema(self):
        self.assertTrue(DB_PATH.exists(), f"Missing generated database at {DB_PATH}")
        db = json.loads(DB_PATH.read_text(encoding="utf-8"))
        self.assertEqual(len(db["categories"]), 8)
        self.assertGreater(len(db["emojis"]), 1500)
        seen = set()
        for item in db["emojis"]:
            self.assertTrue(item["e"])
            self.assertTrue(item["n"])
            self.assertIn(item["c"], {c["id"] for c in db["categories"]})
            self.assertNotIn(item["e"], seen)
            seen.add(item["e"])
            if "s" in item:
                self.assertEqual(len(item["s"]), 5)


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class EmojiPickerQmlTests(unittest.TestCase):
    def test_service_and_content_search_skin_tone_queue_and_copy(self):
        with tempfile.TemporaryDirectory(prefix="emoji-qml-") as directory:
            root = Path(directory)
            for name in ("modules", "scripts", "assets", "translations", "GlobalStates.qml"):
                (root / name).symlink_to(REPOSITORY / name)

            services = root / "services"
            services.mkdir()
            for service in (REPOSITORY / "services").iterdir():
                if service.name != "Idle.qml":
                    (services / service.name).symlink_to(service)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")

            bin_dir = root / "bin"
            bin_dir.mkdir()
            copied_file = root / "copied.txt"
            wl_copy = bin_dir / "wl-copy"
            wl_copy.write_text(
                "#!/usr/bin/env python3\n"
                "import os, sys\n"
                "from pathlib import Path\n"
                "args = sys.argv[1:]\n"
                "if args and args[0] == '--': args = args[1:]\n"
                "Path(os.environ['EMOJI_COPIED_FILE']).write_text(args[0] if args else '', encoding='utf-8')\n"
            )
            wl_copy.chmod(0o755)

            config = root / "config"
            state = root / "state"
            cache = root / "cache"
            (config / "qssettings").mkdir(parents=True)
            (config / "niri/qssettings").mkdir(parents=True)
            (state / "quickshell").mkdir(parents=True)
            cache.mkdir(parents=True)
            (config / "qssettings/config.json").write_text("{}")

            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Window
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.emojiPicker

ShellRoot {
    Window {
        id: win
        visible: true
        width: 560
        height: 600

        EmojiPickerContent {
            id: picker
            anchors.fill: parent
        }

        function check(cond, msg) {
            if (!cond) console.error("ASSERTION_FAILED", msg);
        }

        Timer {
            id: runTest
            interval: 200
            repeat: true
            running: true
            property int step: 0
            onTriggered: {
                if (!EmojiService.ready)
                    return;

                if (step === 0) {
                    step = 1;
                    win.check(EmojiService.emojis.length > 1500, "database loaded");
                    const wave = EmojiService.search("waving hand", "smileys-people");
                    win.check(wave.length > 0 && wave[0].e === "👋", "search finds waving hand");

                    picker.reset();
                    win.check(picker.categoryTabs.length === 8, "no recent tab; 8 category tabs");
                    win.check(picker.recentCount === 0, "recent strip hidden when empty");

                    EmojiService.setSkinTone(2);
                    win.check(EmojiService.applySkinTone(wave[0]) === "👋🏼", "skin tone applies variant");

                    picker.searchText = "fire";
                    win.check(picker.flatEmojis.some(e => e.e === "🔥"), "picker filters fire emoji");

                    const fireEntry = picker.flatEmojis.find(e => e.e === "🔥");
                    picker.queueEntry(wave[0]);
                    picker.queueEntry(fireEntry);
                    win.check(picker.queuedEmojis.length === 2, "queue accumulates emojis");

                    picker.copyQueueAndClose();
                    win.check(picker.queuedEmojis.length === 0, "queue clears after copy");
                    win.check(Quickshell.clipboardText === "👋🏼🔥", "clipboardText receives queued emojis with tone");

                    for (let i = 0; i < 12; i++)
                        EmojiService.recordRecent(EmojiService.emojis[i]);
                    picker.reset();
                    win.check(picker.recentCount === 10, "recent strip caps at 10 emojis");

                    picker.selectCategory("animals-nature");
                    win.check(picker.activeCategory === "animals-nature", "switched to animals-nature");
                    win.check(picker.recentCount === 10, "recent strip stays fixed across category switches");
                    win.check(picker.selectedIndex === 10, "category switch selects first entry in category");
                    picker.moveVertical(-1);
                    win.check(picker.selectedIndex === 0, "Up moves from first category row into recent strip");
                    picker.moveVertical(1);
                    win.check(picker.selectedIndex === 10, "Down moves from recent strip back into category grid");

                    function findByObjectName(item, fn) {
                        if (!item) return [];
                        let matches = fn(item) ? [item] : [];
                        const kids = item.children || [];
                        for (let i = 0; i < kids.length; i++)
                            matches = matches.concat(findByObjectName(kids[i], fn));
                        return matches;
                    }
                    const tabButtons = findByObjectName(picker, obj => obj.buttonRadius !== undefined && obj.height === 40 && obj.contentItem && obj.contentItem.children && obj.contentItem.children.length === 1);
                    win.check(tabButtons.length === 8, "found 8 category tab buttons");
                    for (let i = 0; i < tabButtons.length; i++) {
                        const btn = tabButtons[i];
                        const icon = btn.contentItem.children[0];
                        const cx = icon.x + icon.width / 2;
                        const cy = icon.y + icon.height / 2;
                        win.check(Math.abs(cx - btn.width / 2) <= 1.5, "tab icon horizontally centered " + i + " (" + cx + " vs " + (btn.width / 2) + ")");
                        win.check(Math.abs(cy - btn.height / 2) <= 1.5, "tab icon vertically centered " + i + " (" + cy + " vs " + (btn.height / 2) + ")");
                    }
                    return;
                }

                if (step === 1) {
                    console.log("UI_TEST_DONE");
                    Qt.quit();
                }
            }
        }

        Timer {
            interval: 6000
            running: true
            onTriggered: {
                console.error("ASSERTION_FAILED", "timeout");
                Qt.quit();
            }
        }
    }
}
''')

            env = dict(
                os.environ,
                QT_QPA_PLATFORM="offscreen",
                XDG_CONFIG_HOME=str(config),
                XDG_STATE_HOME=str(state),
                XDG_CACHE_HOME=str(cache),
                PATH=f"{bin_dir}:{os.environ['PATH']}",
                EMOJI_COPIED_FILE=str(copied_file),
            )
            result = subprocess.run(["qs", "-p", str(root)], capture_output=True, text=True, timeout=10, env=env)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("UI_TEST_DONE", output)
            for err in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Error loading configuration"):
                self.assertNotIn(err, output, output)
            self.assertEqual(copied_file.read_text(encoding="utf-8"), "👋🏼🔥")
