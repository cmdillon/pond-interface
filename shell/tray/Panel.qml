pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import "." as Tray
import ".."

// Every tray icon, including the ones hidden from the sidebar.
CardStack {
  id: root
  signal used(var item, int button)
  pageComponents: ({drawer: listComponent})

  Component {
    id: listComponent
    DeviceList {
      id: list
      title: "Tray"
      devices: Tray.State.items
      listBottomPadding: 8
      viewportHeight: Math.min(306, listTop + Math.max(1, devices.length) * PanelStyle.rowHeight + listBottomPadding)
      deviceDelegate: Component {
        Item {
          id: row
          required property var modelData
          readonly property bool off: Tray.State.isHidden(modelData)
          width: PanelStyle.rowWidth
          height: PanelStyle.rowHeight
          Accessible.role: Accessible.Button
          Accessible.name: label.text
          Accessible.onPressAction: root.used(modelData, Qt.LeftButton)

          Rectangle {
            anchors.fill: parent
            radius: PanelStyle.rowRadius
            color: hover.hovered ? PanelStyle.drawerRowHover : "transparent"
          }
          MouseArea {
            anchors.fill: parent
            enabled: list.interactive
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => root.used(row.modelData, mouse.button)
          }
          IconImage {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 16
            source: row.modelData.icon
            asynchronous: true
            opacity: row.off ? 0.4 : 0.85
          }
          Text {
            id: label
            x: 40
            anchors.verticalCenter: parent.verticalCenter
            width: eye.x - x - 8
            text: Tray.State.label(row.modelData)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.colors.text
            opacity: row.off ? 0.45 : 1
            font.family: Theme.fontFamily
            font.weight: Font.Medium
            font.pixelSize: 13
          }
          IconButton {
            id: eye
            x: parent.width - width - 6
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            iconWidth: 18
            iconHeight: 18
            iconSource: Qt.resolvedUrl(row.off ? "../assets/eye-closed.svg" : "../assets/eye-open.svg")
            enabled: list.interactive
            Accessible.role: Accessible.Button
            Accessible.name: (row.off ? "Show " : "Hide ") + label.text + (row.off ? " in sidebar" : " from sidebar")
            Accessible.onPressAction: clicked()
            onClicked: Tray.State.setHidden(row.modelData, !row.off)
          }
          HoverHandler { id: hover; enabled: list.interactive }
        }
      }
    }
  }
}
