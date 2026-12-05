import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions

/**
 * Built-in presets, custom GIF discovery, and system file picker helper for DesktopPets.
 */
QtObject {
    id: root

    readonly property string assetsDir: Quickshell.shellPath("modules/ii/background/widgets/ducky/assets")
    readonly property string pickerScriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/pets/pick-gif.py`)
    readonly property list<string> supportedExtensions: ["gif", "webp", "apng"]

    readonly property var builtInPets: [
        {
            id: "psyduck",
            name: Translation.tr("Psyduck"),
            source: Qt.resolvedUrl(`${root.assetsDir}/psyduck.gif`),
            defaultThought: Translation.tr("Headache level: %ram%% 🧠"),
            particles: ["💖", "✨", "⭐", "🐤", "💛", "🧠"],
            milestoneText: Translation.tr("u are the duck"),
            isCustom: false
        },
        {
            id: "bongo-cat",
            name: Translation.tr("Bongo Cat"),
            source: Qt.resolvedUrl(`${root.assetsDir}/bongo-cat.gif`),
            defaultThought: Translation.tr("Tap tap! 🥁"),
            particles: ["🐾", "🎵", "🎶", "💖", "✨"],
            milestoneText: Translation.tr("100 bongo taps!"),
            isCustom: false
        },
        {
            id: "anime-girl",
            name: Translation.tr("Anime Girl"),
            source: Qt.resolvedUrl(`${root.assetsDir}/anime-girl.gif`),
            defaultThought: Translation.tr("Vibing ✨"),
            particles: ["🌸", "✨", "💖", "⭐", "🎀"],
            milestoneText: Translation.tr("100 headpats!"),
            isCustom: false
        },
        {
            id: "anime-girl-2",
            name: Translation.tr("Yui Panic"),
            source: Qt.resolvedUrl(`${root.assetsDir}/anime-girl-2.gif`),
            defaultThought: Translation.tr("RAM at %ram%%!"),
            particles: ["🍰", "🎸", "✨", "💖", "⭐"],
            milestoneText: Translation.tr("100 snacks!"),
            isCustom: false
        },
        {
            id: "pikachu",
            name: Translation.tr("Pikachu"),
            source: Qt.resolvedUrl(`${root.assetsDir}/pikachu.gif`),
            defaultThought: Translation.tr("Pika pika! ⚡"),
            particles: ["⚡", "💛", "✨", "⭐", "🎈"],
            milestoneText: Translation.tr("100 sparks!"),
            isCustom: false
        },
        {
            id: "nyan-cat",
            name: Translation.tr("Nyan Cat"),
            source: Qt.resolvedUrl(`${root.assetsDir}/nyan-cat.gif`),
            defaultThought: Translation.tr("Nyanyanya! 🌈"),
            particles: ["🌈", "⭐", "✨", "💖", "🎵"],
            milestoneText: Translation.tr("100 nyans!"),
            isCustom: false
        }
    ]

    property var customPets: []
    readonly property var allPets: builtInPets.concat(customPets)
    property string lastError: ""

    signal customPetImported(string petId)
    signal fallbackPickerRequested()

    function rebuildCustomPets() {
        const items = [];
        for (let i = 0; i < customFolderModel.count; i++) {
            const fileName = customFolderModel.get(i, "fileName");
            const fileUrl = customFolderModel.get(i, "fileUrl");
            if (!fileName || !fileUrl) continue;
            items.push({
                id: `custom:${fileName}`,
                fileName: fileName,
                name: FileUtils.trimFileExt(fileName),
                source: fileUrl,
                defaultThought: Translation.tr("Feeling good ✨"),
                particles: ["💖", "✨", "⭐", "🐾", "💫"],
                milestoneText: Translation.tr("100 pets!"),
                isCustom: true
            });
        }
        root.customPets = items;
    }

    function refreshCustomPets() {
        const target = Qt.resolvedUrl(`file://${Directories.petGifs}`);
        customFolderModel.folder = "";
        customFolderModel.folder = target;
    }

    function resolvePet(petId) {
        const list = root.allPets;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === petId) return list[i];
        }
        return root.builtInPets[0];
    }

    function formatThought(templateText, memoryPercent) {
        const ram = String(Math.round(memoryPercent));
        return String(templateText ?? "").replace(/%ram%/g, ram);
    }

    function extensionOf(filePath) {
        const idx = filePath.lastIndexOf(".");
        return idx >= 0 ? filePath.slice(idx + 1).toLowerCase() : "";
    }

    function safeBaseName(fileName) {
        return fileName.replace(/[^A-Za-z0-9._-]/g, "_").replace(/^\.+/, "");
    }

    function pickCustomGif() {
        root.lastError = "";
        if (pickerProc.running) return;
        pickerProc.command = ["python3", root.pickerScriptPath];
        pickerProc.running = true;
    }

    function importCustomGif(sourceUrl) {
        root.lastError = "";
        const srcPath = FileUtils.trimFileProtocol(String(sourceUrl ?? ""));
        if (!srcPath) return;

        const ext = root.extensionOf(srcPath);
        if (!root.supportedExtensions.includes(ext)) {
            root.lastError = Translation.tr("Unsupported image format. Pick a GIF, WebP, or APNG file.");
            return;
        }

        const rawName = FileUtils.fileNameForPath(srcPath);
        let destName = root.safeBaseName(rawName);
        if (!destName || destName === `.${ext}`) {
            destName = `pet-${Date.now()}.${ext}`;
        }

        const existingNames = new Set(root.customPets.map(p => p.fileName));
        if (existingNames.has(destName)) {
            const stem = FileUtils.trimFileExt(destName);
            destName = `${stem}-${Date.now()}.${ext}`;
        }

        const destPath = `${Directories.petGifs}/${destName}`;
        importProc.pendingId = `custom:${destName}`;
        importProc.command = [
            "sh", "-c",
            "mkdir -p \"$1\" && cp -f \"$2\" \"$3\"",
            "sh", Directories.petGifs, srcPath, destPath
        ];
        importProc.running = false;
        importProc.running = true;
    }

    function removeCustomGif(petId) {
        if (!petId || !petId.startsWith("custom:")) return;
        const fileName = petId.slice("custom:".length);
        if (!fileName || fileName.includes("/") || fileName.includes("..")) return;

        const targetPath = `${Directories.petGifs}/${fileName}`;
        removeProc.removedId = petId;
        removeProc.command = [
            "sh", "-c",
            "gio trash \"$1\" 2>/dev/null || rm -f \"$1\"",
            "sh", targetPath
        ];
        removeProc.running = false;
        removeProc.running = true;
    }

    property Connections _petConn: Connections {
        target: Config.options.background.widgets.ducky
        function onPetChanged() {
            const petId = Config.options.background.widgets.ducky.pet;
            if (petId && petId.startsWith("custom:") && !root.customPets.some(p => p.id === petId)) {
                root.refreshCustomPets();
            }
        }
    }

    property FolderListModel _folderModel: FolderListModel {
        id: customFolderModel
        folder: Qt.resolvedUrl(`file://${Directories.petGifs}`)
        caseSensitive: false
        nameFilters: root.supportedExtensions.map(ext => `*.${ext}`)
        showDirs: false
        showDotAndDotDot: false
        showOnlyReadable: true
        sortField: FolderListModel.Name
        onCountChanged: root.rebuildCustomPets()
        onStatusChanged: {
            if (status === FolderListModel.Ready) root.rebuildCustomPets();
        }
    }

    property Process _pickerProc: Process {
        id: pickerProc
        stdout: StdioCollector {
            id: pickerStdout
        }
        onExited: (exitCode) => {
            const chosen = pickerStdout.text.trim();
            if (exitCode === 0 && chosen !== "") {
                root.importCustomGif(chosen);
            } else if (exitCode === 2) {
                root.fallbackPickerRequested();
            }
        }
    }

    property Process _importProc: Process {
        id: importProc
        property string pendingId: ""
        onExited: (exitCode) => {
            if (exitCode === 0 && pendingId !== "") {
                root.refreshCustomPets();
                Config.options.background.widgets.ducky.pet = pendingId;
                root.customPetImported(pendingId);
            } else if (exitCode !== 0) {
                root.lastError = Translation.tr("Failed to copy the selected animation.");
            }
            pendingId = "";
        }
    }

    property Process _removeProc: Process {
        id: removeProc
        property string removedId: ""
        onExited: (exitCode) => {
            if (exitCode === 0) {
                root.refreshCustomPets();
                if (Config.options.background.widgets.ducky.pet === removedId) {
                    Config.options.background.widgets.ducky.pet = "psyduck";
                }
            }
            removedId = "";
        }
    }
}
