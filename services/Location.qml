pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import QtPositioning
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    readonly property bool enabled: Config.options?.location?.enable ?? false
    readonly property string source: Config.options?.location?.source ?? "auto"

    property bool gsettingsAvailable: false
    property bool systemEnabled: false
    property string maxAccuracy: "exact"
    property bool geoclueAvailable: false
    property bool portalAvailable: false
    property string portalError: ""
    property var appPermissions: []

    property bool ready: false
    property bool busy: false
    property string lastError: ""

    property bool geoclueValid: false
    property real geoclueLat: 0
    property real geoclueLon: 0

    property bool ipValid: false
    property real ipLat: 0
    property real ipLon: 0
    property string ipCity: ""
    property bool ipLookupBusy: false
    property string ipLookupError: ""
    property int _ipProviderIndex: 0

    property int nextRequest: 0
    property int pendingRequest: 0
    property bool _syncingFromSystem: false
    property bool _initialSyncPending: true

    readonly property bool manualActive: root.enabled
        && root.source === "manual"
        && (Config.options?.location?.hasManualCoordinates ?? false)
        && isFinite(Config.options?.location?.latitude)
        && isFinite(Config.options?.location?.longitude)

    readonly property bool geoclueFixActive: root.enabled
        && root.source === "auto"
        && root.geoclueValid

    readonly property bool ipFixActive: root.enabled
        && root.source === "auto"
        && !root.geoclueValid
        && root.ipValid

    readonly property bool hasCoordinates: root.manualActive || root.geoclueFixActive || root.ipFixActive
    readonly property real latitude: {
        if (root.manualActive) return Config.options?.location?.latitude ?? 0
        if (root.geoclueFixActive) return root.geoclueLat
        if (root.ipFixActive) return root.ipLat
        return 0
    }
    readonly property real longitude: {
        if (root.manualActive) return Config.options?.location?.longitude ?? 0
        if (root.geoclueFixActive) return root.geoclueLon
        if (root.ipFixActive) return root.ipLon
        return 0
    }
    readonly property string detectedCity: {
        if (root.manualActive) return Config.options?.location?.city ?? ""
        if (root.ipFixActive) return root.ipCity
        return ""
    }

    readonly property string activeSource: {
        if (!root.enabled) return "disabled"
        if (root.manualActive) return "manual"
        if (root.geoclueFixActive) return "geoclue"
        if (root.ipFixActive) return "ip"
        return "unavailable"
    }

    function load() {
        start()
        syncPositionSource()
    }

    function start() {
        if (!worker.running) {
            lastError = ""
            busy = true
            worker.running = true
        }
    }

    function send(command, extra) {
        if (!worker.running) {
            start()
            return
        }
        pendingRequest = ++nextRequest
        busy = true
        lastError = ""
        worker.write(JSON.stringify(Object.assign({ command: command, request: pendingRequest }, extra ?? {})) + "\n")
    }

    function refresh() {
        if (!ready)
            start()
        else
            send("refresh")
        if (root.enabled && root.source === "auto")
            detectAutoLocation(true)
    }

    function setEnabled(value) {
        const next = Boolean(value)
        if (Config.ready && Config.options.location.enable !== next)
            Config.options.location.enable = next
        if (gsettingsAvailable && systemEnabled !== next)
            send("set_system_enabled", { enabled: next })
        syncPositionSource()
    }

    function setAccuracy(level) {
        if (!gsettingsAvailable) return
        send("set_accuracy", { accuracy: level })
    }

    function setAppPermission(appId, permission) {
        send("set_app_permission", { appId: appId, permission: permission })
    }

    function setManualLocation(cityName, lat, lon) {
        const parsedLat = Number(lat)
        const parsedLon = Number(lon)
        if (!isFinite(parsedLat) || parsedLat < -90 || parsedLat > 90) return false
        if (!isFinite(parsedLon) || parsedLon < -180 || parsedLon > 180) return false
        Config.options.location.source = "manual"
        Config.options.location.city = String(cityName ?? "").trim()
        Config.options.location.latitude = parsedLat
        Config.options.location.longitude = parsedLon
        Config.options.location.hasManualCoordinates = true
        return true
    }

    function parseIpResponse(rawText) {
        const data = JSON.parse(rawText)
        if (data.success === false || data.status === "fail") {
            throw new Error(data.message || Translation.tr("IP location lookup failed"))
        }
        const lat = Number(data.latitude ?? data.lat)
        const lon = Number(data.longitude ?? data.lon)
        if (!isFinite(lat) || !isFinite(lon)) {
            throw new Error(Translation.tr("Invalid IP location response"))
        }
        const city = String(data.city ?? "").trim()
        const region = String(data.region ?? data.regionName ?? "").trim()
        const country = String(data.country_code ?? data.countryCode ?? data.country ?? "").trim()
        const parts = []
        if (city) parts.push(city)
        if (region && region !== city) parts.push(region)
        if (country) parts.push(country)
        return {
            lat: lat,
            lon: lon,
            city: parts.join(", ")
        }
    }

    function startIpLookup() {
        if (!Config.ready || !root.enabled || root.source !== "auto" || root.geoclueValid)
            return
        root._ipProviderIndex = 0
        root.ipLookupError = ""
        root.ipLookupBusy = true
        runIpProvider(0)
    }

    function runIpProvider(index) {
        const urls = [
            "https://ipwho.is/",
            "http://ip-api.com/json/?fields=status,message,country,countryCode,regionName,city,lat,lon"
        ]
        if (index >= urls.length) {
            root.ipLookupBusy = false
            root.ipLookupError = Translation.tr("Could not determine approximate location")
            return
        }
        root._ipProviderIndex = index
        ipGeoFetcher.running = false
        ipGeoFetcher.command = ["curl", "-sS", "--max-time", "8", urls[index]]
        ipGeoFetcher.running = true
    }

    function clearAutoFixes() {
        ipFallbackTimer.stop()
        ipGeoFetcher.running = false
        root.ipLookupBusy = false
        root.ipLookupError = ""
        root.geoclueValid = false
        root.geoclueLat = 0
        root.geoclueLon = 0
        root.ipValid = false
        root.ipLat = 0
        root.ipLon = 0
        root.ipCity = ""
    }

    function detectAutoLocation(forceRefresh) {
        if (!Config.ready || !root.enabled || root.source !== "auto")
            return
        if (root.geoclueAvailable) {
            if (!positionSource.active)
                positionSource.start()
            if (forceRefresh)
                positionSource.update()
        }
        if (!root.geoclueValid && (forceRefresh || !root.ipValid)) {
            if (!root.geoclueAvailable) {
                ipFallbackTimer.stop()
                startIpLookup()
            } else {
                ipFallbackTimer.restart()
            }
        }
    }

    function syncPositionSource() {
        if (!Config.ready || !root.enabled || root.source !== "auto") {
            if (positionSource.active)
                positionSource.stop()
            clearAutoFixes()
            return
        }
        if (!root.geoclueAvailable && positionSource.active)
            positionSource.stop()
        detectAutoLocation(false)
    }

    function applyState(state) {
        if (!state) return
        const prevSystemEnabled = root.systemEnabled
        root.gsettingsAvailable = Boolean(state.gsettingsAvailable)
        root.systemEnabled = Boolean(state.systemEnabled)
        root.maxAccuracy = state.maxAccuracy ?? "exact"
        root.geoclueAvailable = Boolean(state.geoclueAvailable)
        root.portalAvailable = Boolean(state.portalAvailable)
        root.portalError = state.portalError ?? ""
        root.appPermissions = Array.isArray(state.apps) ? state.apps : []
        root.ready = true

        if (Config.ready && root.gsettingsAvailable) {
            if (root._initialSyncPending) {
                root._initialSyncPending = false
                if (Config.options.location.enable !== root.systemEnabled)
                    send("set_system_enabled", { enabled: Config.options.location.enable })
            } else if (prevSystemEnabled !== root.systemEnabled && Config.options.location.enable !== root.systemEnabled) {
                root._syncingFromSystem = true
                Config.options.location.enable = root.systemEnabled
                root._syncingFromSystem = false
            }
        }
        syncPositionSource()
    }

    function receive(line) {
        try {
            const response = JSON.parse(line)
            if (response.state)
                applyState(response.state)
            if (response.error)
                root.lastError = response.error
            if (!pendingRequest || response.request === pendingRequest) {
                busy = false
                pendingRequest = 0
            }
        } catch (error) {
            lastError = Translation.tr("Invalid response from the location helper")
            busy = false
            pendingRequest = 0
        }
    }

    onEnabledChanged: {
        if (Config.ready && !root._syncingFromSystem && root.gsettingsAvailable && root.ready && root.systemEnabled !== root.enabled)
            send("set_system_enabled", { enabled: root.enabled })
        syncPositionSource()
    }

    onSourceChanged: syncPositionSource()

    Connections {
        target: Config
        function onReadyChanged() {
            if (!Config.ready) return
            if (root.ready && root._initialSyncPending && root.gsettingsAvailable) {
                root._initialSyncPending = false
                if (Config.options.location.enable !== root.systemEnabled)
                    send("set_system_enabled", { enabled: Config.options.location.enable })
            }
            root.syncPositionSource()
        }
    }

    Process {
        id: worker
        command: ["python3", FileUtils.trimFileProtocol(Qt.resolvedUrl("../scripts/privacy/location.py"))]
        stdinEnabled: true
        stdout: SplitParser { onRead: data => root.receive(data) }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim()) root.lastError = text.trim()
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.busy = false
            root.ready = false
            root.pendingRequest = 0
            if (exitCode !== 0 && !root.lastError)
                root.lastError = Translation.tr("The location helper stopped unexpectedly")
        }
    }

    Process {
        id: ipGeoFetcher
        command: ["curl", "-sS", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.enabled || root.source !== "auto") {
                    root.ipLookupBusy = false
                    return
                }
                if (text.trim().length === 0) {
                    root.runIpProvider(root._ipProviderIndex + 1)
                    return
                }
                try {
                    const parsed = root.parseIpResponse(text)
                    root.ipLat = parsed.lat
                    root.ipLon = parsed.lon
                    root.ipCity = parsed.city
                    root.ipValid = true
                    root.ipLookupError = ""
                    root.ipLookupBusy = false
                } catch (e) {
                    root.runIpProvider(root._ipProviderIndex + 1)
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 && root.ipLookupBusy && root.enabled && root.source === "auto") {
                root.runIpProvider(root._ipProviderIndex + 1)
            }
        }
    }

    Timer {
        id: ipFallbackTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (root.enabled && root.source === "auto" && !root.geoclueValid)
                root.startIpLookup()
        }
    }

    Timer {
        interval: 15000
        running: root.busy
        onTriggered: {
            root.busy = false
            root.pendingRequest = 0
            root.lastError = Translation.tr("The location helper did not respond")
        }
    }

    PositionSource {
        id: positionSource
        updateInterval: (Config.options?.bar?.weather?.fetchInterval ?? 10) * 60 * 1000

        onPositionChanged: {
            if (position.latitudeValid && position.longitudeValid) {
                ipFallbackTimer.stop()
                root.geoclueLat = position.coordinate.latitude
                root.geoclueLon = position.coordinate.longitude
                root.geoclueValid = true
                root.ipLookupBusy = false
            } else {
                root.geoclueValid = false
            }
        }

        onValidityChanged: {
            if (!positionSource.valid) {
                if (positionSource.active)
                    positionSource.stop()
                root.geoclueValid = false
                if (root.enabled && root.source === "auto" && !root.ipValid && !root.ipLookupBusy)
                    root.startIpLookup()
            }
        }
    }
}
