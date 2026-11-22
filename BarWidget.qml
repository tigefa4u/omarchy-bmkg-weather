import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui

BarWidget {
    id: root
    moduleName: "bmkg.weather"

    property string currentTemp: "--°C"
    property string currentCondition: "Memuat..."

    readonly property bool opened: false

    function open() {}
    function close() {}
    function toggle() {}

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    onBarChanged: fetchProcess.running = true

    Process {
        id: fetchProcess
        command: ["curl", "-s", `https://api.bmkg.go.id/publik/prakiraan-cuaca?adm4=${manifest.barWidget.defaults.adm4}`]
        running: false

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "")
                    console.warn("curl:", text.trim());
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var data = JSON.parse(text);
                    if (data && data.data && data.data.length > 0) {
                        var cuaca = data.data[0].cuaca[0][0];
                        root.currentTemp = cuaca.t + "°C";
                        root.currentCondition = cuaca.weather_desc;
                    } else {
                        root.currentCondition = "No data";
                    }
                } catch (e) {
                    console.error("Gagal mem-parsing data BMKG:", e);
                    root.currentCondition = "Error";
                }
            }
        }
    }

    WidgetButton {
        id: button

        anchors.fill: parent
        bar: root.bar

        text: root.currentTemp + " | " + root.currentCondition

        tooltipText: root.currentCondition

        onPressed: function(buttonCode) {
            fetchProcess.running = true
        }
    }

    Timer {
        interval: 600000
        running: true
        repeat: true
        onTriggered: fetchProcess.running = true
    }

    Component.onCompleted: fetchProcess.running = true
}
