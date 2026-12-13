import QtQuick
import ".." as Shell

PowerProfileButton {
  id: button
  readonly property color accent: modelData.accent

  width: 40
  height: 40
  iconSource: Qt.resolvedUrl("../assets/battery/" + modelData.icon
      + (selected || highlighted ? "-active" : "") + ".svg")
  glyphOpacity: !available ? 0.2 : selected || highlighted ? 1 : 0.5

  Rectangle {
    anchors.fill: parent
    z: -1
    radius: width / 2
    color: button.selected ? Qt.alpha(button.accent, 0.1)
        : button.highlighted ? Shell.PanelStyle.rowHover : "transparent"
  }
}
