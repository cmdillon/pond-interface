import QtQuick
import Quickshell
import Quickshell.Wayland
import "audio" as Audio
import "awake" as Awake
import "bluetooth" as Bluetooth
import "settings" as Settings
import "polkit" as Polkit
import "wifi" as Wifi
import "calendar" as Calendar
import "media" as Media
import "monitor" as Monitor
import "minimap" as Minimap
import "notifications" as Notifications
import "installs" as Installs
import "tray" as Tray
import "screenshot" as Screenshot
import "capture" as Capture

PanelWindow {
  id: root
  required property bool expanded
  property bool pinned: false
  property bool edgeReveal: true
  property string popup: ""
  property real collapseProgress: expanded ? 0 : 1
  property bool hoverRevealed: false
  property bool osdPeeking: false
  readonly property bool revealed: pinned
      || (edgeReveal && hoverRevealed)
      || osdPeeking
      || panelOpen
      || popup !== ""
      || Notifications.State.panelOpen
      || workspacesCard.dragSession.active
      || keyboardFeedback.visible
      || Screenshot.State.peekOutput === root.screen.name
  property real revealProgress: revealed ? 1 : 0
  signal toggleRequested
  readonly property real cardWidth: controls.width
  readonly property real slideX: Theme.lerp(
      -(Theme.sidebarOuterMargin + cardWidth + 20),
      Theme.sidebarOuterMargin,
      revealProgress)
  readonly property real notificationCardCenterY: mainStack.y + notificationCard.y + 24
  readonly property bool fullscreenCovered: controls.fullscreenCovered

  onPinnedChanged: {
    if (!pinned) {
      dismissPanels();
      popup = "";
      hoverRevealed = false;
      hideDelay.stop();
    }
  }

  Timer {
    id: hideDelay
    interval: 260
    onTriggered: root.hoverRevealed = false
  }

  Timer {
    id: osdPeekTimer
    interval: 1800
    onTriggered: root.osdPeeking = false
  }

  Behavior on revealProgress {
    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
  }
  onRevealProgressChanged: cardBlur.changed()

  readonly property real panelX: Theme.sidebarOuterMargin + cardWidth + Theme.sidebarCardGap
  readonly property bool panelOpen: activePanel !== null
  readonly property bool screenshotDragging: Screenshot.State.dragging
  readonly property var activePanel: Object.values(panels).find(panel => panel.opened) ?? null
  property string pendingPanel: ""
  readonly property var panels: ({power: powerPanel, wifi: wifiPanel, awake: awakePanel, audio: audioPanel, bluetooth: bluetoothPanel, monitor: monitorPanel,
    tray: trayPanel, trayMenu: trayMenu, screenshots: screenshotPanel})

  function dismissPanels() {
    panelSwitchDelay.stop();
    pendingPanel = "";
    for (const panel of Object.values(panels)) panel.closeAll();
  }

  function togglePanel(name) {
    const panel = panels[name];
    if (!panel) return;
    const wasOpen = panel.opened;
    const wasVisible = Object.values(panels).some(item => item.visible);
    dismissPanels();
    if (wasOpen) return;
    Settings.State.close();
    popup = "";
    Notifications.State.closePanel();
    if (wasVisible) {
      pendingPanel = name;
      panelSwitchDelay.restart();
    } else panel.open();
  }

  function useTrayItem(item, button) {
    if (button === Qt.RightButton || (button === Qt.LeftButton && item.onlyMenu)) {
      const wasOpen = trayMenu.opened && trayMenu.item === item;
      dismissPanels();
      if (wasOpen) return;
      trayMenu.requestedItem = item;
      togglePanel("trayMenu");
      return;
    }
    dismissPanels();
    if (button === Qt.MiddleButton) item.secondaryActivate();
    else item.activate();
  }

  function requestPower(command) {
    if (command === "close" || Displays.sidebarFor(NiriMsg.focusedOutputName) !== screen.name) {
      if (pendingPanel === "power") dismissPanels();
      else powerPanel.closeAll();
    } else if (command === "toggle" || !powerPanel.opened) {
      togglePanel("power");
    }
  }

  function togglePopup(name) {
    dismissPanels();
    Notifications.State.closePanel();
    popup = popup === name ? "" : name;
  }

  Timer {
    id: panelSwitchDelay
    interval: 200
    onTriggered: {
      const panel = root.panels[root.pendingPanel];
      if (panel) panel.open();
      root.pendingPanel = "";
    }
  }

  Connections {
    target: Screenshot.State
    function onEditing() { root.dismissPanels(); }
  }
  Connections {
    target: Capture.State
    function onBarVisibleChanged() {
      if (!Capture.State.barVisible) return;
      Screenshot.State.peekOutput = "";
      screenshotPanel.closeAll();
    }
  }
  Connections {
    target: Settings.State
    function onOpening() {
      root.dismissPanels();
      root.popup = "";
      Notifications.State.closePanel();
    }
  }
  Connections {
    target: Notifications.State
    function onPanelOpenChanged() { if (Notifications.State.panelOpen) root.popup = ""; }
  }
  Connections {
    target: Monitor.State
    function onCommand(action) {
      if (action === "close") {
        if (root.pendingPanel === "monitor") root.dismissPanels();
        else monitorPanel.closeAll();
      } else if (Displays.sidebarFor(NiriMsg.focusedOutputName) === root.screen.name)
        root.togglePanel("monitor");
    }
  }
  Connections {
    target: Audio.State
    function onKeyboardOutputVolumeChanged(value) {
      if (NiriMsg.focusedOutputName === "" || root.screen.name === Displays.sidebarFor(NiriMsg.focusedOutputName)) {
        root.osdPeeking = true;
        osdPeekTimer.restart();
        controls.showKeyboardVolume();
      }
    }
  }

  HoverHandler {
    id: edgeHover
    enabled: root.edgeReveal || root.revealed
    onHoveredChanged: {
      if (hovered) {
        hideDelay.stop();
        if (root.edgeReveal)
          root.hoverRevealed = true;
      } else if (root.hoverRevealed) {
        hideDelay.restart();
      }
    }
  }

  color: "transparent"
  BackgroundEffect.blurRegion: Theme.translucent && revealProgress > 0.05 ? cardBlur : null
  onHeightChanged: cardBlur.changed()
  Region {
    id: cardBlur
    regions: [timeCard.blurRegion, workspaceMap.blurRegion, workspacesCard.blurRegion, trayCard.blurRegion, monitorCard.blurRegion, mediaCard.blurRegion,
      notificationCard.blurRegion, installsCard.blurRegion, controls.blurRegion,
      powerPanel.blurRegion, wifiPanel.blurRegion, awakePanel.blurRegion, audioPanel.blurRegion, bluetoothPanel.blurRegion, monitorPanel.blurRegion, trayPanel.blurRegion, screenshotPanel.blurRegion]
  }
  // Resizing the layer animates the entire sidebar in Hyprland. Reserve the
  // panel space up front and only extend the input mask when a panel opens.
  implicitWidth: Math.ceil(Theme.sidebarOuterMargin + controls.expandedWidth
      + Theme.sidebarCardGap + Math.max(monitorPanel.width + 8,
          powerPanel.width + 67, wifiPanel.width + 67, awakePanel.width + 67, audioPanel.width + 67, bluetoothPanel.width + 67))
  mask: Region {
    width: root.revealed || root.revealProgress > 0.05
        ? (root.activePanel ? Math.ceil(root.panelX + root.activePanel.width + (root.activePanel === monitorPanel ? 8 : 67))
            : Math.ceil(Theme.sidebarOuterMargin + root.cardWidth + 8))
        : (root.edgeReveal ? 4 : 0)
    height: root.revealed || root.revealProgress > 0.05 || root.edgeReveal ? root.height : 0
    // Let the background receive clicks between the card stacks when pinned (keep solid during hover peek).
    Region {
      y: Math.ceil(mainStack.y + mainStack.height)
      width: root.pinned && root.revealProgress > 0.95 ? root.width : 0
      height: Math.max(0, Math.floor(bottomStack.y) - y)
      intersection: Intersection.Subtract
    }
    // Region.item can retain the opening animation's scaled bounds and leave
    // the close button outside the input mask. Track the panel bounds directly.
    Region {
      x: root.activePanel ? root.activePanel.x : 0
      y: root.activePanel ? root.activePanel.y : 0
      width: root.activePanel ? root.activePanel.width : 0
      height: root.activePanel ? root.activePanel.height : 0
    }
  }
  anchors { left: true; top: true; bottom: true }
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.namespace: "pond-sidebar"
  WlrLayershell.keyboardFocus: workspacesCard.dragSession.active || (powerPanel.opened && !Polkit.State.active)
      ? WlrKeyboardFocus.Exclusive : panelOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
  WlrLayershell.exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  Behavior on collapseProgress { Motion {} }

  Column {
    id: mainStack
    x: root.slideX
    y: Theme.sidebarOuterMargin
    opacity: root.revealProgress
    visible: root.revealProgress > 0.01
    spacing: Theme.sidebarCardGap

    Calendar.Clock {
      id: timeCard
      expandedWidth: controls.expandedWidth
      width: root.cardWidth
      collapseProgress: root.collapseProgress
      onClicked: root.togglePopup("calendar")
      onBatteryClicked: root.togglePopup("battery")
    }

    Minimap.WorkspaceMap {
      id: workspaceMap
      width: root.cardWidth
      outputName: root.screen.name
      collapseProgress: root.collapseProgress
      onSelected: workspaceId => NiriMsg.focusWorkspace(workspaceId)
    }

    Minimap.Map {
      id: workspacesCard
      expandedWidth: controls.expandedWidth
      screen: root.screen
      collapseProgress: root.collapseProgress
      readonly property real available:
          bottomStack.y - Theme.sidebarCardGap - mainStack.y
          - timeCard.height - mediaCard.height - notificationCard.height - installsCard.height
          - (workspaceMap.visible ? workspaceMap.height + Theme.sidebarCardGap : 0)
          - (trayCard.visible ? trayCard.height + Theme.sidebarCardGap : 0)
          - (keyboardFeedback.visible ? keyboardFeedback.height + Theme.sidebarCardGap : 0)
          - Theme.sidebarCardGap * (2 + (mediaCard.visible ? 1 : 0) + (installsCard.visible ? 1 : 0))
      maximumHeight: Math.max(64, available - monitorCard.height - Theme.sidebarCardGap)
      onFocusRequested: workspaceId => NiriMsg.focusWorkspace(workspaceId)
      onWindowRequested: windowId => NiriMsg.focusWindow(windowId)
      onAddRequested: workspaceId => NiriMsg.openLauncher(workspaceId)
    }

    Tray.SidebarCard {
      id: trayCard
      width: root.cardWidth
      expandedWidth: controls.expandedWidth
      collapseProgress: root.collapseProgress
      listOpened: trayPanel.opened
      menuItem: trayMenu.opened ? trayMenu.item : null
      onUsed: (item, button) => root.useTrayItem(item, button)
      onListRequested: root.togglePanel("tray")
    }

    Monitor.SidebarCard {
      id: monitorCard
      width: root.cardWidth
      opened: monitorPanel.opened
      compact: workspacesCard.available < 64 + fullHeight + Theme.sidebarCardGap
      onClicked: root.togglePanel("monitor")
    }

    Media.Player {
      id: mediaCard
      expandedWidth: controls.expandedWidth
      collapseProgress: root.collapseProgress
    }

    Notifications.SidebarCard {
      id: notificationCard
      width: root.cardWidth
      collapseProgress: root.collapseProgress
      onPanelRequested: { root.dismissPanels(); Notifications.State.togglePanel(root.screen.name); }
    }

    Installs.SidebarCard {
      id: installsCard
      width: root.cardWidth
      collapseProgress: root.collapseProgress
    }
    KeyboardFeedback {
      id: keyboardFeedback
      width: collapsed ? Theme.sidebarCardExpandedWidth : controls.expandedWidth
      screen: root.screen
      collapseProgress: root.collapseProgress
      expandedTopMargin: mainStack.y + keyboardFeedback.y
    }
  }

  TapHandler {
    enabled: root.panelOpen
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    gesturePolicy: TapHandler.DragThreshold
    property var panelAtPress: null
    onPressedChanged: if (pressed) panelAtPress = root.activePanel
    onTapped: eventPoint => {
      const panel = root.activePanel;
      if (!panel || panel !== panelAtPress) return;
      const point = panel.mapFromItem(null, eventPoint.scenePosition);
      if (!panel.childAt(point.x, point.y))
        root.dismissPanels();
    }
  }

  Monitor.Panel {
    id: monitorPanel
    x: root.panelX
    y: Math.round(Math.max(Theme.sidebarOuterMargin,
        Math.min(root.height - height - Theme.sidebarOuterMargin,
                 mainStack.y + monitorCard.y + (monitorCard.height - height) / 2)))
    z: 80
  }

  Tray.Panel {
    id: trayPanel
    x: root.panelX
    // Line the list up with its card; the close button sits above it.
    y: Math.round(Math.max(Theme.sidebarOuterMargin,
        Math.min(root.height - height - Theme.sidebarOuterMargin, mainStack.y + trayCard.y - 22)))
    z: 80
    onUsed: (item, button) => root.useTrayItem(item, button)
  }

  Tray.Menu {
    id: trayMenu
    x: root.panelX
    y: Math.round(Math.max(Theme.sidebarOuterMargin,
        Math.min(root.height - height - Theme.sidebarOuterMargin, mainStack.y + trayCard.y)))
    z: 80
    maximumHeight: root.height - 2 * Theme.sidebarOuterMargin
  }

  Capture.ScreenshotPanel {
    id: screenshotPanel
    x: root.panelX
    y: Math.max(Theme.sidebarOuterMargin, bottomStack.y + screenshotStack.height - height)
    maximumHeight: root.height - 2 * Theme.sidebarOuterMargin
    z: 80
  }

  PowerPanel {
    id: powerPanel
    x: root.panelX
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Theme.sidebarOuterMargin
  }

  Wifi.Panel {
    id: wifiPanel
    x: root.panelX
    z: 80
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Theme.sidebarOuterMargin
  }

  Awake.Panel {
    id: awakePanel
    x: root.panelX
    z: 80
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Theme.sidebarOuterMargin
  }

  Audio.Panel {
    id: audioPanel
    x: root.panelX
    z: 80
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Theme.sidebarOuterMargin
  }

  Bluetooth.Panel {
    id: bluetoothPanel
    x: root.panelX
    z: 80
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Theme.sidebarOuterMargin
  }

  Column {
    id: bottomStack
    onYChanged: cardBlur.changed()
    x: root.slideX
    opacity: root.revealProgress
    visible: root.revealProgress > 0.01
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Theme.sidebarOuterMargin
    width: controls.width
    spacing: Theme.sidebarCardGap
    Capture.ScreenshotStack {
      id: screenshotStack
      width: root.cardWidth
      opened: screenshotPanel.opened
      onGalleryRequested: root.togglePanel("screenshots")
      collapsed: root.collapseProgress > 0.5
    }
    BrightnessFeedback {
      width: collapsed ? Theme.sidebarCardExpandedWidth : controls.expandedWidth
      screen: root.screen
      collapseProgress: root.collapseProgress
      expandedBottomMargin: Theme.sidebarOuterMargin + controls.height + 8
    }
    BottomControls {
      id: controls
      collapseProgress: root.collapseProgress
      powerOpen: powerPanel.opened
      onPowerClicked: root.togglePanel("power")
      wifiOpen: wifiPanel.opened
      soundOpen: audioPanel.opened
      settingsOpen: Settings.State.opened && Settings.State.outputName === root.screen.name
      onAwakeOptionsRequested: root.togglePanel("awake")
      bluetoothOpen: bluetoothPanel.opened
      onBluetoothClicked: root.togglePanel("bluetooth")
      onWifiClicked: root.togglePanel("wifi")
      onSoundClicked: root.togglePanel("audio")
      onSettingsClicked: Settings.State.toggle(root.screen.name)
      onCollapseClicked: root.toggleRequested()
    }
  }
}
