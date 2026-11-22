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

    property string displayText: "--°C"
    property int retryCount: 0

    readonly property bool opened: true

    function open() {
        controller.show()
        if (!fetchProc.running) fetchProc.running = true
    }

    function close() {
        controller.hide()
    }

    Component.onCompleted: {
        if (!fetchProc.running) fetchProc.running = true
    }

    Timer {
        id: retryTimer
        interval: 2500
        onTriggered: {
            if (!fetchProc.running) fetchProc.running = true
        }
    }

    Process {
        id: fetchProc
        property string outText: ""
        command: ["curl", "-fsS", "--max-time", "10",
            "https://api.bmkg.go.id/publik/prakiraan-cuaca"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                fetchProc.outText = text
                root.parseWeather()
            }
        }
        onExited: function(code) {
            if (code !== 0 && !fetchProc.outText) {
                root.scheduleRetry()
            }
        }
    }

    function parseWeather() {
        var raw = fetchProc.outText.trim()
        if (!raw) return
        try {
            var data = JSON.parse(raw)
            if (data && data.data && data.data.length > 0) {
                var cuaca = data.data[0].cuaca[0][0]
                root.displayText = cuaca.t + "°C " + cuaca.weather_desc
                if (hostWidget) hostWidget.displayText = root.displayText
                retryCount = 0
            } else {
                root.displayText = "No data"
                if (hostWidget) hostWidget.displayText = root.displayText
            }
        } catch (e) {
            root.displayText = "Error"
            if (hostWidget) hostWidget.displayText = root.displayText
        }
    }

    function scheduleRetry() {
        if (retryCount >= 3) return
        retryCount++
        retryTimer.start()
    }

    ListView {
        anchors.fill: parent
        model: ListModel {
            ListElement { name: "Data BMKG"; text: "BMKG Weather Data" }
        }
        delegate: Item {
            width: ListView.view.width
            height: 48
            Text {
                anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                text: model.text
                font.pixelSize: 14
            }
        }
    }
}
