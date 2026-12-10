pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "." as Polkit
import ".." as Shell
import "../settings" as Settings

PanelWindow {
  id: root

  required property var menuScreen

  readonly property string screenName: menuScreen ? menuScreen.name : ""
  readonly property bool targetActive: Polkit.State.active
      && (Polkit.State.targetOutputName === "" || Polkit.State.targetOutputName === screenName)
  readonly property var flow: Polkit.State.flow
  readonly property string displayError: Polkit.State.errorMessage
      || (flow && flow.supplementaryIsError ? flow.supplementaryMessage : "")
  readonly property string displayInfo: flow && !flow.supplementaryIsError
      ? (flow.supplementaryMessage || "") : ""
  readonly property bool canSubmit: targetActive && flow !== null
      && flow.isResponseRequired && !Polkit.State.submitting && passwordField.text.length > 0

  property bool presented: false

  screen: menuScreen
  visible: presented
  color: "transparent"
  BackgroundEffect.blurRegion: Shell.Theme.translucent ? cardBlur : null
  onWidthChanged: cardBlur.changed()
  onHeightChanged: cardBlur.changed()

  Region {
    id: cardBlur
    item: root.targetActive && card.opacity > Shell.PanelStyle.blurRevealOpacity
        && card.color.a < 1 ? card : null
    radius: card.radius
  }

  anchors {
    left: true
    right: true
    top: true
    bottom: true
  }

  // Always render on Overlay so authentication prompts appear cleanly over Settings (Top) without hiding it.
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.namespace: "pond-polkit-" + (screenName || "unknown")
  WlrLayershell.keyboardFocus: root.targetActive
      ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  WlrLayershell.exclusionMode: ExclusionMode.Ignore

  mask: Region {
    x: 0
    y: 0
    width: root.presented ? root.width : 0
    height: root.presented ? root.height : 0
  }

  function focusInput() {
    if (!root.targetActive) return;
    Qt.callLater(() => {
      if (root.targetActive) passwordField.focusEditor();
    });
  }

  function submitPassword() {
    if (!canSubmit) return;
    const value = passwordField.text;
    passwordField.text = "";
    Polkit.State.submit(value);
  }

  onTargetActiveChanged: {
    if (targetActive) {
      closeCleanup.stop();
      passwordField.text = "";
      passwordField.revealed = false;
      presented = true;
      focusInput();
    } else if (presented) {
      passwordField.text = "";
      passwordField.revealed = false;
      closeCleanup.restart();
    }
  }

  Connections {
    target: Polkit.State
    function onErrorMessageChanged() {
      if (Polkit.State.errorMessage !== "" && root.targetActive) {
        passwordField.text = "";
        root.focusInput();
      }
    }
  }

  Connections {
    target: root.flow
    ignoreUnknownSignals: true
    function onIsResponseRequiredChanged() {
      if (root.flow && root.flow.isResponseRequired && root.targetActive)
        root.focusInput();
    }
  }

  Timer {
    id: closeCleanup
    interval: Settings.Style.closeDuration
    onTriggered: {
      if (!root.targetActive)
        root.presented = false;
    }
  }

  // Subtle scrim so the underlying Updates/Settings modal stays calmly visible behind the prompt.
  Rectangle {
    anchors.fill: parent
    color: "#000000"
    opacity: root.targetActive ? 0.32 : 0
    Behavior on opacity {
      NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: root.targetActive
    acceptedButtons: Qt.AllButtons
  }

  Rectangle {
    id: card
    objectName: "polkitModal"
    anchors.centerIn: parent
    width: 420
    height: contentCol.implicitHeight + 52
    radius: 32
    color: Shell.PanelStyle.modalGradient ? "transparent" : Shell.Theme.colors.modalSurface
    opacity: root.targetActive ? 1 : 0
    scale: root.targetActive ? 1 : 0.96

    Behavior on opacity {
      NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic }
    }
    onOpacityChanged: cardBlur.changed()
    onScaleChanged: cardBlur.changed()
    onXChanged: cardBlur.changed()
    onYChanged: cardBlur.changed()

    Keys.onEscapePressed: Polkit.State.cancel()

    Shell.GradientFill { fill: Shell.PanelStyle.modalGradient }
    Shell.Shadow {
      anchors.fill: parent
      z: -1
      cornerRadius: card.radius
      shadows: Shell.PanelStyle.frontShadows
    }
    Shell.PanelBorder {
      radius: card.radius
      color: Shell.PanelStyle.modalBorder
      visible: Shell.Theme.translucent
      z: 4
    }

    Shell.PanelCloseButton {
      x: parent.width - 20
      y: -13
      z: 5
      Accessible.role: Accessible.Button
      Accessible.name: "Cancel authentication"
      activeFocusOnTab: true
      Keys.onReturnPressed: Polkit.State.cancel()
      Keys.onSpacePressed: Polkit.State.cancel()
      onClicked: Polkit.State.cancel()
    }

    Column {
      id: contentCol
      x: 28
      y: 26
      width: parent.width - 56
      spacing: 14

      // Header row
      Row {
        width: parent.width
        spacing: 12

        Rectangle {
          width: 36
          height: 36
          radius: 12
          color: Qt.alpha("#cba6f7", 0.16)
          border.width: 1
          border.color: Qt.alpha("#cba6f7", 0.34)
          anchors.verticalCenter: parent.verticalCenter

          Image {
            anchors.centerIn: parent
            width: 18
            height: 18
            sourceSize: Qt.size(36, 36)
            source: Qt.resolvedUrl("../assets/lock.svg")
            layer.enabled: true
            layer.effect: MultiEffect {
              colorization: 1
              colorizationColor: "#cba6f7"
            }
          }
        }

        Column {
          width: parent.width - 48
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2

          Text {
            width: parent.width
            text: "Authentication required"
            color: Shell.Theme.colors.text
            font.family: Shell.Theme.titleFontFamily
            font.pixelSize: 21
            font.letterSpacing: -0.35
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            visible: text !== ""
            text: root.flow && root.flow.selectedIdentity
                ? (root.flow.selectedIdentity.displayName || "") : ""
            color: Shell.Theme.colors.text
            opacity: 0.58
            font.family: Shell.Theme.plexFontFamily
            font.pixelSize: 11
            elide: Text.ElideRight
          }
        }
      }

      // Prompt description from polkit
      Text {
        width: parent.width
        text: (root.flow && root.flow.message)
            ? root.flow.message
            : "Enter your password to continue."
        color: Shell.Theme.colors.text
        opacity: 0.82
        font.family: Shell.Theme.fontFamily
        font.pixelSize: 13
        lineHeight: 1.35
        wrapMode: Text.WordWrap
      }

      // Password input
      Column {
        width: parent.width
        spacing: 6

        Shell.Field {
          id: passwordField
          objectName: "polkitPasswordField"
          width: parent.width
          password: !(root.flow && root.flow.responseVisible)
          readOnly: Polkit.State.submitting || !(root.flow && root.flow.isResponseRequired)
          placeholderText: (root.flow && root.flow.inputPrompt)
              ? root.flow.inputPrompt.replace(/:\s*$/, "")
              : "Password"
          border.color: "#FA6D80"
          border.width: root.displayError !== "" ? 1 : 0
          onTextChanged: {
            if (text.length > 0 && Polkit.State.errorMessage !== "")
              Polkit.State.errorMessage = "";
          }
          onAccepted: root.submitPassword()
          Keys.onEscapePressed: Polkit.State.cancel()
        }

        Text {
          width: parent.width
          visible: root.displayError !== "" || root.displayInfo !== ""
          text: root.displayError !== "" ? root.displayError : root.displayInfo
          color: root.displayError !== "" ? "#FA6D80" : Qt.alpha(Shell.Theme.colors.text, 0.68)
          font.family: Shell.Theme.fontFamily
          font.weight: Font.Medium
          font.pixelSize: 12
          wrapMode: Text.WordWrap
        }
      }

      // Action buttons
      Row {
        anchors.right: parent.right
        spacing: 8

        Rectangle {
          id: cancelBtn
          width: cancelText.implicitWidth + 28
          height: 40
          radius: 12
          color: cancelHover.hovered || activeFocus
              ? Shell.PanelStyle.controlHover : Shell.PanelStyle.controlFill
          border.width: 1
          border.color: activeFocus ? Qt.alpha("#cba6f7", 0.55) : Shell.PanelStyle.outline
          activeFocusOnTab: true
          Accessible.role: Accessible.Button
          Accessible.name: "Cancel"
          Accessible.onPressAction: Polkit.State.cancel()
          Keys.onReturnPressed: Polkit.State.cancel()
          Keys.onSpacePressed: Polkit.State.cancel()
          Keys.onEscapePressed: Polkit.State.cancel()

          Text {
            id: cancelText
            anchors.centerIn: parent
            text: "Cancel"
            color: Shell.Theme.colors.text
            opacity: 0.85
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.Medium
          }

          HoverHandler { id: cancelHover; cursorShape: Qt.PointingHandCursor }
          TapHandler { onTapped: Polkit.State.cancel() }
        }

        Rectangle {
          id: authBtn
          width: authText.implicitWidth + 32
          height: 40
          radius: 12
          color: authHover.hovered || activeFocus ? "#d6b8fb" : "#cba6f7"
          opacity: root.canSubmit ? 1 : 0.4
          border.width: activeFocus ? 1 : 0
          border.color: Shell.Theme.colors.text
          activeFocusOnTab: root.canSubmit
          Accessible.role: Accessible.Button
          Accessible.name: authText.text
          Accessible.onPressAction: root.submitPassword()
          Keys.onReturnPressed: root.submitPassword()
          Keys.onSpacePressed: root.submitPassword()
          Keys.onEscapePressed: Polkit.State.cancel()

          Text {
            id: authText
            anchors.centerIn: parent
            text: Polkit.State.submitting ? "Verifying…" : "Authenticate"
            color: "#2b1347"
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
          }

          HoverHandler { id: authHover; enabled: root.canSubmit; cursorShape: Qt.PointingHandCursor }
          TapHandler { onTapped: root.submitPassword() }
        }
      }
    }
  }
}
