pragma ComponentBehavior: Bound
import QtQuick
import ".." as Shell
import "../screenshot" as Screenshot

Item {
  id: root
  required property bool collapsed
  required property bool opened
  signal galleryRequested()
  readonly property int count: Screenshot.State.count
  readonly property int layers: collapsed ? 0 : Math.min(2, Math.max(0, count - 1))
  visible: count > 0
  implicitHeight: !count ? 0 : collapsed ? 48 : 96

  // Only the front card takes up space. Two recessed edges suggest more.
  Repeater {
    model: root.layers
    delegate: Rectangle {
      required property int index
      readonly property int depth: root.layers - index
      x: depth * 7
      y: index * 5
      width: root.width - 2 * x
      height: 34
      radius: 12
      color: Shell.Theme.colors.backSurface
      border.color: Shell.Theme.colors.panelBorder
    }
  }

  Screenshot.Preview {
    anchors.fill: parent
    anchors.topMargin: root.layers * 5
    filePath: Screenshot.State.paths[0] ?? ""
    collapsed: root.collapsed
  }

  Rectangle {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: root.collapsed ? 1 : 8
    height: root.collapsed ? 18 : 23
    width: Math.min(root.width - 2, Math.max(height, label.implicitWidth + (root.collapsed ? 8 : 14)))
    radius: height / 2
    color: badgeHover.containsMouse || root.opened ? Shell.Theme.colors.todayFill : Qt.rgba(0, 0, 0, 0.72)
    border.color: Qt.rgba(1, 1, 1, 0.2)
    Accessible.role: Accessible.Button
    Accessible.name: "Show screenshots (" + root.count + ")"
    Accessible.onPressAction: root.galleryRequested()
    Text {
      id: label
      anchors.centerIn: parent
      text: root.count
      color: badgeHover.containsMouse || root.opened ? Shell.PanelStyle.accentText : "white"
      font.family: Shell.Theme.fontFamily
      font.weight: Font.Medium
      font.pixelSize: root.collapsed ? 10 : 12
    }
    MouseArea {
      id: badgeHover
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.galleryRequested()
    }
  }

  TapHandler {
    acceptedButtons: Qt.RightButton
    onTapped: root.galleryRequested()
  }
}
