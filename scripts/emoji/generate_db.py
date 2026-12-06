#!/usr/bin/env python3
"""Generate a local emoji JSON database from OpenMoji metadata, Unicode emoji-test.txt,
and the installed Noto Color Emoji font coverage.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import struct
import urllib.request

OPENMOJI_URL = "https://raw.githubusercontent.com/hfg-gmuend/openmoji/master/data/openmoji.json"
UNICODE_TEST_URL = "https://unicode.org/Public/emoji/latest/emoji-test.txt"
DEFAULT_FONT_PATH = Path("/usr/share/fonts/noto/NotoColorEmoji.ttf")
DEFAULT_OUTPUT_PATH = Path(__file__).resolve().parents[2] / "assets" / "emoji" / "emoji-db.json"

SKIN_TONE_CPS = (0x1F3FB, 0x1F3FC, 0x1F3FD, 0x1F3FE, 0x1F3FF)
SKIN_TONE_CHARS = tuple(chr(cp) for cp in SKIN_TONE_CPS)

CATEGORIES = [
    {"id": "smileys-people", "name": "Smileys & People", "icon": "mood"},
    {"id": "animals-nature", "name": "Animals & Nature", "icon": "pets"},
    {"id": "food-drink", "name": "Food & Drink", "icon": "restaurant"},
    {"id": "activities", "name": "Activities", "icon": "sports_soccer"},
    {"id": "travel-places", "name": "Travel & Places", "icon": "travel_explore"},
    {"id": "objects", "name": "Objects", "icon": "category"},
    {"id": "symbols", "name": "Symbols", "icon": "emoji_symbols"},
    {"id": "flags", "name": "Flags", "icon": "flag"},
]

GROUP_TO_CATEGORY = {
    "smileys-emotion": "smileys-people",
    "Smileys & Emotion": "smileys-people",
    "people-body": "smileys-people",
    "People & Body": "smileys-people",
    "animals-nature": "animals-nature",
    "Animals & Nature": "animals-nature",
    "food-drink": "food-drink",
    "Food & Drink": "food-drink",
    "activities": "activities",
    "Activities": "activities",
    "travel-places": "travel-places",
    "Travel & Places": "travel-places",
    "objects": "objects",
    "Objects": "objects",
    "symbols": "symbols",
    "Symbols": "symbols",
    "flags": "flags",
    "Flags": "flags",
}


def normalize_key(emoji: str) -> str:
    """Strip variation selectors so equivalent forms match across datasets."""
    return emoji.replace("\uFE0F", "").replace("\uFE0E", "")


def strip_skin_tones(emoji: str) -> tuple[str, list[int]]:
    """Return emoji without Fitzpatrick modifiers and the list of tone indices (0..4)."""
    tones: list[int] = []
    out: list[str] = []
    for ch in emoji:
        cp = ord(ch)
        if cp in SKIN_TONE_CPS:
            tones.append(SKIN_TONE_CPS.index(cp))
        else:
            out.append(ch)
    return "".join(out), tones


def hexcode_to_emoji(hexcode: str) -> str:
    return "".join(chr(int(part, 16)) for part in hexcode.split("-") if part)


class NotoFontCoverage:
    """Pure-Python TTF cmap + GSUB ligature reader for verifying emoji rendering."""

    def __init__(self, font_path: Path):
        data = font_path.read_bytes()
        if len(data) < 12:
            raise ValueError(f"Invalid TTF file: {font_path}")
        num_tables = struct.unpack(">H", data[4:6])[0]
        tables: dict[str, tuple[int, int]] = {}
        for i in range(num_tables):
            off = 12 + i * 16
            tag = data[off : off + 4].decode("latin1")
            table_off, table_len = struct.unpack(">II", data[off + 8 : off + 16])
            tables[tag] = (table_off, table_len)

        if "cmap" not in tables:
            raise ValueError(f"TTF missing cmap table: {font_path}")
        self.cp_to_gid = self._parse_cmap(data, tables["cmap"][0])
        self.ligatures = self._parse_gsub_ligatures(data, tables["GSUB"][0]) if "GSUB" in tables else set()

    @staticmethod
    def _parse_cmap(data: bytes, cmap_off: int) -> dict[int, int]:
        _, num_subtables = struct.unpack(">HH", data[cmap_off : cmap_off + 4])
        cp_to_gid: dict[int, int] = {}
        fmt4_offsets: list[int] = []
        fmt12_offsets: list[int] = []

        for i in range(num_subtables):
            rec = cmap_off + 4 + i * 8
            _, _, rel_off = struct.unpack(">HHI", data[rec : rec + 8])
            sub_off = cmap_off + rel_off
            fmt = struct.unpack(">H", data[sub_off : sub_off + 2])[0]
            if fmt == 12:
                fmt12_offsets.append(sub_off)
            elif fmt == 4:
                fmt4_offsets.append(sub_off)

        for sub_off in fmt12_offsets:
            n_groups = struct.unpack(">I", data[sub_off + 12 : sub_off + 16])[0]
            for g in range(n_groups):
                g_off = sub_off + 16 + g * 12
                start_cp, end_cp, start_gid = struct.unpack(">III", data[g_off : g_off + 12])
                for cp in range(start_cp, end_cp + 1):
                    gid = start_gid + (cp - start_cp)
                    if gid:
                        cp_to_gid[cp] = gid

        if not cp_to_gid:
            for sub_off in fmt4_offsets:
                seg_count = struct.unpack(">H", data[sub_off + 6 : sub_off + 8])[0] // 2
                end_off = sub_off + 14
                start_off = end_off + seg_count * 2 + 2
                delta_off = start_off + seg_count * 2
                range_off = delta_off + seg_count * 2
                for s in range(seg_count):
                    end_cp = struct.unpack(">H", data[end_off + s * 2 : end_off + s * 2 + 2])[0]
                    start_cp = struct.unpack(">H", data[start_off + s * 2 : start_off + s * 2 + 2])[0]
                    id_delta = struct.unpack(">h", data[delta_off + s * 2 : delta_off + s * 2 + 2])[0]
                    id_range_pos = range_off + s * 2
                    id_range = struct.unpack(">H", data[id_range_pos : id_range_pos + 2])[0]
                    if start_cp == 0xFFFF and end_cp == 0xFFFF:
                        continue
                    for cp in range(start_cp, end_cp + 1):
                        if id_range == 0:
                            gid = (cp + id_delta) & 0xFFFF
                        else:
                            glyph_pos = id_range_pos + id_range + (cp - start_cp) * 2
                            gid = struct.unpack(">H", data[glyph_pos : glyph_pos + 2])[0]
                            if gid:
                                gid = (gid + id_delta) & 0xFFFF
                        if gid:
                            cp_to_gid[cp] = gid
        return cp_to_gid

    @staticmethod
    def _read_coverage(data: bytes, cov_off: int) -> list[int]:
        fmt, count = struct.unpack(">HH", data[cov_off : cov_off + 4])
        if fmt == 1:
            return list(struct.unpack(f">{count}H", data[cov_off + 4 : cov_off + 4 + count * 2]))
        if fmt == 2:
            gids: list[int] = []
            for r in range(count):
                r_off = cov_off + 4 + r * 6
                start_gid, end_gid, _ = struct.unpack(">HHH", data[r_off : r_off + 6])
                gids.extend(range(start_gid, end_gid + 1))
            return gids
        return []

    def _parse_ligature_subtable(self, data: bytes, sub_off: int, out: set[tuple[int, ...]]) -> None:
        fmt, cov_rel, _ = struct.unpack(">HHH", data[sub_off : sub_off + 6])
        if fmt != 1:
            return
        first_gids = self._read_coverage(data, sub_off + cov_rel)
        for idx, fg in enumerate(first_gids):
            set_rel = struct.unpack(">H", data[sub_off + 6 + idx * 2 : sub_off + 8 + idx * 2])[0]
            set_off = sub_off + set_rel
            lig_count = struct.unpack(">H", data[set_off : set_off + 2])[0]
            for l in range(lig_count):
                lig_rel = struct.unpack(">H", data[set_off + 2 + l * 2 : set_off + 4 + l * 2])[0]
                lig_off = set_off + lig_rel
                _, comp_count = struct.unpack(">HH", data[lig_off : lig_off + 4])
                comps = struct.unpack(f">{comp_count - 1}H", data[lig_off + 4 : lig_off + 4 + (comp_count - 1) * 2])
                out.add((fg,) + comps)

    def _parse_gsub_ligatures(self, data: bytes, gsub_off: int) -> set[tuple[int, ...]]:
        _, _, _, _, ll_rel = struct.unpack(">HHHHH", data[gsub_off : gsub_off + 10])
        ll_off = gsub_off + ll_rel
        lookup_count = struct.unpack(">H", data[ll_off : ll_off + 2])[0]
        ligatures: set[tuple[int, ...]] = set()
        for i in range(lookup_count):
            lo = ll_off + struct.unpack(">H", data[ll_off + 2 + i * 2 : ll_off + 4 + i * 2])[0]
            ltype, _, subcount = struct.unpack(">HHH", data[lo : lo + 6])
            for s in range(subcount):
                so = lo + struct.unpack(">H", data[lo + 6 + s * 2 : lo + 8 + s * 2])[0]
                if ltype == 4:
                    self._parse_ligature_subtable(data, so, ligatures)
                elif ltype == 7:
                    ext_fmt, ext_type, ext_rel = struct.unpack(">HHI", data[so : so + 8])
                    if ext_fmt == 1 and ext_type == 4:
                        self._parse_ligature_subtable(data, so + ext_rel, ligatures)
        return ligatures

    def supports(self, emoji: str) -> bool:
        cleaned = normalize_key(emoji)
        if not cleaned:
            return False
        gids = [self.cp_to_gid.get(ord(ch), 0) for ch in cleaned]
        if any(g == 0 for g in gids):
            return False
        if len(gids) == 1:
            return True
        return tuple(gids) in self.ligatures


def fetch_bytes(url: str, timeout: int = 30) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "end4-pC-emoji-db-generator/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def parse_unicode_emoji_test(text: str) -> list[dict[str, str]]:
    """Parse Unicode emoji-test.txt into ordered fully-qualified emoji descriptors."""
    entries: list[dict[str, str]] = []
    current_group = ""
    current_subgroup = ""
    line_re = re.compile(r"^([0-9A-Fa-f ]+?)\s*;\s*([\w-]+)\s*#\s*(\S+)\s+E[\d.]+\s+(.+)$")

    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("# group:"):
            current_group = line.split(":", 1)[1].strip()
            continue
        if line.startswith("# subgroup:"):
            current_subgroup = line.split(":", 1)[1].strip()
            continue
        if line.startswith("#"):
            continue
        match = line_re.match(line)
        if not match:
            continue
        _, status, emoji, name = match.groups()
        if status != "fully-qualified":
            continue
        cat_id = GROUP_TO_CATEGORY.get(current_group)
        if not cat_id:
            continue
        entries.append(
            {
                "emoji": emoji,
                "name": name.strip(),
                "category": cat_id,
                "subgroup": current_subgroup,
            }
        )
    return entries


def split_tags(raw: str | None) -> list[str]:
    if not raw:
        return []
    out: list[str] = []
    for part in str(raw).split(","):
        cleaned = part.strip().lower()
        if cleaned and cleaned not in out:
            out.append(cleaned)
    return out


def format_name(name: str) -> str:
    text = re.sub(r"\s+", " ", name.strip())
    if not text:
        return ""
    return text[0].upper() + text[1:]


def merge_keywords(name: str, extra_tags: list[str]) -> list[str]:
    name_words = set(re.findall(r"[a-z0-9]+", name.lower()))
    keywords: list[str] = []
    seen: set[str] = set()
    for tag in extra_tags:
        t = tag.strip().lower()
        if not t or t == name.lower() or t in seen:
            continue
        if t in name_words and len(t) <= 3:
            continue
        seen.add(t)
        keywords.append(t)
    return keywords


def build_database(
    openmoji_data: list[dict],
    unicode_entries: list[dict[str, str]] | None,
    font_coverage: NotoFontCoverage | None,
) -> dict:
    openmoji_by_norm: dict[str, dict] = {}
    openmoji_ordered: list[dict] = []

    for item in openmoji_data:
        group = item.get("group", "")
        cat_id = GROUP_TO_CATEGORY.get(group)
        if not cat_id:
            continue
        emoji = item.get("emoji") or hexcode_to_emoji(item.get("hexcode", ""))
        if not emoji:
            continue
        norm = normalize_key(emoji)
        record = {
            "emoji": emoji,
            "norm": norm,
            "category": cat_id,
            "annotation": item.get("annotation", ""),
            "tags": split_tags(item.get("tags")) + split_tags(item.get("openmoji_tags")),
            "skintone": str(item.get("skintone", "") or ""),
            "skintone_combination": str(item.get("skintone_combination", "") or ""),
        }
        if norm not in openmoji_by_norm:
            openmoji_by_norm[norm] = record
            openmoji_ordered.append(record)

    # Prefer Unicode canonical ordering when available, then append any missing OpenMoji standard entries.
    ordered_candidates: list[dict] = []
    seen_norms: set[str] = set()

    if unicode_entries:
        for u in unicode_entries:
            norm = normalize_key(u["emoji"])
            if norm in seen_norms:
                continue
            seen_norms.add(norm)
            om = openmoji_by_norm.get(norm)
            ordered_candidates.append(
                {
                    "emoji": u["emoji"],
                    "norm": norm,
                    "category": u["category"],
                    "name": (om["annotation"] if om and om["annotation"] else u["name"]),
                    "tags": (om["tags"] if om else []) + split_tags(u["name"].replace(":", ",")) + ([u["subgroup"].replace("-", " ")] if u.get("subgroup") else []),
                    "is_multi_skintone": bool(om and om["skintone_combination"] == "multiple"),
                }
            )

    for om in openmoji_ordered:
        if om["norm"] in seen_norms:
            continue
        seen_norms.add(om["norm"])
        ordered_candidates.append(
            {
                "emoji": om["emoji"],
                "norm": om["norm"],
                "category": om["category"],
                "name": om["annotation"],
                "tags": om["tags"],
                "is_multi_skintone": om["skintone_combination"] == "multiple",
            }
        )

    base_entries: list[dict] = []
    base_by_norm: dict[str, dict] = {}
    variants_by_base: dict[str, dict[int, str]] = {}

    for cand in ordered_candidates:
        emoji = cand["emoji"]
        if font_coverage is not None and not font_coverage.supports(emoji):
            continue

        stripped_norm, tones = strip_skin_tones(cand["norm"])
        if tones:
            if cand["is_multi_skintone"] or len(set(tones)) != 1:
                continue
            tone_idx = tones[0]
            variants_by_base.setdefault(stripped_norm, {})[tone_idx] = emoji
            continue

        name = format_name(cand["name"])
        if not name:
            continue
        entry = {
            "e": emoji,
            "n": name,
            "k": merge_keywords(name, cand["tags"]),
            "c": cand["category"],
        }
        base_entries.append(entry)
        base_by_norm[cand["norm"]] = entry

    # Attach Fitzpatrick skin-tone variants cleanly onto their base emoji.
    for base_norm, tone_map in variants_by_base.items():
        base_entry = base_by_norm.get(base_norm)
        if not base_entry:
            continue
        if len(tone_map) == 5:
            base_entry["s"] = [tone_map[i] for i in range(5)]

    return {
        "version": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "sources": ["OpenMoji", "Unicode emoji-test.txt", "NotoColorEmoji.ttf"],
        "categories": CATEGORIES,
        "emojis": base_entries,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--openmoji-url", default=OPENMOJI_URL)
    parser.add_argument("--openmoji-file", type=Path, default=None)
    parser.add_argument("--unicode-url", default=UNICODE_TEST_URL)
    parser.add_argument("--unicode-file", type=Path, default=None)
    parser.add_argument("--font", type=Path, default=DEFAULT_FONT_PATH)
    parser.add_argument("--no-font-check", action="store_true")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT_PATH)
    args = parser.parse_args()

    if args.openmoji_file is not None:
        openmoji_raw = args.openmoji_file.read_text(encoding="utf-8")
    else:
        openmoji_raw = fetch_bytes(args.openmoji_url).decode("utf-8")
    openmoji_data = json.loads(openmoji_raw)

    unicode_entries = None
    if args.unicode_file is not None:
        unicode_entries = parse_unicode_emoji_test(args.unicode_file.read_text(encoding="utf-8"))
    elif args.unicode_url:
        try:
            unicode_entries = parse_unicode_emoji_test(fetch_bytes(args.unicode_url).decode("utf-8"))
        except Exception as exc:
            print(f"Warning: could not fetch Unicode emoji-test.txt ({exc}); falling back to OpenMoji list.")

    font_coverage = None
    if not args.no_font_check and args.font.exists():
        font_coverage = NotoFontCoverage(args.font)

    db = build_database(openmoji_data, unicode_entries, font_coverage)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = args.output.with_suffix(".json.tmp")
    tmp_path.write_text(json.dumps(db, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    os.replace(tmp_path, args.output)

    with_tones = sum(1 for item in db["emojis"] if "s" in item)
    print(f"Wrote {len(db['emojis'])} emojis ({with_tones} with skin tones) to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
