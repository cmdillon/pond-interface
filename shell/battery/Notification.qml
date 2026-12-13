import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "." as Battery
import ".." as Shell

PanelWindow {
  id: root
  required property var bar
  required property var above
  readonly property bool fullscreen: bar.fullscreenCovered
  readonly property bool sidebarHidden: bar && bar.revealProgress < 0.05

  screen: bar.screen
  visible: Battery.State.alert > 0
      && (fullscreen || sidebarHidden || bar.collapseProgress > 0.42 || Battery.State.critical)
  color: "transparent"
  implicitWidth: card.width + 68
  implicitHeight: card.height + (fullscreen ? 54 : 145)
  mask: Region { item: card }

  anchors { left: true; top: !root.fullscreen; bottom: root.fullscreen }
  margins {
    left: Math.round(fullscreen ? (screen.width - card.width) / 2
        : sidebarHidden ? Shell.Theme.sidebarOuterMargin
        : Shell.Theme.sidebarOuterMargin + bar.cardWidth + 20) - card.x
    top: (above.visible ? 20 + above.cardHeight
        : sidebarHidden ? Shell.Theme.sidebarOuterMargin : 20) - card.y
  }

  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.namespace: "pond-battery-alert-" + (screen ? screen.name : "unknown")
  WlrLayershell.exclusionMode: ExclusionMode.Ignore

  Item {
    id: card
    x: 34
    y: 14
    width: Math.max(root.fullscreen ? 0 : 140,
        Math.ceil(label.implicitWidth) + (root.fullscreen ? 46 : 49))
    height: root.fullscreen ? 32 : 34

    Shell.Shadow {
      anchors.fill: parent
      cornerRadius: surface.radius
      shadows: Shell.PanelStyle.controlShadows
    }

    Rectangle {
      id: surface
      anchors.fill: parent
      radius: root.fullscreen ? 4 : 8
      color: Battery.State.lowSurface
      border.width: 1
      border.color: Qt.alpha(Battery.State.lowColor, Battery.State.critical ? 0.45 : 0.25)
    }

    FontMetrics { id: metrics; font: label.font }

    Text {
      id: label
      x: 12
      y: (parent.height - metrics.capitalHeight) / 2 + metrics.capitalHeight - baselineOffset
      text: Battery.State.alertText
      color: Battery.State.lowColor
      font.family: Shell.Theme.fontFamily
      font.weight: Font.Medium
      font.pixelSize: 13
    }

    Rectangle {
      anchors.fill: dismiss
      radius: root.fullscreen ? 2 : 4
      color: dismiss.hovered ? Qt.alpha(Battery.State.lowColor, 0.1) : "transparent"
    }

    Shell.IconButton {
      id: dismiss
      x: parent.width - (root.fullscreen ? 28 : 29)
      y: (parent.height - 24) / 2
      iconSource: Qt.resolvedUrl("../assets/battery/dismiss.svg")
      iconWidth: 24
      iconHeight: 24
      restingOpacity: root.fullscreen ? 1 : 0.3
      animateGlyphOpacity: false
      layer.enabled: true
      layer.effect: MultiEffect { colorization: 1; colorizationColor: Battery.State.lowColor }
      onClicked: Battery.State.dismissAlert()
      Accessible.role: Accessible.Button
      Accessible.name: "Dismiss"
      Accessible.onPressAction: Battery.State.dismissAlert()
    }
  }
}
