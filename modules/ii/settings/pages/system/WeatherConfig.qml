pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    bottomContentPadding: 15

    ContentSection {
        icon: "weather_mix"
        shape: MaterialShape.Shape.Pill
        title: Translation.tr("Weather")

        GroupedList {
            ConfigSwitch {
                buttonIcon: "assistant_navigation"
                text: Translation.tr("Use Location Services")
                description: {
                    if (Config.options.bar.weather.enableGPS && Location.enabled && Location.hasCoordinates) {
                        const sourceLabel = Location.activeSource === "manual"
                            ? Translation.tr("manual")
                            : (Location.activeSource === "ip" ? Translation.tr("IP") : "GeoClue2")
                        return Translation.tr("Using active coordinates from Location (%1)").arg(sourceLabel)
                    }
                    if (Config.options.bar.weather.enableGPS && Location.enabled)
                        return Translation.tr("Waiting for coordinates from Location Services")
                    if (Config.options.location.hasManualCoordinates) {
                        const label = Config.options.location.city.trim() || `${Config.options.location.latitude.toFixed(2)}, ${Config.options.location.longitude.toFixed(2)}`
                        return Translation.tr("Using manual location: %1").arg(label)
                    }
                    if (Config.options.bar.weather.city.trim().length > 0)
                        return Translation.tr("Using configured city: %1").arg(Config.options.bar.weather.city.trim())
                    return Translation.tr("Enable Location Services or set a manual city in Location settings")
                }
                checked: Config.options.bar.weather.enableGPS
                onCheckedChanged: {
                    Config.options.bar.weather.enableGPS = checked
                }
            }

            RowLayout {
                visible: !Location.enabled
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 10

                MaterialSymbol {
                    text: "location_off"
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Location Services are off. Enable Location or set a manual city in Privacy and Security -> Location.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }

                RippleButtonWithIcon {
                    materialIcon: "location_on"
                    mainText: Translation.tr("Location settings")
                    onClicked: GlobalStates.openSettingsAt("location")
                }
            }

            ConfigSwitch {
                buttonIcon: "thermometer"
                text: Translation.tr("Fahrenheit unit")
                checked: Config.options.bar.weather.useUSCS
                onCheckedChanged: {
                    Config.options.bar.weather.useUSCS = checked
                }
            }

            ConfigSpinBox {
                icon: "av_timer"
                text: Translation.tr("Polling interval (m)")
                value: Config.options.bar.weather.fetchInterval
                from: 5
                to: 50
                stepSize: 5
                onValueModified: {
                    Config.options.bar.weather.fetchInterval = value
                }
            }
        }
    }
}
