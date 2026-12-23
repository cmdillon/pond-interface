pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "." as Settings
import ".." as Shell
import "system" as System

Item {
  id: root

  required property real buttonX
  required property real buttonY
  property bool opened: false
  property bool confirming: false
  // Leave enough space for the hover label as well as the panel.
  readonly property bool opensLeft: width - buttonX - Settings.Style.sessionSize < 240
  readonly property Region blurRegion: Region {
    item: panel.visible && panel.opacity > Shell.PanelStyle.blurRevealOpacity ? panel : null
    radius: panel.radius
  }
  signal requested(string action)
  signal dismissed(bool keyboard)

  function open(keyboard) {
    opened = true;
    if (keyboard) choices.itemAt(0).forceActiveFocus();
    else forceActiveFocus();
  }

  function back(keyboard) {
    if (confirming) {
      confirming = false;
      if (keyboard) choices.itemAt(1).forceActiveFocus();
      else forceActiveFocus();
    } else {
      opened = false;
      dismissed(keyboard);
    }
  }

  function choose(action) {
    if (action === "logout") {
      confirming = true;
      cancel.forceActiveFocus();
    } else {
      requested(action);
    }
  }

  enabled: opened
  visible: opened || panel.opacity > 0
  onOpenedChanged: if (!opened) confirming = false
  Keys.onEscapePressed: event => { if (!event.isAutoRepeat) back(true); }
  Keys.onPressed: event => {
    if (!confirming && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
      const backKey = opensLeft ? Qt.Key_Right : Qt.Key_Left;
      if (!event.isAutoRepeat && event.key === backKey) back(true);
      event.accepted = true;
      return;
    }
    const first = confirming ? cancel : choices.itemAt(0);
    const second = confirming ? confirm : choices.itemAt(1);
    switch (event.key) {
      case Qt.Key_Up: case Qt.Key_Left: case Qt.Key_Backtab:
        (second.activeFocus ? first : second).forceActiveFocus();
        break;
      case Qt.Key_Down: case Qt.Key_Right: case Qt.Key_Tab:
        (first.activeFocus ? second : first).forceActiveFocus();
        break;
      case Qt.Key_Enter: case Qt.Key_Return: case Qt.Key_Space:
        if (!event.isAutoRepeat && (first.activeFocus || second.activeFocus))
          (first.activeFocus ? first : second).clicked();
        break;
      default: return;
    }
    event.accepted = true;
  }

  // Swallow outside clicks, including those over the other session actions.
  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.AllButtons
    onClicked: root.back(false)
  }

  Shell.Shadow {
    anchors.fill: panel
    opacity: panel.opacity
    cornerRadius: panel.radius
    shadows: Shell.PanelStyle.controlShadows
  }
  Shell.PanelBackground {
    id: panel
    objectName: "userMenu"
    x: root.opensLeft ? root.buttonX - width - 10 : root.buttonX + Settings.Style.sessionSize + 10
    y: root.buttonY
    width: 196
    height: Settings.Style.sessionSize
    visible: opacity > 0
    enabled: root.opened && !root.confirming
    opacity: root.opened ? 1 : 0
    scale: 0.96 + 0.04 * opacity
    transformOrigin: root.opensLeft ? Item.Right : Item.Left
    Behavior on opacity { NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic } }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

    Column {
      id: rows
      anchors.fill: parent
      anchors.margins: 8
      spacing: 8
      Repeater {
        id: choices
        model: Settings.State.userActions
        delegate: Rectangle {
          id: row
          required property var modelData
          signal clicked
          objectName: "session-" + modelData.action
          width: parent.width
          height: (rows.height - rows.spacing) / 2
          radius: Settings.Style.radius
          color: hover.hovered || activeFocus ? Shell.PanelStyle.drawerHover : Shell.PanelStyle.drawerFill
          Behavior on color { ColorAnimation { duration: Settings.Style.hoverDuration; easing.type: Easing.InOutCubic } }
          Accessible.role: Accessible.MenuItem
          Accessible.name: modelData.name
          Accessible.onPressAction: if (enabled) clicked()
          onClicked: root.choose(modelData.action)
          Image {
            x: 17; anchors.verticalCenter: parent.verticalCenter
            width: 22; height: 22; sourceSize: Qt.size(44, 44)
            source: row.modelData.source
          }
          Text {
            x: 53; anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.name
            color: Shell.Theme.colors.text
            font.family: Shell.Theme.fontFamily; font.pixelSize: 17
            font.weight: Font.Medium; font.letterSpacing: -0.25
          }
          HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
          TapHandler { onTapped: row.clicked() }
        }
      }
    }
  }

  Rectangle {
    anchors.fill: parent
    enabled: root.confirming
    visible: root.confirming || opacity > 0
    opacity: root.confirming ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic } }
    color: Qt.alpha(Settings.Style.overlay, 0.72)
    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.AllButtons
      onClicked: root.back(false)
    }

    Rectangle {
      objectName: "logoutConfirmation"
      anchors.centerIn: parent
      scale: 0.96 + 0.04 * parent.opacity
      width: 344; height: buttons.y + buttons.height + 25
      radius: Shell.PanelStyle.radius
      color: Settings.Style.card; border.color: Qt.rgba(1, 1, 1, 0.15)
      Accessible.role: Accessible.Dialog
      Accessible.name: title.text
      Accessible.description: warning.text
      Shell.Shadow { anchors.fill: parent; z: -1; cornerRadius: parent.radius; shadows: Shell.PanelStyle.controlShadows }
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
      Text {
        id: title
        x: 25; y: 25
        text: "Log out?"
        color: Shell.Theme.colors.text
        font.family: Shell.Theme.titleFontFamily; font.pixelSize: 24; font.letterSpacing: -0.48
      }
      Text {
        id: warning
        x: 25; y: title.y + title.height + 8; width: parent.width - 50
        text: "This will close your apps and return you to the login screen. Unsaved work may be lost."
        color: Shell.Theme.colors.text; opacity: 0.7
        font.family: Shell.Theme.fontFamily; font.pixelSize: 14
        wrapMode: Text.WordWrap; lineHeight: 21; lineHeightMode: Text.FixedHeight
      }
      Row {
        id: buttons
        x: 25; y: warning.y + warning.height + 24; spacing: 8
        System.Pill {
          id: cancel
          width: 143; text: "Cancel"
          border.width: activeFocus ? 1 : 0; border.color: Shell.PanelStyle.accent
          onClicked: root.back(true)
        }
        System.Pill {
          id: confirm
          objectName: "confirmLogout"
          width: 143; text: "Log out"; primary: true
          border.width: activeFocus ? 2 : 0; border.color: Shell.Theme.colors.text
          onClicked: if (root.opened && root.confirming) root.requested("logout")
        }
      }
    }
  }
}
