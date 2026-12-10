pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root

    property string coordError: ""

    Component.onCompleted: Location.refresh()

    function appEntry(appId) {
        return AppService.list.find(a => a.id === appId) ?? null
    }

    function appDisplayName(appId) {
        return appEntry(appId)?.name || appId
    }

    function applyManualCoordinates() {
        const lat = Number(latField.value.trim())
        const lon = Number(lonField.value.trim())
        if (latField.value.trim() === "" || lonField.value.trim() === ""
            || !isFinite(lat) || lat < -90 || lat > 90
            || !isFinite(lon) || lon < -180 || lon > 180) {
            root.coordError = Translation.tr("Latitude must be between -90 and 90, and longitude between -180 and 180")
            return
        }
        root.coordError = ""
        Location.setManualLocation(Config.options.location.city, lat, lon)
    }

    Connections {
        target: Config.options.location
        function onLatitudeChanged() {
            if (!latField.textArea.activeFocus)
                latField.value = Config.options.location.hasManualCoordinates ? String(Config.options.location.latitude) : ""
        }
        function onLongitudeChanged() {
            if (!lonField.textArea.activeFocus)
                lonField.value = Config.options.location.hasManualCoordinates ? String(Config.options.location.longitude) : ""
        }
        function onHasManualCoordinatesChanged() {
            if (!Config.options.location.hasManualCoordinates) {
                latField.value = ""
                lonField.value = ""
            } else {
                latField.value = String(Config.options.location.latitude)
                lonField.value = String(Config.options.location.longitude)
            }
        }
    }

    ContentSection {
        icon: "location_on"
        shape: MaterialShape.Shape.Cookie6Sided
        title: Translation.tr("Location")

        Rectangle {
            id: mapCard
            Layout.fillWidth: true
            implicitHeight: 196
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            clip: true

            WorldMap {
                anchors.fill: parent
                useWeatherFallback: false
                dotColor: Appearance.colors.colOutlineVariant
                markerColor: Appearance.colors.colPrimary
                opacity: Location.enabled ? 1.0 : 0.45

                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            Rectangle {
                anchors {
                    left: parent.left
                    bottom: parent.bottom
                    margins: 12
                }
                implicitWidth: Math.min(parent.width - 24, statusRow.implicitWidth + 24)
                implicitHeight: statusRow.implicitHeight + 16
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer0

                RowLayout {
                    id: statusRow
                    anchors {
                        fill: parent
                        leftMargin: 12
                        rightMargin: 12
                        topMargin: 8
                        bottomMargin: 8
                    }
                    spacing: 10

                    MaterialSymbol {
                        text: Location.enabled ? "location_on" : "location_off"
                        fill: Location.enabled ? 1 : 0
                        iconSize: Appearance.font.pixelSize.larger
                        color: Location.enabled ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (!Location.enabled)
                                    return Translation.tr("Location services are off")
                                if (Location.activeSource === "geoclue")
                                    return Translation.tr("Active via GeoClue2")
                                if (Location.activeSource === "ip")
                                    return Location.detectedCity.length > 0
                                        ? Location.detectedCity
                                        : Translation.tr("Approximate location active")
                                if (Location.activeSource === "manual")
                                    return Config.options.location.city.length > 0
                                        ? Config.options.location.city
                                        : Translation.tr("Manual coordinates active")
                                if (Location.ipLookupBusy)
                                    return Translation.tr("Detecting location...")
                                return Translation.tr("Waiting for coordinates")
                            }
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer0
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (!Location.enabled)
                                    return Translation.tr("Shell features and portal apps cannot access your location")
                                if (Location.activeSource === "ip")
                                    return Translation.tr("Approximate via IP • %1, %2").arg(Location.latitude.toFixed(4)).arg(Location.longitude.toFixed(4))
                                if (Location.hasCoordinates)
                                    return `${Location.latitude.toFixed(4)}, ${Location.longitude.toFixed(4)}`
                                if (Location.ipLookupBusy)
                                    return Translation.tr("Looking up approximate location...")
                                if (Location.ipLookupError !== "")
                                    return Location.ipLookupError
                                if (Config.options.location.source === "auto" && !Location.geoclueAvailable)
                                    return Translation.tr("GeoClue2 is not available; switch source to Manual or install GeoClue2")
                                return Translation.tr("No coordinates available yet")
                            }
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.features: { "tnum": 1 }
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }

            RippleButtonWithIcon {
                anchors {
                    top: parent.top
                    right: parent.right
                    margins: 10
                }
                implicitHeight: 36
                horizontalPadding: 10
                materialIcon: "refresh"
                mainText: ""
                enabled: !Location.busy && !Location.ipLookupBusy
                onClicked: Location.refresh()

                StyledToolTip {
                    text: Translation.tr("Refresh location status")
                }
            }
        }

        GroupedList {
            ConfigSwitch {
                id: masterLocationSwitch
                objectName: "locationMasterSwitch"
                buttonIcon: "location_on"
                text: Translation.tr("Location services")
                description: Location.gsettingsAvailable
                    ? Translation.tr("Allow shell features and desktop portal apps to access your location")
                    : Translation.tr("Allow shell features to access your location (org.gnome.system.location schema unavailable)")
                checked: Location.enabled
                onCheckedChanged: {
                    if (checked !== Location.enabled)
                        Location.setEnabled(checked)
                }
                Connections {
                    target: Location
                    function onEnabledChanged() {
                        masterLocationSwitch.checked = Location.enabled
                    }
                }
            }

            ConfigComboBox {
                visible: Location.gsettingsAvailable
                enabled: Location.enabled && !Location.busy
                buttonIcon: "my_location"
                text: Translation.tr("Maximum accuracy")
                description: Translation.tr("Caps the location detail provided to portal applications")
                model: [
                    { displayName: Translation.tr("Country"), value: "country" },
                    { displayName: Translation.tr("City"), value: "city" },
                    { displayName: Translation.tr("Neighborhood"), value: "neighborhood" },
                    { displayName: Translation.tr("Street"), value: "street" },
                    { displayName: Translation.tr("Exact"), value: "exact" }
                ]
                currentValue: Location.maxAccuracy
                onSelected: value => {
                    if (value !== Location.maxAccuracy)
                        Location.setAccuracy(value)
                }
            }

            ConfigSelectionArray {
                icon: "explore"
                text: Translation.tr("Location source")
                currentValue: Config.options.location.source
                options: [
                    { displayName: Translation.tr("Automatic"), icon: "gps_fixed", value: "auto" },
                    { displayName: Translation.tr("Manual"), icon: "edit_location_alt", value: "manual" }
                ]
                onSelected: value => {
                    Config.options.location.source = value
                }
            }

            CitySearchPicker {
                objectName: "locationCityPicker"
                visible: Config.options.location.source === "manual"
                title: Translation.tr("Manual city")
                buttonIcon: "travel_explore"
                selectedCity: Config.options.location.city
                hasCoordinates: Config.options.location.hasManualCoordinates
                latitude: Config.options.location.latitude
                longitude: Config.options.location.longitude
                emptyDescription: Translation.tr("Search OpenWeatherMap to set your city and coordinates")
                onCitySelected: (displayName, lat, lon) => {
                    root.coordError = ""
                    Location.setManualLocation(displayName, lat, lon)
                }
                onClearRequested: {
                    root.coordError = ""
                    Config.options.location.city = ""
                    Config.options.location.latitude = 0
                    Config.options.location.longitude = 0
                    Config.options.location.hasManualCoordinates = false
                }
            }

            ColumnLayout {
                visible: Config.options.location.source === "manual"
                Layout.fillWidth: true
                spacing: 6

                ConfigRow {
                    uniform: true
                    ConfigTextArea {
                        id: latField
                        buttonIcon: "north"
                        text: Translation.tr("Latitude")
                        placeholderText: "e.g. 23.8103"
                        fieldWidth: 120
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundFocused: Appearance.colors.colLayer2
                        colBorder: root.coordError !== "" ? Appearance.colors.colError : Appearance.colors.colOutlineVariant
                        value: Config.options.location.hasManualCoordinates ? String(Config.options.location.latitude) : ""
                        onValueChanged: root.coordError = ""
                    }
                    ConfigTextArea {
                        id: lonField
                        buttonIcon: "east"
                        text: Translation.tr("Longitude")
                        placeholderText: "e.g. 90.4125"
                        fieldWidth: 120
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundFocused: Appearance.colors.colLayer2
                        colBorder: root.coordError !== "" ? Appearance.colors.colError : Appearance.colors.colOutlineVariant
                        value: Config.options.location.hasManualCoordinates ? String(Config.options.location.longitude) : ""
                        onValueChanged: root.coordError = ""
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        text: root.coordError !== ""
                            ? root.coordError
                            : Translation.tr("Enter decimal coordinates (-90..90, -180..180) and apply")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.coordError !== "" ? Appearance.colors.colError : Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                    }

                    DialogButton {
                        buttonText: Translation.tr("Apply coordinates")
                        onClicked: root.applyManualCoordinates()
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Shell features")

            GroupedList {
                ConfigSwitch {
                    buttonIcon: "partly_cloudy_day"
                    text: Translation.tr("Weather")
                    description: Location.enabled
                        ? Translation.tr("Use Location Services for weather updates")
                        : Translation.tr("Disabled while Location Services are off; Weather uses its selected city")
                    enabled: Location.enabled
                    checked: Config.options.bar.weather.enableGPS
                    onCheckedChanged: {
                        Config.options.bar.weather.enableGPS = checked
                    }
                }

                ConfigSwitch {
                    buttonIcon: "nightlight"
                    text: Translation.tr("Night Light solar schedule")
                    description: {
                        if (!Location.enabled)
                            return Translation.tr("Disabled while Location Services are off")
                        if (!Location.hasCoordinates)
                            return Translation.tr("Requires active coordinates to calculate sunrise and sunset")
                        return Translation.tr("Use your coordinates for automatic Night Light sunrise and sunset")
                    }
                    enabled: Location.enabled
                    checked: Config.options.light.night.useLocation
                    onCheckedChanged: {
                        Config.options.light.night.useLocation = checked
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Application permissions")

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Per-application decisions stored by the XDG desktop portal")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                wrapMode: Text.Wrap
            }

            MaterialLoadingIndicator {
                visible: !portalLoadingDelay.running && Location.busy
                Layout.alignment: Qt.AlignHCenter
                implicitSize: 32
            }
            Timer { id: portalLoadingDelay; interval: 200; running: Location.busy }

            StyledText {
                visible: Location.lastError !== "" || (!Location.portalAvailable && Location.portalError !== "")
                Layout.fillWidth: true
                text: Location.lastError !== "" ? Location.lastError : Location.portalError
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colError
                wrapMode: Text.Wrap
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(68, portalAppsCol.implicitHeight + 20)
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                ColumnLayout {
                    id: portalAppsCol
                    anchors {
                        fill: parent
                        margins: 10
                    }
                    spacing: 6

                    StyledText {
                        visible: Location.appPermissions.length === 0
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.topMargin: 12
                        Layout.bottomMargin: 12
                        text: {
                            if (!Location.ready)
                                return Translation.tr("Loading...")
                            if (!Location.portalAvailable)
                                return Translation.tr("Portal permission store is unavailable")
                            return Translation.tr("No applications have stored location permissions yet")
                        }
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                    }

                    Repeater {
                        model: Location.appPermissions
                        delegate: RowLayout {
                            id: appRow
                            required property var modelData
                            readonly property bool allowed: modelData.permission === "allow"
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 10

                            IconImage {
                                Layout.alignment: Qt.AlignVCenter
                                implicitSize: 28
                                source: Quickshell.iconPath(AppService.guessIcon(appRow.modelData.appId), "application-x-executable")
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.appDisplayName(appRow.modelData.appId)
                                    color: Appearance.colors.colOnSecondaryContainer
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: appRow.modelData.appId
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                }
                            }

                            StyledSwitch {
                                id: appPermissionSwitch
                                checked: appRow.allowed
                                enabled: !Location.busy && Location.portalAvailable
                                onClicked: Location.setAppPermission(appRow.modelData.appId, checked ? "allow" : "deny")
                                Connections {
                                    target: Location
                                    function onAppPermissionsChanged() {
                                        appPermissionSwitch.checked = appRow.allowed
                                    }
                                }
                            }

                            RippleButtonWithIcon {
                                materialIcon: "delete_outline"
                                mainText: ""
                                implicitHeight: 34
                                horizontalPadding: 8
                                enabled: !Location.busy && Location.portalAvailable
                                onClicked: Location.setAppPermission(appRow.modelData.appId, "unset")
                                StyledToolTip {
                                    text: Translation.tr("Remove stored permission")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
