pragma ComponentBehavior: Bound
import QtQuick
import "." as Updates
import "../settings" as Settings
import ".." as Shell

Settings.Modal {
  id: root
  objectName: "updatesPanel"
  title: "Updates"
  bodyTop: 86
  readonly property real modalBodyHeight: Math.max(320, Math.min(640, availableHeight) - bodyTop)
  contentHeight: modalBodyHeight
  onBackRequested: Settings.State.back()
  Keys.onEscapePressed: Settings.State.back()

  property string tab: Updates.State.initialTab || "pending"
  property string sourceFilter: "All"
  property string expandedSessionId: ""

  readonly property bool isUpdating: Updates.State.status === "updating"
  readonly property bool isRestart: Updates.State.status === "restart"
  readonly property bool isComplete: Updates.State.status === "complete"
  readonly property int totalCount: Updates.State.packageCount
  readonly property bool showingCompletedRun: (isComplete || isRestart)
      && totalCount === 0 && Updates.State.lastRunPackages.length > 0
  readonly property var displayPackages: totalCount > 0
      ? (Updates.State.packages || [])
      : ((isUpdating || isComplete || isRestart) ? (Updates.State.lastRunPackages || []) : [])
  readonly property bool showFooter: tab === "pending" && (totalCount > 0 || isUpdating || isRestart)
  readonly property bool showErrorBanner: !isUpdating && Updates.State.errorMessage !== ""
  readonly property bool showStatusBanner: isUpdating || isRestart || isComplete || Updates.State.rebootRequired
  readonly property bool showFilterChips: availableSources.length > 2
  readonly property bool showPinnedSubHeader: tab === "pending"
      && (showErrorBanner || showStatusBanner || showFilterChips)
  readonly property var filteredPackages: {
    const list = displayPackages;
    if (sourceFilter === "All") return list;
    return list.filter(p => p.source === sourceFilter);
  }
  readonly property var availableSources: {
    const list = displayPackages;
    const seen = ["All"];
    const order = ["Pond", "Arch", "AUR", "Flatpak"];
    for (let i = 0; i < order.length; ++i) {
      if (list.some(p => p.source === order[i])) seen.push(order[i]);
    }
    return seen;
  }

  onAvailableSourcesChanged: {
    if (availableSources.indexOf(sourceFilter) < 0)
      sourceFilter = "All";
  }

  Component.onCompleted: {
    tab = Updates.State.initialTab || "pending";
    if (Updates.State.historySessions.length > 0 && expandedSessionId === "")
      expandedSessionId = Updates.State.historySessions[0].id;
    if (!isUpdating) Updates.State.refreshPending(false);
    Updates.State.refreshHistory();
  }

  Connections {
    target: Updates.State
    function onTabRequested(nextTab) {
      root.tab = nextTab || "pending";
      listScroll.contentY = 0;
    }
    function onHistorySessionsChanged() {
      if (root.expandedSessionId === "" && Updates.State.historySessions.length > 0)
        root.expandedSessionId = Updates.State.historySessions[0].id;
    }
  }

  function sourceAccent(src) {
    if (src === "Pond") return "#cef058";
    if (src === "AUR") return "#cba6f7";
    if (src === "Flatpak") return "#89dceb";
    return Qt.alpha(Shell.Theme.colors.text, 0.72);
  }

  function sourceBg(src) {
    if (src === "Pond") return Qt.alpha("#cef058", 0.14);
    if (src === "AUR") return Qt.alpha("#cba6f7", 0.16);
    if (src === "Flatpak") return Qt.alpha("#89dceb", 0.14);
    return Qt.alpha(Shell.Theme.colors.text, 0.08);
  }

  function sourceCount(src) {
    const list = displayPackages;
    if (src === "All") return list.length;
    let count = 0;
    for (let i = 0; i < list.length; ++i)
      if (list[i].source === src) count += 1;
    return count;
  }

  Item {
    id: frame
    x: 30
    width: root.width - 60
    height: root.modalBodyHeight

    // Pinned Top Bar: Switcher (Available / History) + Refresh button
    Item {
      id: topBar
      anchors.top: parent.top
      width: parent.width
      height: tabSwitcher.height

      Settings.Switcher {
        id: tabSwitcher
        objectName: "updatesTabSwitcher"
        current: root.tab
        model: [
          {
            key: "pending",
            label: root.totalCount > 0 ? "Available (" + root.totalCount + ")" : "Available",
            width: 128
          },
          {
            key: "history",
            label: "History",
            width: 96
          }
        ]
        onSelected: key => {
          root.tab = key;
          listScroll.contentY = 0;
          if (key === "history") Updates.State.refreshHistory();
        }
      }

      Rectangle {
        id: refreshBtn
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: refreshText.implicitWidth + 24
        height: 36
        radius: 10
        visible: !root.isUpdating
        color: refreshHover.hovered || activeFocus ? Shell.PanelStyle.controlHover : Shell.PanelStyle.controlFill
        border.width: 1
        border.color: activeFocus ? Qt.alpha("#cba6f7", 0.55) : Shell.PanelStyle.outline
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: refreshText.text
        Accessible.onPressAction: refreshAction()
        Keys.onReturnPressed: refreshAction()
        Keys.onSpacePressed: refreshAction()

        function refreshAction() {
          if (root.tab === "pending") Updates.State.refreshPending(true);
          else Updates.State.refreshHistory();
        }

        Text {
          id: refreshText
          anchors.centerIn: parent
          text: (root.tab === "pending" && Updates.State.loadingPending)
              || (root.tab === "history" && Updates.State.loadingHistory)
              ? "Checking…" : "Refresh"
          color: Shell.Theme.colors.text
          opacity: refreshHover.hovered || refreshBtn.activeFocus ? 1 : 0.78
          font.family: Shell.Theme.fontFamily
          font.pixelSize: 13
          font.weight: Font.Medium
        }

        HoverHandler { id: refreshHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: refreshBtn.refreshAction() }
      }
    }

    // Pinned Sub-Header on Available tab: Error Banner + Status Banner + Source Filter Chips
    Column {
      id: pinnedSubHeader
      anchors.top: topBar.bottom
      anchors.topMargin: visible ? 12 : 0
      width: parent.width
      spacing: 10
      visible: root.showPinnedSubHeader

      // Error Banner (shown when pm -u exits non-zero)
      Rectangle {
        id: errorBanner
        width: parent.width
        visible: root.showErrorBanner
        height: errCol.implicitHeight + 22
        radius: 14
        color: Qt.alpha("#fe6146", 0.12)
        border.width: 1
        border.color: Qt.alpha("#fe6146", 0.35)

        Column {
          id: errCol
          x: 14; y: 11
          width: parent.width - 48
          spacing: 3

          Text {
            width: parent.width
            text: "Update failed"
            color: "#fe6146"
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
          }

          Text {
            width: parent.width
            text: Updates.State.errorMessage
            color: Shell.Theme.colors.text
            opacity: 0.78
            font.family: Shell.Theme.plexFontFamily
            font.pixelSize: 11
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
          }
        }

        Rectangle {
          anchors.right: parent.right
          anchors.rightMargin: 10
          anchors.top: parent.top
          anchors.topMargin: 10
          width: 24; height: 24; radius: 12
          color: errCloseHover.hovered || activeFocus ? Qt.alpha("#fe6146", 0.22) : "transparent"
          activeFocusOnTab: true
          Accessible.role: Accessible.Button
          Accessible.name: "Dismiss error"
          Accessible.onPressAction: Updates.State.clearError()
          Keys.onReturnPressed: Updates.State.clearError()
          Keys.onSpacePressed: Updates.State.clearError()

          Text {
            anchors.centerIn: parent
            text: "✕"
            color: Shell.Theme.colors.text
            opacity: 0.7
            font.pixelSize: 11
          }

          HoverHandler { id: errCloseHover; cursorShape: Qt.PointingHandCursor }
          TapHandler { onTapped: Updates.State.clearError() }
        }
      }

      // Status Banner (updating / reboot warning / complete)
      Rectangle {
        id: statusBanner
        width: parent.width
        visible: root.showStatusBanner
        height: bannerCol.implicitHeight + 24
        radius: 14
        color: root.isComplete || root.isRestart
            ? Qt.alpha("#cef058", 0.10)
            : Qt.alpha("#cba6f7", 0.11)
        border.width: 1
        border.color: root.isComplete || root.isRestart
            ? Qt.alpha("#cef058", 0.30)
            : Qt.alpha("#cba6f7", 0.28)

        Column {
          id: bannerCol
          x: 14; y: 12
          width: parent.width - 28
          spacing: 8

          Row {
            width: parent.width
            spacing: 10

            Updates.Indicator {
              visible: root.isUpdating
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              width: parent.width - (root.isUpdating ? 26 : 0)
              spacing: 2

              Text {
                width: parent.width
                text: root.isUpdating
                    ? Updates.State.liveStage
                    : root.isRestart
                        ? "Update complete — restart recommended"
                        : root.isComplete
                            ? "Update complete"
                            : "Restart will be required"
                color: Shell.Theme.colors.text
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                text: root.isUpdating
                    ? (Updates.State.liveDisplayTotal > 0
                        ? Updates.State.liveCompletedCount + " of " + Updates.State.liveDisplayTotal + " packages upgraded"
                        : Updates.State.liveCompletedCount + " packages upgraded")
                    : root.isRestart
                        ? "Core system or kernel packages were updated."
                        : root.isComplete
                            ? "All packages are up to date."
                            : "Includes " + Updates.State.rebootReasons.join(", ")
                color: Shell.Theme.colors.text
                opacity: 0.65
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 12
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            visible: root.isUpdating
            width: parent.width
            height: 5
            radius: 3
            color: Qt.rgba(1, 1, 1, 0.12)

            Rectangle {
              height: parent.height
              radius: 3
              width: Updates.State.liveDisplayTotal > 0
                  ? Math.max(parent.width * 0.06, parent.width * Math.min(1, Updates.State.liveCompletedCount / Updates.State.liveDisplayTotal))
                  : parent.width * 0.25
              color: "#cba6f7"
              Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            }
          }

          Rectangle {
            visible: root.isUpdating && Updates.State.liveLastLine !== ""
            width: parent.width
            height: logText.implicitHeight + 12
            radius: 8
            color: Qt.rgba(0, 0, 0, 0.28)
            border.width: 1
            border.color: Shell.PanelStyle.outline

            Text {
              id: logText
              x: 10; y: 6
              width: parent.width - 20
              text: Updates.State.liveLastLine
              color: Shell.Theme.colors.text
              opacity: 0.72
              font.family: Shell.Theme.plexFontFamily
              font.pixelSize: 11
              elide: Text.ElideLeft
            }
          }
        }
      }

      // Source Filter Chips (pinned so you can switch sources without scrolling back up)
      Flow {
        id: filterFlow
        width: parent.width
        spacing: 6
        visible: root.showFilterChips

        Repeater {
          model: root.availableSources
          delegate: Rectangle {
            id: chip
            required property var modelData
            required property int index
            readonly property bool selected: root.sourceFilter === modelData
            width: chipText.implicitWidth + 20
            height: 28
            radius: 14
            color: selected ? Qt.alpha("#cba6f7", 0.22)
                : activeFocus ? Shell.PanelStyle.controlHover : Shell.PanelStyle.controlFill
            border.width: 1
            border.color: selected || activeFocus ? Qt.alpha("#cba6f7", 0.5) : Shell.PanelStyle.outline
            activeFocusOnTab: true
            Accessible.role: Accessible.RadioButton
            Accessible.name: chipText.text
            Accessible.checked: selected
            Accessible.onPressAction: selectChip()
            Keys.onReturnPressed: selectChip()
            Keys.onSpacePressed: selectChip()

            function selectChip() {
              root.sourceFilter = chip.modelData;
              listScroll.contentY = 0;
            }

            Text {
              id: chipText
              anchors.centerIn: parent
              text: chip.modelData + " " + root.sourceCount(chip.modelData)
              color: chip.selected ? "#cba6f7" : Qt.alpha(Shell.Theme.colors.text, 0.75)
              font.family: Shell.Theme.plexFontFamily
              font.pixelSize: 12
              font.weight: Font.Medium
            }

            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: chip.selectChip() }
          }
        }
      }
    }

    // Middle Scrollable Viewport (fixed modal height, zero jumping)
    Item {
      id: scrollRegion
      anchors.top: root.showPinnedSubHeader ? pinnedSubHeader.bottom : topBar.bottom
      anchors.topMargin: 12
      anchors.bottom: root.showFooter ? footerBar.top : parent.bottom
      anchors.bottomMargin: root.showFooter ? 12 : 20
      width: parent.width

      Flickable {
        id: listScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: scrollContent.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        Shell.ScrollWheel { view: listScroll }

        Column {
          id: scrollContent
          width: listScroll.width
          spacing: 12

          // =========================================================
          // TAB 1: AVAILABLE / LIVE UPDATING / COMPLETE
          // =========================================================
          Column {
            width: parent.width
            spacing: 12
            visible: root.tab === "pending"

            // Empty / Loading State
            Rectangle {
              width: parent.width
              height: 110
              radius: 14
              visible: root.filteredPackages.length === 0 && !root.isUpdating
              color: Shell.PanelStyle.controlFill
              border.width: 1
              border.color: Shell.PanelStyle.outline

              Column {
                anchors.centerIn: parent
                spacing: 4

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: Updates.State.loadingPending
                      ? "Checking for updates…"
                      : Updates.State.checkError !== ""
                          ? "Couldn't check for updates"
                          : root.isRestart
                              ? "Restart to finish applying updates"
                              : "Your system is up to date"
                  color: Updates.State.checkError !== "" && !Updates.State.loadingPending
                      ? "#fe6146" : Shell.Theme.colors.text
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 14
                  font.weight: Font.Medium
                }

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: Math.min(implicitWidth, root.width - 100)
                  horizontalAlignment: Text.AlignHCenter
                  elide: Text.ElideRight
                  visible: !Updates.State.loadingPending
                      && (Updates.State.checkError !== "" || Updates.State.checkedAt !== "")
                  text: Updates.State.checkError !== ""
                      ? Updates.State.checkError
                      : "Last checked at " + Updates.State.checkedAt
                  color: Shell.Theme.colors.text
                  opacity: 0.55
                  font.family: Shell.Theme.plexFontFamily
                  font.pixelSize: 12
                }
              }
            }

            // Package Rows
            Column {
              width: parent.width
              spacing: 6
              visible: root.filteredPackages.length > 0

              Repeater {
                model: root.filteredPackages
                delegate: Rectangle {
                  id: pkgRow
                  required property var modelData
                  required property int index
                  readonly property bool done: root.showingCompletedRun || Updates.State.isCompleted(modelData.name)
                  readonly property bool current: root.isUpdating && !done && Updates.State.liveCurrent === modelData.name

                  width: parent ? parent.width : 0
                  height: 54
                  radius: 12
                  color: current
                      ? Qt.alpha("#cba6f7", 0.14)
                      : pkgHover.hovered ? Shell.PanelStyle.rowHover : Shell.PanelStyle.controlFill
                  border.width: 1
                  border.color: current ? Qt.alpha("#cba6f7", 0.38) : Shell.PanelStyle.outline

                  HoverHandler { id: pkgHover }

                  Rectangle {
                    id: numBadge
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24; height: 24; radius: 12
                    color: pkgRow.done ? Qt.alpha("#cef058", 0.18) : "transparent"
                    border.width: pkgRow.done || pkgRow.current ? 0 : 1
                    border.color: Qt.rgba(1, 1, 1, 0.16)

                    Text {
                      anchors.centerIn: parent
                      visible: !pkgRow.current
                      text: pkgRow.done ? "✓" : String(pkgRow.index + 1)
                      color: pkgRow.done ? "#cef058" : Qt.alpha(Shell.Theme.colors.text, 0.55)
                      font.family: Shell.Theme.plexFontFamily
                      font.pixelSize: pkgRow.done ? 13 : 11
                      font.weight: Font.DemiBold
                    }

                    Updates.Indicator {
                      anchors.centerIn: parent
                      visible: pkgRow.current
                    }
                  }

                  Column {
                    anchors.left: numBadge.right
                    anchors.leftMargin: 12
                    anchors.right: sourceTag.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Row {
                      width: parent.width
                      spacing: 6

                      Text {
                        text: pkgRow.modelData.name
                        color: Shell.Theme.colors.text
                        font.family: Shell.Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, parent.width - (rebootChip.visible ? rebootChip.width + 6 : 0))
                      }

                      Rectangle {
                        id: rebootChip
                        visible: !!pkgRow.modelData.reboot
                        anchors.verticalCenter: parent.verticalCenter
                        width: rebootChipText.implicitWidth + 10
                        height: 17
                        radius: 5
                        color: Qt.alpha("#fe6146", 0.16)

                        Text {
                          id: rebootChipText
                          anchors.centerIn: parent
                          text: "reboot"
                          color: "#fe6146"
                          font.family: Shell.Theme.plexFontFamily
                          font.pixelSize: 10
                          font.weight: Font.Medium
                        }
                      }
                    }

                    Text {
                      width: parent.width
                      text: pkgRow.modelData.old + "  →  " + pkgRow.modelData.new
                      color: Shell.Theme.colors.text
                      opacity: 0.62
                      font.family: Shell.Theme.plexFontFamily
                      font.pixelSize: 11
                      elide: Text.ElideRight
                    }
                  }

                  Rectangle {
                    id: sourceTag
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: sourceTagText.implicitWidth + 14
                    height: 22
                    radius: 6
                    color: root.sourceBg(pkgRow.modelData.source)

                    Text {
                      id: sourceTagText
                      anchors.centerIn: parent
                      text: pkgRow.modelData.source
                      color: root.sourceAccent(pkgRow.modelData.source)
                      font.family: Shell.Theme.plexFontFamily
                      font.pixelSize: 11
                      font.weight: Font.Medium
                    }
                  }
                }
              }
            }
          }

          // =========================================================
          // TAB 2: UPDATE HISTORY
          // =========================================================
          Column {
            width: parent.width
            spacing: 8
            visible: root.tab === "history"

            Rectangle {
              width: parent.width
              height: 92
              radius: 14
              visible: Updates.State.historySessions.length === 0
              color: Shell.PanelStyle.controlFill
              border.width: 1
              border.color: Shell.PanelStyle.outline

              Text {
                anchors.centerIn: parent
                text: Updates.State.loadingHistory ? "Loading update history…" : "No recent updates found"
                color: Shell.Theme.colors.text
                opacity: 0.7
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 13
              }
            }

            Repeater {
              model: Updates.State.historySessions
              delegate: Rectangle {
                id: sessionCard
                required property var modelData
                required property int index
                readonly property bool expanded: root.expandedSessionId === modelData.id

                width: parent ? parent.width : 0
                height: sessionCol.implicitHeight + 24
                radius: 14
                color: Shell.PanelStyle.controlFill
                border.width: 1
                border.color: expanded ? Qt.alpha("#cba6f7", 0.30) : Shell.PanelStyle.outline

                Column {
                  id: sessionCol
                  x: 14; y: 12
                  width: parent.width - 28
                  spacing: 10

                  Item {
                    id: sessionHeader
                    width: parent.width
                    height: 36
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: sessionCard.modelData.date + " " + sessionCard.modelData.summary
                    Accessible.onPressAction: toggleSession()
                    Keys.onReturnPressed: toggleSession()
                    Keys.onSpacePressed: toggleSession()

                    function toggleSession() {
                      root.expandedSessionId = sessionCard.expanded ? "" : sessionCard.modelData.id;
                    }

                    Column {
                      anchors.left: parent.left
                      anchors.right: chevron.left
                      anchors.rightMargin: 8
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: 2

                      Row {
                        spacing: 8
                        Text {
                          text: sessionCard.modelData.date
                          color: Shell.Theme.colors.text
                          font.family: Shell.Theme.fontFamily
                          font.pixelSize: 13
                          font.weight: Font.DemiBold
                        }
                        Rectangle {
                          visible: !!sessionCard.modelData.snapshot
                          anchors.verticalCenter: parent.verticalCenter
                          width: snapText.implicitWidth + 12
                          height: 18
                          radius: 9
                          color: Qt.alpha("#cef058", 0.14)
                          Text {
                            id: snapText
                            anchors.centerIn: parent
                            text: sessionCard.modelData.snapshot || ""
                            color: "#cef058"
                            font.family: Shell.Theme.plexFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Medium
                          }
                        }
                        Rectangle {
                          visible: !!sessionCard.modelData.reboot
                          anchors.verticalCenter: parent.verticalCenter
                          width: histRebootText.implicitWidth + 10
                          height: 18
                          radius: 9
                          color: Qt.alpha("#fe6146", 0.16)
                          Text {
                            id: histRebootText
                            anchors.centerIn: parent
                            text: "reboot"
                            color: "#fe6146"
                            font.family: Shell.Theme.plexFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Medium
                          }
                        }
                      }

                      Text {
                        text: sessionCard.modelData.summary
                            + (sessionCard.modelData.sources.length ? " · " + sessionCard.modelData.sources.join(", ") : "")
                        color: Shell.Theme.colors.text
                        opacity: 0.62
                        font.family: Shell.Theme.fontFamily
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        width: parent.width
                      }
                    }

                    Text {
                      id: chevron
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      text: sessionCard.expanded ? "▾" : "▸"
                      color: Shell.Theme.colors.text
                      opacity: 0.65
                      font.pixelSize: 14
                    }

                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: sessionHeader.toggleSession() }
                  }

                  Column {
                    width: parent.width
                    spacing: 6
                    visible: sessionCard.expanded

                    Rectangle {
                      width: parent.width
                      height: 1
                      color: Shell.PanelStyle.outline
                    }

                    Repeater {
                      model: sessionCard.expanded ? sessionCard.modelData.packages : []
                      delegate: Item {
                        id: hPkg
                        required property var modelData
                        required property int index
                        width: parent ? parent.width : 0
                        height: 22

                        Text {
                          id: hAction
                          anchors.left: parent.left
                          anchors.verticalCenter: parent.verticalCenter
                          visible: hPkg.modelData.action === "installed" || hPkg.modelData.action === "removed"
                          text: hPkg.modelData.action === "installed" ? "+ " : "− "
                          color: hPkg.modelData.action === "installed" ? "#cef058" : "#fe6146"
                          font.family: Shell.Theme.plexFontFamily
                          font.pixelSize: 12
                          font.weight: Font.Bold
                        }

                        Text {
                          anchors.left: hAction.visible ? hAction.right : parent.left
                          anchors.right: hVer.left
                          anchors.rightMargin: 8
                          anchors.verticalCenter: parent.verticalCenter
                          text: hPkg.modelData.name
                          color: Shell.Theme.colors.text
                          font.family: Shell.Theme.fontFamily
                          font.pixelSize: 12
                          elide: Text.ElideRight
                        }

                        Text {
                          id: hVer
                          anchors.right: hSrc.left
                          anchors.rightMargin: 8
                          anchors.verticalCenter: parent.verticalCenter
                          text: hPkg.modelData.old && hPkg.modelData.new
                              ? hPkg.modelData.old + " → " + hPkg.modelData.new
                              : (hPkg.modelData.new || hPkg.modelData.old || hPkg.modelData.action)
                          color: Shell.Theme.colors.text
                          opacity: 0.58
                          font.family: Shell.Theme.plexFontFamily
                          font.pixelSize: 11
                          elide: Text.ElideRight
                          width: Math.min(implicitWidth, 210)
                          horizontalAlignment: Text.AlignRight
                        }

                        Rectangle {
                          id: hSrc
                          anchors.right: parent.right
                          anchors.verticalCenter: parent.verticalCenter
                          width: hSrcText.implicitWidth + 10
                          height: 18
                          radius: 5
                          color: root.sourceBg(hPkg.modelData.source)
                          Text {
                            id: hSrcText
                            anchors.centerIn: parent
                            text: hPkg.modelData.source
                            color: root.sourceAccent(hPkg.modelData.source)
                            font.family: Shell.Theme.plexFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Medium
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
      }

      Settings.ModalScrollBar {
        view: listScroll
        x: parent.width + 12
        y: 4
        height: parent.height - 8
      }
    }

    // Pinned Bottom Action Footer
    Item {
      id: footerBar
      visible: root.showFooter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 20
      width: parent.width
      height: 52

      Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: 1
        color: Shell.PanelStyle.outline
      }

      Rectangle {
        visible: root.isUpdating
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: afterRow.implicitWidth + 20
        height: 38
        radius: 10
        color: Updates.State.pending === "reboot"
            ? Qt.alpha("#cef058", 0.18)
            : afterHover.hovered || activeFocus ? Shell.PanelStyle.controlHover : Shell.PanelStyle.controlFill
        border.width: 1
        border.color: Updates.State.pending === "reboot"
            ? Qt.alpha("#cef058", 0.45)
            : activeFocus ? Qt.alpha("#cba6f7", 0.55) : Shell.PanelStyle.outline
        activeFocusOnTab: true
        Accessible.role: Accessible.CheckBox
        Accessible.name: "Restart after update"
        Accessible.checked: Updates.State.pending === "reboot"
        Accessible.onPressAction: Updates.State.after("reboot")
        Keys.onReturnPressed: Updates.State.after("reboot")
        Keys.onSpacePressed: Updates.State.after("reboot")

        Row {
          id: afterRow
          anchors.centerIn: parent
          spacing: 6
          Text {
            text: Updates.State.pending === "reboot" ? "✓ Restarting after update" : "Restart after update"
            color: Updates.State.pending === "reboot" ? "#cef058" : Shell.Theme.colors.text
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
          }
        }
        HoverHandler { id: afterHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: Updates.State.after("reboot") }
      }

      Rectangle {
        id: primaryBtn
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: primaryBtnText.implicitWidth + 32
        height: 40
        radius: 10
        color: root.isRestart
            ? (primaryHover.hovered || activeFocus ? "#d9f774" : "#cef058")
            : root.isUpdating
                ? (primaryHover.hovered || activeFocus ? Shell.PanelStyle.controlHover : Shell.PanelStyle.controlFill)
                : (primaryHover.hovered || activeFocus ? "#d6b8fb" : "#cba6f7")
        border.width: root.isUpdating || activeFocus ? 1 : 0
        border.color: activeFocus ? Shell.Theme.colors.text : Shell.PanelStyle.outline
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: primaryBtnText.text
        Accessible.onPressAction: triggerPrimary()
        Keys.onReturnPressed: triggerPrimary()
        Keys.onSpacePressed: triggerPrimary()

        function triggerPrimary() {
          if (root.isRestart) Settings.State.requestSessionAction("reboot");
          else if (root.isUpdating) Settings.State.close();
          else Updates.State.start(true);
        }

        Text {
          id: primaryBtnText
          anchors.centerIn: parent
          text: root.isRestart
              ? "Restart now"
              : root.isUpdating
                  ? "Continue in background"
                  : "Update all (" + root.totalCount + ")"
          color: root.isRestart
              ? "#1b322d"
              : root.isUpdating
                  ? Shell.Theme.colors.text
                  : "#2b1347"
          font.family: Shell.Theme.fontFamily
          font.pixelSize: 13
          font.weight: Font.DemiBold
        }

        HoverHandler { id: primaryHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: primaryBtn.triggerPrimary() }
      }
    }
  }
}
