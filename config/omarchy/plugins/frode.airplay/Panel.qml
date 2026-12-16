import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "."

// AirPlay in the bar: shows when the screen is being mirrored, and opens a
// list of receivers to start and stop from. Right-click stops everything.
// Takes no room on a machine without doubletake.
Panel {
  id: root
  moduleName: "frode.airplay"
  ipcTarget: "frode.airplay"

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  property int cursor: -1
  // The receiver this panel was asked to connect to, until it is mirroring.
  property string pendingIp: ""
  readonly property var receivers: Doubletake.receivers
  readonly property var waiting: Doubletake.waiting

  readonly property string summary: {
    if (waiting) return strings.t("codeNeeded").arg(Doubletake.nameFor(waiting))
    var connecting = Doubletake.streams.find(s => s.state === "connecting")
    if (connecting) return strings.t("connectingTo").arg(Doubletake.nameFor(connecting))
    var names = Doubletake.streams.filter(s => s.state === "streaming").map(s => Doubletake.nameFor(s))
    return names.length > 0 ? strings.t("mirroringTo").arg(names.join(", ")) : strings.t("idle")
  }

  visible: Doubletake.installed
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: visible ? button.implicitHeight : 0

  // The bar's tooltip decides its own text format, so a receiver's name must
  // not be able to look like markup there.
  function plain(value) { return String(value).replace(/[<>&]/g, "") }

  function activate(receiver) {
    if (!receiver) return
    if (receiver.stream) {
      pendingIp = ""
      Doubletake.disconnectFrom(receiver.ip)
    } else {
      pendingIp = receiver.ip
      Doubletake.connectTo(receiver.ip)
    }
  }

  function toggleMute(receiver) {
    if (receiver && receiver.stream && receiver.stream.has_audio)
      Doubletake.setMuted(receiver.ip, !receiver.stream.audio_muted)
  }

  function detail(receiver) {
    var s = receiver.stream
    if (!s) return receiver.model
    if (s.state === "pin_required") return strings.t("waiting")
    if (s.state !== "streaming") return strings.t("connecting")
    return s.width ? strings.t("streaming") + " · " + s.width + "×" + s.height + "@" + s.fps : strings.t("streaming")
  }

  onOpenedChanged: {
    if (opened) {
      cursor = -1
      Doubletake.panelOpened()
    } else {
      pendingIp = ""
      Doubletake.panelClosed()
    }
  }
  Component.onDestruction: if (opened) Doubletake.panelClosed()

  onReceiversChanged: {
    if (cursor >= receivers.length) cursor = receivers.length - 1
    // The panel would otherwise be the first thing shown on the TV.
    var stream = pendingIp !== "" ? Doubletake.streamFor(pendingIp) : null
    if (stream && stream.state === "streaming") close()
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Doubletake.streaming ? "󰄙" : "󰄘"
    active: Doubletake.streaming || !!root.waiting
    tooltipText: root.plain(root.summary) + (Doubletake.streaming ? "\n" + strings.t("stopHint") : "")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (Doubletake.streams.length > 0) Doubletake.stopAll()
      } else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    // The portal's screen picker opens while connecting and needs the
    // pointer and keyboard.
    yielding: root.opened && Doubletake.connecting
    contentWidth: panel.fittedContentWidth(Style.space(320))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      blocked: code.activeFocus

      onMoveRequested: function(dx, dy) {
        if (root.receivers.length > 0 && dy !== 0)
          root.cursor = Math.max(0, Math.min(root.receivers.length - 1, root.cursor + dy))
      }
      onActivateRequested: root.activate(root.receivers[root.cursor])
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "m") root.toggleMute(root.receivers[root.cursor])
        else if (t === "s" && Doubletake.streams.length > 0) Doubletake.stopAll()
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        PanelHero {
          width: parent.width
          title: strings.t("title")
          meta: root.summary
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconOpacity: Doubletake.streaming ? 1 : 0.6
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

        Text {
          visible: text !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: Doubletake.notResponding ? strings.t("notResponding") : Doubletake.error
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
          maximumLineCount: 4
          elide: Text.ElideRight
        }

        TextField {
          id: code
          readonly property string target: root.waiting ? root.waiting.device_ip : ""
          readonly property bool isPassword: !!root.waiting && root.waiting.credential_kind === "password"
          visible: target !== ""
          width: parent.width
          password: isPassword
          placeholderText: strings.t(isPassword ? "passwordPlaceholder" : "pinPlaceholder")
          foreground: root.foreground
          onTargetChanged: {
            text = ""
            if (target !== "") Qt.callLater(code.forceActiveFocus)
            else keys.forceActiveFocus()
          }
          onAccepted: if (text !== "") Doubletake.submitCode(target, text)
          Keys.onEscapePressed: root.close()
        }

        PanelSeparator { width: parent.width; foreground: root.foreground }

        PanelSectionHeader {
          text: strings.t("receivers")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Text {
          visible: root.receivers.length === 0
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("searching")
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Column {
          width: parent.width
          spacing: Style.space(4)

          Repeater {
            model: root.receivers
            ReceiverRow {
              required property var modelData
              required property int index
              width: parent.width
              receiver: modelData
              rowIndex: index
            }
          }
        }

        Button {
          visible: Doubletake.streams.length > 0
          width: parent.width
          bordered: true
          iconText: "󰓛"
          text: strings.t("stopAll")
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: Doubletake.stopAll()
        }
      }
    }
  }

  component ReceiverRow: CursorSurface {
    id: row
    property var receiver: null
    property int rowIndex: 0
    readonly property var stream: receiver ? receiver.stream : null

    hasCursor: root.cursor === rowIndex
    current: !!stream
    foreground: root.foreground
    implicitHeight: labels.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.cursor = row.rowIndex
      onClicked: root.activate(row.receiver)
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: row.receiver.audioOnly ? "󰕾" : (/^Mac/.test(row.receiver.model) ? "󰌢" : "󰔂")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.iconLarge
      }

      ColumnLayout {
        id: labels
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: row.receiver.name
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
        Text {
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.detail(row.receiver)
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      PanelActionButton {
        visible: !!row.stream && row.stream.state === "streaming" && !!row.stream.has_audio
        iconText: row.stream && row.stream.audio_muted ? "󰖁" : "󰕾"
        tooltipText: strings.t(row.stream && row.stream.audio_muted ? "unmute" : "mute")
        foreground: root.foreground
        fontFamily: root.fontFamily
        onClicked: root.toggleMute(row.receiver)
      }
    }
  }
}
