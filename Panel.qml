import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
    id: root
    moduleName: "bmkg.weather"
    ipcTarget: "bmkg.weather"

    property var anchorItem: null
    property var hostWidget: null

    // The bar identifies a panel by the widget mounted in its slot, not by
    // this nested panel; pass the widget through so popout switching and the
    // open-panel dot track the right item.
    readonly property var barIdentity: hostWidget || root

    // ADM4 from the manifest defaults, overridable per-widget through the
    // shell.json entry the bar injects as `settings`.
    readonly property string adm4: setting("adm4", "33.07.04.2006")
    // api.bmkg.go.id/publik/prakiraan-cuaca now answers 301 to this location.
    // Fetching the redirect target directly matters: curl -f treats a 301 as
    // success and hands the HTML redirect page to the parser, which can only
    // report "invalid".
    readonly property string url: "https://www.bmkg.go.id/publik/cuaca/" + encodeURIComponent(adm4)

    property var location: Model.emptyLocation()
    property var current: null
    property var days: []
    property string errorText: ""
    property string updatedAt: ""
    property bool loading: false
    property real lastFetchAt: 0
    property int retryCount: 0

    readonly property string locationLine: Model.locationLine(location)

    readonly property string displayText: {
        if (!current || current.temp === null) return "--°C"
        var temp = Commons.I18n.formatNumber(current.temp) + "°C"
        return current.desc ? temp + " " + current.desc : temp
    }

    // Vertical bars are only as wide as a single icon, so stack the glyph over
    // the temperature instead of clipping the full description.
    readonly property string compactText: {
        if (!current) return Model.ICONS.unknown + "\n--°"
        var temp = current.temp === null ? "--" : Commons.I18n.formatNumber(current.temp)
        return (current.icon || Model.ICONS.unknown) + "\n" + temp + "°"
    }

    readonly property string tooltipText: locationLine !== ""
        ? locationLine + (updatedAt !== "" ? " · " + strings.t("panel.updated").arg(updatedAt) : "")
        : "BMKG Weather"

    Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

    function open() {
        controller.show()
        // An open is the user asking for current conditions; refetch unless
        // the data is under five minutes old.
        if (!current || Date.now() - lastFetchAt > 5 * 60 * 1000) refresh()
    }

    function close() {
        controller.hide()
    }

    function refresh() {
        if (fetchProc.running) return
        fetchProc.outText = ""
        loading = true
        fetchProc.running = true
    }

    function pad(n) {
        return (n < 10 ? "0" : "") + n
    }

    function keyOf(date) {
        return date.getFullYear() + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate()) +
               " " + pad(date.getHours()) + ":" + pad(date.getMinutes()) + ":" + pad(date.getSeconds())
    }

    function dayKey(offset) {
        var date = new Date()
        date.setDate(date.getDate() + (offset || 0))
        return date.getFullYear() + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate())
    }

    function dayLabel(dateKey) {
        if (dateKey === dayKey(0)) return strings.t("panel.today")
        if (dateKey === dayKey(1)) return strings.t("panel.tomorrow")
        var parts = String(dateKey).split("-")
        var date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
        var locale = Qt.locale(Commons.I18n.formatLocale)
        // QLocale counts Monday as 1 and Sunday as 7; Date.getDay() starts at Sunday.
        return locale.dayName([7, 1, 2, 3, 4, 5, 6][date.getDay()], Locale.ShortFormat)
    }

    function detailRows() {
        var c = current || {}
        return [
            { label: strings.t("panel.time"), value: c.time ? c.time.slice(11, 16) : "—" },
            { label: strings.t("panel.humidity"), value: c.humidity === null || c.humidity === undefined ? "—" : Commons.I18n.formatNumber(c.humidity) + "%" },
            { label: strings.t("panel.wind"), value: c.wind === null || c.wind === undefined ? "—" : Commons.I18n.formatNumber(c.wind) + " " + strings.t("unit.kmh") + (c.windDirection ? " · " + c.windDirection : "") },
            { label: strings.t("panel.region"), value: adm4 }
        ]
    }

    function parseWeather() {
        var raw = fetchProc.outText.trim()
        if (!raw) {
            // onExited reports the failure; parsing nothing here would count
            // the same failure twice and burn a retry.
            loading = false
            return
        }
        var result = Model.parseForecast(raw, keyOf(new Date()), Commons.I18n.language)
        if (!result.ok) {
            failWith(result.error === "nodata" ? strings.t("panel.unavailable") : strings.t("panel.error"))
            return
        }
        location = result.location
        current = result.current
        days = result.days
        errorText = ""
        loading = false
        updatedAt = current && current.time ? current.time.slice(11, 16) : keyOf(new Date()).slice(11, 16)
        lastFetchAt = Date.now()
        retryCount = 0
        retryTimer.stop()
    }

    function failWith(message) {
        errorText = message
        loading = false
        scheduleRetry()
    }

    function scheduleRetry() {
        if (retryCount >= 3) return
        // 5s, 10s, 20s: a failed endpoint usually recovers within seconds,
        // and hammering it on a fixed short interval does not help.
        retryTimer.interval = 5000 * Math.pow(2, retryCount)
        retryCount++
        retryTimer.start()
    }

    Component.onCompleted: refresh()

    Timer {
        id: retryTimer
        onTriggered: refresh()
    }

    // The bar value has to stay current even while the popup is closed, so
    // this one background refresh runs for the whole session.
    Timer {
        interval: 10 * 60 * 1000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    Process {
        id: fetchProc
        property string outText: ""
        command: ["curl", "-fsSL", "--max-time", "10", "--max-filesize", String(Model.MAX_RAW_BYTES),
                  "-H", "User-Agent: omarchy-bmkg-weather", root.url]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                fetchProc.outText = String(text || "")
                root.parseWeather()
            }
        }
        onExited: function(code) {
            if (fetchProc.outText === "") failWith(strings.t("panel.error"))
        }
    }

    KeyboardPanel {
        id: panel
        anchorItem: root.anchorItem
        owner: root.barIdentity
        bar: root.bar
        open: root.opened
        centerOnBar: false
        focusTarget: panel.loadedContent
        contentWidth: panel.fittedContentWidth(Style.space(340))
        contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

        content: PanelKeyCatcher {
            id: catcher
            implicitHeight: body.implicitHeight
            onCloseRequested: root.close()
            onTextKey: function(text) {
                if (text === "r" || text === "R") root.refresh()
            }

            Column {
                id: body
                width: parent.width
                spacing: Style.space(12)

                Item {
                    width: parent.width
                    implicitHeight: Math.max(header.height, place.height)

                    Row {
                        id: header
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(12)

                        Text {
                            textFormat: Text.PlainText
                            text: root.current ? root.current.icon : Model.ICONS.unknown
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.displayLarge
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(2)

                            Text {
                                textFormat: Text.PlainText
                                text: root.current && root.current.temp !== null
                                    ? Commons.I18n.formatNumber(root.current.temp) + "°C"
                                    : "--°C"
                                color: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Style.font.heading
                                font.bold: true
                            }
                            Text {
                                textFormat: Text.PlainText
                                text: root.current ? root.current.desc : strings.t("panel.loading")
                                color: Commons.Color.muted
                                font.family: Style.font.family
                                font.pixelSize: Style.font.bodySmall
                            }
                        }
                    }

                    Column {
                        id: place
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width * 0.5)
                        spacing: Style.space(2)

                        Text {
                            width: parent.width
                            textFormat: Text.PlainText
                            text: root.locationLine || "BMKG"
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.bodySmall
                        }
                        Text {
                            width: parent.width
                            textFormat: Text.PlainText
                            text: root.updatedAt !== "" ? strings.t("panel.updated").arg(root.updatedAt) : ""
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            color: Commons.Color.muted
                            font.family: Style.font.family
                            font.pixelSize: Style.font.caption
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: Style.space(4)

                    Repeater {
                        model: root.detailRows()

                        Item {
                            width: body.width
                            height: Style.space(20)

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                text: modelData.label
                                color: Commons.Color.muted
                                font.family: Style.font.family
                                font.pixelSize: Style.font.bodySmall
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width * 0.68
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: modelData.value
                                color: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Style.font.bodySmall
                            }
                        }
                    }
                }

                Item {
                    width: parent.width
                    height: Style.space(1)

                    Rectangle {
                        anchors.fill: parent
                        color: Commons.Color.popups.border
                        opacity: 0.4
                    }
                }

                Text {
                    textFormat: Text.PlainText
                    text: strings.t("panel.forecast")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Row {
                    width: parent.width
                    spacing: Style.space(8)

                    Repeater {
                        model: root.days

                        Item {
                            width: (body.width - Style.space(16)) / 3
                            height: Style.space(76)
                            visible: root.days.length > 0

                            Rectangle {
                                anchors.fill: parent
                                radius: Style.space(6)
                                color: Commons.Color.popups.border
                                opacity: 0.12
                            }

                            Column {
                                anchors.centerIn: parent
                                width: parent.width - Style.space(8)
                                spacing: Style.space(2)

                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: root.dayLabel(modelData.date)
                                    color: Commons.Color.muted
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.caption
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: modelData.icon
                                    color: Commons.Color.popups.text
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.iconLarge
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: modelData.max !== null && modelData.min !== null
                                        ? Commons.I18n.formatNumber(modelData.max) + "°/" + Commons.I18n.formatNumber(modelData.min) + "°"
                                        : "--°"
                                    color: Commons.Color.popups.text
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.bodySmall
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: modelData.desc
                                    color: Commons.Color.muted
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.caption
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.errorText !== "" ? root.errorText : (root.loading && !root.current ? strings.t("panel.loading") : "")
                    visible: text !== ""
                    color: root.errorText !== "" ? Commons.Color.urgent : Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: strings.t("panel.hint")
                    color: Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    opacity: 0.7
                }
            }
        }
    }
}
