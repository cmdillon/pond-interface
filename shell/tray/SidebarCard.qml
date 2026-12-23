pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Widgets
import "." as Tray
import ".." as Shell

// Status notifier icons in the map's three columns, or one button when collapsed.
Shell.Card {
  id: root
  property var items: Tray.State.shown
  property var menuItem: null
  property bool listOpened: false
  property real expandedWidth: Shell.Theme.sidebarCardExpandedWidth
  property real collapseProgress: 0
  signal used(var item, int button)
  signal listRequested

  readonly property int columns: Shell.Theme.workspaceGridColumns
  readonly property bool collapsed: collapseProgress >= 0.56
  readonly property int overflow: items.length > columns ? items.length - columns + 1 : 0
  readonly property real gridInset: Shell.Theme.workspaceContentPadding
      + (expandedWidth - Shell.Theme.sidebarCardExpandedWidth) / 2

  implicitHeight: Shell.Theme.sidebarSimpleRowHeight
  visible: Tray.State.showInSidebar && items.length > 0
  radius: Shell.Theme.lerp(12, Shell.Theme.sidebarCardRadius,
      Shell.Theme.collapseWidth(collapseProgress))

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.RightButton
    onClicked: root.listRequested()
  }

  Repeater {
    model: ScriptModel {
      values: root.collapsed ? [] : root.items.slice(0, root.columns - (root.overflow ? 1 : 0))
    }
    delegate: Slot {
      id: slot
      required property int index
      required property var modelData
      x: root.gridInset + index * Shell.Theme.workspaceControlPitch
      name: Tray.State.label(modelData)
      selected: root.menuItem === modelData
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      onClicked: mouse => root.used(modelData, mouse.button)
      onPressAction: root.used(modelData, Qt.LeftButton)
      Icon { anchors.centerIn: parent; source: slot.modelData.icon; active: slot.active }
    }
  }

  Slot {
    visible: !root.collapsed && root.overflow > 0
    x: root.gridInset + (root.columns - 1) * Shell.Theme.workspaceControlPitch
    name: root.overflow + " more tray icons"
    selected: root.listOpened
    onClicked: root.listRequested()
    onPressAction: root.listRequested()
    Rectangle {
      anchors.centerIn: parent
      width: Math.max(24, more.implicitWidth + 10)
      height: 24
      radius: 6
      color: "transparent"
      border.color: Shell.Theme.colors.clockChipBorder
      Text {
        id: more
        anchors.centerIn: parent
        text: "+" + root.overflow
        color: Shell.Theme.sidebarForeground
        font.family: Shell.Theme.fontFamily
        font.weight: Font.Medium
        font.pixelSize: 12
      }
    }
  }

  Slot {
    id: compact
    visible: root.collapsed
    x: 4
    name: "Tray"
    selected: root.listOpened || root.menuItem !== null
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: root.listRequested()
    onPressAction: root.listRequested()
    Row {
      anchors.centerIn: parent
      spacing: 3
      Repeater {
        model: ScriptModel { values: root.collapsed ? root.items.slice(0, 2) : [] }
        delegate: Icon {
          required property var modelData
          width: root.items.length > 1 ? 14 : 16
          source: modelData.icon
          active: compact.active
        }
      }
    }
  }

  component Icon: IconImage {
    property bool active: false
    width: 16
    height: width
    asynchronous: true
    opacity: active ? 1 : 0.85
    Behavior on opacity { Shell.HoverAnimation {} }
  }

  component Slot: MouseArea {
    id: area
    property string name
    property bool selected: false
    readonly property bool active: containsMouse || selected
    signal pressAction
    y: 4
    width: Shell.Theme.workspaceControlSize
    height: width
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.onPressAction: pressAction()
    Rectangle {
      anchors.fill: parent
      radius: root.collapsed ? 12 : 8
      color: area.active ? Shell.Theme.colors.sidebarButtonHover : Shell.Theme.colors.sidebarButtonRest
      Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }
  }
}
