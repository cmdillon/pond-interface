import QtQuick
import ".."
import "../settings/system" as System

Item {
  id: root
  property var stackController
  property bool interactive: false
  implicitWidth: PanelStyle.width
  implicitHeight: 216
  onInteractiveChanged: if (interactive) minutes.focusEditor()

  function start() {
    if (!startButton.interactive) return;
    System.Idle.setKeepAwake(Number(minutes.text));
    stackController.pop();
  }

  PanelBackground { anchors.fill: parent; stacked: true }
  Text {
    x: 19.5; y: 19.5
    text: "Custom duration"
    color: Theme.colors.text
    font.family: Theme.titleFontFamily
    font.pixelSize: 20
  }
  Text {
    x: 20; y: 76
    text: "Minutes (1–1440)"
    color: Theme.colors.text
    font.family: Theme.fontFamily
    font.weight: Font.Medium
    font.pixelSize: 13
  }
  Field {
    id: minutes
    x: 20; y: 98
    placeholderText: "Enter minutes"
    onAccepted: root.start()
  }
  ActionButton {
    id: startButton
    x: 20; y: 156
    width: PanelStyle.fieldWidth
    text: "Start timer"
    interactive: root.interactive && /^[0-9]{1,4}$/.test(minutes.text)
        && Number(minutes.text) >= 1 && Number(minutes.text) <= 1440
    onClicked: root.start()
  }
}
