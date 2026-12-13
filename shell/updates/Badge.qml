import QtQuick
import QtQuick.Effects
import "." as Updates
import ".." as Shell
import "../settings" as Settings

Rectangle {
  id: root
  signal rightClicked
  readonly property alias hovered: pointer.containsMouse
  readonly property string status: Updates.State.status
  readonly property bool actionable: true
  readonly property bool restartHovered: status === "restart" && pointer.containsMouse
  readonly property color accent: status === "complete" ? "#cef058" : "#cba6f7"
  readonly property color foreground: restartHovered ? "#3f1d68" : accent

  function activate() {
    if (status === "available" || status === "updating") Updates.State.openUpdates("pending");
    else if (status === "complete") Updates.State.openUpdates("history");
    else if (status === "restart") Settings.State.requestSessionAction("reboot");
  }

  readonly property string displayText: {
    if (status === "available") {
      return Updates.State.packageCount > 0
          ? "Update available · " + Updates.State.packageCount
          : "Update available";
    }
    if (status === "updating") {
      if (Updates.State.liveCompletedCount > 0 && Updates.State.liveDisplayTotal > 0)
        return "Updating · " + Updates.State.liveCompletedCount + "/" + Updates.State.liveDisplayTotal;
      return "Updating";
    }
    if (status === "complete") return "Update complete";
    if (status === "restart") return "Restart recommended";
    return "";
  }

  readonly property string hoverHint: {
    if (status === "restart") return "Click to restart";
    if (status === "updating") return "Click to view live progress";
    if (status === "complete") return "Click to view what updated";
    return "";
  }

  implicitWidth: content.width + 24
  implicitHeight: 40
  radius: 8
  color: restartHovered ? accent : Qt.alpha(accent, pointer.containsMouse ? 0.16 : 0.1)
  activeFocusOnTab: actionable
  Accessible.role: Accessible.Button
  Accessible.name: label.text
  Accessible.onPressAction: activate()
  Keys.onReturnPressed: activate()
  Keys.onSpacePressed: activate()

  Row {
    id: content
    anchors.centerIn: parent
    spacing: 6

    Image {
      anchors.verticalCenter: parent.verticalCenter
      visible: root.status === "complete"
      source: Qt.resolvedUrl("../assets/updates/complete.svg")
    }
    Image {
      anchors.verticalCenter: parent.verticalCenter
      visible: root.status === "restart"
      source: Qt.resolvedUrl("../assets/updates/restart.svg")
      layer.enabled: true
      layer.effect: MultiEffect { colorization: 1; colorizationColor: root.foreground }
    }
    Updates.Indicator {
      anchors.verticalCenter: parent.verticalCenter
      visible: root.status === "updating"
    }
    Text {
      id: label
      anchors.verticalCenter: parent.verticalCenter
      text: root.displayText
      color: root.foreground
      font.family: Shell.Theme.fontFamily
      font.pixelSize: 13
      font.weight: Font.Medium
    }
    Image {
      anchors.verticalCenter: parent.verticalCenter
      visible: root.status === "available"
      source: Qt.resolvedUrl("../assets/updates/available.svg")
    }
  }

  Text {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.baseline: parent.top
    anchors.baselineOffset: -14
    visible: pointer.containsMouse && root.hoverHint !== ""
    text: root.hoverHint
    color: root.accent
    font.family: Shell.Theme.fontFamily
    font.pixelSize: 13
    font.weight: Font.Medium
  }

  MouseArea {
    id: pointer
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: Qt.PointingHandCursor
    onClicked: mouse => {
      if (mouse.button === Qt.RightButton) root.rightClicked();
      else root.activate();
    }
  }
}
