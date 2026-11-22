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

    // data[].cuaca is a list of daily buckets; the first bucket's first entry
    // is the current/nearest forecast.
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
            var cuaca = first && first.length > 0 ? first[0][0] : null
            if (cuaca) {
                root.displayText = cuaca.t + "°C " + cuaca.weather_desc
                retryCount = 0
            } else {
                root.displayText = "No data"
            }
        } catch (e) {
            root.displayText = "Error"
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