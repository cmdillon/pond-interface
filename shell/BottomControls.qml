import QtQuick
import Quickshell
import Quickshell.Wayland
import "audio" as Audio
import "bluetooth" as Bluetooth
import "settings/system" as System
import "updates" as Updates
import "wifi" as Wifi

Card {
  id: root
  property real collapseProgress: 0
  signal collapseClicked
  readonly property real widthProgress: Theme.collapseWidth(collapseProgress)
  readonly property real heightProgress: Theme.collapseHeight(collapseProgress)
  // Preserve the original six-button row's pitch as optional controls come and go.
  readonly property int inset: 4
  readonly property real horizontalPitch: (Theme.sidebarCardExpandedWidth - 2 * inset) / 6
  readonly property int verticalPitch: Theme.sidebarCardCollapsedWidth - 2 * inset
  readonly property int expandedWidth: Math.round(2 * inset + icons.length * horizontalPitch)
  width: Theme.lerp(expandedWidth, Theme.sidebarCardCollapsedWidth, widthProgress)
  height: Theme.lerp(openExpandedHeight, 2 * inset + icons.length * verticalPitch, heightProgress)
  contentClipped: false
  radius: Theme.translucent ? Theme.lerp(12, 16, heightProgress) : Theme.sidebarCardRadius

  property bool bluetoothOpen: false
  property bool wifiOpen: false
  property bool soundOpen: false
  property bool powerOpen: false
  property bool settingsOpen: false
  property bool wifiHoverRetained: false
  property bool keyboardVolumeVisible: false
  readonly property var activeToplevel: ToplevelManager.activeToplevel
  readonly property bool fullscreenCovered: activeToplevel !== null && activeToplevel.fullscreen
      && QsWindow.window !== null && activeToplevel.screens.some(s => s.name === QsWindow.window.screen.name)
  readonly property bool collapsed: collapseProgress >= 0.56
  readonly property bool besideSidebar: collapsed && !fullscreenCovered
  readonly property bool collapsedVolumeVisible: (collapsed || fullscreenCovered) && keyboardVolumeVisible && !soundOpen
  // Wi-Fi metrics and the compact sound control share the same staged exit:
  // fade the content, hold the shell, then collapse its height.
  property bool hoverHeightRetained: false
  property string displayedReveal: ""
  readonly property bool wifiContentVisible: displayedReveal === "wifi"
  readonly property bool soundSliderContentVisible: displayedReveal === "sound"
  readonly property bool updatesContentVisible: displayedReveal === "updates"
  readonly property bool hasUpdateAlert: Updates.State.status === "available"
      || Updates.State.status === "restart"
  readonly property string requestedReveal: wifiPresentationRequested ? "wifi"
      : soundSliderRequested ? "sound"
      : awakeButtonHovered && collapseProgress <= 0.001 ? "awake"
      : updatesDrawerRequested ? "updates" : ""
  signal awakeOptionsRequested
  signal bluetoothClicked
  signal wifiClicked
  signal powerClicked
  signal settingsClicked
  signal soundClicked

  property bool wifiButtonHovered: false
  property bool soundButtonHovered: false
  property bool awakeButtonHovered: false
  onAwakeButtonHoveredChanged: if (awakeButtonHovered) wifiHoverRetained = false
  property bool settingsButtonHovered: false
  readonly property bool wifiHovered: wifiButtonHovered
      || (wifiHoverRetained && panelHover.hovered)
  readonly property bool noInternet: Wifi.State.internetUnavailable
      && (Wifi.State.wifiConnected || Wifi.State.wiredConnected)
  // The compact slider belongs only to the sound control. Keep it open while
  // the pointer moves onto the revealed slider or drags it past its ends, but
  // not merely because the pointer remains somewhere else inside the settings card.
  readonly property bool soundHovered: soundButtonHovered
      || compactSoundSlider.hovered || compactSoundSlider.pressed
  readonly property bool settingsHovered: settingsButtonHovered
      || updatesDrawerHover.hovered
  readonly property bool wifiPresentationRequested: wifiHovered || wifiOpen
  readonly property bool wifiMetricsVisible: wifiMetrics.visible
  onWifiMetricsVisibleChanged: Wifi.State.setRateConsumer(root, wifiMetricsVisible)
  Component.onCompleted: Wifi.State.setRateConsumer(root, wifiMetricsVisible)
  Component.onDestruction: Wifi.State.setRateConsumer(root, false)
  readonly property bool soundSliderRequested: !soundOpen && !wifiPresentationRequested
      && collapseProgress <= 0.001
      && (soundHovered || keyboardVolumeVisible)
  readonly property bool updatesDrawerRequested: hasUpdateAlert && !settingsOpen
      && !wifiPresentationRequested && !soundSliderRequested
      && collapseProgress <= 0.001 && settingsHovered
  readonly property int openExpandedHeight:
      hoverHeightRetained ? 80 : 48

  onWifiButtonHoveredChanged: {
    if (wifiButtonHovered) {
      wifiHoverRetained = true;
    }
  }

  onSoundButtonHoveredChanged: {
    if (soundButtonHovered) {
      wifiHoverRetained = false;
    }
  }

  onSettingsButtonHoveredChanged: {
    if (settingsButtonHovered) {
      wifiHoverRetained = false;
    }
  }

  onSoundOpenChanged: {
    if (soundOpen) {
      keyboardVolumeVisible = false;
      keyboardVolumeTimer.stop();
    }
  }

  // Moving controls can transfer hover twice in one event; use the final target.
  onRequestedRevealChanged: Qt.callLater(syncReveal)
  function syncReveal() {
    if (requestedReveal === "") {
      displayedReveal = "";
      revealExit.restart();
      return;
    }
    revealExit.stop();
    hoverHeightRetained = true;
    displayedReveal = requestedReveal;
  }

  HoverHandler {
    id: panelHover
    onHoveredChanged: {
      if (!hovered)
        root.wifiHoverRetained = false;
    }
  }

  Slider {
    id: compactSoundSlider
    z: 2
    x: 12
    y: 4
    width: root.expandedWidth - 2 * x
    height: 32
    externalValue: Audio.State.outputVolume
    muted: Audio.State.outputMuted
    trackColor: Theme.colors.sidebarSliderTrack
    interactive: root.soundSliderRequested
    hoverEnabled: root.soundSliderContentVisible
    visible: opacity > 0.001
    opacity: root.soundSliderContentVisible ? 1 : 0
    wheelEnabled: true
    stepSize: 0.01
    onMoved: Audio.State.setOutputVolume(compactSoundSlider.value)

  }

  LazyLoader {
    active: root.collapsedVolumeVisible
    PanelWindow {
      id: volumeWindow
      readonly property real cardX: root.besideSidebar ? Theme.sidebarOuterMargin + root.width + 4
          : Math.round((screen.width + Theme.sidebarOuterMargin
              + Theme.sidebarCardCollapsedWidth - Theme.sidebarCardExpandedWidth) / 2)
      readonly property real cardBottom: root.besideSidebar ? Math.round(Theme.sidebarOuterMargin + root.height - 86 - 36) : 40
      screen: root.QsWindow.window ? root.QsWindow.window.screen : null
      color: "transparent"
      BackgroundEffect.blurRegion: Theme.translucent ? volumeCard.blurRegion : null
      implicitWidth: cardX + Theme.sidebarCardExpandedWidth + 67
      implicitHeight: cardBottom + 36 + 67
      anchors { left: true; bottom: true }
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-volume"
      WlrLayershell.exclusionMode: ExclusionMode.Ignore
      mask: Region {}

      Item {
        x: volumeWindow.cardX
        y: 67
        width: Theme.sidebarCardExpandedWidth
        height: 36
        Shadow {
          anchors.fill: parent
          cornerRadius: PanelStyle.radius
          visible: !Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
          shadows: visible ? PanelStyle.controlShadows : []
        }
        Card {
          id: volumeCard
          anchors.fill: parent
          radius: PanelStyle.radius
          classicColor: PanelStyle.surface
        }
        Slider {
          x: 12
          width: 132
          height: 32
          externalValue: Audio.State.outputVolume
          muted: Audio.State.outputMuted
          trackColor: Theme.colors.sidebarSliderTrack
          interactive: false
          hoverEnabled: false
        }
      }
    }
  }

  Behavior on height {
    // Hover expansion needs its short local animation, but the sidebar
    // collapse is already animated by collapseProgress. Letting both animate
    // the same height makes the card shell trail behind the moving
    // controls during the horizontal-to-vertical transition.
    enabled: root.collapseProgress <= 0.001
    NumberAnimation {
      duration: PanelStyle.controlDuration
      easing.type: Easing.OutCubic
    }
  }

  Text {
    id: noInternetLabel
    anchors.horizontalCenter: parent.horizontalCenter
    y: 14.5 + noInternetMetrics.capitalHeight - baselineOffset
    text: "No internet"
    color: Theme.colors.text
    font.family: Theme.fontFamily
    font.weight: Font.Medium
    font.pixelSize: 13
    opacity: root.noInternet && root.wifiContentVisible
        && root.collapseProgress <= 0.001 ? 0.6 : 0
    visible: opacity > 0
    FontMetrics { id: noInternetMetrics; font: noInternetLabel.font }
  }

  Row {
    id: wifiMetrics
    anchors.horizontalCenter: parent.horizontalCenter
    y: 12
    height: 19
    spacing: 8
    opacity: root.wifiContentVisible && !root.noInternet
        && root.collapseProgress <= 0.001 ? 1 : 0
    visible: opacity > 0


    Row {
      height: 19
      spacing: 4
      opacity: 0.6
      Image {
        width: 14
        height: 14
        anchors.verticalCenter: parent.verticalCenter
        source: Qt.resolvedUrl("assets/wifi/upload.svg")
      }
      Text {
        height: 19
        text: Wifi.State.uploadRate
        color: Theme.colors.text
        font.family: Theme.fontFamily
        font.weight: Font.Medium
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
      }
    }

    Rectangle {
      width: 1
      height: 14
      anchors.verticalCenter: parent.verticalCenter
      color: Theme.sidebarForeground
      opacity: 0.24
    }

    Row {
      height: 19
      spacing: 4
      opacity: 0.6
      Image {
        width: 14
        height: 14
        anchors.verticalCenter: parent.verticalCenter
        source: Qt.resolvedUrl("assets/wifi/download.svg")
      }
      Text {
        height: 19
        text: Wifi.State.downloadRate
        color: Theme.colors.text
        font.family: Theme.fontFamily
        font.weight: Font.Medium
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
      }
    }
  }

  Text {
    anchors.horizontalCenter: parent.horizontalCenter
    y: 4
    height: 30
    verticalAlignment: Text.AlignVCenter
    visible: root.displayedReveal === "awake" && root.collapseProgress <= 0.001
    text: System.Idle.timed ? System.Idle.statusText
        : System.Idle.keepAwake ? "Keep Awake · On" : "Keep Awake · Off"
    color: System.Idle.keepAwake ? PanelStyle.enabledMark : Theme.colors.text
    font.family: Theme.fontFamily
    font.weight: Font.Medium
    font.pixelSize: 13
  }

  Rectangle {
    id: updatesDrawer
    x: 4
    y: 4
    width: parent.width - 8
    height: 30
    radius: 8
    color: updatesDrawerHover.hovered ? Theme.colors.sidebarButtonHover : "transparent"
    opacity: root.updatesContentVisible && root.hasUpdateAlert
        && root.collapseProgress <= 0.001 ? 1 : 0
    visible: opacity > 0
    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }

    Row {
      anchors.centerIn: parent
      spacing: 6

      Rectangle {
        width: 6
        height: 6
        radius: 3
        color: "#cba6f7"
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: Updates.State.status === "restart"
            ? "Restart needed"
            : Updates.State.packageCount > 0
                ? Updates.State.packageCount + (Updates.State.packageCount === 1 ? " update" : " updates")
                : "Update ready"
        color: "#cba6f7"
        font.family: Theme.fontFamily
        font.weight: Font.Medium
        font.pixelSize: 12
        verticalAlignment: Text.AlignVCenter
      }
    }

    HoverHandler {
      id: updatesDrawerHover
      enabled: root.updatesContentVisible && root.hasUpdateAlert
      cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
      enabled: root.updatesContentVisible && root.hasUpdateAlert
      onTapped: Updates.State.openUpdates("pending")
    }
  }

  readonly property var icons: [
      { name: "Wi-Fi", icon: Wifi.State.statusIcon,
        width: Wifi.State.statusIcon.startsWith("wifi/signal-") ? 13.9972 : 14,
        height: Wifi.State.statusIcon.startsWith("wifi/signal-") ? 10.2141 : 14 },
      ...(Bluetooth.State.showInSidebar ? [{ name: "Bluetooth", icon: "bluetooth/bluetooth.svg", width: 16, height: 16 }] : []),
      { name: "Sound", icon: "sound.svg", width: 14, height: 14 },
      { name: "Keep Awake", icon: "keep-awake.svg", width: 16, height: 16 },
      { name: "Settings", icon: "settings.svg", width: 13.6667, height: 11.9167 },
      { name: "Power", icon: "settings/power.svg", width: 17, height: 17 },
      { name: "Collapse", icon: "", width: 10.1572, height: 12.3327 }
  ]
  Repeater {
    model: root.icons.length * 2 - 1
    IconButton {
      id: action
      required property int index
      readonly property bool vertical: index >= root.icons.length
      readonly property int slot: index % root.icons.length
      readonly property bool isCollapse: name === "Collapse"
      readonly property string name: modelData.name
      readonly property var modelData: root.icons[slot]
      opacity: !vertical && isCollapse ? 1
          : vertical ? (root.collapsed ? Theme.clamp01((y + 8) / 12) : 0)
          : Theme.clamp01((x + 8) / 12)
      visible: opacity > 0.001
      x: root.inset + (vertical ? 0 : root.horizontalPitch * (slot - (root.icons.length - 1) * root.widthProgress))
      y: root.height - root.inset - height - (vertical ? (root.icons.length - 1 - slot) * root.verticalPitch : 0)
      width: vertical ? root.verticalPitch : Theme.lerp(root.horizontalPitch, root.verticalPitch, root.widthProgress)
      height: root.verticalPitch
      enabled: opacity > 0.5
      onHoveredChanged: {
        if (name === "Wi-Fi") root.wifiButtonHovered = hovered;
        else if (name === "Sound") root.soundButtonHovered = hovered;
        else if (name === "Keep Awake") root.awakeButtonHovered = hovered;
        else if (name === "Settings") root.settingsButtonHovered = hovered;
      }
      readonly property bool selected: name === "Wi-Fi" ? root.wifiOpen
          : name === "Bluetooth" ? root.bluetoothOpen : name === "Sound" ? root.soundOpen
          : name === "Keep Awake" ? System.Idle.keepAwake : name === "Settings" ? root.settingsOpen : name === "Power" && root.powerOpen
      restingOpacity: selected || (name === "Sound" && root.keyboardVolumeVisible)
          || (Theme.translucent && !root.soundSliderContentVisible) ? 1 : 0.6
      iconSource: modelData.icon ? Qt.resolvedUrl("assets/" + modelData.icon) : ""
      iconWidth: modelData.width
      iconHeight: modelData.height
      onClicked: {
        if (name === "Wi-Fi") root.wifiClicked();
        else if (name === "Bluetooth") root.bluetoothClicked();
        else if (name === "Sound") root.soundClicked();
        else if (name === "Keep Awake") System.Idle.toggleKeepAwake();
        else if (name === "Settings") root.settingsClicked();
        else if (name === "Power") root.powerClicked();
        else root.collapseClicked();
      }
      TapHandler {
        enabled: action.name === "Keep Awake"
        acceptedButtons: Qt.RightButton
        onTapped: root.awakeOptionsRequested()
      }
      Accessible.description: name === "Keep Awake" ? System.Idle.statusText + ". Right-click for durations" : ""
      Accessible.role: name === "Keep Awake" ? Accessible.CheckBox : Accessible.Button
      Accessible.checked: name === "Keep Awake" && System.Idle.keepAwake
      Accessible.name: !isCollapse ? name
          : root.collapseProgress < 0.5 ? "Collapse sidebar" : "Expand sidebar"
      Accessible.onPressAction: action.clicked()

      WheelHandler {
        enabled: action.name === "Sound"
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => Audio.State.adjustOutputVolume(
            (event.inverted ? -1 : 1) * event.angleDelta.y / 120 * 0.01)
      }

      Rectangle {
        anchors.fill: parent
        z: -1
        topLeftRadius: action.name === "Wi-Fi" ? 12 : 4
        topRightRadius: action.name === "Wi-Fi" ? Theme.lerp(4, 12, root.collapseProgress)
            : action.isCollapse ? Theme.lerp(12, 4, root.collapseProgress) : 4
        bottomLeftRadius: action.name === "Wi-Fi" ? Theme.lerp(12, 4, root.collapseProgress)
            : action.isCollapse ? Theme.lerp(4, 12, root.collapseProgress) : 4
        bottomRightRadius: action.isCollapse ? 12 : 4
        color: action.name === "Keep Awake" && action.selected ? PanelStyle.enabledSurface
            : action.selected ? Theme.colors.sidebarButtonSelected
            : action.hovered ? Theme.colors.sidebarButtonHover : Theme.colors.sidebarButtonRest
        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
      }

      Loader {
        active: action.name === "Keep Awake" && System.Idle.timed && action.visible
        anchors.centerIn: parent
        sourceComponent: Canvas {
          width: Math.min(26, action.width); height: width
          property real fraction: System.Idle.progress
          property color mark: System.Idle.minutesLeft <= 5 ? "#FFCB66" : PanelStyle.enabledMark
          onFractionChanged: requestPaint()
          onMarkChanged: requestPaint()
          onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            ctx.lineWidth = 2;
            ctx.strokeStyle = mark;
            ctx.beginPath();
            ctx.arc(width / 2, height / 2, width / 2 - 1.5, -Math.PI / 2, Math.PI * (2 * fraction - 0.5));
            ctx.stroke();
          }
        }
      }

      Rectangle {
        visible: action.name === "Keep Awake" && action.selected && !System.Idle.timed
        anchors.horizontalCenter: parent.horizontalCenter
        y: 32
        width: 10
        height: 2
        radius: 1
        color: PanelStyle.enabledMark
      }

      Rectangle {
        visible: action.name === "Settings" && root.hasUpdateAlert
        x: parent.width - 11
        y: 8
        width: 6
        height: 6
        radius: 3
        color: "#cba6f7"
      }

      Repeater {
        model: action.isCollapse ? 2 : 0
        Image {
          required property int index
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: -0.1667
          width: 10.1572
          height: 12.3327
          source: "assets/navigation/collapse.svg"
          sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
          fillMode: Image.PreserveAspectFit
          rotation: index === 0 ? 90 : -90
          readonly property real flipProgress: root.collapseProgress >= 0.5 ? 1 : 0
          opacity: action.glyphOpacity * (index === 0 ? 1 - flipProgress : flipProgress)
          smooth: true
          antialiasing: true
        }
      }
    }
  }
  Timer {
    id: revealExit
    interval: PanelStyle.hoverCollapseDelay
    onTriggered: if (root.requestedReveal === "") root.hoverHeightRetained = false
  }

  Timer {
    id: keyboardVolumeTimer
    interval: 1200
    onTriggered: root.keyboardVolumeVisible = false
  }

  function showKeyboardVolume() {
    if (soundOpen)
      return;
    keyboardVolumeVisible = true;
    keyboardVolumeTimer.restart();
  }
}
