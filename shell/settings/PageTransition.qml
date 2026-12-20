import QtQuick
import ".." as Shell

Transition {
  id: slide
  required property bool entering
  required property int offset
  NumberAnimation {
    property: "x"; from: slide.entering ? slide.offset : 0; to: slide.entering ? 0 : slide.offset
    duration: Shell.PanelStyle.openDuration; easing.type: Easing.OutCubic
  }
  NumberAnimation {
    property: "opacity"; from: slide.entering ? 0 : 1; to: slide.entering ? 1 : 0
    duration: Shell.PanelStyle.openDuration; easing.type: Easing.OutCubic
  }
}
