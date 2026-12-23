pragma ComponentBehavior: Bound

import QtQuick
import "." as Settings
import ".." as Shell
import "appearance" as Appearance
import "bluetooth" as Bluetooth
import "display" as Display
import "information" as Information
import "manual" as Manual
import "system" as System
import "../battery" as Battery
import "../polkit" as Polkit
import "../updates" as Updates
import Quickshell
import Quickshell.Wayland

PanelWindow {
  id: root

  required property var menuScreen

  property bool presented: false
  property int revealStep: -1
  property var revealRanks: []
  readonly property int cardCount: primaryButtons.length + 1 + Settings.State.powerActions.length

  readonly property bool targetOpen: Settings.State.opened
      && Settings.State.outputName === (menuScreen ? menuScreen.name : "")
  readonly property bool cardsOpen: targetOpen && Settings.State.page === ""
  readonly property bool modalOpen: targetOpen && Settings.State.page !== ""
  readonly property bool blockedByExternalDialog: Appearance.State.pickingWallpaper
      || Shell.NiriMsg.systemDialogOpen
  property string pendingDialogAddress: ""

  readonly property var primaryButtons: [
    {
      slot: 0, x: 0, y: 0, name: "Appearance", page: "appearance",
      source: Qt.resolvedUrl("../assets/settings/appearance.svg"),
      boxWidth: 48, boxHeight: 48, iconWidth: 48, iconHeight: 48
    },
    {
      slot: 1, x: 274, y: 0, name: "Bluetooth", page: "bluetooth",
      source: Qt.resolvedUrl("../assets/settings/bluetooth.svg"),
      boxWidth: 30, boxHeight: 48, iconWidth: 30, iconHeight: 48
    },
    {
      slot: 2, x: 0, y: 274, name: "System", page: "system",
      source: Qt.resolvedUrl("../assets/settings/system.svg"),
      boxWidth: 48, boxHeight: 48, iconWidth: 42, iconHeight: 36
    },
    {
      slot: 3, x: 274, y: 274, name: "Information", page: "information",
      source: Qt.resolvedUrl("../assets/settings/information.svg"),
      boxWidth: 48, boxHeight: 48, iconWidth: 48, iconHeight: 48
    }
  ]

  screen: menuScreen
  visible: presented && !blockedByExternalDialog
  color: "transparent"
  BackgroundEffect.blurRegion: Shell.Theme.translucent ? cardBlur : null
  onWidthChanged: cardBlur.changed()
  onHeightChanged: cardBlur.changed()
  onVisibleChanged: {
    if (visible) {
      cardBlur.changed();
      if (modalOpen && modal.currentItem)
        Qt.callLater(() => { if (root.visible && root.modalOpen && modal.currentItem) modal.focusPage(); });
    }
  }
  Region {
    id: cardBlur
    regions: Array.from(composition.children).concat(profileSelector, tray, modal, sessionMenu)
        .filter(Boolean).map(item => item.blurRegion).filter(Boolean)
  }

  anchors {
    left: true
    right: true
    top: true
    bottom: true
  }

  // Stay below WlrLayer.Overlay so Pond's Polkit modal, notifications, battery alerts, and OSDs always render above Settings.
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.namespace: "pond-settings-"
      + (screen ? screen.name : "unknown")
  WlrLayershell.keyboardFocus: visible && root.targetOpen && !Polkit.State.active
      ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  WlrLayershell.exclusionMode: ExclusionMode.Ignore

  mask: Region {
    x: 0
    y: 0
    width: root.visible ? root.width : 0
    height: root.visible ? root.height : 0
  }

  onTargetOpenChanged: {
    if (targetOpen)
      beginOpen();
    else
      beginClose();
  }
  onCardsOpenChanged: {
    if (cardsOpen) beginOpen();
    else sessionMenu.opened = false;
  }
  Connections {
    target: Polkit.State
    function onActiveChanged() {
      if (!Polkit.State.active && root.visible && root.modalOpen && modal.currentItem)
        Qt.callLater(() => { if (root.visible && root.modalOpen && modal.currentItem) modal.focusPage(); });
    }
  }
  Connections {
    target: Shell.NiriMsg
    function onSystemDialogOpened(address) {
      if (!root.presented) return;
      root.pendingDialogAddress = address;
      dialogFocusTimer.restart();
    }
  }
  Timer {
    id: dialogFocusTimer
    interval: 40
    onTriggered: {
      const addr = root.pendingDialogAddress;
      root.pendingDialogAddress = "";
      if (addr && Shell.NiriMsg.systemDialogOpen)
        Shell.NiriMsg.focusAddress(addr);
    }
  }

  Rectangle {
    anchors.fill: parent
    color: Settings.Style.overlay
    opacity: root.targetOpen ? Settings.Style.overlayOpacity : 0

    Behavior on opacity {
      NumberAnimation {
        duration: Settings.Style.closeDuration
        easing.type: Easing.OutCubic
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: root.targetOpen
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    onClicked: Settings.State.close()
  }

  Item {
    id: composition
    z: 2
    width: 675
    height: 538
    anchors.centerIn: parent
    clip: false
    enabled: root.cardsOpen
    visible: opacity > 0
    opacity: root.cardsOpen ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic } }

    Repeater {
      model: root.primaryButtons

      delegate: CategoryButton {
        required property var modelData

        x: modelData.x
        y: modelData.y
        width: 264
        height: 264
        iconSource: modelData.source
        iconBoxWidth: modelData.boxWidth
        iconBoxHeight: modelData.boxHeight
        iconWidth: modelData.iconWidth
        iconHeight: modelData.iconHeight
        accessibleName: modelData.name
        onClicked: Settings.State.openPage(modelData.page)
        revealed: root.cardsOpen
            && root.revealStep >= root.revealRanks[modelData.slot]
      }
    }

    SessionButton {
      id: userButton
      objectName: "userSessionButton"
      x: 548
      iconSource: Qt.resolvedUrl("../assets/settings/user.svg")
      hoverColor: "#FFE51D"; hoverControlColor: "#632B0F"
      label: "Lock / Log out"; labelWidth: 220
      accessibleName: "Lock or log out"
      hasMenu: true
      expanded: sessionMenu.opened
      opensLeft: sessionMenu.opensLeft
      revealed: root.cardsOpen && root.revealStep >= root.revealRanks[4]
      onClicked: sessionMenu.open(activeFocus)
      Keys.onRightPressed: if (!opensLeft) sessionMenu.open(true)
      Keys.onLeftPressed: if (opensLeft) sessionMenu.open(true)
      Keys.onEscapePressed: Settings.State.close()
    }

    Repeater {
      model: Settings.State.powerActions

      delegate: SessionButton {
        required property var modelData
        readonly property bool afterUpdate: Updates.State.status === "updating" && !!modelData.updatingName

        x: 548
        y: modelData.y
        width: Settings.Style.sessionSize
        height: Settings.Style.sessionSize
        iconSource: modelData.source
        iconWidth: modelData.iconWidth
        iconHeight: modelData.iconHeight
        showStatusDot: modelData.dot
        highlighted: modelData.action === "reboot" && updateBadge.restartHovered
        hoverColor: modelData.hover
        hoverControlColor: modelData.control
        label: !afterUpdate ? modelData.name
            : Updates.State.pending === modelData.action ? modelData.pendingName : modelData.updatingName
        labelWidth: modelData.labelWidth
        accessibleName: modelData.name
        revealed: root.cardsOpen
            && root.revealStep >= root.revealRanks[modelData.slot]
        onClicked: afterUpdate ? Updates.State.after(modelData.action)
            : Settings.State.requestSessionAction(modelData.action)
      }
    }
  }

  Updates.Badge {
    id: updateBadge
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 15
    visible: root.cardsOpen && status !== ""
  }

  Battery.ProfileSelector {
    id: profileSelector
    z: 2
    anchors.right: parent.right
    anchors.rightMargin: 10
    anchors.verticalCenter: parent.verticalCenter
    enabled: root.cardsOpen
    visible: opacity > 0
    opacity: root.cardsOpen ? 1 : 0
    Keys.onEscapePressed: Settings.State.close()
    Behavior on opacity {
      NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic }
    }
  }

  Tray {
    id: tray
    z: 3
    anchors.fill: parent
    enabled: root.cardsOpen
    visible: opacity > 0
    opacity: root.cardsOpen ? 1 : 0
    Behavior on opacity {
      NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic }
    }
  }

  SessionMenu {
    id: sessionMenu
    z: 4
    anchors.fill: parent
    buttonX: composition.x + userButton.x
    buttonY: composition.y + userButton.y
    onRequested: action => Settings.State.requestSessionAction(action)
    onDismissed: keyboard => {
      if (keyboard) userButton.forceActiveFocus();
      else keyboardTarget.forceActiveFocus();
    }
  }

  Settings.Modal {
    id: modal
    z: 3
    anchors.centerIn: parent
    opened: root.modalOpen
    categoryTitle: root.primaryButtons.find(button => button.page === modal.displayed[0]?.name)?.name ?? ""
    pages: Object.assign({}, Settings.State.networkExtension?.pages, Settings.State.mouseExtension?.pages, {
      appearance: appearancePage, wallpaper: wallpaperPage, display: displayPage, arrange: arrangePage,
      information: informationPage, manual: manualPage, updates: updatesPage, system: systemPage,
      bluetooth: bluetoothPage, nearbyBluetooth: nearbyBluetoothPage, bluetoothDevice: bluetoothDevicePage,
      mouse: mousePage, zoom: zoomPage, keybinds: keybindsPage, password: passwordPage, lock: lockPage,
      security: securityPage, fingerprints: fingerprintsPage, enroll: enrollPage,
      keyboard: keyboardPage, time: timePage, timezone: timezonePage
    })
    onXChanged: cardBlur.changed()
    onYChanged: cardBlur.changed()
    onScaleChanged: cardBlur.changed()
  }
  Rectangle {
    objectName: "settingsToast"
    z: 3
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: modal.top; anchors.bottomMargin: 32
    width: toastLabel.x + toastLabel.width + 12; height: 32; radius: 16
    color: Shell.Theme.colors.accent
    visible: opacity > 0
    opacity: toastTimer.running && root.modalOpen ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic } }
    Shell.Shadow { anchors.fill: parent; z: -1; cornerRadius: 16; shadows: Shell.PanelStyle.controlShadows }
    Image {
      x: 8; y: 6; width: 20; height: 20; sourceSize: Qt.size(40, 40)
      source: Qt.resolvedUrl("../assets/check.svg")
    }
    Text {
      id: toastLabel
      x: 34; anchors.baseline: parent.top; anchors.baselineOffset: 21
      color: "black"
      font.family: Shell.Theme.fontFamily; font.weight: Font.Medium; font.pixelSize: 13
    }
    Timer { id: toastTimer; interval: 3000 }
    Connections {
      target: Settings.State
      function onToast(text) { toastLabel.text = text; toastTimer.restart(); }
    }
  }
  Component { id: displayPage; Display.Panel {} }
  Component { id: arrangePage; Display.Arrange {} }
  Component { id: appearancePage; Appearance.Panel {} }
  Component { id: wallpaperPage; Appearance.WallpaperPicker {} }
  Component { id: informationPage; Information.Panel {} }
  Component { id: systemPage; System.Panel {} }
  Component { id: bluetoothPage; Bluetooth.Panel {} }
  Component { id: nearbyBluetoothPage; Bluetooth.Nearby {} }
  Component { id: bluetoothDevicePage; Bluetooth.Device {} }
  Component { id: mousePage; System.Mouse {} }
  Component { id: zoomPage; System.Zoom {} }
  Component { id: keybindsPage; System.Keybinds {} }
  Component { id: passwordPage; System.Password {} }
  Component { id: securityPage; System.Security {} }
  Component { id: fingerprintsPage; System.Fingerprints {} }
  Component { id: enrollPage; System.Enroll {} }
  Component { id: lockPage; System.Lock {} }
  Component {
    id: keyboardPage
    System.Picker {
      title: "Keyboard language"; placeholder: "Search languages"; multiple: true
      options: System.State.languages; selected: System.State.selectedLanguages
      onPicked: id => System.State.toggleLanguage(id)
    }
  }
  Component { id: timePage; System.Time {} }
  Component {
    id: timezonePage
    System.Picker {
      title: "Timezone"; placeholder: "Search timezone"
      options: System.State.timezones; selected: [System.State.timezone]
      onPicked: id => System.State.setTimezone(id)
    }
  }
  Component { id: manualPage; Manual.Panel {} }
  Component { id: updatesPage; Updates.Panel {} }
  Item {
    id: keyboardTarget
    focus: root.cardsOpen
    Keys.onEscapePressed: Settings.State.close()
  }

  Timer {
    id: revealTimer
    interval: Settings.Style.staggerInterval
    repeat: true
    onTriggered: {
      if (root.revealStep >= root.cardCount - 1) {
        stop();
        return;
      }
      root.revealStep += 1;
    }
  }

  Timer {
    id: closeCleanup
    interval: Settings.Style.closeDuration
    onTriggered: {
      if (!root.targetOpen)
        root.presented = false;
    }
  }

  function beginOpen() {
    closeCleanup.stop();
    revealTimer.stop();
    revealRanks = shuffledRanks();
    revealStep = -1;
    presented = true;
    Qt.callLater(function() {
      if (!root.targetOpen)
        return;
      root.revealStep = 0;
      revealTimer.restart();
    });
  }

  function beginClose() {
    revealTimer.stop();
    revealStep = -1;
    if (presented)
      closeCleanup.restart();
  }

  function shuffledRanks() {
    const order = Array.from({length: root.cardCount}, (_, index) => index);
    for (let index = order.length - 1; index > 0; --index) {
      const other = Math.floor(Math.random() * (index + 1));
      const held = order[index];
      order[index] = order[other];
      order[other] = held;
    }
    return order;
  }
}
