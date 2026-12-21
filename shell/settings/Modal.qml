pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Templates as T
import Quickshell
import "." as Settings
import ".." as Shell

// One surface for the whole path. StackView keeps the parent viewports alive.
Rectangle {
  id: root
  required property bool opened
  required property var pages
  required property string categoryTitle
  readonly property var entries: opened ? Settings.State.path : []
  readonly property Settings.Page currentItem: stack.currentItem as Settings.Page
  readonly property bool document: currentItem?.document ?? false
  property var displayed: []
  property bool navigating: false

  function focusPage() { currentItem?.forceActiveFocus(); }
  function back() { if (opened && currentItem?.navigationEnabled) currentItem.backAction(); }

  function navigate() {
    if (!entries.length) return; // Keep the outgoing page through the close animation.
    const depth = entries.length;
    const next = entries[depth - 1];
    const forward = depth === displayed.length + 1 && depth > 1
        && entries[depth - 2] === displayed[depth - 2];
    const backward = depth < displayed.length && next === displayed[depth - 1];
    navigating = forward || backward;
    if (forward) {
      stack.push(pages[next.name], next.properties);
    } else if (backward) {
      stack.pop(stack.get(depth - 1, T.StackView.ForceLoad));
    } else {
      // Direct launches instantiate their ancestors lazily on Back.
      stack.clear(T.StackView.Immediate);
      const items = [];
      for (const entry of entries) items.push(pages[entry.name], entry.properties);
      stack.push(items, T.StackView.Immediate);
    }
    displayed = entries;
    focusPage();
  }

  onEntriesChanged: navigate()
  onOpacityChanged: if (!opened && opacity === 0) {
    navigating = false;
    stack.clear(T.StackView.Immediate);
    displayed = [];
  }
  enabled: opened
  opacity: opened ? 1 : 0
  visible: opacity > 0
  width: currentItem?.implicitWidth ?? 580
  height: currentItem?.implicitHeight ?? 0
  scale: Math.min(1, (parent.width - 60) / width) * (opened ? 1 : 0.96)
  Behavior on opacity { NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic } }
  Behavior on scale { NumberAnimation { duration: Settings.Style.closeDuration; easing.type: Easing.OutCubic } }
  // Only interpolate between pages. Accordions already animate their own height.
  Behavior on width { enabled: root.navigating; NumberAnimation { duration: Shell.PanelStyle.openDuration; easing.type: Easing.OutCubic } }
  Behavior on height { enabled: root.navigating; NumberAnimation { duration: Shell.PanelStyle.openDuration; easing.type: Easing.OutCubic } }
  radius: 32
  color: document ? Settings.Style.card : Shell.PanelStyle.modalGradient ? "transparent" : Shell.Theme.colors.modalSurface
  readonly property Region blurRegion: Region {
    item: root.enabled && root.opacity > Shell.PanelStyle.blurRevealOpacity && root.color.a < 1 ? root : null
    radius: root.radius
  }
  Shell.GradientFill { fill: root.document ? null : Shell.PanelStyle.modalGradient }
  MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
  Keys.onEscapePressed: back()
  FontMetrics { id: titleMetrics; font: pageTitle.font }
  Text {
    id: pageTitle
    x: 68; y: 20
    width: categoryButton.visible ? Math.max(0, categoryButton.x - x - 12) : implicitWidth
    elide: Text.ElideRight
    text: root.currentItem?.title ?? ""
    opacity: root.currentItem?.titleOpacity ?? 1
    color: Shell.Theme.colors.text
    font.family: Shell.Theme.titleFontFamily
    font.pixelSize: 32
    font.letterSpacing: -0.64
  }
  Rectangle {
    id: backButton
    objectName: "settingsBack"
    readonly property bool highlighted: hover.hovered || activeFocus || tap.pressed
    z: 1 // Keep pointer hover above the full-size StackView.
    x: 20; width: 40; height: 40; radius: Shell.PanelStyle.rowRadius
    y: Math.round(pageTitle.y + pageTitle.baselineOffset - (titleMetrics.capitalHeight + height) / 2)
    color: tap.pressed ? Shell.PanelStyle.rowHover
        : highlighted ? Shell.PanelStyle.controlHover : Qt.alpha(Shell.PanelStyle.controlHover, 0)
    Behavior on color { ColorAnimation { duration: Shell.PanelStyle.controlDuration; easing.type: Easing.OutCubic } }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: "Back"
    Accessible.onPressAction: root.back()
    Keys.onReturnPressed: root.back()
    Keys.onSpacePressed: root.back()
    Image {
      anchors.centerIn: parent
      anchors.horizontalCenterOffset: hover.hovered ? -2 : 0
      width: 18; height: 18; rotation: 90
      sourceSize: Qt.size(36, 36)
      source: Qt.resolvedUrl("../assets/wifi/chevron.svg")
      opacity: backButton.highlighted ? 1 : 0.7
      Behavior on opacity { NumberAnimation { duration: Shell.PanelStyle.controlDuration; easing.type: Easing.OutCubic } }
      Behavior on anchors.horizontalCenterOffset {
        NumberAnimation { duration: Shell.PanelStyle.controlDuration; easing.type: Easing.OutCubic }
      }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; gesturePolicy: TapHandler.WithinBounds; onTapped: root.back() }
  }

  // One level down, Back already goes straight to the category.
  Basic.Button {
    id: categoryButton
    objectName: "settingsCategoryReturn"
    visible: root.displayed.length > 2 && !!root.categoryTitle
    enabled: root.opened && !stack.busy && !!root.currentItem?.navigationEnabled
    z: 1
    anchors.right: parent.right; anchors.rightMargin: 30
    anchors.verticalCenter: backButton.verticalCenter
    height: 34; leftPadding: 10; rightPadding: 14; spacing: 4
    text: root.categoryTitle
    Accessible.name: "Return to " + text
    font.family: Shell.Theme.fontFamily
    font.pixelSize: 13; font.weight: Font.Medium
    icon.source: Qt.resolvedUrl("../assets/navigation/chevron-up.svg")
    icon.width: 18; icon.height: 18
    palette.buttonText: Qt.tint(Shell.PanelStyle.accent, Qt.alpha(Shell.Theme.colors.text, 0.45))
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
      radius: height / 2
      color: Qt.alpha(Shell.PanelStyle.accent, categoryButton.down ? 0.38
          : categoryButton.hovered || categoryButton.visualFocus ? 0.29 : 0.18)
      border.width: categoryButton.visualFocus ? 1 : 0
      border.color: Shell.PanelStyle.accent
      Behavior on color { ColorAnimation { duration: Shell.PanelStyle.controlDuration; easing.type: Easing.OutCubic } }
    }
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    onClicked: if (root.entries.length > 2) Settings.State.back(root.entries.length - 1)
  }

  T.StackView {
    id: stack
    readonly property real maximumPageHeight: Math.max(200, root.parent.height - 70)
    anchors.fill: parent
    clip: busy
    onBusyChanged: if (!busy) root.navigating = false
    pushEnter: Settings.PageTransition { entering: true; offset: 60 }
    pushExit: Settings.PageTransition { entering: false; offset: -60 }
    popEnter: Settings.PageTransition { entering: true; offset: -60 }
    popExit: Settings.PageTransition { entering: false; offset: 60 }
  }
  Shell.PanelBorder {
    radius: root.radius
    color: Shell.PanelStyle.modalBorder
    visible: Shell.Theme.translucent && !root.document
  }
  Shell.PanelCloseButton {
    objectName: "settingsModalClose"
    x: parent.width - 20; y: -13
    Accessible.role: Accessible.Button
    Accessible.name: "Close Settings"
    Accessible.onPressAction: clicked()
    activeFocusOnTab: true
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    onClicked: Settings.State.close()
    Rectangle {
      anchors.fill: parent; radius: 12; color: "transparent"
      visible: parent.activeFocus; border.color: Shell.Theme.colors.text
    }
  }
}
