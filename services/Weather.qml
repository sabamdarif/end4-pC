pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick

import qs.modules.common

Singleton {
    id: root

    // 10 minute default
    readonly property int fetchInterval: Config.options.bar.weather.fetchInterval * 60 * 1000
    readonly property string city: Config.options.bar.weather.city
    readonly property bool useUSCS: Config.options.bar.weather.useUSCS
    readonly property bool gpsActive: Location.enabled && Config.options.bar.weather.enableGPS

    readonly property var location: ({
        valid: Location.enabled && Location.hasCoordinates,
        lat: Location.latitude,
        lon: Location.longitude
    })

    property var citySearchResults: []
    property bool citySearchBusy: false
    property string citySearchError: ""
    property string _pendingCityQuery: ""

    onUseUSCSChanged: root.getData()
    onCityChanged: root.getData()
    onGpsActiveChanged: root.getData()

    Connections {
        target: Location
        function onEnabledChanged() { root.getData() }
        function onHasCoordinatesChanged() { root.getData() }
        function onLatitudeChanged() { if (root.gpsActive) root.getData() }
        function onLongitudeChanged() { if (root.gpsActive) root.getData() }
    }

    Connections {
        target: Config.options.bar.weather
        function onHasCityCoordinatesChanged() { root.getData() }
        function onLatitudeChanged() { if (!root.gpsActive) root.getData() }
        function onLongitudeChanged() { if (!root.gpsActive) root.getData() }
    }

    Connections {
        target: Config.options.location
        function onHasManualCoordinatesChanged() { root.getData() }
        function onLatitudeChanged() { root.getData() }
        function onLongitudeChanged() { root.getData() }
        function onCityChanged() { root.getData() }
    }

    property var data: ({
        uv: 0,
        humidity: 0,
        sunrise: 0,
        sunset: 0,
        windDir: 0,
        wCode: 0,
        city: "",
        wind: "",
        precip: "",
        visib: "",
        press: "",
        temp: "",
        tempFeelsLike: "",
        lastRefresh: ""
    })

    function apiKey() {
        const defaultApiKey = "8b05d62206f459e1d298cbe5844d7d87"
        return KeyringStorage.keyringData?.apiKeys?.openweather || defaultApiKey
    }

    function selectManualCity(displayName, lat, lon) {
        const parsedLat = Number(lat)
        const parsedLon = Number(lon)
        if (!isFinite(parsedLat) || !isFinite(parsedLon)) return false
        Config.options.bar.weather.city = String(displayName ?? "").trim()
        Config.options.bar.weather.latitude = parsedLat
        Config.options.bar.weather.longitude = parsedLon
        Config.options.bar.weather.hasCityCoordinates = true
        return true
    }

    function clearManualCity() {
        Config.options.bar.weather.city = ""
        Config.options.bar.weather.latitude = 0
        Config.options.bar.weather.longitude = 0
        Config.options.bar.weather.hasCityCoordinates = false
    }

    function parseGeocodingResults(rawText) {
        const parsed = JSON.parse(rawText)
        if (!Array.isArray(parsed)) {
            const msg = parsed?.message || Translation.tr("Unexpected OpenWeatherMap response")
            throw new Error(msg)
        }
        const seen = new Set()
        const results = []
        for (const item of parsed) {
            const name = String(item?.name ?? "").trim()
            const state = String(item?.state ?? "").trim()
            const country = String(item?.country ?? "").trim()
            const lat = Number(item?.lat)
            const lon = Number(item?.lon)
            if (!name || !isFinite(lat) || !isFinite(lon)) continue
            const parts = [name]
            if (state && state !== name) parts.push(state)
            if (country) parts.push(country)
            const displayName = parts.join(", ")
            const dedupeKey = `${displayName}|${lat.toFixed(2)}|${lon.toFixed(2)}`
            if (seen.has(dedupeKey)) continue
            seen.add(dedupeKey)
            results.push({
                name: name,
                state: state,
                country: country,
                displayName: displayName,
                lat: lat,
                lon: lon
            })
        }
        return results
    }

    function searchCities(query) {
        const trimmed = String(query ?? "").trim()
        root._pendingCityQuery = trimmed
        if (trimmed.length < 2) {
            citySearcher.running = false
            root.citySearchBusy = false
            root.citySearchError = ""
            root.citySearchResults = []
            return
        }
        const key = root.apiKey()
        if (!key) {
            root.citySearchBusy = false
            root.citySearchError = Translation.tr("Missing OpenWeather API key")
            root.citySearchResults = []
            return
        }
        const url = `https://api.openweathermap.org/geo/1.0/direct?q=${encodeURIComponent(trimmed)}&limit=8&appid=${encodeURIComponent(key)}`
        citySearcher.running = false
        citySearcher.command = ["curl", "-sS", "--max-time", "10", url]
        root.citySearchError = ""
        root.citySearchBusy = true
        citySearcher.running = true
    }

    function clearCitySearch() {
        root._pendingCityQuery = ""
        citySearcher.running = false
        root.citySearchBusy = false
        root.citySearchError = ""
        root.citySearchResults = []
    }

    function refineData(data) {
        let temp = {}
        const rainMm = data?.rain?.["1h"] || data?.rain?.["3h"] || 0
        const snowMm = data?.snow?.["1h"] || data?.snow?.["3h"] || 0

        temp.description = data?.weather?.[0]?.description || ""
        temp.cr = data?.clouds?.all !== undefined
            ? Math.round(data.clouds.all * 0.8) + "%"
            : "0%"
        temp.humidity = (data?.main?.humidity || 0) + "%"

        const fmt = (unix) => new Date(unix * 1000).toLocaleTimeString("en-US", {
            hour: "numeric",
            minute: "2-digit",
            second: "2-digit",
            hour12: true
        })

        temp.sunrise = data?.sys?.sunrise ? fmt(data.sys.sunrise) : "0"
        temp.sunset  = data?.sys?.sunset  ? fmt(data.sys.sunset)  : "0"

        temp.windDir = data?.wind?.deg || 0
        temp.wCode = data?.weather?.[0]?.id || 0
        temp.city = data?.name || "City"

        if (root.useUSCS) {
            temp.wind = (data?.wind?.speed || 0) + " mph"
            temp.precip = ((rainMm + snowMm) * 0.0394).toFixed(2) + " in"
            temp.visib = ((data?.visibility || 0) / 1609).toFixed(1) + " mi"
            temp.press = (data?.main?.pressure || 0) + " hPa"
            temp.temp = Math.round(data?.main?.temp || 0) + "°F"
            temp.tempFeelsLike = Math.round(data?.main?.feels_like || 0) + "°F"
        } else {
            temp.wind = (data?.wind?.speed || 0) + " m/s"
            temp.precip = (rainMm + snowMm).toFixed(1) + " mm"
            temp.visib = ((data?.visibility || 0) / 1000).toFixed(1) + " km"
            temp.press = (data?.main?.pressure || 0) + " hPa"
            let roundedTemp = Math.round(data?.main?.temp || 0)
            let roundedFeels = Math.round(data?.main?.feels_like || 0)

            temp.temp = roundedTemp + "°C"
            temp.tempFeelsLike = roundedFeels + "°C"
        }

        temp.lastRefresh = DateTime.time + " • " + DateTime.date

        root.data = temp
    }

    function getData() {
        const key = root.apiKey()
        if (!key || key === "") {
            console.error("[WeatherService] Missing OpenWeather API key.")
            return
        }

        const units = root.useUSCS ? "imperial" : "metric"
        let url = "https://api.openweathermap.org/data/2.5/weather?"

        if (root.gpsActive && Location.hasCoordinates) {
            url += `lat=${Location.latitude}&lon=${Location.longitude}`
        } else if (Config.options.location.hasManualCoordinates) {
            url += `lat=${Config.options.location.latitude}&lon=${Config.options.location.longitude}`
        } else if (Config.options.bar.weather.hasCityCoordinates) {
            url += `lat=${Config.options.bar.weather.latitude}&lon=${Config.options.bar.weather.longitude}`
        } else if (Config.options.location.city.trim().length > 0) {
            url += `q=${encodeURIComponent(Config.options.location.city.trim())}`
        } else if (root.city.trim().length > 0) {
            url += `q=${encodeURIComponent(root.city.trim())}`
        } else {
            return
        }

        url += `&units=${units}&appid=${encodeURIComponent(key)}`

        fetcher.running = false
        fetcher.command = ["curl", "-sS", "--max-time", "15", url]
        fetcher.running = true
    }

    Process {
        id: fetcher
        command: ["curl", "-sS", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.length === 0)
                    return

                try {
                    const parsedData = JSON.parse(text)

                    if (parsedData.cod && parsedData.cod !== 200) {
                        console.error("[WeatherService] API error:", parsedData.message)
                        return
                    }

                    root.refineData(parsedData)
                } catch (e) {
                    console.error("[WeatherService] JSON parse error:", e.message)
                }
            }
        }
    }

    Process {
        id: citySearcher
        command: ["curl", "-sS", ""]
        property string stderrText: ""
        stdout: StdioCollector {
            onStreamFinished: {
                root.citySearchBusy = false
                if (text.length === 0) {
                    root.citySearchError = Translation.tr("Could not reach OpenWeatherMap")
                    root.citySearchResults = []
                    return
                }
                try {
                    root.citySearchResults = root.parseGeocodingResults(text)
                    root.citySearchError = ""
                } catch (e) {
                    root.citySearchError = e.message || Translation.tr("Could not parse OpenWeatherMap results")
                    root.citySearchResults = []
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                citySearcher.stderrText = text.trim()
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.citySearchBusy = false
                root.citySearchResults = []
                root.citySearchError = citySearcher.stderrText || Translation.tr("City search failed")
            }
        }
    }

    Timer {
        running: true
        repeat: true
        interval: root.fetchInterval
        triggeredOnStart: true
        onTriggered: root.getData()
    }
}
