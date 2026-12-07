import QtQuick
import Quickshell
import Quickshell.Wayland
import ".." as Shell
import "." as Capture

// Floating Pond-themed recording indicator pill.
// - Region recordings outside the top-right corner: stays visible so it never enters the video.
// - Full-screen (or overlapping) recordings: stays completely hidden so the video is spotless,
//   and peeks smoothly when you bump the top-right screen edge (or stop anytime via Super+Shift+R).
Variants {
  model: Quickshell.screens

  delegate: Scope {
    id: scope
    required property var modelData

    property bool peekActive: false

    Timer {
      id: hideDelay
      interval: 260
      repeat: false
      onTriggered: scope.peekActive = false
    }

    Connections {
      target: Capture.State
      function onRecordingChanged() {
        if (!Capture.State.recording) {
          hideDelay.stop();
          scope.peekActive = false;
        }
      }
    }

    // Invisible 4px top-right hot-edge sensor (no blur, zero pixels painted)
    PanelWindow {
      screen: scope.modelData
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-recording-edge"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0
      anchors {
        top: true
        right: true
      }
      visible: Capture.State.recording && Capture.State.pillAutoHide && !scope.peekActive
      color: "transparent"
      implicitWidth: 220
      implicitHeight: 5

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onEntered: {
          hideDelay.stop();
          scope.peekActive = true;
        }
      }
    }

    PanelWindow {
      id: win
      screen: scope.modelData
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-recording-pill"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0
      anchors {
        top: true
        right: true
      }
      margins {
        top: 14
        right: 16
      }

      visible: Capture.State.recording && (!Capture.State.pillAutoHide || scope.peekActive)
      color: "transparent"
      implicitWidth: pill.implicitWidth
      implicitHeight: pill.implicitHeight

      Rectangle {
        id: pill
        implicitWidth: contentRow.implicitWidth + 24
        implicitHeight: 34
        radius: height / 2
        color: Shell.Theme.colors.panelGradient ? "transparent" : Shell.Theme.colors.menuSurface
        border.width: 1
        border.color: hoverArea.containsMouse
            ? Qt.rgba(0.95, 0.34, 0.40, 0.72)
            : Shell.Theme.colors.panelBorder
        antialiasing: true

        Behavior on border.color {
          ColorAnimation { duration: 120 }
        }

        Shell.GradientFill {
          fill: Shell.Theme.colors.panelGradient
        }

        // Subtle hover tint (matches pill radius so outer corners stay alpha=0 for Hyprland blur)
        Rectangle {
          anchors.fill: parent
          radius: pill.radius
          antialiasing: true
          color: hoverArea.containsMouse ? Qt.rgba(0.95, 0.34, 0.40, 0.14) : "transparent"
          Behavior on color {
            ColorAnimation { duration: 120 }
          }
        }

        // Subtle inner sheen matching Pond glass panels
        Rectangle {
          anchors.fill: parent
          anchors.margins: 1
          radius: Math.max(0, pill.radius - 1)
          color: "transparent"
          border.width: 1
          border.color: Qt.rgba(1, 1, 1, 0.08)
        }

        Row {
          id: contentRow
          anchors.centerIn: parent
          spacing: 9

          // Pulsing record indicator dot
          Item {
            width: 10
            height: 10
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
              anchors.centerIn: parent
              width: 10
              height: 10
              radius: 5
              color: Qt.rgba(1.0, 0.33, 0.38, 0.30)
              scale: recDot.opacity > 0.6 ? 1.35 : 0.9
              Behavior on scale {
                NumberAnimation { duration: 550; easing.type: Easing.InOutSine }
              }
            }

            Rectangle {
              id: recDot
              anchors.centerIn: parent
              width: 8
              height: 8
              radius: 4
              color: "#ff5560"

              SequentialAnimation on opacity {
                running: win.visible
                loops: Animation.Infinite
                NumberAnimation { from: 1.0; to: 0.32; duration: 650; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.32; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
              }
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "REC"
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.DemiBold
            font.letterSpacing: 0.9
            color: Shell.Theme.colors.text
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Capture.State.formattedTime
            font.family: Shell.Theme.plexFontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
            color: Qt.alpha(Shell.Theme.colors.text, 0.88)
          }

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: 14
            color: Qt.alpha(Shell.Theme.colors.text, 0.16)
          }

          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: 8
              height: 8
              radius: 2
              color: hoverArea.containsMouse ? "#ff5560" : Qt.alpha(Shell.Theme.colors.text, 0.78)
              Behavior on color {
                ColorAnimation { duration: 120 }
              }
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "Stop"
              font.family: Shell.Theme.fontFamily
              font.pixelSize: 11
              font.weight: Font.Medium
              color: hoverArea.containsMouse ? Shell.Theme.colors.text : Qt.alpha(Shell.Theme.colors.text, 0.78)
            }
          }
        }

        MouseArea {
          id: hoverArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: hideDelay.stop()
          onExited: if (Capture.State.pillAutoHide) hideDelay.restart()
          onClicked: Capture.State.stop()
        }
      }
    }
  }
}
