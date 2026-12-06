import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

Panel {
    id: root
    moduleName: "bmkg.weather"

    property var anchorItem: null
    property var hostWidget: null

    // ADM4 from the manifest defaults, overridable per-widget via the
    // settings entry the bar injects (shell.json layout entry).
    readonly property string adm4: setting("adm4", "33.07.04.2006")

    readonly property string url: "https://api.bmkg.go.id/publik/prakiraan-cuaca?adm4=" + encodeURIComponent(adm4)

    // `opened` comes from Ui/Panel (panelController.open) — redeclaring it here
    // would shadow it and make the widget's toggle only ever close.

    property string displayText: "--°C"
    property string location: ""
    property string forecastTime: ""
    property string humidity: ""
    property int retryCount: 0

    function open() {
        controller.show()
        if (!fetchProc.running) fetchProc.running = true
    }

    function close() {
        controller.hide()
    }

    function refresh() {
        if (!fetchProc.running) fetchProc.running = true
    }

    Component.onCompleted: refresh()

    Timer {
        id: retryTimer
        interval: 2500
        onTriggered: refresh()
    }

    Timer {
        interval: 10 * 60 * 1000
        running: true
        repeat: true
        onTriggered: refresh()
    }

    Process {
        id: fetchProc
        property string outText: ""
        command: ["curl", "-fsS", "--max-time", "10", root.url]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                fetchProc.outText = String(text || "")
                root.parseWeather()
            }
        }
        onExited: function(code) {
            if (code !== 0 && !fetchProc.outText) root.scheduleRetry()
        }
    }
    // Pick the forecast slot nearest "now": the latest entry whose
    // local_datetime is not in the future, or the first future entry when the
    // feed starts ahead of us. Taking first[0][0] blindly would show a stale
    // midnight forecast all day whenever the API does not trim past slots.
    function pickCurrentSlot(entries) {
        if (!entries || entries.length === 0) return null
        var now = new Date()
        var pad = function(n) { return (n < 10 ? "0" : "") + n }
        var nowKey = now.getFullYear() + "-" + pad(now.getMonth() + 1) + "-" + pad(now.getDate()) +
                     " " + pad(now.getHours()) + ":" + pad(now.getMinutes()) + ":00"
        var best = null
        for (var i = 0; i < entries.length; i++) {
            var slot = entries[i]
            if (!slot || !slot.local_datetime) continue
            if (slot.local_datetime <= nowKey) best = slot
            else if (best === null) return slot
            else break
        }
        return best || entries[0]
    }

    // data[].cuaca is a list of daily buckets of 3-hourly forecast slots.
    function parseWeather() {
        var raw = fetchProc.outText.trim()
        if (!raw) return
        try {
            var data = JSON.parse(raw)
            var lokasi = data && data.data && data.data.length > 0 ? data.data[0].lokasi : null
            if (lokasi) {
                var place = [lokasi.desa, lokasi.kecamatan, lokasi.kotkab].filter(function(s) { return s }).join(", ")
                root.location = place || "BMKG"
            }
            var first = data && data.data && data.data.length > 0 ? data.data[0].cuaca : null
            // cuaca is an array of day buckets, each an array of 3-hourly
            // slots — flatten before picking the current one.
            var slots = first ? Array.prototype.concat.apply([], first) : null
            var slot = pickCurrentSlot(slots)
            if (slot && slot.t !== undefined) {
                root.displayText = slot.t + "°C " + (slot.weather_desc || "")
                root.forecastTime = slot.local_datetime || ""
                root.humidity = slot.humidity !== undefined ? slot.humidity + "%" : ""
                retryCount = 0
            } else {
                root.displayText = "Data tidak tersedia"
                root.forecastTime = ""
                root.humidity = ""
                scheduleRetry()
            }
        } catch (e) {
            root.displayText = "Error"
            root.forecastTime = ""
            root.humidity = ""
            scheduleRetry()
        }
    }

    function scheduleRetry() {
        if (retryCount >= 3) return
        retryCount++
        retryTimer.start()
    }

    // Rows are a bound array, not a ListModel: ListElement properties must be
    // constants, so the weather text could never update.
    ListView {
        anchors.fill: parent
        model: [
            { name: "Suhu", text: root.displayText },
            { name: "Waktu", text: root.forecastTime || "--" },
            { name: "Kelembapan", text: root.humidity || "--" },
            { name: "Lokasi", text: root.location || "--" },
            { name: "Wilayah", text: root.adm4 }
        ]
        delegate: Item {
            width: ListView.view.width
            height: 48
            Text {
                anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                text: model.text ? model.text : ""
                font.pixelSize: 14
            }
        }
    }
}