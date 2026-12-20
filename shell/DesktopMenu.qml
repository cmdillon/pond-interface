pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "settings" as Settings

PanelWindow {
  id: root

  property point position

  function open(output, x, y) {
    screen = output;
    position = Qt.point(x, y);
    visible = true;
  }

  visible: false
  color: "transparent"
  anchors { left: true; right: true; top: true; bottom: true }
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.namespace: "pond-desktop-menu"
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
  exclusionMode: ExclusionMode.Ignore

  Connections {
    target: Settings.State
    function onOpening() { root.visible = false; }
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.AllButtons
    onClicked: root.visible = false
  }

  Loader {
    active: root.visible
    x: Math.max(8, Math.min(root.position.x, root.width - width - 8))
    y: Math.max(8, Math.min(root.position.y, root.height - height - 8))
    onLoaded: item.forceActiveFocus()
    sourceComponent: Settings.Dropdown {
      width: 200
      actionMenu: true
      options: [
        { label: "Change Background", value: "wallpaper" },
        { label: "", separator: true, disabled: true },
        { label: "Display Settings", value: "display" },
        { label: "Settings", value: "" }
      ]
      onDismissed: root.visible = false
      onSelected: value => Settings.State.open(root.screen.name, value)
    }
  }
}
