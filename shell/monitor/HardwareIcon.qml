import QtQuick
import QtQuick.Shapes
import ".." as Shell

Shape {
  id: root
  required property int kind
  width: 18
  height: width
  opacity: 0.78
  ShapePath {
    fillColor: "transparent"
    strokeColor: Shell.Theme.sidebarForeground
    strokeWidth: 1.4
    joinStyle: ShapePath.RoundJoin
    capStyle: ShapePath.RoundCap
    PathSvg {
      path: [
        "M4 4H14V14H4ZM7 7H11V11H7ZM7 1V4M11 1V4M7 14V17M11 14V17M1 7H4M1 11H4M14 7H17M14 11H17",
        "M2 4H16V13H2ZM5 13V15H11V13M14 7V10M10 8.5a2.5 2.5 0 1 0-5 0a2.5 2.5 0 1 0 5 0",
        "M1 4H17V12H1ZM5 7V10M9 7V10M13 7V10M4 12V15M8 12V15M12 12V15M16 12V15",
        "M2 4H16V14H2ZM5 7H13M5 11H6M9 11H10"
      ][root.kind]
    }
  }
}
