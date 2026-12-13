pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "." as Updates
import ".." as Shell
import "../settings" as Settings

// Surfaces Pond's Updates.Badge on the desktop wallpaper layer (below app windows)
// so pending updates are visible without opening Super+, Settings.
PanelWindow {
  id: root

  required property var menuScreen

  readonly property string screenName: menuScreen ? menuScreen.name : ""
  readonly property bool shown: Updates.State.status !== ""
      && !Updates.State.desktopBadgeDismissed
      && !Settings.State.opened

  screen: menuScreen
  visible: shown || pillFrame.opacity > 0.01
  color: "transparent"

  implicitWidth: Math.max(badge.implicitWidth + 40, 240)
  implicitHeight: badge.implicitHeight + 36

  anchors {
    bottom: true
  }
  margins {
    bottom: 15
  }

  // Sit directly above the wallpaper and strictly below all normal/floating app windows.
  WlrLayershell.layer: WlrLayer.Bottom
  WlrLayershell.namespace: "pond-updates-desktop-" + (screenName || "unknown")
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  WlrLayershell.exclusionMode: ExclusionMode.Ignore

  BackgroundEffect.blurRegion: Shell.Theme.translucent && pillFrame.opacity > Shell.PanelStyle.blurRevealOpacity
      ? pillBlur : null
  Region {
    id: pillBlur
    item: root.shown ? pillFrame : null
    radius: pillFrame.radius
  }

  mask: Region {
    item: root.shown ? pillFrame : null
  }

  Rectangle {
    id: pillFrame
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    width: badge.implicitWidth
    height: badge.implicitHeight
    radius: badge.radius
    color: Shell.Theme.translucent ? Qt.rgba(0.08, 0.08, 0.11, 0.54) : Shell.Theme.colors.modalSurface
    border.width: 1
    border.color: Shell.PanelStyle.outline
    opacity: root.shown ? 1 : 0
    scale: root.shown ? 1 : 0.96

    Behavior on opacity {
      NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }
    onWidthChanged: pillBlur.changed()
    onOpacityChanged: pillBlur.changed()

    Updates.Badge {
      id: badge
      anchors.fill: parent
      onRightClicked: Updates.State.dismissDesktopBadge()
    }
  }
}
