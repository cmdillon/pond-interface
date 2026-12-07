import QtQuick
import Quickshell
import Quickshell.Wayland
import ".." as Shell
import "." as Capture

// Native Pond glass Capture Hub: Region / Monitor / Record Area / Record Screen / Color Picker.
// Uses Pond's Gramercy serif title, Onest sans, IBM Plex Mono hints, and theme-reactive GradientFill.
Scope {
  id: root

  readonly property var actions: [
    { id: "region",        key: "1", label: "Region",        sub: "Area shot",   icon: "region" },
    { id: "screen",        key: "2", label: "Monitor",       sub: "Full display", icon: "monitor" },
    { id: "record-region", key: "3", label: "Record Area",   sub: "Video clip",  icon: "rec-region" },
    { id: "record-screen", key: "4", label: "Record Screen", sub: "Full video",  icon: "rec-screen" },
    { id: "color",         key: "5", label: "Color",         sub: "Hex picker",  icon: "color" }
  ]

  function isTargetScreen(screenObj) {
    if (!screenObj) return false;
    const target = Capture.State.targetOutputName;
    if (target) return screenObj.name === target;
    return screenObj === Quickshell.screens[0];
  }

  // Click-away & keyboard capture layer (transparent, no blur so the desktop stays crisp).
  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      required property var modelData

      screen: modelData
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.namespace: "pond-capture-dismiss"
      WlrLayershell.keyboardFocus: Capture.State.barVisible && root.isTargetScreen(modelData)
          ? WlrKeyboardFocus.Exclusive
          : WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      visible: Capture.State.barVisible
      color: "transparent"

      Item {
        anchors.fill: parent
        focus: Capture.State.barVisible && root.isTargetScreen(modelData)

        Keys.onPressed: event => {
          if (event.key === Qt.Key_Escape) {
            Capture.State.closeBar();
            event.accepted = true;
          } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            Capture.State.selectedIndex = (Capture.State.selectedIndex + root.actions.length - 1) % root.actions.length;
            event.accepted = true;
          } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab) {
            Capture.State.selectedIndex = (Capture.State.selectedIndex + 1) % root.actions.length;
            event.accepted = true;
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (Capture.State.recording)
              Capture.State.launch("stop");
            else
              Capture.State.launch(root.actions[Capture.State.selectedIndex].id);
            event.accepted = true;
          } else if (event.key === Qt.Key_A) {
            Capture.State.toggleAnnotate();
            event.accepted = true;
          } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
            const idx = event.key - Qt.Key_1;
            if (root.actions[idx])
              Capture.State.launch(root.actions[idx].id);
            event.accepted = true;
          }
        }

        MouseArea {
          anchors.fill: parent
          onClicked: Capture.State.closeBar()
        }
      }
    }
  }

  // Tightly-sized bottom-center frosted Pond glass dock (blurred by Hyprland).
  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: pillWin
      required property var modelData

      screen: modelData
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-capture-pill"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0
      anchors {
        bottom: true
      }
      margins {
        bottom: 34
      }
      visible: Capture.State.barVisible && root.isTargetScreen(modelData)
      color: "transparent"
      implicitWidth: dock.implicitWidth
      implicitHeight: dock.implicitHeight

      Rectangle {
        id: dock
        implicitWidth: mainCol.implicitWidth + 32
        implicitHeight: mainCol.implicitHeight + 28
        radius: 20
        color: Shell.Theme.colors.panelGradient ? "transparent" : Shell.Theme.colors.modalSurface
        border.width: 1
        border.color: Shell.Theme.colors.panelBorder
        antialiasing: true
        clip: true

        Shell.GradientFill {
          fill: Shell.Theme.colors.modalGradient || Shell.Theme.colors.panelGradient
        }

        // Pond hairline inner glass sheen
        Rectangle {
          anchors.fill: parent
          anchors.margins: 1
          radius: Math.max(0, dock.radius - 1)
          color: "transparent"
          border.width: 1
          border.color: Qt.rgba(1, 1, 1, 0.08)
        }

        Column {
          id: mainCol
          anchors.centerIn: parent
          spacing: 12

          // Header: Pond Gramercy serif title + Annotate toggle + Stop pill (when recording) + Close
          Item {
            width: tileRow.implicitWidth
            height: 28

            Row {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: 10

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Capture"
                font.family: Shell.Theme.titleFontFamily
                font.pixelSize: 20
                color: Shell.Theme.colors.text
              }

              // Active recording inline stop pill
              Rectangle {
                visible: Capture.State.recording
                anchors.verticalCenter: parent.verticalCenter
                height: 24
                width: stopRecRow.implicitWidth + 18
                radius: 12
                color: stopRecHover.containsMouse
                    ? Qt.rgba(0.96, 0.34, 0.40, 0.34)
                    : Qt.rgba(0.96, 0.34, 0.40, 0.20)
                border.width: 1
                border.color: Qt.rgba(1.0, 0.42, 0.46, 0.65)

                Behavior on color { ColorAnimation { duration: 110 } }

                Row {
                  id: stopRecRow
                  anchors.centerIn: parent
                  spacing: 6

                  Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7
                    height: 7
                    radius: 3.5
                    color: "#ff5560"
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: `Stop ${Capture.State.formattedTime}`
                    font.family: Shell.Theme.plexFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Shell.Theme.colors.text
                  }
                }

                MouseArea {
                  id: stopRecHover
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: Capture.State.launch("stop")
                }
              }
            }

            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: 8

              // Annotate in Satty toggle chip
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 26
                width: annotateRow.implicitWidth + 18
                radius: 13
                color: Capture.State.annotate
                    ? Shell.Theme.colors.selectFill
                    : (annotateMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill)
                border.width: 1
                border.color: Capture.State.annotate
                    ? Shell.Theme.colors.panelBorder
                    : Qt.alpha(Shell.Theme.colors.text, 0.12)

                Behavior on color { ColorAnimation { duration: 120 } }

                Row {
                  id: annotateRow
                  anchors.centerIn: parent
                  spacing: 6

                  Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7
                    height: 7
                    radius: 3.5
                    color: Capture.State.annotate
                        ? Shell.Theme.colors.todayFill
                        : Qt.alpha(Shell.Theme.colors.text, 0.32)
                    Behavior on color { ColorAnimation { duration: 120 } }
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Capture.State.annotate ? "Annotate: On" : "Annotate: Off"
                    font.family: Shell.Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Capture.State.annotate
                        ? Shell.Theme.colors.text
                        : Qt.alpha(Shell.Theme.colors.text, 0.65)
                  }
                }

                MouseArea {
                  id: annotateMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: Capture.State.toggleAnnotate()
                }
              }

              // Minimal Pond close button
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                radius: 13
                color: closeMouse.containsMouse
                    ? Shell.Theme.colors.drawerHover
                    : Shell.Theme.colors.drawerFill
                border.width: 1
                border.color: Shell.Theme.colors.closeBorder

                Behavior on color { ColorAnimation { duration: 110 } }

                Text {
                  anchors.centerIn: parent
                  text: "×"
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 15
                  color: Shell.Theme.colors.closeGlyph
                }

                MouseArea {
                  id: closeMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: Capture.State.closeBar()
                }
              }
            }
          }

          // 5 tactile Pond capture tiles
          Row {
            id: tileRow
            spacing: 8

            Repeater {
              model: root.actions

              delegate: Rectangle {
                id: tile
                required property var modelData
                required property int index

                readonly property bool isSelected: Capture.State.selectedIndex === index
                readonly property bool isHovered: tileMouse.containsMouse
                readonly property bool isRec: modelData.id === "record-region" || modelData.id === "record-screen"

                width: 108
                height: 82
                radius: 14
                color: isHovered
                    ? Shell.Theme.colors.drawerHover
                    : (isSelected ? Shell.Theme.colors.selectFill : Shell.Theme.colors.drawerFill)
                border.width: 1
                border.color: isHovered || isSelected
                    ? Shell.Theme.colors.panelBorder
                    : Qt.alpha(Shell.Theme.colors.text, 0.08)

                Behavior on color { ColorAnimation { duration: 110 } }
                Behavior on border.color { ColorAnimation { duration: 110 } }

                // Shortcut badge (1–5) in IBM Plex Mono
                Text {
                  anchors.top: parent.top
                  anchors.right: parent.right
                  anchors.topMargin: 7
                  anchors.rightMargin: 9
                  text: tile.modelData.key
                  font.family: Shell.Theme.plexFontFamily
                  font.pixelSize: 10
                  color: Qt.alpha(Shell.Theme.colors.text, isHovered || isSelected ? 0.75 : 0.40)
                }

                Column {
                  anchors.centerIn: parent
                  anchors.verticalCenterOffset: 2
                  spacing: 6

                  // Crisp Pond-weight vector icon
                  Canvas {
                    id: iconCanvas
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 26
                    height: 22

                    readonly property color strokeColor: Shell.Theme.colors.text
                    readonly property string iconKind: tile.modelData.icon
                    onStrokeColorChanged: requestPaint()
                    Component.onCompleted: requestPaint()

                    onPaint: {
                      const ctx = getContext("2d");
                      ctx.reset();
                      ctx.strokeStyle = strokeColor;
                      ctx.fillStyle = strokeColor;
                      ctx.lineWidth = 1.6;
                      ctx.lineCap = "round";
                      ctx.lineJoin = "round";

                      if (iconKind === "region" || iconKind === "rec-region") {
                        // Corner brackets (viewfinder crop)
                        const l = 4, t = 3, r = 22, b = 19, arm = 5;
                        ctx.beginPath();
                        ctx.moveTo(l, t + arm); ctx.lineTo(l, t); ctx.lineTo(l + arm, t);
                        ctx.moveTo(r - arm, t); ctx.lineTo(r, t); ctx.lineTo(r, t + arm);
                        ctx.moveTo(r, b - arm); ctx.lineTo(r, b); ctx.lineTo(r - arm, b);
                        ctx.moveTo(l + arm, b); ctx.lineTo(l, b); ctx.lineTo(l, b - arm);
                        ctx.stroke();

                        if (iconKind === "rec-region") {
                          ctx.fillStyle = "#ff5560";
                          ctx.beginPath();
                          ctx.arc(13, 11, 3.4, 0, Math.PI * 2);
                          ctx.fill();
                        } else {
                          ctx.beginPath();
                          ctx.moveTo(13, 8.2); ctx.lineTo(13, 13.8);
                          ctx.moveTo(10.2, 11); ctx.lineTo(15.8, 11);
                          ctx.stroke();
                        }
                      } else if (iconKind === "monitor" || iconKind === "rec-screen") {
                        // Rounded monitor bezel + stand
                        ctx.beginPath();
                        ctx.roundedRect(3, 2.5, 20, 13.5, 2.8, 2.8);
                        ctx.stroke();
                        ctx.beginPath();
                        ctx.moveTo(9.5, 19.5); ctx.lineTo(16.5, 19.5);
                        ctx.moveTo(13, 16); ctx.lineTo(13, 19.5);
                        ctx.stroke();

                        if (iconKind === "rec-screen") {
                          ctx.fillStyle = "#ff5560";
                          ctx.beginPath();
                          ctx.arc(13, 9.2, 3.0, 0, Math.PI * 2);
                          ctx.fill();
                        }
                      } else if (iconKind === "color") {
                        // Clean minimalist eyedropper
                        ctx.beginPath();
                        ctx.moveTo(16.5, 3.5);
                        ctx.lineTo(20.5, 7.5);
                        ctx.moveTo(18.5, 5.5);
                        ctx.lineTo(9.5, 14.5);
                        ctx.lineTo(6.5, 17.5);
                        ctx.lineTo(5.5, 18.5);
                        ctx.lineTo(6.5, 15.5);
                        ctx.lineTo(15.5, 6.5);
                        ctx.stroke();
                        ctx.fillStyle = Shell.Theme.colors.todayFill;
                        ctx.beginPath();
                        ctx.arc(19.2, 16.2, 3.0, 0, Math.PI * 2);
                        ctx.fill();
                      }
                    }
                  }

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: tile.modelData.label
                    font.family: Shell.Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Shell.Theme.colors.text
                  }

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: tile.modelData.sub
                    font.family: Shell.Theme.fontFamily
                    font.pixelSize: 10
                    color: Qt.alpha(Shell.Theme.colors.text, 0.56)
                  }
                }

                MouseArea {
                  id: tileMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: Capture.State.selectedIndex = tile.index
                  onClicked: Capture.State.launch(tile.modelData.id)
                }
              }
            }
          }

          // Subtle keyboard hint footer
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "1–5 capture   ·   A toggle Satty   ·   Enter launch   ·   Esc close"
            font.family: Shell.Theme.plexFontFamily
            font.pixelSize: 10
            color: Qt.alpha(Shell.Theme.colors.text, 0.46)
          }
        }
      }
    }
  }
}
