import QtQuick
import Quickshell
import Quickshell.Io

Item {
    // Properti ini di-inject oleh shell
    property var manifest
    property var barWidgetRegistry

    // State
    property var weatherData: null
    property string currentTemp: "--°C"
    property string currentCondition: "Memuat..."

    // Proses untuk mengambil data dari API BMKG
    Process {
        id: fetchProcess
        command: ["curl", "-s", `https://api.bmkg.go.id/publik/prakiraan-cuaca?adm4=${manifest.barWidget.defaults.adm4}`]
        running: false

        stdout: SplitParser {
            onRead: {
                try {
                    var data = JSON.parse(data);
                    weatherData = data;
                    // Logika parsing data JSON BMKG untuk mendapatkan suhu & kondisi
                    // Contoh: currentTemp = data.data[0].cuaca[0].t + "°C";
                } catch (e) {
                    console.error("Gagal mem-parsing data BMKG:", e);
                    currentCondition = "Error";
                }
            }
        }
    }

    // Tampilan di bar
    Text {
        text: `${currentTemp} | ${currentCondition}`
        color: "white" // Sesuaikan dengan tema Omarchy
    }

    // Timer untuk refresh data secara berkala
    Timer {
        interval: 600000 // 10 menit
        running: true
        repeat: true
        onTriggered: fetchProcess.running = true
    }

    Component.onCompleted: fetchProcess.running = true
}