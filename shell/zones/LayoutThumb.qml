import QtQuick
import ".." as Shell

// Miniature visual representation of a zone layout for the switcher dock.
Rectangle {
  id: root

  required property var layoutData
  property bool active: false
  signal clicked()

  readonly property bool hovered: mouseArea.containsMouse
  readonly property color accentColor: Shell.Theme.colors.accent
  readonly property color textColor: Shell.Theme.colors.text

  width: 108
  height: 76
  radius: 12
  scale: hovered ? 1.04 : 1.0
  color: active
      ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.22)
      : hovered
        ? Shell.Theme.colors.drawerHover
        : Shell.Theme.colors.drawerFill
  border.width: active ? 1.5 : 1
  border.color: active
      ? accentColor
      : hovered
        ? Shell.Theme.colors.panelBorder
        : Qt.rgba(1, 1, 1, 0.12)

  Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
  Behavior on color { ColorAnimation { duration: 120 } }
  Behavior on border.color { ColorAnimation { duration: 120 } }

  // Mini monitor screen preview
  Item {
    id: preview
    anchors.top: parent.top
    anchors.topMargin: 8
    anchors.horizontalCenter: parent.horizontalCenter
    width: 88
    height: 44

    Repeater {
      model: root.layoutData && root.layoutData.zones ? root.layoutData.zones : []
      delegate: Rectangle {
        required property var modelData
        required property int index
        readonly property real pad: 1.5

        x: Math.round(modelData.x * preview.width) + pad
        y: Math.round(modelData.y * preview.height) + pad
        width: Math.max(6, Math.round(modelData.w * preview.width) - pad * 2)
        height: Math.max(6, Math.round(modelData.h * preview.height) - pad * 2)
        radius: 4

        color: root.active
            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.42)
            : root.hovered
              ? Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.28)
              : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.16)
        border.width: 1
        border.color: root.active
            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.9)
            : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, root.hovered ? 0.5 : 0.28)

        Behavior on color { ColorAnimation { duration: 120 } }
      }
    }
  }

  Text {
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 6
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: 6
    anchors.rightMargin: 6
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
    text: root.layoutData ? root.layoutData.name : ""
    font.family: Shell.Theme.fontFamily
    font.pixelSize: 11
    font.weight: root.active ? Font.DemiBold : Font.Medium
    color: root.active ? root.textColor : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.78)
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
