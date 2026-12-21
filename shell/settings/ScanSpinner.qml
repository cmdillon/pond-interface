import QtQuick
import QtQuick.Shapes
import ".." as Shell

Shape {
  id: spinner
  anchors.verticalCenter: parent.verticalCenter
  width: 14; height: 14
  Accessible.role: Accessible.Indicator
  ShapePath {
    strokeColor: Qt.alpha(Shell.Theme.colors.text, 0.7)
    strokeWidth: 1.6; capStyle: ShapePath.RoundCap
    fillColor: "transparent"
    PathAngleArc { centerX: 7; centerY: 7; radiusX: 5; radiusY: 5; startAngle: 0; sweepAngle: 270 }
  }
  RotationAnimator on rotation {
    running: spinner.visible
    from: 0; to: 360; duration: 850; loops: Animation.Infinite
  }
}
