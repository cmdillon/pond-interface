import QtQuick

// Holding a finger down stands in for a right click, as in the Settings tray.
MouseArea {
  id: area
  property bool longPressed: false
  signal used(int button)
  cursorShape: Qt.PointingHandCursor
  onPressed: longPressed = false
  onClicked: mouse => { if (!longPressed) used(mouse.button); }
  TapHandler {
    acceptedDevices: PointerDevice.TouchScreen
    onLongPressed: { area.longPressed = true; area.used(Qt.RightButton); }
  }
}
