pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    readonly property int columns: 10
    readonly property real cellHeight: 56

    property string searchText: ""
    property string activeCategory: "smileys-people"
    property int selectedIndex: 0
    property bool skinToneMenuOpen: false
    property var queuedEmojis: []

    property bool hoverArmed: false
    property point lastMousePos: Qt.point(-1, -1)

    readonly property var categoryTabs: {
        const tabs = [];
        const cats = EmojiService.categories;
        for (let i = 0; i < cats.length; i++) {
            tabs.push({
                id: cats[i].id,
                name: Translation.tr(cats[i].name),
                icon: cats[i].icon
            });
        }
        return tabs;
    }

    readonly property string activeCategoryLabel: {
        for (let i = 0; i < root.categoryTabs.length; i++) {
            if (root.categoryTabs[i].id === root.activeCategory)
                return root.categoryTabs[i].name;
        }
        return Translation.tr("Emoji");
    }

    readonly property var recentItems: root.searchText.trim() === ""
        ? EmojiService.recentEmojis.slice(0, root.columns)
        : []
    readonly property int recentCount: root.recentItems.length

    readonly property var gridViewData: {
        const query = root.searchText.trim();
        const entries = query !== ""
            ? EmojiService.search(query, root.activeCategory)
            : (EmojiService.byCategory[root.activeCategory] ?? []);
        const rows = [];
        const entryRowIndex = [];

        if (entries.length > 0 && query === "")
            rows.push({ type: "header", title: root.activeCategoryLabel, items: [], startIndex: -1 });

        for (let i = 0; i < entries.length; i += root.columns) {
            const chunk = entries.slice(i, i + root.columns);
            const rowIdx = rows.length;
            for (let j = 0; j < chunk.length; j++)
                entryRowIndex.push(rowIdx);
            rows.push({
                type: "emojiRow",
                title: "",
                items: chunk,
                startIndex: root.recentCount + i
            });
        }

        return { rows: rows, entries: entries, entryRowIndex: entryRowIndex };
    }

    readonly property var rows: root.gridViewData.rows
    readonly property var gridEntries: root.gridViewData.entries
    readonly property var entryRowIndex: root.gridViewData.entryRowIndex
    readonly property var flatEmojis: root.recentItems.concat(root.gridEntries)
    readonly property var selectedEntry: (root.selectedIndex >= 0 && root.selectedIndex < root.flatEmojis.length)
        ? root.flatEmojis[root.selectedIndex] : null

    onRowsChanged: {
        Qt.callLater(() => {
            if (root.flatEmojis.length === 0)
                root.selectedIndex = -1;
            else if (root.selectedIndex < 0 || root.selectedIndex >= root.flatEmojis.length)
                root.selectedIndex = 0;
        });
    }

    function reset() {
        searchField.text = "";
        root.searchText = "";
        root.activeCategory = "smileys-people";
        root.skinToneMenuOpen = false;
        root.queuedEmojis = [];
        root.hoverArmed = false;
        root.lastMousePos = Qt.point(-1, -1);
        root.selectedIndex = root.flatEmojis.length > 0 ? 0 : -1;
        listView.positionViewAtBeginning();
        searchField.forceActiveFocus();
    }

    function selectCategory(categoryId) {
        if (root.activeCategory === categoryId && root.searchText === "")
            return;
        root.activeCategory = categoryId;
        root.selectedIndex = root.gridEntries.length > 0 ? root.recentCount : (root.flatEmojis.length > 0 ? 0 : -1);
        listView.positionViewAtBeginning();
        searchField.forceActiveFocus();
    }

    function revealSelectedRow() {
        if (root.selectedIndex < root.recentCount) {
            listView.positionViewAtBeginning();
            return;
        }
        const gridIdx = root.selectedIndex - root.recentCount;
        const rowIdx = root.entryRowIndex[gridIdx] ?? 0;
        listView.positionViewAtIndex(rowIdx, ListView.Contain);
    }

    function moveHorizontal(delta) {
        const count = root.flatEmojis.length;
        if (count === 0)
            return;
        const current = root.selectedIndex < 0 ? 0 : root.selectedIndex;
        root.selectedIndex = Math.max(0, Math.min(count - 1, current + delta));
        root.revealSelectedRow();
    }

    function moveVertical(rowDelta) {
        const count = root.flatEmojis.length;
        if (count === 0)
            return;
        const current = root.selectedIndex < 0 ? 0 : root.selectedIndex;

        if (current < root.recentCount) {
            if (rowDelta <= 0 || root.gridEntries.length === 0)
                return;
            const col = current % root.columns;
            const targetGridIdx = Math.min(root.gridEntries.length - 1, (rowDelta - 1) * root.columns + col);
            root.selectedIndex = root.recentCount + targetGridIdx;
            root.revealSelectedRow();
            return;
        }

        const gridIdx = current - root.recentCount;
        const targetGridIdx = gridIdx + rowDelta * root.columns;
        if (targetGridIdx < 0) {
            if (root.recentCount > 0 && rowDelta === -1) {
                root.selectedIndex = Math.min(gridIdx % root.columns, root.recentCount - 1);
            } else if (root.recentCount > 0) {
                root.selectedIndex = 0;
            } else {
                root.selectedIndex = 0;
            }
            root.revealSelectedRow();
            return;
        }

        const clampedGrid = Math.min(root.gridEntries.length - 1, targetGridIdx);
        root.selectedIndex = root.recentCount + clampedGrid;
        root.revealSelectedRow();
    }

    function noteMouseMove(globalPos) {
        if (root.lastMousePos.x < 0) {
            root.lastMousePos = globalPos;
            return;
        }
        if (Math.abs(globalPos.x - root.lastMousePos.x) > 2 || Math.abs(globalPos.y - root.lastMousePos.y) > 2)
            root.hoverArmed = true;
        root.lastMousePos = globalPos;
    }

    function queueEntry(entry) {
        if (!entry)
            return;
        const next = root.queuedEmojis.slice();
        next.push(entry);
        root.queuedEmojis = next;
    }

    function popQueue() {
        if (root.queuedEmojis.length === 0)
            return;
        root.queuedEmojis = root.queuedEmojis.slice(0, root.queuedEmojis.length - 1);
    }

    function copyEntryAndClose(entry) {
        if (!entry)
            return;
        EmojiService.copyEmoji(entry);
        GlobalStates.emojiPickerOpen = false;
    }

    function copyQueueAndClose() {
        if (root.queuedEmojis.length === 0)
            return;
        EmojiService.copyQueue(root.queuedEmojis);
        root.queuedEmojis = [];
        GlobalStates.emojiPickerOpen = false;
    }

    function activateSelected(shiftHeld) {
        if (shiftHeld) {
            if (root.selectedEntry)
                root.queueEntry(root.selectedEntry);
            return;
        }
        if (root.queuedEmojis.length > 0) {
            root.copyQueueAndClose();
            return;
        }
        root.copyEntryAndClose(root.selectedEntry);
    }

    component EmojiCell: RippleButton {
        id: cell
        required property var entryData
        required property int flatIndex
        required property real cellWidth

        readonly property bool isSelected: cell.flatIndex === root.selectedIndex
        property bool lastPressShift: false

        width: cell.cellWidth
        height: root.cellHeight
        padding: 0
        toggled: cell.isSelected
        buttonRadius: Appearance.rounding.small
        buttonRadiusPressed: Appearance.rounding.verysmall
        colBackground: "transparent"
        colBackgroundHover: "transparent"
        colBackgroundToggled: Appearance.colors.colSecondaryContainer
        colBackgroundToggledHover: Appearance.colors.colSecondaryContainer

        downAction: event => {
            cell.lastPressShift = Boolean(event.modifiers & Qt.ShiftModifier);
        }
        altAction: _event => {
            root.selectedIndex = cell.flatIndex;
            root.queueEntry(cell.entryData);
        }
        onClicked: {
            root.selectedIndex = cell.flatIndex;
            if (cell.lastPressShift)
                root.queueEntry(cell.entryData);
            else
                root.copyEntryAndClose(cell.entryData);
        }

        HoverHandler {
            onPointChanged: {
                const globalPos = cell.mapToItem(root, point.position.x, point.position.y);
                root.noteMouseMove(globalPos);
                if (root.hoverArmed)
                    root.selectedIndex = cell.flatIndex;
            }
        }

        contentItem: Item {
            Text {
                anchors.centerIn: parent
                text: EmojiService.applySkinTone(cell.entryData)
                font.family: "Noto Color Emoji"
                font.pixelSize: 30
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    StyledRectangularShadow {
        target: card
    }

    Rectangle {
        id: card
        WindowGlass {
            anchors.fill: parent
            glassEnabled: (parent?.color.a ?? 0) > 0
            cardRadius: parent?.radius ?? 0
            tint: parent?.color ?? "transparent"
        }
        anchors {
            fill: parent
            margins: Appearance.sizes.elevationMargin
        }
        color: Appearance.colors.colLayer0Blurred
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
        radius: Appearance.rounding.screenRounding + 5

        ColumnLayout {
            anchors {
                fill: parent
                margins: 14
            }
            spacing: 10

            RowLayout { // Search & skin-tone selector
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 44
                    radius: Appearance.rounding.full
                    color: Appearance.colors.colLayer1
                    border.width: searchField.activeFocus ? 2 : 1
                    border.color: searchField.activeFocus
                        ? Appearance.colors.colPrimary
                        : ColorUtils.transparentize(Appearance.colors.colOutline, 0.4)

                    Behavior on border.color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                    }

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: 14
                            rightMargin: 8
                        }
                        spacing: 6

                        MaterialSymbol {
                            text: "search"
                            iconSize: 20
                            color: searchField.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colSubtext

                            Behavior on color {
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                            }
                        }

                        ToolbarTextField {
                            id: searchField
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            colBackground: "transparent"
                            focus: true
                            font.pixelSize: Appearance.font.pixelSize.normal
                            placeholderText: Translation.tr("Search in %1").arg(root.activeCategoryLabel)

                            onTextChanged: {
                                root.searchText = text;
                                root.selectedIndex = root.flatEmojis.length > 0 ? 0 : -1;
                                listView.positionViewAtBeginning();
                            }

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    if (root.skinToneMenuOpen)
                                        root.skinToneMenuOpen = false;
                                    else
                                        GlobalStates.emojiPickerOpen = false;
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down) {
                                    root.moveVertical(1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Up) {
                                    root.moveVertical(-1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Right && (searchField.text === "" || (event.modifiers & Qt.AltModifier))) {
                                    root.moveHorizontal(1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Left && (searchField.text === "" || (event.modifiers & Qt.AltModifier))) {
                                    root.moveHorizontal(-1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_PageDown) {
                                    root.moveVertical(4);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_PageUp) {
                                    root.moveVertical(-4);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Backspace && searchField.text === "" && root.queuedEmojis.length > 0) {
                                    root.popQueue();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root.activateSelected(Boolean(event.modifiers & Qt.ShiftModifier));
                                    event.accepted = true;
                                }
                            }
                        }

                        RippleButton {
                            visible: searchField.text !== ""
                            implicitWidth: 32
                            implicitHeight: 32
                            padding: 0
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.verysmall
                            colBackground: "transparent"
                            colBackgroundHover: "transparent"
                            onClicked: {
                                searchField.text = "";
                                searchField.forceActiveFocus();
                            }

                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 18
                                    color: Appearance.colors.colSubtext
                                }
                            }

                            StyledToolTip {
                                text: Translation.tr("Clear search")
                            }
                        }
                    }
                }

                RippleButton {
                    id: skinToneButton
                    implicitWidth: 44
                    implicitHeight: 44
                    padding: 0
                    toggled: root.skinToneMenuOpen
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer1
                    colBackgroundToggled: Appearance.colors.colSecondaryContainer
                    colBackgroundToggledHover: Appearance.colors.colSecondaryContainer
                    border: true
                    borderWidth: 1
                    colBorder: root.skinToneMenuOpen
                        ? Appearance.colors.colPrimary
                        : ColorUtils.transparentize(Appearance.colors.colOutline, 0.4)
                    onClicked: {
                        root.skinToneMenuOpen = !root.skinToneMenuOpen;
                        searchField.forceActiveFocus();
                    }

                    contentItem: Item {
                        Text {
                            anchors.centerIn: parent
                            text: EmojiService.skinToneHands[EmojiService.skinTone] ?? "✋"
                            font.family: "Noto Color Emoji"
                            font.pixelSize: 22
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }

                    StyledToolTip {
                        text: Translation.tr("Skin tone: %1").arg(EmojiService.skinToneLabels[EmojiService.skinTone] ?? "")
                    }
                }
            }

            Rectangle { // Collapsible 6-tone selector strip
                id: skinToneStrip
                Layout.fillWidth: true
                implicitHeight: root.skinToneMenuOpen ? 50 : 0
                visible: implicitHeight > 0
                clip: true
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: root.skinToneMenuOpen ? 1 : 0
                border.color: Appearance.colors.colOutlineVariant

                Behavior on implicitHeight {
                    animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 10
                        rightMargin: 10
                    }
                    spacing: 6

                    StyledText {
                        text: Translation.tr("Skin tone")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        Layout.rightMargin: 4
                    }

                    Repeater {
                        model: EmojiService.skinToneHands.length
                        delegate: RippleButton {
                            required property int index
                            readonly property bool isCurrent: EmojiService.skinTone === index
                            Layout.fillWidth: true
                            implicitHeight: 36
                            padding: 0
                            toggled: isCurrent
                            buttonRadius: isCurrent ? Appearance.rounding.full : Appearance.rounding.small
                            buttonRadiusPressed: Appearance.rounding.verysmall
                            colBackground: "transparent"
                            colBackgroundHover: "transparent"
                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                            colBackgroundToggledHover: Appearance.colors.colSecondaryContainer

                            onClicked: {
                                EmojiService.setSkinTone(index);
                                root.skinToneMenuOpen = false;
                                searchField.forceActiveFocus();
                            }

                            contentItem: Item {
                                Text {
                                    anchors.centerIn: parent
                                    text: EmojiService.skinToneHands[index]
                                    font.family: "Noto Color Emoji"
                                    font.pixelSize: 20
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            StyledToolTip {
                                text: EmojiService.skinToneLabels[index] ?? ""
                            }
                        }
                    }
                }
            }

            RowLayout { // Category tabs (8 categories, no dedicated Recent page)
                id: categoryTabRow
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: root.categoryTabs
                    delegate: RippleButton {
                        required property var modelData
                        required property int index
                        readonly property bool isActive: root.activeCategory === modelData.id

                        Layout.fillWidth: true
                        implicitHeight: 40
                        padding: 0
                        toggled: isActive
                        buttonRadius: isActive ? Appearance.rounding.full : Appearance.rounding.small
                        buttonRadiusPressed: Appearance.rounding.verysmall
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1
                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainer

                        Behavior on buttonRadius {
                            animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
                        }

                        onClicked: root.selectCategory(modelData.id)

                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: modelData.icon
                                iconSize: 20
                                fill: isActive ? 1 : 0
                                color: isActive ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1

                                Behavior on color {
                                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                }
                            }
                        }

                        StyledToolTip {
                            text: modelData.name
                        }
                    }
                }
            }

            ColumnLayout { // Fixed Recently Used strip across all category tabs (hidden when empty)
                id: recentSection
                Layout.fillWidth: true
                spacing: 4
                visible: root.recentCount > 0

                StyledText {
                    Layout.leftMargin: 4
                    text: Translation.tr("Recently Used")
                    font {
                        family: Appearance.font.family.title
                        pixelSize: Appearance.font.pixelSize.smaller
                        variableAxes: Appearance.font.variableAxes.title
                    }
                    color: Appearance.colors.colSubtext
                }

                Row {
                    id: recentRow
                    Layout.fillWidth: true
                    spacing: 0

                    readonly property real cellWidth: Math.floor((recentSection.width - 8) / root.columns)

                    Repeater {
                        model: root.recentItems
                        delegate: EmojiCell {
                            required property var modelData
                            required property int index
                            entryData: modelData
                            flatIndex: index
                            cellWidth: recentRow.cellWidth
                        }
                    }
                }
            }

            Item { // Scrollable emoji grid
                Layout.fillWidth: true
                Layout.fillHeight: true

                StyledListView {
                    id: listView
                    anchors.fill: parent
                    clip: true
                    spacing: 2
                    visible: root.gridEntries.length > 0
                    model: root.rows

                    delegate: Item {
                        id: rowItem
                        required property var modelData
                        required property int index

                        readonly property bool isHeader: modelData.type === "header"
                        readonly property real cellWidth: Math.floor((listView.width - 8) / root.columns)

                        width: listView.width
                        height: isHeader ? headerLabel.implicitHeight + 8 : root.cellHeight

                        StyledText {
                            id: headerLabel
                            visible: rowItem.isHeader
                            anchors {
                                left: parent.left
                                leftMargin: 4
                                bottom: parent.bottom
                                bottomMargin: 4
                            }
                            text: rowItem.modelData.title
                            font {
                                family: Appearance.font.family.title
                                pixelSize: Appearance.font.pixelSize.smaller
                                variableAxes: Appearance.font.variableAxes.title
                            }
                            color: Appearance.colors.colSubtext
                        }

                        Row {
                            visible: !rowItem.isHeader
                            anchors {
                                left: parent.left
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 0

                            Repeater {
                                model: rowItem.modelData.items
                                delegate: EmojiCell {
                                    required property var modelData
                                    required property int index
                                    entryData: modelData
                                    flatIndex: rowItem.modelData.startIndex + index
                                    cellWidth: rowItem.cellWidth
                                }
                            }
                        }
                    }
                }

                PagePlaceholder {
                    shown: root.flatEmojis.length === 0
                    icon: EmojiService.ready ? "search_off" : "hourglass_empty"
                    title: EmojiService.ready ? Translation.tr("No emojis found") : Translation.tr("Loading emojis")
                    description: EmojiService.ready ? Translation.tr("Try a different search keyword") : ""
                    descriptionHorizontalAlignment: Text.AlignHCenter
                }
            }

            Rectangle { // Multi-emoji queue strip
                Layout.fillWidth: true
                implicitHeight: root.queuedEmojis.length > 0 ? 44 : 0
                visible: implicitHeight > 0
                clip: true
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: root.queuedEmojis.length > 0 ? 1 : 0
                border.color: Appearance.colors.colOutlineVariant

                Behavior on implicitHeight {
                    animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 10
                        rightMargin: 6
                    }
                    spacing: 8

                    StyledText {
                        text: Translation.tr("Queue")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }

                    Text {
                        Layout.fillWidth: true
                        text: {
                            let s = "";
                            for (let i = 0; i < root.queuedEmojis.length; i++)
                                s += EmojiService.applySkinTone(root.queuedEmojis[i]);
                            return s;
                        }
                        font.family: "Noto Color Emoji"
                        font.pixelSize: 20
                        elide: Text.ElideLeft
                        verticalAlignment: Text.AlignVCenter
                    }

                    RippleButton {
                        implicitHeight: 32
                        implicitWidth: copyQueueRow.implicitWidth + 18
                        padding: 0
                        buttonRadius: Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.small
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimary
                        colRipple: Appearance.colors.colPrimaryActive
                        onClicked: root.copyQueueAndClose()

                        contentItem: Item {
                            RowLayout {
                                id: copyQueueRow
                                anchors.centerIn: parent
                                spacing: 4

                                MaterialSymbol {
                                    text: "content_copy"
                                    iconSize: 15
                                    color: Appearance.colors.colOnPrimary
                                }
                                StyledText {
                                    text: Translation.tr("Copy")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnPrimary
                                }
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: 32
                        implicitHeight: 32
                        padding: 0
                        buttonRadius: Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.verysmall
                        colBackground: "transparent"
                        colBackgroundHover: "transparent"
                        onClicked: {
                            root.queuedEmojis = [];
                            searchField.forceActiveFocus();
                        }

                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 18
                                color: Appearance.colors.colSubtext
                            }
                        }

                        StyledToolTip {
                            text: Translation.tr("Clear queue")
                        }
                    }
                }
            }

            Rectangle { // Footer: selected emoji preview + key hints
                Layout.fillWidth: true
                implicitHeight: 42
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 10
                        rightMargin: 10
                    }
                    spacing: 10

                    Text {
                        visible: root.selectedEntry !== null
                        text: root.selectedEntry ? EmojiService.applySkinTone(root.selectedEntry) : ""
                        font.family: "Noto Color Emoji"
                        font.pixelSize: 24
                        verticalAlignment: Text.AlignVCenter
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.selectedEntry ? root.selectedEntry.n : Translation.tr("Select an emoji")
                        font {
                            family: Appearance.font.family.title
                            pixelSize: Appearance.font.pixelSize.small
                            variableAxes: Appearance.font.variableAxes.title
                        }
                        color: root.selectedEntry ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        spacing: 8

                        Repeater {
                            model: [
                                { keys: "↑↓", label: Translation.tr("nav") },
                                { keys: "↵", label: Translation.tr("copy") },
                                { keys: "⇧↵", label: Translation.tr("queue") },
                                { keys: "Esc", label: Translation.tr("close") }
                            ]
                            delegate: RowLayout {
                                required property var modelData
                                spacing: 4

                                Rectangle {
                                    implicitWidth: keyLabel.implicitWidth + 10
                                    implicitHeight: 22
                                    radius: Appearance.rounding.unsharpenmore
                                    color: Appearance.colors.colLayer2
                                    border.width: 1
                                    border.color: Appearance.colors.colOutlineVariant

                                    StyledText {
                                        id: keyLabel
                                        anchors.centerIn: parent
                                        text: modelData.keys
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: Appearance.colors.colOnLayer2
                                    }
                                }

                                StyledText {
                                    text: modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
