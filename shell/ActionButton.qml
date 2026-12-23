import QtQuick
Rectangle {
  id: root
  property string text: ""
  property real textOpacity: 0.8
  property bool interactive: true
  signal clicked
  border.width: activeFocus ? 1 : 0
  border.color: PanelStyle.accent
  Keys.onReturnPressed: event => { if (!event.isAutoRepeat && interactive) clicked(); }
  Keys.onSpacePressed: event => { if (!event.isAutoRepeat && interactive) clicked(); }
  Accessible.role: Accessible.Button
  Accessible.name: text
  Accessible.onPressAction: if (interactive && enabled) clicked()
  implicitWidth: 146
  implicitHeight: 40
  radius: 10
  color: pointer.containsMouse ? PanelStyle.drawerHover : PanelStyle.drawerFill
  opacity: interactive ? 1 : 0.4
  Text {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.baseline: parent.verticalCenter
    anchors.baselineOffset: font.pixelSize * Theme.fontCapCenter
    text: root.text
    color: Theme.colors.text
    opacity: root.textOpacity
    font.family: Theme.fontFamily
    font.weight: Font.Medium
    font.pixelSize: 13
  }
  MouseArea {
    id: pointer
    anchors.fill: parent
    enabled: root.interactive
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
