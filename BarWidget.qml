import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
    id: root
    moduleName: "bmkg.weather"

    readonly property string displayText: panelLoader.item ? panelLoader.item.displayText : "--°C"
    readonly property string compactText: panelLoader.item ? panelLoader.item.compactText : "--°"
    readonly property string tooltipText: panelLoader.item && panelLoader.item.tooltipText
        ? panelLoader.item.tooltipText
        : "BMKG Weather"

    readonly property bool openedState: panelLoader.item ? panelLoader.item.opened === true : false

    function injectPanel() {
        var target = panelLoader.item
        if (!target) return
        if ("bar" in target) target.bar = root.bar
        if ("settings" in target) target.settings = root.settings
        if ("anchorItem" in target) target.anchorItem = button
        if ("hostWidget" in target) target.hostWidget = root
    }

    function open() {
        if (panelLoader.item) panelLoader.item.open()
    }

    function close() {
        if (panelLoader.item) panelLoader.item.close()
    }

    function toggle() {
        if (root.openedState) root.close()
        else root.open()
    }

    function refresh() {
        if (panelLoader.item) panelLoader.item.refresh()
    }

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    onBarChanged: injectPanel()
    onSettingsChanged: injectPanel()

    Loader {
        id: panelLoader
        active: true
        source: Qt.resolvedUrl("Panel.qml")
        visible: false
        onLoaded: {
            root.injectPanel()
            Qt.callLater(root.injectPanel)
        }
    }

    WidgetButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: root.vertical ? root.compactText : root.displayText
        tooltipText: root.tooltipText
        onPressed: function(mouseButton) {
            if (!root.bar) return
            if (mouseButton === Qt.MiddleButton) root.refresh()
            else if (mouseButton === Qt.LeftButton) root.toggle()
        }
    }
}