import QtQuick
import Quickshell
import Quickshell.Wayland
import "." as Zones
import ".." as Shell

// Glassmorphic Tiling Shell-style zone overlay + interactive visual layout editor.
// Snap Mode: visual mini-layout dock, frosted zone tiles, click-to-snap, drag-to-span,
// stacked window indicators, and 1-9 keyboard shortcuts.
// Edit Mode: split zones vertically/horizontally, remove/merge zones, drag shared
// interior dividers with live % readouts, adjust gaps, rename, and save custom layouts.
Scope {
  id: root

  Variants {
    model: Zones.State.visible
        ? Quickshell.screens.filter(s => !Zones.State.targetOutputName || s.name === Zones.State.targetOutputName)
        : []

    delegate: PanelWindow {
      id: overlay
      required property var modelData
      screen: modelData

      color: "transparent"
      anchors { left: true; right: true; top: true; bottom: true }
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-zones"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
      WlrLayershell.exclusionMode: ExclusionMode.Ignore

      readonly property bool editing: Zones.State.editing
      readonly property var savedLayout: Zones.State.layoutFor(screen.name)
      readonly property var area: Zones.State.workArea(screen.name, screen)
      readonly property color accentColor: Shell.Theme.colors.accent
      readonly property color textColor: Shell.Theme.colors.text
      readonly property color surfaceColor: Shell.Theme.colors.menuSurface
      readonly property color borderColor: Shell.Theme.colors.panelBorder

      // Draft state used while in Visual Editor mode
      property string draftId: ""
      property string draftName: ""
      property var draftZones: []
      property int draftRevision: 0
      property bool isNewDraft: false
      property int savedGapBeforeEdit: 10

      // Snap interaction state
      property int hoveredIndex: -1
      property bool dragging: false
      property int dragStartIndex: -1
      property var selectedIndices: []

      // Active divider drag state in editor mode
      property string activeSeamKey: ""

      readonly property var activeZones: {
        draftRevision;
        return editing ? draftZones : (savedLayout ? savedLayout.zones : []);
      }

      readonly property var mergedPixelRect: {
        if (!selectedIndices.length) return null;
        const norm = Zones.State.unionNormalizedRect(activeZones, selectedIndices);
        return norm ? Zones.State.pixelRectForNormalized(area, norm) : null;
      }

      // Compute draggable interior seams between zones for the Visual Editor.
      readonly property var editorSeams: {
        draftRevision;
        if (!editing || !draftZones || draftZones.length < 2) return [];
        const eps = 0.004;
        const vMap = {};
        const hMap = {};

        for (let i = 0; i < draftZones.length; i++) {
          const z = draftZones[i];
          const right = z.x + z.w;
          const bottom = z.y + z.h;

          if (right > 0.05 && right < 0.95) {
            const key = Math.round(right * 200);
            if (!vMap[key]) vMap[key] = { pos: right, minSpan: 1, maxSpan: 0, left: [], right: [] };
            vMap[key].left.push(i);
            vMap[key].minSpan = Math.min(vMap[key].minSpan, z.y);
            vMap[key].maxSpan = Math.max(vMap[key].maxSpan, z.y + z.h);
          }
          if (z.x > 0.05 && z.x < 0.95) {
            const key = Math.round(z.x * 200);
            if (!vMap[key]) vMap[key] = { pos: z.x, minSpan: 1, maxSpan: 0, left: [], right: [] };
            vMap[key].right.push(i);
            vMap[key].minSpan = Math.min(vMap[key].minSpan, z.y);
            vMap[key].maxSpan = Math.max(vMap[key].maxSpan, z.y + z.h);
          }
          if (bottom > 0.05 && bottom < 0.95) {
            const key = Math.round(bottom * 200);
            if (!hMap[key]) hMap[key] = { pos: bottom, minSpan: 1, maxSpan: 0, top: [], bottom: [] };
            hMap[key].top.push(i);
            hMap[key].minSpan = Math.min(hMap[key].minSpan, z.x);
            hMap[key].maxSpan = Math.max(hMap[key].maxSpan, z.x + z.w);
          }
          if (z.y > 0.05 && z.y < 0.95) {
            const key = Math.round(z.y * 200);
            if (!hMap[key]) hMap[key] = { pos: z.y, minSpan: 1, maxSpan: 0, top: [], bottom: [] };
            hMap[key].bottom.push(i);
            hMap[key].minSpan = Math.min(hMap[key].minSpan, z.x);
            hMap[key].maxSpan = Math.max(hMap[key].maxSpan, z.x + z.w);
          }
        }

        const seams = [];
        for (const k in vMap) {
          const s = vMap[k];
          if (s.left.length > 0 && s.right.length > 0 && s.maxSpan > s.minSpan + eps) {
            seams.push({
              key: "v-" + k,
              orientation: "vertical",
              pos: s.pos,
              minSpan: s.minSpan,
              maxSpan: s.maxSpan,
              before: s.left,
              after: s.right
            });
          }
        }
        for (const k in hMap) {
          const s = hMap[k];
          if (s.top.length > 0 && s.bottom.length > 0 && s.maxSpan > s.minSpan + eps) {
            seams.push({
              key: "h-" + k,
              orientation: "horizontal",
              pos: s.pos,
              minSpan: s.minSpan,
              maxSpan: s.maxSpan,
              before: s.top,
              after: s.bottom
            });
          }
        }
        return seams;
      }

      function enterEditMode(layoutObj, isNew) {
        const src = Zones.State.cloneLayout(layoutObj || savedLayout);
        savedGapBeforeEdit = Zones.State.gap;
        isNewDraft = !!isNew;
        draftId = src.id;
        draftName = src.name;
        draftZones = src.zones;
        draftRevision++;
        dragging = false;
        selectedIndices = [];
        Zones.State.editing = true;
      }

      function startNewLayout() {
        const fresh = Zones.State.makeDraftLayout();
        enterEditMode(fresh, true);
      }

      function saveDraft() {
        Zones.State.saveLayout({
          id: draftId || ("custom-" + Date.now()),
          name: (draftName || "").trim() || "Custom Layout",
          zones: draftZones
        }, screen.name);
        isNewDraft = false;
        draftZones = [];
        Zones.State.editing = false;
        keyScope.forceActiveFocus();
      }

      function cancelEdit() {
        Zones.State.gap = savedGapBeforeEdit;
        isNewDraft = false;
        draftId = "";
        draftName = "";
        draftZones = [];
        Zones.State.editing = false;
        keyScope.forceActiveFocus();
      }

      function splitZone(index, vertical) {
        if (index < 0 || index >= draftZones.length || draftZones.length >= 9) return;
        const z = draftZones[index];
        if (vertical && z.w < 0.16) return;
        if (!vertical && z.h < 0.16) return;

        const next = draftZones.map(item => ({ x: item.x, y: item.y, w: item.w, h: item.h }));
        if (vertical) {
          const half = Math.round((z.w / 2) * 100) / 100;
          const rest = Math.max(0.08, z.w - half);
          next.splice(index, 1,
            { x: z.x, y: z.y, w: half, h: z.h },
            { x: z.x + half, y: z.y, w: rest, h: z.h }
          );
        } else {
          const half = Math.round((z.h / 2) * 100) / 100;
          const rest = Math.max(0.08, z.h - half);
          next.splice(index, 1,
            { x: z.x, y: z.y, w: z.w, h: half },
            { x: z.x, y: z.y + half, w: z.w, h: rest }
          );
        }
        draftZones = next;
        draftRevision++;
      }

      // Remove a zone and expand an adjacent neighbor sharing a full edge so no hole is left.
      function removeZone(index) {
        if (draftZones.length <= 1 || index < 0 || index >= draftZones.length) return;
        const z = draftZones[index];
        const eps = 0.01;
        const next = draftZones.map(item => ({ x: item.x, y: item.y, w: item.w, h: item.h }));
        let merged = false;

        for (let i = 0; i < next.length; i++) {
          if (i === index) continue;
          const n = next[i];
          // Same vertical span -> merge horizontally
          if (Math.abs(n.y - z.y) < eps && Math.abs(n.h - z.h) < eps) {
            if (Math.abs((n.x + n.w) - z.x) < eps) {
              n.w = Math.min(1 - n.x, n.w + z.w);
              merged = true;
              break;
            }
            if (Math.abs((z.x + z.w) - n.x) < eps) {
              n.x = z.x;
              n.w = Math.min(1 - n.x, n.w + z.w);
              merged = true;
              break;
            }
          }
          // Same horizontal span -> merge vertically
          if (Math.abs(n.x - z.x) < eps && Math.abs(n.w - z.w) < eps) {
            if (Math.abs((n.y + n.h) - z.y) < eps) {
              n.h = Math.min(1 - n.y, n.h + z.h);
              merged = true;
              break;
            }
            if (Math.abs((z.y + z.h) - n.y) < eps) {
              n.y = z.y;
              n.h = Math.min(1 - n.y, n.h + z.h);
              merged = true;
              break;
            }
          }
        }

        // Fallback: expand any neighbor sharing a side proportionally
        if (!merged) {
          for (let i = 0; i < next.length; i++) {
            if (i === index) continue;
            const n = next[i];
            if (Math.abs((n.x + n.w) - z.x) < eps && n.y >= z.y - eps && n.y + n.h <= z.y + z.h + eps) {
              n.w = Math.min(1 - n.x, n.w + z.w);
            } else if (Math.abs((z.x + z.w) - n.x) < eps && n.y >= z.y - eps && n.y + n.h <= z.y + z.h + eps) {
              n.x = z.x;
              n.w = Math.min(1 - n.x, n.w + z.w);
            } else if (Math.abs((n.y + n.h) - z.y) < eps && n.x >= z.x - eps && n.x + n.w <= z.x + z.w + eps) {
              n.h = Math.min(1 - n.y, n.h + z.h);
            } else if (Math.abs((z.y + z.h) - n.y) < eps && n.x >= z.x - eps && n.x + n.w <= z.x + z.w + eps) {
              n.y = z.y;
              n.h = Math.min(1 - n.y, n.h + z.h);
            }
          }
        }

        next.splice(index, 1);
        draftZones = next;
        draftRevision++;
      }

      function moveSeam(seam, newNormPos, snapFine) {
        const minSize = 0.10;
        let minAllowed = 0.10;
        let maxAllowed = 0.90;

        for (const i of seam.before) {
          const z = draftZones[i];
          if (!z) continue;
          minAllowed = Math.max(minAllowed, (seam.orientation === "vertical" ? z.x : z.y) + minSize);
        }
        for (const i of seam.after) {
          const z = draftZones[i];
          if (!z) continue;
          maxAllowed = Math.min(maxAllowed, (seam.orientation === "vertical" ? (z.x + z.w) : (z.y + z.h)) - minSize);
        }
        if (maxAllowed <= minAllowed) return;

        const step = snapFine ? 0.01 : 0.025;
        let clamped = Math.max(minAllowed, Math.min(maxAllowed, newNormPos));
        clamped = Math.round(clamped / step) * step;
        clamped = Math.max(minAllowed, Math.min(maxAllowed, clamped));

        const next = draftZones.map(item => ({ x: item.x, y: item.y, w: item.w, h: item.h }));
        if (seam.orientation === "vertical") {
          for (const i of seam.before)
            next[i].w = Math.max(minSize, clamped - next[i].x);
          for (const i of seam.after) {
            const right = next[i].x + next[i].w;
            next[i].x = clamped;
            next[i].w = Math.max(minSize, right - clamped);
          }
        } else {
          for (const i of seam.before)
            next[i].h = Math.max(minSize, clamped - next[i].y);
          for (const i of seam.after) {
            const bottom = next[i].y + next[i].h;
            next[i].y = clamped;
            next[i].h = Math.max(minSize, bottom - clamped);
          }
        }
        draftZones = next;
        draftRevision++;
      }

      function zoneIndexAt(px, py) {
        for (let i = 0; i < activeZones.length; i++) {
          const r = Zones.State.pixelRectForNormalized(area, activeZones[i]);
          if (px >= r.x && px <= r.x + r.width && py >= r.y && py <= r.y + r.height)
            return i;
        }
        return -1;
      }

      function updateSpanSelection(currentIdx) {
        if (dragStartIndex < 0 || currentIdx < 0) {
          selectedIndices = dragStartIndex >= 0 ? [dragStartIndex] : [];
          return;
        }
        const zA = activeZones[dragStartIndex];
        const zB = activeZones[currentIdx];
        if (!zA || !zB) return;
        const minX = Math.min(zA.x, zB.x);
        const minY = Math.min(zA.y, zB.y);
        const maxX = Math.max(zA.x + zA.w, zB.x + zB.w);
        const maxY = Math.max(zA.y + zA.h, zB.y + zB.h);
        const picked = [];
        for (let i = 0; i < activeZones.length; i++) {
          const z = activeZones[i];
          const cx = z.x + z.w / 2;
          const cy = z.y + z.h / 2;
          if (cx >= minX - 0.001 && cx <= maxX + 0.001 && cy >= minY - 0.001 && cy <= maxY + 0.001)
            picked.push(i);
        }
        selectedIndices = picked;
      }

      Component.onCompleted: {
        if (editing && draftZones.length === 0)
          enterEditMode(savedLayout);
      }

      onEditingChanged: {
        if (editing && draftZones.length === 0)
          enterEditMode(savedLayout);
      }

      // Keyboard navigation
      FocusScope {
        id: keyScope
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()

        Keys.onPressed: event => {
          if (event.key === Qt.Key_Escape) {
            if (overlay.editing) overlay.cancelEdit();
            else Zones.State.close();
            event.accepted = true;
            return;
          }
          if (overlay.editing) return;

          if (event.key === Qt.Key_E) {
            overlay.enterEditMode(overlay.savedLayout);
            event.accepted = true;
          } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Right || event.key === Qt.Key_BracketRight) {
            Zones.State.cycleLayout(overlay.screen.name, 1);
            event.accepted = true;
          } else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left || event.key === Qt.Key_BracketLeft) {
            Zones.State.cycleLayout(overlay.screen.name, -1);
            event.accepted = true;
          } else if (event.key === Qt.Key_F || event.key === Qt.Key_Space) {
            Zones.State.snapToNormalized(overlay.screen.name, { x: 0, y: 0, w: 1, h: 1 },
                Zones.State.targetWindowAddress, overlay.screen);
            event.accepted = true;
          } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            const idx = event.key - Qt.Key_1;
            if (idx < overlay.activeZones.length)
              Zones.State.snapToZones(overlay.screen.name, [idx], overlay.screen);
            event.accepted = true;
          }
        }
      }

      // Soft dark backdrop scrim
      Rectangle {
        anchors.fill: parent
        color: overlay.editing ? "#88000000" : "#66000000"
        Behavior on color { ColorAnimation { duration: 180 } }
      }

      // Snap mode pointer surface (disabled in editor mode so zone buttons & dividers take clicks)
      MouseArea {
        anchors.fill: parent
        enabled: !overlay.editing
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPositionChanged: mouse => {
          const idx = overlay.zoneIndexAt(mouse.x, mouse.y);
          overlay.hoveredIndex = idx;
          if (overlay.dragging && idx >= 0)
            overlay.updateSpanSelection(idx);
        }
        onPressed: mouse => {
          if (mouse.button === Qt.RightButton) {
            Zones.State.close();
            return;
          }
          const idx = overlay.zoneIndexAt(mouse.x, mouse.y);
          if (idx < 0) {
            Zones.State.close();
            return;
          }
          overlay.dragging = true;
          overlay.dragStartIndex = idx;
          overlay.selectedIndices = [idx];
        }
        onReleased: mouse => {
          if (!overlay.dragging) return;
          overlay.dragging = false;
          if (overlay.selectedIndices.length > 0)
            Zones.State.snapToZones(overlay.screen.name, overlay.selectedIndices, overlay.screen);
          overlay.dragStartIndex = -1;
          overlay.selectedIndices = [];
        }
      }

      // Full-screen frosted glass zone cards
      Repeater {
        model: overlay.activeZones.length
        delegate: Rectangle {
          id: zoneCard
          required property int index
          readonly property var normZone: overlay.activeZones[index]
          readonly property var rect: Zones.State.pixelRectForNormalized(overlay.area, normZone)
          readonly property bool isSelected: !overlay.editing && overlay.selectedIndices.indexOf(index) >= 0
          readonly property bool isHovered: !overlay.editing && !overlay.dragging && overlay.hoveredIndex === index
          readonly property int stackedCount: overlay.editing ? 0
              : Zones.State.windowCountInZone(overlay.screen.name, overlay.area, normZone)
          readonly property int pctW: Math.round(normZone.w * 100)
          readonly property int pctH: Math.round(normZone.h * 100)

          x: rect.x
          y: rect.y
          width: rect.width
          height: rect.height
          radius: 18

          color: isSelected
              ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.28)
              : isHovered
                ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.16)
                : overlay.editing
                  ? Qt.rgba(overlay.surfaceColor.r, overlay.surfaceColor.g, overlay.surfaceColor.b, 0.72)
                  : Qt.rgba(overlay.surfaceColor.r, overlay.surfaceColor.g, overlay.surfaceColor.b, 0.56)

          border.width: isSelected ? 2.5 : (isHovered || overlay.editing ? 1.5 : 1)
          border.color: isSelected
              ? overlay.accentColor
              : isHovered
                ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.85)
                : overlay.borderColor

          Behavior on color { ColorAnimation { duration: 120 } }
          Behavior on border.color { ColorAnimation { duration: 120 } }

          // Subtle top inner glass highlight sheen
          Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, parent.radius - 1)
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, isHovered || isSelected ? 0.16 : 0.07)
          }

          // Center badge & info (Snap Mode)
          Column {
            anchors.centerIn: parent
            spacing: 8
            visible: !overlay.editing

            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              width: 50
              height: 50
              radius: 15
              scale: isHovered || isSelected ? 1.08 : 1.0
              color: isSelected || isHovered
                  ? overlay.accentColor
                  : Qt.rgba(overlay.textColor.r, overlay.textColor.g, overlay.textColor.b, 0.12)
              border.width: 1
              border.color: isSelected || isHovered
                  ? Qt.rgba(1, 1, 1, 0.4)
                  : Qt.rgba(overlay.textColor.r, overlay.textColor.g, overlay.textColor.b, 0.2)

              Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
              Behavior on color { ColorAnimation { duration: 120 } }

              Text {
                anchors.centerIn: parent
                text: String(index + 1)
                font.family: Shell.Theme.plexFontFamily
                font.pixelSize: 20
                font.weight: Font.Bold
                color: isSelected || isHovered ? "#1D1626" : overlay.textColor
              }
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: zoneCard.pctW + "% × " + zoneCard.pctH + "%"
              font.family: Shell.Theme.fontFamily
              font.pixelSize: 13
              font.weight: Font.DemiBold
              color: overlay.textColor
              opacity: isHovered || isSelected ? 1.0 : 0.85
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: rect.width + " × " + rect.height
              font.family: Shell.Theme.plexFontFamily
              font.pixelSize: 11
              color: overlay.textColor
              opacity: isHovered || isSelected ? 0.85 : 0.55
            }

            // Stacked windows pill (highlights Pond's overlapping-zone superpower!)
            Rectangle {
              visible: zoneCard.stackedCount > 0
              anchors.horizontalCenter: parent.horizontalCenter
              height: 24
              width: stackRow.implicitWidth + 16
              radius: 12
              color: Qt.rgba(overlay.textColor.r, overlay.textColor.g, overlay.textColor.b, 0.12)
              border.width: 1
              border.color: Qt.rgba(overlay.textColor.r, overlay.textColor.g, overlay.textColor.b, 0.18)

              Row {
                id: stackRow
                anchors.centerIn: parent
                spacing: 6
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: 6
                  height: 6
                  radius: 3
                  color: overlay.accentColor
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: zoneCard.stackedCount === 1 ? "1 window here" : (zoneCard.stackedCount + " stacked here")
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 11
                  color: overlay.textColor
                  opacity: 0.9
                }
              }
            }
          }

          // Visual Editor controls inside each zone
          Column {
            anchors.centerIn: parent
            spacing: 10
            visible: overlay.editing

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: "Zone " + (index + 1) + "  ·  " + zoneCard.pctW + "% × " + zoneCard.pctH + "%"
              font.family: Shell.Theme.plexFontFamily
              font.pixelSize: 13
              font.weight: Font.DemiBold
              color: overlay.textColor
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: rect.width + " × " + rect.height + " px"
              font.family: Shell.Theme.plexFontFamily
              font.pixelSize: 11
              color: overlay.textColor
              opacity: 0.65
            }

            Row {
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: 8

              // Split Vertical (Left | Right)
              Rectangle {
                readonly property bool canSplit: overlay.draftZones.length < 9 && normZone.w >= 0.16
                height: 34
                width: splitVLabel.implicitWidth + 22
                radius: 10
                opacity: canSplit ? 1.0 : 0.35
                color: splitVMouse.containsMouse && canSplit
                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.32)
                    : Shell.Theme.colors.drawerFill
                border.width: 1
                border.color: splitVMouse.containsMouse && canSplit ? overlay.accentColor : overlay.borderColor

                Text {
                  id: splitVLabel
                  anchors.centerIn: parent
                  text: "◫ Split |"
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 12
                  font.weight: Font.Medium
                  color: overlay.textColor
                }
                MouseArea {
                  id: splitVMouse
                  anchors.fill: parent
                  enabled: parent.canSplit
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: overlay.splitZone(zoneCard.index, true)
                }
              }

              // Split Horizontal (Top / Bottom)
              Rectangle {
                readonly property bool canSplit: overlay.draftZones.length < 9 && normZone.h >= 0.16
                height: 34
                width: splitHLabel.implicitWidth + 22
                radius: 10
                opacity: canSplit ? 1.0 : 0.35
                color: splitHMouse.containsMouse && canSplit
                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.32)
                    : Shell.Theme.colors.drawerFill
                border.width: 1
                border.color: splitHMouse.containsMouse && canSplit ? overlay.accentColor : overlay.borderColor

                Text {
                  id: splitHLabel
                  anchors.centerIn: parent
                  text: "⊟ Split —"
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 12
                  font.weight: Font.Medium
                  color: overlay.textColor
                }
                MouseArea {
                  id: splitHMouse
                  anchors.fill: parent
                  enabled: parent.canSplit
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: overlay.splitZone(zoneCard.index, false)
                }
              }

              // Remove / Merge Zone
              Rectangle {
                visible: overlay.draftZones.length > 1
                height: 34
                width: 34
                radius: 10
                color: rmMouse.containsMouse ? "#55FF6B6B" : Shell.Theme.colors.drawerFill
                border.width: 1
                border.color: rmMouse.containsMouse ? "#FF8A8A" : overlay.borderColor

                Text {
                  anchors.centerIn: parent
                  text: "×"
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 16
                  font.weight: Font.Bold
                  color: rmMouse.containsMouse ? "#FFD6D6" : overlay.textColor
                }
                MouseArea {
                  id: rmMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: overlay.removeZone(zoneCard.index)
                }
              }
            }
          }
        }
      }

      // Draggable shared interior divider handles (Visual Editor Mode)
      Repeater {
        model: overlay.editorSeams
        delegate: Item {
          id: seamHandle
          required property var modelData
          readonly property bool isVert: modelData.orientation === "vertical"
          readonly property real innerX: overlay.area.x + Zones.State.gap
          readonly property real innerY: overlay.area.y + Zones.State.gap
          readonly property real innerW: Math.max(100, overlay.area.width - Zones.State.gap * 2)
          readonly property real innerH: Math.max(100, overlay.area.height - Zones.State.gap * 2)
          readonly property bool activeDrag: overlay.activeSeamKey === modelData.key
          readonly property bool hovered: seamMouse.containsMouse || activeDrag

          z: 8
          x: isVert
              ? Math.round(innerX + modelData.pos * innerW) - 12
              : Math.round(innerX + modelData.minSpan * innerW) + 20
          y: isVert
              ? Math.round(innerY + modelData.minSpan * innerH) + 20
              : Math.round(innerY + modelData.pos * innerH) - 12
          width: isVert ? 24 : Math.max(40, Math.round((modelData.maxSpan - modelData.minSpan) * innerW) - 40)
          height: isVert ? Math.max(40, Math.round((modelData.maxSpan - modelData.minSpan) * innerH) - 40) : 24

          // Glowing seam guide line
          Rectangle {
            anchors.centerIn: parent
            width: seamHandle.isVert ? (seamHandle.hovered ? 4 : 2) : parent.width
            height: seamHandle.isVert ? parent.height : (seamHandle.hovered ? 4 : 2)
            radius: 2
            color: seamHandle.hovered
                ? overlay.accentColor
                : Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.35)
            Behavior on color { ColorAnimation { duration: 100 } }
          }

          // Center tactile drag pill with % readout
          Rectangle {
            anchors.centerIn: parent
            width: seamHandle.isVert ? (seamHandle.activeDrag ? 46 : 16) : (seamHandle.activeDrag ? 54 : 56)
            height: seamHandle.isVert ? (seamHandle.activeDrag ? 28 : 56) : (seamHandle.activeDrag ? 28 : 16)
            radius: 10
            color: seamHandle.hovered ? overlay.accentColor : overlay.surfaceColor
            border.width: 1.5
            border.color: seamHandle.hovered ? Qt.rgba(1, 1, 1, 0.65) : overlay.accentColor

            Text {
              anchors.centerIn: parent
              visible: seamHandle.activeDrag
              text: Math.round(seamHandle.modelData.pos * 100) + "%"
              font.family: Shell.Theme.plexFontFamily
              font.pixelSize: 11
              font.weight: Font.Bold
              color: "#1D1626"
            }

            // Grip dots when idle
            Row {
              anchors.centerIn: parent
              visible: !seamHandle.activeDrag && !seamHandle.isVert
              spacing: 4
              Repeater {
                model: 3
                Rectangle { width: 4; height: 4; radius: 2; color: seamHandle.hovered ? "#1D1626" : overlay.textColor }
              }
            }
            Column {
              anchors.centerIn: parent
              visible: !seamHandle.activeDrag && seamHandle.isVert
              spacing: 4
              Repeater {
                model: 3
                Rectangle { width: 4; height: 4; radius: 2; color: seamHandle.hovered ? "#1D1626" : overlay.textColor }
              }
            }
          }

          MouseArea {
            id: seamMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: seamHandle.isVert ? Qt.SizeHorCursor : Qt.SizeVerCursor
            onPressed: overlay.activeSeamKey = seamHandle.modelData.key
            onReleased: overlay.activeSeamKey = ""
            onPositionChanged: mouse => {
              if (!pressed) return;
              const pt = mapToItem(overlay.contentItem, mouse.x, mouse.y);
              const normPos = seamHandle.isVert
                  ? (pt.x - seamHandle.innerX) / seamHandle.innerW
                  : (pt.y - seamHandle.innerY) / seamHandle.innerH;
              const fine = (mouse.modifiers & Qt.ShiftModifier) !== 0;
              overlay.moveSeam(seamHandle.modelData, normPos, fine);
            }
          }
        }
      }

      // Live merged-span preview box when dragging across 2+ zones in Snap Mode
      Rectangle {
        visible: !overlay.editing && overlay.dragging && overlay.selectedIndices.length > 1 && overlay.mergedPixelRect !== null
        z: 6
        x: overlay.mergedPixelRect ? overlay.mergedPixelRect.x : 0
        y: overlay.mergedPixelRect ? overlay.mergedPixelRect.y : 0
        width: overlay.mergedPixelRect ? overlay.mergedPixelRect.width : 0
        height: overlay.mergedPixelRect ? overlay.mergedPixelRect.height : 0
        radius: 18
        color: Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.22)
        border.width: 3
        border.color: overlay.accentColor

        Rectangle {
          anchors.centerIn: parent
          height: 36
          width: spanText.implicitWidth + 28
          radius: 12
          color: overlay.accentColor
          Text {
            id: spanText
            anchors.centerIn: parent
            text: "Span " + overlay.selectedIndices.length + " zones · "
                + (overlay.mergedPixelRect ? (overlay.mergedPixelRect.width + " × " + overlay.mergedPixelRect.height) : "")
            font.family: Shell.Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: "#1D1626"
          }
        }
      }

      // Top Visual Layout Switcher Dock (Snap Mode)
      Rectangle {
        id: switcherDock
        visible: !overlay.editing
        z: 12
        anchors.top: parent.top
        anchors.topMargin: overlay.area.y + 22
        x: overlay.area.x + Math.round((overlay.area.width - width) / 2)
        height: 96
        width: Math.min(overlay.area.width - 40, dockRow.implicitWidth + 24)
        radius: 18
        color: Shell.Theme.colors.panelGradient ? "transparent" : overlay.surfaceColor
        border.width: 1.5
        border.color: overlay.borderColor
        clip: true
        Shell.GradientFill { fill: Shell.Theme.colors.panelGradient }

        Row {
          id: dockRow
          anchors.centerIn: parent
          spacing: 10

          Repeater {
            model: Zones.State.layouts
            delegate: Zones.LayoutThumb {
              required property var modelData
              layoutData: modelData
              active: overlay.savedLayout && overlay.savedLayout.id === modelData.id
              onClicked: Zones.State.setLayoutFor(overlay.screen.name, modelData.id)
            }
          }

          // Subtle vertical divider
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: 54
            color: Qt.rgba(overlay.textColor.r, overlay.textColor.g, overlay.textColor.b, 0.16)
          }

          // Edit & + New action buttons stacked neatly
          Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Row {
              spacing: 6

              Rectangle {
                width: 72
                height: 34
                radius: 10
                color: editBtnMouse.containsMouse
                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.28)
                    : Shell.Theme.colors.drawerFill
                border.width: 1
                border.color: editBtnMouse.containsMouse ? overlay.accentColor : overlay.borderColor

                Text {
                  anchors.centerIn: parent
                  text: "✎ Edit"
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 12
                  font.weight: Font.DemiBold
                  color: overlay.textColor
                }
                MouseArea {
                  id: editBtnMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: overlay.enterEditMode(overlay.savedLayout)
                }
              }

              Rectangle {
                width: 68
                height: 34
                radius: 10
                color: newBtnMouse.containsMouse
                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.28)
                    : Shell.Theme.colors.drawerFill
                border.width: 1
                border.color: newBtnMouse.containsMouse ? overlay.accentColor : overlay.borderColor

                Text {
                  anchors.centerIn: parent
                  text: "+ New"
                  font.family: Shell.Theme.fontFamily
                  font.pixelSize: 12
                  font.weight: Font.DemiBold
                  color: overlay.textColor
                }
                MouseArea {
                  id: newBtnMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: overlay.startNewLayout()
                }
              }
            }

            // Auto-snap mode cycler (Smart / Cursor / Off)
            Rectangle {
              width: 146
              height: 34
              radius: 10
              readonly property bool enabledMode: Zones.State.autoSnapMode !== "off"
              color: autoBtnMouse.containsMouse
                  ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.28)
                  : enabledMode
                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.14)
                    : Shell.Theme.colors.drawerFill
              border.width: 1
              border.color: autoBtnMouse.containsMouse || enabledMode ? overlay.accentColor : overlay.borderColor

              Text {
                anchors.centerIn: parent
                text: Zones.State.autoSnapLabel()
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: overlay.textColor
              }
              MouseArea {
                id: autoBtnMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Zones.State.cycleAutoSnapMode()
              }
            }
          }
        }
      }

      // Top Visual Editor Toolbar (Edit Mode)
      Rectangle {
        id: editorDock
        visible: overlay.editing
        z: 12
        anchors.top: parent.top
        anchors.topMargin: overlay.area.y + 22
        x: overlay.area.x + Math.round((overlay.area.width - width) / 2)
        height: 56
        width: editorRow.implicitWidth + 24
        radius: 16
        color: Shell.Theme.colors.panelGradient ? "transparent" : overlay.surfaceColor
        border.width: 1.5
        border.color: overlay.accentColor
        clip: true
        Shell.GradientFill { fill: Shell.Theme.colors.panelGradient }

        Row {
          id: editorRow
          anchors.centerIn: parent
          spacing: 10

          // Editable layout name
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 164
            height: 36
            radius: 10
            color: Shell.Theme.colors.drawerFill
            border.width: 1
            border.color: nameInput.activeFocus ? overlay.accentColor : overlay.borderColor

            TextInput {
              id: nameInput
              anchors.fill: parent
              anchors.leftMargin: 10
              anchors.rightMargin: 10
              verticalAlignment: TextInput.AlignVCenter
              text: overlay.draftName
              onTextEdited: overlay.draftName = text
              font.family: Shell.Theme.fontFamily
              font.pixelSize: 13
              font.weight: Font.DemiBold
              color: overlay.textColor
              selectionColor: overlay.accentColor
              selectedTextColor: "#1D1626"
              clip: true
              Keys.onReturnPressed: overlay.saveDraft()
              Keys.onEscapePressed: overlay.cancelEdit()
            }
          }

          // Live Gap stepper
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 36
            width: gapRow.implicitWidth + 14
            radius: 10
            color: Shell.Theme.colors.drawerFill
            border.width: 1
            border.color: overlay.borderColor

            Row {
              id: gapRow
              anchors.centerIn: parent
              spacing: 8

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Gap"
                font.family: Shell.Theme.fontFamily
                font.pixelSize: 12
                color: overlay.textColor
                opacity: 0.7
              }
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 24; radius: 6
                color: gapMinus.containsMouse ? Shell.Theme.colors.drawerHover : "transparent"
                Text { anchors.centerIn: parent; text: "−"; color: overlay.textColor; font.pixelSize: 14; font.weight: Font.Bold }
                MouseArea { id: gapMinus; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Zones.State.gap = Math.max(0, Math.min(32, Zones.State.gap - 2)) }
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Zones.State.gap + "px"
                font.family: Shell.Theme.plexFontFamily
                font.pixelSize: 12
                color: overlay.textColor
              }
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 24; radius: 6
                color: gapPlus.containsMouse ? Shell.Theme.colors.drawerHover : "transparent"
                Text { anchors.centerIn: parent; text: "+"; color: overlay.textColor; font.pixelSize: 14; font.weight: Font.Bold }
                MouseArea { id: gapPlus; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Zones.State.gap = Math.max(0, Math.min(32, Zones.State.gap + 2)) }
              }
            }
          }

          // Delete layout (only when editing an existing saved layout and > 1 exists)
          Rectangle {
            visible: !overlay.isNewDraft && Zones.State.layouts.length > 1
            anchors.verticalCenter: parent.verticalCenter
            height: 36
            width: delLabel.implicitWidth + 20
            radius: 10
            color: delMouse.containsMouse ? "#55FF6B6B" : Shell.Theme.colors.drawerFill
            border.width: 1
            border.color: delMouse.containsMouse ? "#FF8A8A" : overlay.borderColor
            Text { id: delLabel; anchors.centerIn: parent; text: "Delete"; font.family: Shell.Theme.fontFamily; font.pixelSize: 12; color: overlay.textColor }
            MouseArea {
              id: delMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                Zones.State.deleteLayout(overlay.draftId, overlay.screen.name);
                Zones.State.editing = false;
                keyScope.forceActiveFocus();
              }
            }
          }

          // Cancel
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 36
            width: cancelLabel.implicitWidth + 22
            radius: 10
            color: cancelMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill
            border.width: 1
            border.color: overlay.borderColor
            Text { id: cancelLabel; anchors.centerIn: parent; text: "Cancel"; font.family: Shell.Theme.fontFamily; font.pixelSize: 12; color: overlay.textColor }
            MouseArea { id: cancelMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: overlay.cancelEdit() }
          }

          // Save primary CTA
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 36
            width: saveLabel.implicitWidth + 26
            radius: 10
            color: saveMouse.containsMouse ? Qt.lighter(overlay.accentColor, 1.08) : overlay.accentColor
            Text {
              id: saveLabel
              anchors.centerIn: parent
              text: "Save Layout"
              font.family: Shell.Theme.fontFamily
              font.pixelSize: 12
              font.weight: Font.Bold
              color: "#1D1626"
            }
            MouseArea { id: saveMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: overlay.saveDraft() }
          }
        }
      }

      // Bottom hint bar
      Rectangle {
        z: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 22
        x: overlay.area.x + Math.round((overlay.area.width - width) / 2)
        height: 34
        width: hintText.implicitWidth + 28
        radius: 12
        color: Shell.Theme.colors.panelGradient ? "transparent" : overlay.surfaceColor
        border.width: 1
        border.color: overlay.borderColor
        clip: true
        Shell.GradientFill { fill: Shell.Theme.colors.panelGradient }

        Text {
          id: hintText
          anchors.centerIn: parent
          text: overlay.editing
              ? "Drag dividers to resize (Shift for 1% precision) · Split or remove zones · Save to persist"
              : "Click or press 1–" + overlay.activeZones.length + " to snap · Drag to span · E: visual editor · Tab: switch layout · F: full · Esc: close"
          font.family: Shell.Theme.fontFamily
          font.pixelSize: 12
          color: overlay.textColor
          opacity: 0.88
        }
      }
    }
  }
}
