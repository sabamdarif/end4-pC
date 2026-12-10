pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root

    property string title: Translation.tr("City")
    property string buttonIcon: "location_city"
    property string selectedCity: ""
    property bool hasCoordinates: false
    property real latitude: 0
    property real longitude: 0
    property string emptyDescription: Translation.tr("Search OpenWeatherMap to select a city")

    signal citySelected(string displayName, real lat, real lon)
    signal clearRequested()

    readonly property string query: searchField.text.trim()
    readonly property bool matchingQuery: root.query.length >= 2 && Weather._pendingCityQuery === root.query
    readonly property bool hasSelection: root.selectedCity.trim().length > 0 || root.hasCoordinates

    Layout.fillWidth: true
    Layout.leftMargin: 8
    Layout.rightMargin: 8
    spacing: 10

    onVisibleChanged: {
        if (!visible) {
            searchDebounce.stop()
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        OptionalMaterialSymbol {
            icon: root.buttonIcon
            iconSize: Appearance.font.pixelSize.larger
            opacity: root.enabled ? 1 : 0.4
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.title
                color: Appearance.colors.colOnSecondaryContainer
                opacity: root.enabled ? 1 : 0.4
            }

            StyledText {
                Layout.fillWidth: true
                text: {
                    if (root.selectedCity.trim().length > 0 && root.hasCoordinates)
                        return `${root.selectedCity} (${root.latitude.toFixed(4)}, ${root.longitude.toFixed(4)})`
                    if (root.selectedCity.trim().length > 0)
                        return root.selectedCity
                    if (root.hasCoordinates)
                        return `${root.latitude.toFixed(4)}, ${root.longitude.toFixed(4)}`
                    return root.emptyDescription
                }
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                wrapMode: Text.Wrap
                opacity: root.enabled ? 1 : 0.4
            }
        }

        ToolbarTextField {
            id: searchField
            Layout.fillHeight: false
            Layout.preferredWidth: Math.min(240, Math.max(150, root.width * 0.4))
            implicitHeight: 40
            leadingIcon: "search"
            clearable: true
            colBackground: Appearance.colors.colLayer2
            colBackgroundFocused: Appearance.colors.colLayer2
            placeholderText: Translation.tr("Search city...")
            onTextChanged: searchDebounce.restart()
            onAccepted: {
                searchDebounce.stop()
                if (root.query.length >= 2)
                    Weather.searchCities(root.query)
            }
            onCleared: {
                searchDebounce.stop()
                Weather.clearCitySearch()
            }
        }

        RippleButtonWithIcon {
            visible: root.hasSelection
            materialIcon: "close"
            mainText: ""
            implicitHeight: 36
            horizontalPadding: 10
            onClicked: {
                searchField.text = ""
                Weather.clearCitySearch()
                root.clearRequested()
            }
            StyledToolTip {
                text: Translation.tr("Clear selected city")
            }
        }
    }

    Timer {
        id: searchDebounce
        interval: 400
        repeat: false
        onTriggered: {
            if (root.query.length >= 2)
                Weather.searchCities(root.query)
            else
                Weather.clearCitySearch()
        }
    }

    Timer {
        id: loadingDelay
        interval: 200
        running: root.matchingQuery && Weather.citySearchBusy
    }

    RowLayout {
        visible: root.matchingQuery && Weather.citySearchBusy && !loadingDelay.running
        Layout.fillWidth: true
        Layout.leftMargin: 32
        spacing: 8

        MaterialLoadingIndicator {
            implicitSize: 24
        }

        StyledText {
            text: Translation.tr("Searching OpenWeatherMap...")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
    }

    StyledText {
        visible: root.matchingQuery && !Weather.citySearchBusy && Weather.citySearchError !== ""
        Layout.fillWidth: true
        Layout.leftMargin: 32
        text: Weather.citySearchError
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colError
        wrapMode: Text.Wrap
    }

    StyledText {
        visible: root.matchingQuery && !Weather.citySearchBusy && Weather.citySearchError === "" && Weather.citySearchResults.length === 0
        Layout.fillWidth: true
        Layout.leftMargin: 32
        text: Translation.tr("No matching cities found")
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }

    ColumnLayout {
        visible: root.matchingQuery && !Weather.citySearchBusy && Weather.citySearchResults.length > 0
        Layout.fillWidth: true
        Layout.leftMargin: 32
        spacing: 4

        Repeater {
            model: Weather.citySearchResults
            delegate: RippleButton {
                id: resultRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 46
                horizontalPadding: 12
                buttonRadius: Appearance.rounding.small
                buttonRadiusPressed: Appearance.rounding.verysmall
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2
                colRipple: Appearance.colors.colLayer2Active

                onClicked: {
                    const chosen = resultRow.modelData
                    searchField.text = ""
                    Weather.clearCitySearch()
                    root.citySelected(chosen.displayName, chosen.lat, chosen.lon)
                }

                contentItem: RowLayout {
                    spacing: 8

                    MaterialSymbol {
                        text: "location_on"
                        iconSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colPrimary
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: resultRow.modelData.displayName
                        color: Appearance.colors.colOnLayer2
                        elide: Text.ElideRight
                    }

                    StyledText {
                        text: `${Number(resultRow.modelData.lat).toFixed(2)}, ${Number(resultRow.modelData.lon).toFixed(2)}`
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.features: { "tnum": 1 }
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
