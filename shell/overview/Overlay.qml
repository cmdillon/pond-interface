import QtQuick
import "../WorkspaceGrid.js" as Grid
import Quickshell
import Quickshell.Wayland
import "." as Overview
import ".." as Shell

// Pond Overview (Super + Shift + O) with 3 live-switchable, fully theme-reactive styles
// (Floating Gallery, Spatial Workspace Stage, Editorial Split) + Visual Alt+Tab Switcher.
Scope {
  id: root

  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: panel
      required property var modelData
      screen: modelData

      visible: Overview.State.visible
          && (!Overview.State.targetOutputName || modelData.name === Overview.State.targetOutputName)
      color: "transparent"
      anchors { left: true; right: true; top: true; bottom: true }
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-overview"
      WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
      WlrLayershell.exclusionMode: ExclusionMode.Ignore

      readonly property bool isSwitcher: Overview.State.mode === "switcher"
      readonly property string style: Overview.State.mode === "spatial" ? "spatial" : Overview.State.overviewStyle
      readonly property color accentColor: Shell.Theme.colors.accent
      readonly property color accentInk: Shell.Theme.colors.dismissGlyph
      readonly property color textColor: Shell.Theme.colors.text
      readonly property color surfaceColor: Shell.Theme.colors.panelSurface
      readonly property color menuSurfaceColor: Shell.Theme.colors.menuSurface
      readonly property color borderColor: Shell.Theme.colors.panelBorder

      readonly property real screenW: panel.width > 0 ? panel.width : (modelData ? modelData.width : 1920)
      readonly property real screenH: panel.height > 0 ? panel.height : (modelData ? modelData.height : 1080)
      readonly property real contentMaxW: Math.min(Math.max(640, screenW - 96), 1440)

      property real enterProgress: visible ? 1 : 0
      onVisibleChanged: {
        enterProgress = visible ? 1 : 0;
        if (visible)
          Qt.callLater(() => keyScope.forceActiveFocus());
      }
      Behavior on enterProgress { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

      readonly property var switcherWindows: {
        Shell.NiriMsg._windows;
        return Overview.State.allWindowsMru();
      }
      readonly property var overviewWindows: {
        Shell.NiriMsg._windows;
        Overview.State.overviewStyle;
        Overview.State.workspaceFilter;
        Overview.State.stageWorkspaceId;
        Overview.State.searchQuery;
        return style === "spatial" ? [] : Overview.State.filteredOverviewWindows();
      }
      readonly property var activeWorkspaces: {
        Shell.NiriMsg._windows;
        Shell.NiriMsg.workspaces;
        return Overview.State.activeWorkspaces();
      }
      readonly property var selectedOverviewWindow: {
        const list = overviewWindows;
        if (!list.length) return null;
        const idx = Math.max(0, Math.min(list.length - 1, Overview.State.selectedIndex));
        return list[idx];
      }

      // Keyboard controller across Switcher + all 3 Overview styles
      FocusScope {
        id: keyScope
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()

        Keys.onReleased: event => {
          // Update the snap preview even when the pointer stays still.
          if (spatial.item?.keyReleased) spatial.item.keyReleased(event);
          if (panel.isSwitcher && (event.key === Qt.Key_Alt || event.key === Qt.Key_Meta)) {
            Overview.State.confirmSelection();
            event.accepted = true;
          }
        }

        Keys.onPressed: event => {
          if (event.key === Qt.Key_O && (event.modifiers & Qt.MetaModifier)) {
            if (event.modifiers & Qt.ShiftModifier) Overview.State.toggleOverview();
            else Overview.State.toggleSpatial();
            event.accepted = true;
            return;
          }
          if (spatial.item) {
            spatial.item.key(event);
            event.accepted = true;
            return;
          }
          if (event.key === Qt.Key_Escape) {
            if (!panel.isSwitcher && Overview.State.searchQuery !== "") {
              Overview.State.searchQuery = "";
              Overview.State.selectedIndex = 0;
              keyScope.forceActiveFocus();
            } else {
              Overview.State.close();
            }
            event.accepted = true;
            return;
          }
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            Overview.State.confirmSelection();
            event.accepted = true;
            return;
          }

          // Ctrl+1/2/3 switches Overview style live
          if (!panel.isSwitcher && (event.modifiers & Qt.ControlModifier)) {
            if (event.key === Qt.Key_1) { Overview.State.setStyle("gallery"); event.accepted = true; return; }
            if (event.key === Qt.Key_2) { Overview.State.setStyle("stage");   event.accepted = true; return; }
            if (event.key === Qt.Key_3) { Overview.State.setStyle("split");   event.accepted = true; return; }
          }

          const list = panel.isSwitcher ? panel.switcherWindows : panel.overviewWindows;
          const count = list.length;

          if (event.key === Qt.Key_Tab || event.key === Qt.Key_Right || (event.key === Qt.Key_Down && panel.style === "split")) {
            if (count > 0)
              Overview.State.selectedIndex = (Overview.State.selectedIndex + 1) % count;
            event.accepted = true;
          } else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left || (event.key === Qt.Key_Up && panel.style === "split")) {
            if (count > 0)
              Overview.State.selectedIndex = (Overview.State.selectedIndex - 1 + count) % count;
            event.accepted = true;
          } else if (event.key === Qt.Key_Down && !panel.isSwitcher) {
            if (count > 0)
              Overview.State.selectedIndex = Math.min(count - 1, Overview.State.selectedIndex + 3);
            event.accepted = true;
          } else if (event.key === Qt.Key_Up && !panel.isSwitcher) {
            if (count > 0)
              Overview.State.selectedIndex = Math.max(0, Overview.State.selectedIndex - 3);
            event.accepted = true;
          } else if (event.key === Qt.Key_BracketRight && !panel.isSwitcher && panel.style === "stage") {
            const wsList = panel.activeWorkspaces;
            if (wsList.length > 1) {
              const cur = Math.max(0, wsList.findIndex(w => w.id === Overview.State.stageWorkspaceId));
              Overview.State.stageWorkspaceId = wsList[(cur + 1) % wsList.length].id;
              Overview.State.selectedIndex = 0;
            }
            event.accepted = true;
          } else if (event.key === Qt.Key_BracketLeft && !panel.isSwitcher && panel.style === "stage") {
            const wsList = panel.activeWorkspaces;
            if (wsList.length > 1) {
              const cur = Math.max(0, wsList.findIndex(w => w.id === Overview.State.stageWorkspaceId));
              Overview.State.stageWorkspaceId = wsList[(cur - 1 + wsList.length) % wsList.length].id;
              Overview.State.selectedIndex = 0;
            }
            event.accepted = true;
          } else if ((event.key === Qt.Key_Delete || (event.key === Qt.Key_W && (event.modifiers & Qt.ControlModifier))) && count > 0) {
            const idx = Math.max(0, Math.min(count - 1, Overview.State.selectedIndex));
            Overview.State.closeWindow(list[idx]);
            event.accepted = true;
          } else if (!panel.isSwitcher && panel.style === "stage" && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            const targetId = event.key - Qt.Key_0;
            if (panel.activeWorkspaces.some(w => w.id === targetId)) {
              Overview.State.stageWorkspaceId = targetId;
              Overview.State.selectedIndex = 0;
            }
            event.accepted = true;
          } else if (!panel.isSwitcher && panel.style !== "stage" && event.text && event.text.length === 1 && event.text >= " ") {
            if (panel.style === "gallery") gallerySearch.forceActiveFocus();
            else if (panel.style === "split") splitSearch.forceActiveFocus();
            Overview.State.searchQuery += event.text;
            Overview.State.selectedIndex = 0;
            event.accepted = true;
          }
        }
      }

      // Frosted atmospheric backdrop (paired with Hyprland blur on pond-overview)
      Rectangle {
        anchors.fill: parent
        color: panel.isSwitcher
            ? Qt.rgba(panel.menuSurfaceColor.r, panel.menuSurfaceColor.g, panel.menuSurfaceColor.b, 0.42)
            : Qt.rgba(panel.menuSurfaceColor.r, panel.menuSurfaceColor.g, panel.menuSurfaceColor.b, 0.68)
        opacity: panel.enterProgress
        MouseArea {
          anchors.fill: parent
          onClicked: Overview.State.close()
        }
      }

      Overview.SpatialHost {
        id: spatial
        anchors.fill: parent
        outputName: panel.modelData.name
        active: panel.visible && panel.style === "spatial"
      }

      // MODE A: VISUAL MRU ALT+TAB SWITCHER
      // ================================================================
      Overview.GlassSurface {
        id: switcherCard
        visible: panel.isSwitcher
        anchors.centerIn: parent
        width: Math.max(460, Math.min(panel.screenW - 80, Math.max(460, switcherHint.implicitWidth + 48, switcherFlick.contentWidth + 40)))
        height: 282
        radius: 20
        opacity: panel.enterProgress
        scale: 0.97 + 0.03 * panel.enterProgress

        MouseArea { anchors.fill: parent }

        Column {
          anchors.fill: parent
          anchors.margins: 20
          spacing: 12

          Row {
            width: parent.width
            spacing: 10
            Text {
              text: "Switch Window"
              font.family: Shell.Theme.titleFontFamily
              font.pixelSize: 19
              color: panel.textColor
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: panel.switcherWindows.length + (panel.switcherWindows.length === 1 ? " open" : " open across workspaces")
              font.family: Shell.Theme.plexFontFamily
              font.pixelSize: 11
              color: panel.textColor
              opacity: 0.65
            }
          }

          Flickable {
            id: switcherFlick
            width: parent.width
            height: 192
            contentWidth: switcherRow.implicitWidth + 16
            contentHeight: height
            clip: true
            flickableDirection: Flickable.HorizontalFlick

            function ensureSelectedVisible() {
              const maxScroll = Math.max(0, contentWidth - width);
              if (maxScroll <= 0) {
                scrollAnim.stop();
                contentX = 0;
                return;
              }
              const idx = Math.max(0, Overview.State.selectedIndex);
              const cardPitch = 236 + 14;
              const cardLeft = 8 + idx * cardPitch;
              const cardRight = cardLeft + 236;
              let targetX = contentX;
              if (cardLeft - 12 < contentX)
                targetX = Math.max(0, cardLeft - 12);
              else if (cardRight + 12 > contentX + width)
                targetX = Math.min(maxScroll, cardRight + 12 - width);
              if (Math.abs(targetX - contentX) > 1) {
                scrollAnim.to = targetX;
                scrollAnim.restart();
              }
            }

            NumberAnimation {
              id: scrollAnim
              target: switcherFlick
              property: "contentX"
              duration: 150
              easing.type: Easing.OutCubic
            }

            Connections {
              target: Overview.State
              function onSelectedIndexChanged() {
                if (panel.isSwitcher) switcherFlick.ensureSelectedVisible();
              }
              function onVisibleChanged() {
                if (Overview.State.visible && panel.isSwitcher)
                  Qt.callLater(() => switcherFlick.ensureSelectedVisible());
              }
            }

            Component.onCompleted: {
              if (panel.isSwitcher)
                Qt.callLater(() => switcherFlick.ensureSelectedVisible());
            }

            WheelHandler {
              onWheel: event => {
                const maxScroll = Math.max(0, switcherFlick.contentWidth - switcherFlick.width);
                if (maxScroll <= 0) return;
                const delta = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                scrollAnim.stop();
                switcherFlick.contentX = Math.max(0, Math.min(maxScroll, switcherFlick.contentX - delta));
              }
            }

            Row {
              id: switcherRow
              x: 8
              y: 8
              spacing: 14

              Repeater {
                id: switcherRepeater
                model: Overview.State.switcherModel
                delegate: Item {
                  id: swWrap
                  required property int index
                  required property var model
                  width: swCard.width
                  height: swCard.height

                  Overview.WindowCard {
                    id: swCard
                    windowData: ({
                      id: swWrap.model.winId,
                      address: swWrap.model.address,
                      appId: swWrap.model.appId,
                      title: swWrap.model.title,
                      workspaceId: swWrap.model.workspaceId,
                      output: swWrap.model.output,
                      isFocused: swWrap.model.isFocused,
                      focusHistoryId: swWrap.model.focusHistoryId
                    })
                    compact: true
                    selected: Overview.State.selectedIndex === swWrap.index
                    showWorkspaceBadge: true
                    onActivated: Overview.State.activateWindow(windowData)
                    onCloseRequested: Overview.State.closeWindow(windowData)
                  }
                }
              }
            }
          }

          Text {
            id: switcherHint
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "Release Alt / Enter to focus · Tab to cycle · Middle-click to close · Esc to cancel"
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 11
            color: panel.textColor
            opacity: 0.72
          }
        }
      }

      // ================================================================
      // OVERVIEW STYLE 1: POND FLOATING GALLERY (Airy over frosted desktop)
      // ================================================================
      Item {
        id: galleryView
        visible: !panel.isSwitcher && panel.style === "gallery"
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 36
        anchors.bottomMargin: 32
        width: panel.contentMaxW
        opacity: panel.enterProgress
        scale: 0.985 + 0.015 * panel.enterProgress

        // Floating frosted top header bar
        Overview.GlassSurface {
          id: galleryHeader
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: 58
          radius: 18

          // Swallow background click-to-close on header
          MouseArea { anchors.fill: parent }

          Row {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "Overview"
              font.family: Shell.Theme.titleFontFamily
              font.pixelSize: 22
              color: panel.textColor
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: 1
              height: 22
              color: panel.borderColor
            }

            // All filter pill
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: 32
              width: gAllTxt.implicitWidth + 20
              radius: 9
              readonly property bool active: Overview.State.workspaceFilter === 0
              color: active ? panel.accentColor
                  : gAllMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill
              Text {
                id: gAllTxt
                anchors.centerIn: parent
                text: "All (" + panel.switcherWindows.length + ")"
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: parent.active ? panel.accentInk : panel.textColor
              }
              MouseArea {
                id: gAllMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { Overview.State.workspaceFilter = 0; Overview.State.selectedIndex = 0; }
              }
            }

            Repeater {
              model: panel.activeWorkspaces
              delegate: Rectangle {
                required property var modelData
                anchors.verticalCenter: parent.verticalCenter
                readonly property bool active: Overview.State.workspaceFilter === modelData.id
                height: 32
                width: gWsTxt.implicitWidth + 18
                radius: 9
                color: active ? panel.accentColor
                    : gWsMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill
                border.width: modelData.isFocused && !active ? 1 : 0
                border.color: panel.accentColor

                Text {
                  id: gWsTxt
                  anchors.centerIn: parent
                  text: "WS " + Grid.label(modelData.id)
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 12
                  font.weight: active || modelData.isFocused ? Font.DemiBold : Font.Medium
                  color: active ? panel.accentInk : panel.textColor
                }
                MouseArea {
                  id: gWsMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: { Overview.State.workspaceFilter = active ? 0 : modelData.id; Overview.State.selectedIndex = 0; }
                  onDoubleClicked: Overview.State.switchWorkspace(modelData.id)
                }
              }
            }

            // + New Workspace
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: 32
              width: 32
              radius: 9
              color: gNewMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill
              border.width: 1
              border.color: panel.borderColor
              Text {
                anchors.centerIn: parent
                text: "+"
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 16
                font.weight: Font.Medium
                color: panel.textColor
              }
              MouseArea {
                id: gNewMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Overview.State.switchWorkspace(Overview.State.nextEmptyWorkspaceId())
              }
            }
          }

          // Right side: Search + StyleSwitcher
          Row {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: 36
              width: 220
              radius: 11
              color: Shell.Theme.colors.drawerFill
              border.width: 1
              border.color: gallerySearch.activeFocus ? panel.accentColor : panel.borderColor

              Text {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                visible: Overview.State.searchQuery === ""
                text: "Filter windows…"
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 12
                color: panel.textColor
                opacity: 0.55
              }

              TextInput {
                id: gallerySearch
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                text: Overview.State.searchQuery
                onTextEdited: { Overview.State.searchQuery = text; Overview.State.selectedIndex = 0; }
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 12
                color: panel.textColor
                selectionColor: panel.accentColor
                selectedTextColor: panel.accentInk
                clip: true
                Keys.onReturnPressed: Overview.State.confirmSelection()
                Keys.onEscapePressed: {
                  if (Overview.State.searchQuery !== "") { Overview.State.searchQuery = ""; keyScope.forceActiveFocus(); }
                  else Overview.State.close();
                }
              }
            }

            Overview.StyleSwitcher {
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }

        // Airy floating window cards grid
        Flickable {
          anchors.top: galleryHeader.bottom
          anchors.topMargin: 28
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: galleryFooter.top
          anchors.bottomMargin: 18
          contentWidth: width
          contentHeight: galleryFlow.implicitHeight + 16
          clip: true

          Flow {
            id: galleryFlow
            width: parent.width
            spacing: 18
            padding: 8

            Repeater {
              model: panel.overviewWindows
              delegate: Overview.WindowCard {
                required property var modelData
                required property int index
                windowData: modelData
                compact: false
                hero: false
                showWorkspaceBadge: true
                selected: Overview.State.selectedIndex === index
                onActivated: Overview.State.activateWindow(modelData)
                onCloseRequested: Overview.State.closeWindow(modelData)
              }
            }
          }

          Text {
            anchors.centerIn: parent
            visible: panel.overviewWindows.length === 0
            text: Overview.State.searchQuery ? ("No windows matching \"" + Overview.State.searchQuery + "\"") : "No open windows"
            font.family: Shell.Theme.titleFontFamily
            font.pixelSize: 22
            color: panel.textColor
            opacity: 0.75
          }
        }

        // Minimal floating bottom hint pill
        Overview.GlassSurface {
          id: galleryFooter
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          height: 34
          width: gHint.implicitWidth + 30
          radius: 17

          Text {
            id: gHint
            anchors.centerIn: parent
            text: "Click or Enter to focus & raise · Type to filter · Middle-click to close · Ctrl+1/2/3 style · Esc to close"
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 11
            color: panel.textColor
            opacity: 0.85
          }
        }
      }

      // ================================================================
      // OVERVIEW STYLE 2: SPATIAL WORKSPACE STAGE (Mission Control-style)
      // ================================================================
      Item {
        id: stageView
        visible: !panel.isSwitcher && panel.style === "stage"
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 36
        anchors.bottomMargin: 32
        width: panel.contentMaxW
        opacity: panel.enterProgress
        scale: 0.985 + 0.015 * panel.enterProgress

        // Top Bar: Centered Spatial Workspace Filmstrip + Right-Aligned StyleSwitcher
        Item {
          id: stageTopBar
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: 112

          Row {
            id: filmstrip
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14

            Repeater {
              model: panel.activeWorkspaces
              delegate: Overview.GlassSurface {
                id: wsFilmCard
                required property var modelData
                readonly property bool selected: Overview.State.stageWorkspaceId === modelData.id
                readonly property var miniRects: {
                  Shell.NiriMsg._windows;
                  return Overview.State.spatialRectsForWorkspace(modelData.id);
                }

                width: 164
                height: 108
                radius: 16
                activeBorder: selected
                scale: selected ? 1.03 : (wsFilmMouse.containsMouse ? 1.015 : 1.0)
                Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

                // Spatial miniature monitor map showing actual window/zone placement
                Rectangle {
                  id: miniMap
                  anchors.top: parent.top
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.margins: 9
                  height: 64
                  radius: 9
                  color: Qt.rgba(Shell.Theme.colors.backSurface.r, Shell.Theme.colors.backSurface.g, Shell.Theme.colors.backSurface.b, 0.78)
                  border.width: 1
                  border.color: Shell.Theme.colors.outline
                  clip: true

                  Repeater {
                    model: wsFilmCard.miniRects
                    delegate: Rectangle {
                      required property var modelData
                      x: Math.round(modelData.x * miniMap.width) + 2
                      y: Math.round(modelData.y * miniMap.height) + 2
                      width: Math.max(8, Math.round(modelData.w * miniMap.width) - 4)
                      height: Math.max(8, Math.round(modelData.h * miniMap.height) - 4)
                      radius: 4
                      color: modelData.isFocused
                          ? Qt.rgba(panel.accentColor.r, panel.accentColor.g, panel.accentColor.b, 0.62)
                          : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.28)
                      border.width: 1
                      border.color: modelData.isFocused ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.45)
                    }
                  }
                }

                // Clean footer row (label left, badge right — zero overlap)
                Item {
                  anchors.bottom: parent.bottom
                  anchors.bottomMargin: 8
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: 12
                  anchors.rightMargin: 12
                  height: 18

                  Text {
                    anchors.left: parent.left
                    anchors.right: countBadge.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: "Workspace " + Grid.label(wsFilmCard.modelData.id)
                    font.family: Shell.Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: wsFilmCard.selected ? Font.DemiBold : Font.Medium
                    color: panel.textColor
                  }
                  Text {
                    id: countBadge
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(wsFilmCard.modelData.count)
                    font.family: Shell.Theme.plexFontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: wsFilmCard.selected ? panel.accentColor : panel.textColor
                    opacity: wsFilmCard.selected ? 1.0 : 0.7
                  }
                }

                MouseArea {
                  id: wsFilmMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    Overview.State.stageWorkspaceId = wsFilmCard.modelData.id;
                    Overview.State.selectedIndex = 0;
                  }
                  onDoubleClicked: Overview.State.switchWorkspace(wsFilmCard.modelData.id)
                }
              }
            }

            // + New Workspace circular glass button (matches filmstrip height)
            Overview.GlassSurface {
              anchors.verticalCenter: parent.verticalCenter
              width: 108
              height: 108
              radius: 54
              activeBorder: newFilmMouse.containsMouse
              scale: newFilmMouse.containsMouse ? 1.04 : 1.0
              opacity: newFilmMouse.containsMouse ? 1.0 : 0.88
              Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

              Text {
                anchors.centerIn: parent
                text: "+"
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 36
                font.weight: Font.Light
                color: newFilmMouse.containsMouse ? panel.accentColor : panel.textColor
              }
              MouseArea {
                id: newFilmMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Overview.State.switchWorkspace(Overview.State.nextEmptyWorkspaceId())
              }
            }
          }

          // Top-right StyleSwitcher in a properly sized GlassSurface
          Overview.GlassSurface {
            anchors.top: parent.top
            anchors.right: parent.right
            width: sSwitcher.implicitWidth + 14
            height: sSwitcher.implicitHeight + 12
            radius: 15
            Overview.StyleSwitcher {
              id: sSwitcher
              anchors.centerIn: parent
            }
          }
        }

        // Hero Stage Heading
        Item {
          id: stageHeading
          anchors.top: stageTopBar.bottom
          anchors.topMargin: 28
          anchors.left: parent.left
          anchors.right: parent.right
          height: 44

          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "Workspace " + Grid.label(Overview.State.stageWorkspaceId)
              font.family: Shell.Theme.titleFontFamily
              font.pixelSize: 30
              color: panel.textColor
            }
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: 24
              width: stageCountTxt.implicitWidth + 16
              radius: 8
              color: Shell.Theme.colors.drawerFill
              border.width: 1
              border.color: panel.borderColor
              Text {
                id: stageCountTxt
                anchors.centerIn: parent
                text: panel.overviewWindows.length === 1
                    ? "1 window"
                    : (panel.overviewWindows.length + " windows")
                font.family: Shell.Theme.plexFontFamily
                font.pixelSize: 11
                color: panel.textColor
                opacity: 0.88
              }
            }
          }

          Overview.GlassSurface {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 36
            width: switchWsTxt.implicitWidth + 26
            radius: 12
            activeBorder: switchWsMouse.containsMouse

            Text {
              id: switchWsTxt
              anchors.centerIn: parent
              text: "Switch to Workspace " + Grid.label(Overview.State.stageWorkspaceId) + " →"
              font.family: Shell.Theme.fontFamily
              font.pixelSize: 12
              font.weight: Font.Medium
              color: panel.textColor
            }
            MouseArea {
              id: switchWsMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: Overview.State.switchWorkspace(Overview.State.stageWorkspaceId)
            }
          }
        }

        // Large Hero Window Cards spread side-by-side cleanly
        Flickable {
          anchors.top: stageHeading.bottom
          anchors.topMargin: 18
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: stageFooter.top
          anchors.bottomMargin: 18
          contentWidth: width
          contentHeight: stageFlow.implicitHeight + 16
          clip: true

          Flow {
            id: stageFlow
            width: parent.width
            spacing: 22
            padding: 8

            Repeater {
              model: panel.overviewWindows
              delegate: Overview.WindowCard {
                required property var modelData
                required property int index
                windowData: modelData
                compact: false
                hero: true
                showWorkspaceBadge: false
                selected: Overview.State.selectedIndex === index
                onActivated: Overview.State.activateWindow(modelData)
                onCloseRequested: Overview.State.closeWindow(modelData)
              }
            }
          }

          Text {
            anchors.centerIn: parent
            visible: panel.overviewWindows.length === 0
            text: "This workspace is empty — double-click a workspace card to switch"
            font.family: Shell.Theme.titleFontFamily
            font.pixelSize: 22
            color: panel.textColor
            opacity: 0.72
          }
        }

        // Floating bottom hint pill
        Overview.GlassSurface {
          id: stageFooter
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          height: 34
          width: sHint.implicitWidth + 30
          radius: 17

          Text {
            id: sHint
            anchors.centerIn: parent
            text: "1–9 or [ ] switch workspace · Click or Enter to focus & raise · Middle-click to close · Ctrl+1/2/3 style · Esc to close"
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 11
            color: panel.textColor
            opacity: 0.85
          }
        }
      }

      // ================================================================
      // OVERVIEW STYLE 3: POND EDITORIAL SPLIT (Fast list + Huge preview)
      // ================================================================
      Overview.GlassSurface {
        id: splitSheet
        visible: !panel.isSwitcher && panel.style === "split"
        anchors.centerIn: parent
        width: Math.min(panel.screenW - 96, 1200)
        height: Math.min(panel.screenH - 96, 740)
        radius: 22
        useModal: true
        opacity: panel.enterProgress
        scale: 0.98 + 0.02 * panel.enterProgress

        MouseArea { anchors.fill: parent }

        Row {
          anchors.fill: parent

          // Left Pane: Searchable Window List
          Item {
            width: Math.round(parent.width * 0.40)
            height: parent.height

            Column {
              anchors.fill: parent
              anchors.margins: 22
              spacing: 14

              Item {
                width: parent.width
                height: 36
                Text {
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  text: "Windows"
                  font.family: Shell.Theme.titleFontFamily
                  font.pixelSize: 26
                  color: panel.textColor
                }
                Text {
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: panel.overviewWindows.length + " open"
                  font.family: Shell.Theme.plexFontFamily
                  font.pixelSize: 12
                  color: panel.textColor
                  opacity: 0.65
                }
              }

              // Search Input
              Rectangle {
                width: parent.width
                height: 38
                radius: 11
                color: Shell.Theme.colors.drawerFill
                border.width: 1
                border.color: splitSearch.activeFocus ? panel.accentColor : panel.borderColor

                Text {
                  anchors.left: parent.left
                  anchors.leftMargin: 12
                  anchors.verticalCenter: parent.verticalCenter
                  visible: Overview.State.searchQuery === ""
                  text: "Filter by app or window title…"
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 12
                  color: panel.textColor
                  opacity: 0.55
                }

                TextInput {
                  id: splitSearch
                  anchors.fill: parent
                  anchors.leftMargin: 12
                  anchors.rightMargin: 12
                  verticalAlignment: TextInput.AlignVCenter
                  text: Overview.State.searchQuery
                  onTextEdited: { Overview.State.searchQuery = text; Overview.State.selectedIndex = 0; }
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 12
                  color: panel.textColor
                  selectionColor: panel.accentColor
                  selectedTextColor: panel.accentInk
                  clip: true
                  Keys.onReturnPressed: Overview.State.confirmSelection()
                  Keys.onEscapePressed: {
                    if (Overview.State.searchQuery !== "") { Overview.State.searchQuery = ""; keyScope.forceActiveFocus(); }
                    else Overview.State.close();
                  }
                }
              }

              // Scrollable Window Rows
              ListView {
                id: splitList
                width: parent.width
                height: parent.height - 102
                clip: true
                spacing: 6
                model: panel.overviewWindows
                currentIndex: Overview.State.selectedIndex

                delegate: Rectangle {
                  id: splitRow
                  required property var modelData
                  required property int index
                  readonly property bool selected: Overview.State.selectedIndex === index
                  readonly property var appInfo: Shell.NiriMsg._appInfo(modelData.appId || "")

                  width: splitList.width
                  height: 48
                  radius: 11
                  color: selected
                      ? Qt.rgba(panel.accentColor.r, panel.accentColor.g, panel.accentColor.b, 0.24)
                      : rowMouse.containsMouse ? Shell.Theme.colors.drawerHover : "transparent"
                  border.width: selected ? 1 : 0
                  border.color: panel.accentColor

                  Row {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 10

                    Image {
                      anchors.verticalCenter: parent.verticalCenter
                      width: 22
                      height: 22
                      source: splitRow.appInfo ? splitRow.appInfo.iconSource : ""
                      sourceSize: Qt.size(22, 22)
                      smooth: true
                    }

                    Column {
                      anchors.verticalCenter: parent.verticalCenter
                      width: parent.width - 78
                      spacing: 1
                      Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: splitRow.modelData.title || splitRow.modelData.appId || "Untitled"
                        font.family: Shell.Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: splitRow.selected ? Font.DemiBold : Font.Medium
                        color: panel.textColor
                      }
                      Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: splitRow.modelData.appId || ""
                        font.family: Shell.Theme.plexFontFamily
                        font.pixelSize: 10
                        color: panel.textColor
                        opacity: 0.62
                      }
                    }

                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      height: 22
                      width: wsRowLbl.implicitWidth + 12
                      radius: 6
                      color: Shell.Theme.colors.drawerFill
                      Text {
                        id: wsRowLbl
                        anchors.centerIn: parent
                        text: "W" + Grid.label(splitRow.modelData.workspaceId)
                        font.family: Shell.Theme.plexFontFamily
                        font.pixelSize: 10
                        color: panel.textColor
                        opacity: 0.85
                      }
                    }
                  }

                  MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onEntered: Overview.State.selectedIndex = splitRow.index
                    onClicked: mouse => {
                      if (mouse.button === Qt.MiddleButton) Overview.State.closeWindow(splitRow.modelData);
                      else Overview.State.activateWindow(splitRow.modelData);
                    }
                  }
                }
              }
            }
          }

          // Vertical divider
          Rectangle {
            width: 1
            height: parent.height
            color: Shell.Theme.colors.modalBorder
          }

          // Right Pane: Large Live Screencopy Preview + Quick Actions
          Item {
            width: parent.width - Math.round(parent.width * 0.40) - 1
            height: parent.height

            Column {
              anchors.fill: parent
              anchors.margins: 22
              spacing: 14

              // Top row: Selected window header + StyleSwitcher
              Item {
                width: parent.width
                height: 36

                Row {
                  anchors.left: parent.left
                  anchors.right: splitStyleSwitcher.left
                  anchors.rightMargin: 12
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 10

                  Image {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: panel.selectedOverviewWindow !== null
                    width: 22
                    height: 22
                    source: panel.selectedOverviewWindow
                        ? Shell.NiriMsg._appInfo(panel.selectedOverviewWindow.appId || "").iconSource
                        : ""
                    sourceSize: Qt.size(22, 22)
                    smooth: true
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 36
                    elide: Text.ElideRight
                    text: panel.selectedOverviewWindow
                        ? (panel.selectedOverviewWindow.title || panel.selectedOverviewWindow.appId || "Window")
                        : "No window selected"
                    font.family: Shell.Theme.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: panel.textColor
                  }
                }

                Overview.StyleSwitcher {
                  id: splitStyleSwitcher
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              // Huge live preview viewport
              Rectangle {
                id: splitPreviewBox
                width: parent.width
                height: parent.height - 114
                radius: 14
                color: Shell.Theme.colors.backSurface
                border.width: 1
                border.color: panel.borderColor
                clip: true

                readonly property var previewToplevel: panel.selectedOverviewWindow
                    ? Overview.State.waylandToplevelFor(panel.selectedOverviewWindow.address)
                    : null

                ScreencopyView {
                  id: splitLiveView
                  anchors.centerIn: parent
                  constraintSize: Qt.size(splitPreviewBox.width - 14, splitPreviewBox.height - 14)
                  captureSource: Overview.State.visible && panel.style === "split" ? splitPreviewBox.previewToplevel : null
                  live: Overview.State.visible && panel.style === "split" && splitPreviewBox.previewToplevel !== null
                  visible: hasContent
                }

                Column {
                  anchors.centerIn: parent
                  spacing: 10
                  visible: !splitLiveView.hasContent && panel.selectedOverviewWindow !== null
                  Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 56
                    height: 56
                    source: panel.selectedOverviewWindow
                        ? Shell.NiriMsg._appInfo(panel.selectedOverviewWindow.appId || "").iconSource
                        : ""
                    sourceSize: Qt.size(56, 56)
                    smooth: true
                  }
                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: panel.selectedOverviewWindow ? (panel.selectedOverviewWindow.appId || "") : ""
                    font.family: Shell.Theme.fontFamily
                    font.pixelSize: 13
                    color: panel.textColor
                    opacity: 0.65
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: if (panel.selectedOverviewWindow) Overview.State.activateWindow(panel.selectedOverviewWindow)
                }
              }

              // Action toolbar
              Item {
                width: parent.width
                height: 36
                visible: panel.selectedOverviewWindow !== null

                Row {
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 8

                  Rectangle {
                    height: 34
                    width: focusActTxt.implicitWidth + 24
                    radius: 10
                    color: focusActMouse.containsMouse ? Qt.lighter(panel.accentColor, 1.08) : panel.accentColor
                    Text {
                      id: focusActTxt
                      anchors.centerIn: parent
                      text: "Focus & Raise"
                      font.family: Shell.Theme.fontFamily
                      font.pixelSize: 12
                      font.weight: Font.Bold
                      color: panel.accentInk
                    }
                    MouseArea {
                      id: focusActMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: Overview.State.activateWindow(panel.selectedOverviewWindow)
                    }
                  }

                  Rectangle {
                    height: 34
                    width: snapActTxt.implicitWidth + 22
                    radius: 10
                    color: snapActMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill
                    border.width: 1
                    border.color: snapActMouse.containsMouse ? panel.accentColor : panel.borderColor
                    Text {
                      id: snapActTxt
                      anchors.centerIn: parent
                      text: "Snap Zone"
                      font.family: Shell.Theme.fontFamily
                      font.pixelSize: 12
                      font.weight: Font.Medium
                      color: panel.textColor
                    }
                    MouseArea {
                      id: snapActMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: Overview.State.openZonesForWindow(panel.selectedOverviewWindow)
                    }
                  }

                  Rectangle {
                    readonly property int sourceId: panel.selectedOverviewWindow?.workspaceId ?? 1
                    readonly property int targetId: Grid.cell(Grid.column(sourceId) + 1, Grid.row(sourceId))
                    visible: targetId > 0
                    height: 34
                    width: moveActTxt.implicitWidth + 22
                    radius: 10
                    color: moveActMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill
                    border.width: 1
                    border.color: moveActMouse.containsMouse ? panel.accentColor : panel.borderColor
                    Text {
                      id: moveActTxt
                      anchors.centerIn: parent
                      text: "Move → WS " + Grid.label(parent.targetId)
                      font.family: Shell.Theme.fontFamily
                      font.pixelSize: 12
                      font.weight: Font.Medium
                      color: panel.textColor
                    }
                    MouseArea {
                      id: moveActMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        if (panel.selectedOverviewWindow)
                          Overview.State.moveWindowToWorkspace(panel.selectedOverviewWindow, parent.targetId);
                      }
                    }
                  }
                }

                Rectangle {
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  height: 34
                  width: closeActTxt.implicitWidth + 22
                  radius: 10
                  color: closeActMouse.containsMouse ? Shell.Theme.colors.closeHover : Shell.Theme.colors.closeFill
                  border.width: 1
                  border.color: closeActMouse.containsMouse ? Shell.Theme.colors.closeHoverBorder : Shell.Theme.colors.closeBorder
                  Text {
                    id: closeActTxt
                    anchors.centerIn: parent
                    text: "Close"
                    font.family: Shell.Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: closeActMouse.containsMouse ? Shell.Theme.colors.closeHoverGlyph : Shell.Theme.colors.closeGlyph
                  }
                  MouseArea {
                    id: closeActMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Overview.State.closeWindow(panel.selectedOverviewWindow)
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
