import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "."

// Remote control in the bar: lists the machines from this widget's "hosts" in
// shell.json. A machine opens its laptop screen; one with several screens on
// lists them below it. Takes no room on a machine without gliff.
Panel {
  id: root
  moduleName: "frode.remote"
  ipcTarget: "frode.remote"

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  property int cursor: -1

  // Machines and screens in one list, which is what the arrow keys walk.
  readonly property var rows: {
    var list = []
    Machines.machines.forEach(m => {
      list.push({ machine: m, screen: null })
      if (m.screens.length > 1) m.screens.forEach(s => list.push({ machine: m, screen: s }))
    })
    return list
  }

  visible: Machines.installed
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: visible ? button.implicitHeight : 0

  function screenName(screen) {
    return screen.laptop ? strings.t("laptop") : (screen.model || screen.name)
  }

  function detail(row) {
    if (row.screen) return row.screen.name + " · " + row.screen.size
    var m = row.machine
    if (m.status === "") return strings.t("searching")
    if (m.status === "ok") return screenName(m.screen) + " · " + m.screen.size
    if (m.status === "noSession" || m.status === "denied") return strings.t(m.status).arg(m.host)
    return strings.t(m.status)
  }

  function activate(row) {
    if (!row) return
    var screen = row.screen || row.machine.screen
    if (!screen) return Machines.probe(row.machine.host)
    Machines.connectTo(row.machine.host, screen.name)
    close()
  }

  onOpenedChanged: {
    if (!opened) return
    cursor = -1
    Machines.setHosts(setting("hosts", []))
    Machines.refresh()
  }
  onRowsChanged: if (cursor >= rows.length) cursor = rows.length - 1

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰢹"
    tooltipText: strings.t("title")
    onPressed: root.toggle()
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(320))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight

      onMoveRequested: function(dx, dy) {
        if (root.rows.length > 0 && dy !== 0)
          root.cursor = Math.max(0, Math.min(root.rows.length - 1, root.cursor + dy))
      }
      onActivateRequested: root.activate(root.rows[root.cursor])
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        PanelHero {
          width: parent.width
          title: strings.t("title")
          meta: strings.t(root.rows.length > 0 ? "subtitle" : "noMachines")
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: button.text
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
        }

        PanelSeparator { width: parent.width; foreground: root.foreground }

        Column {
          width: parent.width
          spacing: Style.space(4)

          Repeater {
            model: root.rows
            RemoteRow {
              required property var modelData
              required property int index
              width: parent.width
              row: modelData
              rowIndex: index
            }
          }
        }
      }
    }
  }

  component RemoteRow: CursorSurface {
    id: item
    property var row: null
    property int rowIndex: 0
    readonly property bool isScreen: !!row.screen
    readonly property bool usable: isScreen || row.machine.status === "ok"

    hasCursor: root.cursor === rowIndex
    foreground: root.foreground
    implicitHeight: labels.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.cursor = item.rowIndex
      onClicked: root.activate(item.row)
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(item.isScreen ? 34 : 10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: !item.isScreen ? "󰢹" : (item.row.screen.laptop ? "󰌢" : "󰍹")
        color: item.usable ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: item.isScreen ? Style.font.body : Style.font.iconLarge
      }

      ColumnLayout {
        id: labels
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: item.isScreen ? root.screenName(item.row.screen) : item.row.machine.name
          color: item.usable ? root.foreground : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.detail(item.row)
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
          maximumLineCount: 2
          elide: Text.ElideRight
        }
      }
    }
  }
}
