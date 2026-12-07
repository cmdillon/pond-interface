import QtQuick
import ".." as Shell

// Authentic Pond glass surface that works across all 5 themes (Hazel, Daylight,
// Wisteria, North, Unthemed) using Pond's own GradientFill + hairline border.
Rectangle {
  id: root

  property bool useModal: false
  property bool activeBorder: false
  readonly property Gradient activeFill: useModal
      ? (Shell.Theme.colors.modalGradient || Shell.Theme.colors.panelGradient)
      : Shell.Theme.colors.panelGradient

  radius: 16
  color: activeFill ? "transparent" : (useModal ? Shell.Theme.colors.modalSurface : Shell.Theme.colors.menuSurface)
  border.width: activeBorder ? 2 : 1
  border.color: activeBorder
      ? Shell.Theme.colors.accent
      : (useModal ? Shell.Theme.colors.modalBorder : Shell.Theme.colors.panelBorder)
  antialiasing: true
  clip: true

  Shell.GradientFill {
    fill: root.activeFill
  }

  // Subtle top glass sheen matching Pond panels
  Rectangle {
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, root.radius - 1)
    color: "transparent"
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.08)
  }
}
