pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Local emoji database service backed by assets/emoji/emoji-db.json
 * and Persistent.states.emoji (recent history and skin-tone preference).
 */
Singleton {
    id: root

    readonly property int maxRecent: 24
    readonly property var skinToneLabels: [
        Translation.tr("Default"),
        Translation.tr("Light"),
        Translation.tr("Medium-Light"),
        Translation.tr("Medium"),
        Translation.tr("Medium-Dark"),
        Translation.tr("Dark")
    ]
    readonly property var skinToneHands: ["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"]

    property string dbPath: Quickshell.shellPath("assets/emoji/emoji-db.json")
    property bool ready: false
    property var categories: []
    property var emojis: []
    property var byCategory: ({})
    property var emojiByBase: ({})
    property var searchIndex: []

    readonly property int skinTone: Math.max(0, Math.min(5, Persistent.states?.emoji?.skinTone ?? 0))
    readonly property var recentEmojis: root.recentEntries()

    function setSkinTone(toneIndex) {
        const clamped = Math.max(0, Math.min(5, Number(toneIndex) || 0));
        if (Persistent.states?.emoji)
            Persistent.states.emoji.skinTone = clamped;
    }

    function applySkinTone(entry, toneIndex) {
        if (!entry)
            return "";
        const tone = toneIndex === undefined ? root.skinTone : toneIndex;
        if (tone >= 1 && tone <= 5 && Array.isArray(entry.s) && entry.s.length >= tone)
            return entry.s[tone - 1];
        return entry.e ?? "";
    }

    function recentEntries() {
        const stored = Persistent.states?.emoji?.recent ?? [];
        const out = [];
        for (let i = 0; i < stored.length; i++) {
            const code = String(stored[i] ?? "");
            if (!code)
                continue;
            const entry = root.emojiByBase[code];
            if (entry)
                out.push(entry);
            else
                out.push({ e: code, n: code, k: [], c: "recent" });
        }
        return out;
    }

    function recordRecent(entry) {
        if (!entry || !Persistent.states?.emoji)
            return;
        const base = typeof entry === "string" ? entry : String(entry.e ?? "");
        if (!base)
            return;
        const current = Persistent.states.emoji.recent ?? [];
        const next = [base];
        for (let i = 0; i < current.length && next.length < root.maxRecent; i++) {
            const item = String(current[i] ?? "");
            if (item && item !== base)
                next.push(item);
        }
        Persistent.states.emoji.recent = next;
    }

    function copyText(text) {
        const payload = String(text ?? "");
        if (!payload)
            return;
        Quickshell.clipboardText = payload;
        Quickshell.execDetached(["wl-copy", "--", payload]);
    }

    function copyEmoji(entry) {
        const rendered = root.applySkinTone(entry);
        if (!rendered)
            return "";
        root.copyText(rendered);
        root.recordRecent(entry);
        return rendered;
    }

    function copyQueue(entries) {
        if (!entries || entries.length === 0)
            return "";
        let joined = "";
        for (let i = 0; i < entries.length; i++) {
            const item = entries[i];
            joined += root.applySkinTone(item);
        }
        if (!joined)
            return "";
        root.copyText(joined);
        for (let i = entries.length - 1; i >= 0; i--)
            root.recordRecent(entries[i]);
        return joined;
    }

    function loadJson(rawText) {
        if (!rawText || rawText.trim() === "")
            return false;
        try {
            const parsed = JSON.parse(rawText);
            const cats = Array.isArray(parsed.categories) ? parsed.categories : [];
            const list = Array.isArray(parsed.emojis) ? parsed.emojis : [];
            const grouped = ({});
            const byBase = ({});
            const indexed = [];

            for (let i = 0; i < cats.length; i++)
                grouped[cats[i].id] = [];

            for (let i = 0; i < list.length; i++) {
                const item = list[i];
                if (!item || !item.e)
                    continue;
                if (!grouped[item.c])
                    grouped[item.c] = [];
                grouped[item.c].push(item);
                byBase[item.e] = item;
                if (Array.isArray(item.s)) {
                    for (let j = 0; j < item.s.length; j++)
                        byBase[item.s[j]] = item;
                }
                const nameLower = String(item.n ?? "").toLowerCase();
                const keywords = Array.isArray(item.k) ? item.k.map(k => String(k).toLowerCase()) : [];
                indexed.push({
                    entry: item,
                    nameLower: nameLower,
                    keywords: keywords,
                    search: Fuzzy.prepare(`${nameLower} ${keywords.join(" ")}`)
                });
            }

            root.categories = cats;
            root.emojis = list;
            root.byCategory = grouped;
            root.emojiByBase = byBase;
            root.searchIndex = indexed;
            root.ready = true;
            return true;
        } catch (err) {
            console.error("[EmojiService] Failed to parse emoji database:", err);
            return false;
        }
    }

    function search(query, categoryId) {
        const q = String(query ?? "").trim().toLowerCase();
        if (q === "") {
            if (!categoryId)
                return root.byCategory["smileys-people"] ?? [];
            return root.byCategory[categoryId] ?? [];
        }

        const scored = [];
        const seen = ({});

        for (let i = 0; i < root.searchIndex.length; i++) {
            const rec = root.searchIndex[i];
            const name = rec.nameLower;
            const keywords = rec.keywords;
            let score = 0;

            if (name === q) {
                score = 120;
            } else if (name.startsWith(q)) {
                score = 100;
            } else if (name.indexOf(" " + q) !== -1) {
                score = 80;
            } else if (name.indexOf(q) !== -1) {
                score = 60;
            } else {
                for (let j = 0; j < keywords.length; j++) {
                    const kw = keywords[j];
                    if (kw === q) {
                        score = Math.max(score, 55);
                        break;
                    } else if (kw.startsWith(q)) {
                        score = Math.max(score, 40);
                    } else if (kw.indexOf(q) !== -1) {
                        score = Math.max(score, 25);
                    }
                }
            }

            if (score > 0) {
                if (categoryId && rec.entry.c === categoryId)
                    score += 5;
                scored.push({ entry: rec.entry, score: score, order: i });
                seen[rec.entry.e] = true;
            }
        }

        scored.sort((a, b) => b.score - a.score || a.order - b.order);
        const results = scored.map(item => item.entry);

        if (results.length < 24 && q.length >= 2) {
            const fuzzyMatches = Fuzzy.go(q, root.searchIndex, {
                key: "search",
                limit: 32,
                threshold: -4000
            });
            for (let i = 0; i < fuzzyMatches.length; i++) {
                const entry = fuzzyMatches[i].obj.entry;
                if (!seen[entry.e]) {
                    seen[entry.e] = true;
                    results.push(entry);
                }
            }
        }

        return results;
    }

    FileView {
        id: dbFileView
        path: root.dbPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadJson(dbFileView.text())
        onLoadFailed: err => console.error("[EmojiService] Could not load emoji database:", root.dbPath, err)
    }
}
