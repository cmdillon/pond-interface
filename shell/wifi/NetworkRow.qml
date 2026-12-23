pragma ComponentBehavior: Bound
import QtQuick
import ".."
import "../settings" as Settings

Item {
  id: root
  required property var network
  property bool interactive: true
  property bool connecting: false
  property bool editing: false
  property string error: ""
  signal rowClicked
  signal submitted(string secret)
  signal cancelled
  signal edited
  signal reveal
  implicitWidth: PanelStyle.rowWidth
  implicitHeight: PanelStyle.rowHeight + (editing ? editor.height : 0)

  Rectangle {
    width: parent.width; height: PanelStyle.rowHeight
    radius: PanelStyle.rowRadius
    color: pointer.containsMouse ? PanelStyle.drawerRowHover : "transparent"
    MouseArea {
      id: pointer
      anchors.fill: parent
      enabled: root.interactive && !root.network.connected && !root.editing
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.rowClicked()
    }
    SignalIcon {
      x: 12; anchors.verticalCenter: parent.verticalCenter
      bars: root.network.bars || 1
    }
    Text {
      id: label
      x: 40; width: 224
      anchors.baseline: parent.verticalCenter
      anchors.baselineOffset: font.pixelSize * Theme.fontCapCenter
      elide: Text.ElideRight
      text: root.network.ssid; textFormat: Text.PlainText
      color: Theme.colors.text
      font.family: Theme.fontFamily
      font.weight: root.network.connected ? Font.DemiBold : Font.Medium
      font.pixelSize: 14
      Accessible.name: text + (root.network.connected ? ", connected" : "")
    }
    Rectangle {
      visible: root.network.connected
      x: label.x + Math.min(label.width, label.contentWidth) + 8
      anchors.verticalCenter: parent.verticalCenter
      width: 6; height: 6; radius: 3; color: PanelStyle.enabledMark
    }
    Image {
      visible: root.network.locked && !root.network.connected && !root.connecting
      x: 272; width: 16; height: 16
      anchors.verticalCenter: parent.verticalCenter
      source: Qt.resolvedUrl("../assets/wifi/lock.svg")
      sourceSize: Qt.size(32, 32)
      smooth: true
      antialiasing: true
    }
    Settings.ScanSpinner { x: 273; visible: root.connecting }
  }

  Loader {
    id: editor
    active: root.editing
    x: 40; y: PanelStyle.rowHeight
    width: parent.width - x - 12
    onHeightChanged: if (root.editing && height > 0) Qt.callLater(root.reveal)
    sourceComponent: Column {
      id: form
      spacing: 6
      bottomPadding: 8
      function focusPassword() {
        root.reveal();
        password.focusEditor();
        if (root.error) password.selectAll();
      }
      Component.onCompleted: Qt.callLater(focusPassword)
      Connections {
        target: root
        function onErrorChanged() { if (root.error) Qt.callLater(form.focusPassword); }
      }
      Field {
        id: password
        width: parent.width; height: 36
        password: true
        placeholderText: "Enter password"
        readOnly: !root.interactive
        border.width: root.error ? 1 : 0
        border.color: Theme.colors.errorText
        onTextChanged: root.edited()
        onAccepted: if (submit.interactive) submit.clicked()
        Keys.onEscapePressed: if (root.interactive) root.cancelled()
      }
      Text {
        width: parent.width
        visible: !!text; text: root.error; textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.colors.errorText
        font.family: Theme.fontFamily; font.pixelSize: 12
      }
      Row {
        anchors.right: parent.right
        spacing: 6
        ActionButton {
          width: 70; height: 30; radius: 15
          color: "transparent"; text: "Cancel"
          activeFocusOnTab: true; interactive: root.interactive
          onClicked: root.cancelled()
        }
        ActionButton {
          id: submit
          width: 80; height: 30; radius: 15
          text: root.error ? "Retry" : "Connect"
          activeFocusOnTab: true; interactive: root.interactive && !!password.text
          onClicked: root.submitted(password.text)
        }
      }
    }
  }
}
