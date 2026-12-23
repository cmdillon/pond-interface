import QtQuick
import Quickshell
import Quickshell.Wayland
import "settings/system" as System

// Fades every screen to black once the display idle timeout passes, then
// powers the monitors off. Activity ends the idle state, which drops the fade.
Scope {
  id: root
  readonly property int duration: 5000
  readonly property bool hyprland: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
  readonly property bool active: idle.enabled && idle.isIdle
  property bool poweredOff: false

  onActiveChanged: if (!active && poweredOff) {
    poweredOff = false;
    if (hyprland)
      Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.dpms(\"on\")"]);
  }

  IdleMonitor {
    id: idle
    enabled: timeout > 0
    timeout: System.Idle.effective.display
  }

  Timer {
    interval: root.duration
    running: root.active
    onTriggered: {
      root.poweredOff = true;
      Quickshell.execDetached(root.hyprland
          ? ["hyprctl", "dispatch", "hl.dsp.dpms(\"off\")"]
          : ["niri", "msg", "action", "power-off-monitors"]);
    }
  }

  Variants {
    model: root.active ? Quickshell.screens : []
    PanelWindow {
      required property var modelData
      screen: modelData
      color: "transparent"
      anchors { left: true; right: true; top: true; bottom: true }
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-idle-fade"
      WlrLayershell.exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      ColorAnimation on color { to: "black"; duration: root.duration }
    }
  }
}
