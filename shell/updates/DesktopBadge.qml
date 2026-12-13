pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "." as Updates
import ".." as Shell
import "../settings" as Settings

// Surfaces Pond's Updates.Badge on the desktop wallpaper layer (below app windows)
// so pending updates are visible without opening Super+, Settings.
PanelWindow {
  id: root

  required property var menuScreen

  readonly property string screenName: menuScreen ? menuScreen.name : ""
  readonly property bool shown: Updates.State.status !== ""
      && !Updates.State.desktopBadgeDismissed
      && !Settings.State.opened
  readonly property bool traceActive: shown
      && (Updates.State.status === "available" || Updates.State.status === "restart")
      && !badge.hovered

  screen: menuScreen
  visible: shown || pillFrame.opacity > 0.01
  color: "transparent"

  implicitWidth: Math.max(badge.implicitWidth + 40, 240)
  implicitHeight: badge.implicitHeight + 36

  anchors {
    bottom: true
  }
  margins {
    bottom: 15
  }

  // Sit directly above the wallpaper and strictly below all normal/floating app windows.
  WlrLayershell.layer: WlrLayer.Bottom
  WlrLayershell.namespace: "pond-updates-desktop-" + (screenName || "unknown")
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  WlrLayershell.exclusionMode: ExclusionMode.Ignore

  BackgroundEffect.blurRegion: Shell.Theme.translucent && pillFrame.opacity > Shell.PanelStyle.blurRevealOpacity
      ? pillBlur : null
  Region {
    id: pillBlur
    item: root.shown ? pillFrame : null
    radius: pillFrame.radius
  }

  mask: Region {
    item: root.shown ? pillFrame : null
  }

  Rectangle {
    id: pillFrame
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    width: badge.implicitWidth
    height: badge.implicitHeight
    radius: badge.radius
    color: Shell.Theme.translucent ? Qt.rgba(0.08, 0.08, 0.11, 0.54) : Shell.Theme.colors.modalSurface
    border.width: 1
    border.color: Shell.PanelStyle.outline
    opacity: root.shown ? 1 : 0
    scale: root.shown ? 1 : 0.96

    Behavior on opacity {
      NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }
    onWidthChanged: {
      pillBlur.changed();
      borderTrace.requestPaint();
    }
    onOpacityChanged: pillBlur.changed()

    Updates.Badge {
      id: badge
      anchors.fill: parent
      onRightClicked: Updates.State.dismissDesktopBadge()
    }

    // Subtle traveling light trace along the pill border with a calm pause between sweeps.
    Canvas {
      id: borderTrace
      anchors.fill: parent
      z: 2
      antialiasing: true
      opacity: root.traceActive ? 1 : 0
      visible: opacity > 0.01

      property real progress: 0
      readonly property real fadeEnvelope: {
        if (progress <= 0 || progress >= 1) return 0;
        const edge = 0.12;
        if (progress < edge) return progress / edge;
        if (progress > 1 - edge) return (1 - progress) / edge;
        return 1;
      }

      Behavior on opacity {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
      }

      onProgressChanged: requestPaint()
      onVisibleChanged: if (visible) requestPaint()

      SequentialAnimation on progress {
        running: root.traceActive && borderTrace.visible
        loops: Animation.Infinite
        NumberAnimation {
          from: 0
          to: 1
          duration: 2600
          easing.type: Easing.InOutSine
        }
        PauseAnimation { duration: 4200 }
      }

      function pointAt(d, x0, y0, w, h, r) {
        const topLen = Math.max(0, w - 2 * r);
        const sideLen = Math.max(0, h - 2 * r);
        const arcLen = 0.5 * Math.PI * r;
        const total = 2 * topLen + 2 * sideLen + 4 * arcLen;
        let s = ((d % total) + total) % total;

        if (s < topLen) return { x: x0 + r + s, y: y0 };
        s -= topLen;
        if (s < arcLen) {
          const a = -Math.PI / 2 + (s / arcLen) * (Math.PI / 2);
          return { x: x0 + w - r + Math.cos(a) * r, y: y0 + r + Math.sin(a) * r };
        }
        s -= arcLen;
        if (s < sideLen) return { x: x0 + w, y: y0 + r + s };
        s -= sideLen;
        if (s < arcLen) {
          const a = (s / arcLen) * (Math.PI / 2);
          return { x: x0 + w - r + Math.cos(a) * r, y: y0 + h - r + Math.sin(a) * r };
        }
        s -= arcLen;
        if (s < topLen) return { x: x0 + w - r - s, y: y0 + h };
        s -= topLen;
        if (s < arcLen) {
          const a = Math.PI / 2 + (s / arcLen) * (Math.PI / 2);
          return { x: x0 + r + Math.cos(a) * r, y: y0 + h - r + Math.sin(a) * r };
        }
        s -= arcLen;
        if (s < sideLen) return { x: x0, y: y0 + h - r - s };
        s -= sideLen;
        const a = Math.PI + (s / arcLen) * (Math.PI / 2);
        return { x: x0 + r + Math.cos(a) * r, y: y0 + r + Math.sin(a) * r };
      }

      onPaint: {
        const ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        const env = fadeEnvelope;
        if (env <= 0.001 || width <= 4 || height <= 4) return;

        const inset = 0.75;
        const x0 = inset;
        const y0 = inset;
        const w = width - inset * 2;
        const h = height - inset * 2;
        const r = Math.min(pillFrame.radius - inset, h / 2);
        const total = 2 * Math.max(0, w - 2 * r) + 2 * Math.max(0, h - 2 * r) + 2 * Math.PI * r;
        const arcSpan = total * 0.24;
        const head = progress * total;
        const steps = 28;
        const peakAlpha = 0.62 * env;

        ctx.lineCap = "round";
        ctx.lineJoin = "round";

        for (let i = 0; i < steps; ++i) {
          const t0 = i / steps;
          const t1 = (i + 1) / steps;
          const tm = (t0 + t1) * 0.5;
          // Smooth teardrop taper: gentle trailing tail, crisp glowing head.
          const shape = Math.pow(Math.sin(Math.PI * tm), 1.4) * (0.45 + 0.55 * tm);
          const alpha = peakAlpha * shape;
          if (alpha < 0.01) continue;

          const p0 = pointAt(head - arcSpan * (1 - t0), x0, y0, w, h, r);
          const p1 = pointAt(head - arcSpan * (1 - t1), x0, y0, w, h, r);

          ctx.beginPath();
          ctx.moveTo(p0.x, p0.y);
          ctx.lineTo(p1.x, p1.y);
          ctx.strokeStyle = "rgba(203, 166, 247, " + alpha.toFixed(3) + ")";
          ctx.lineWidth = 1.5;
          ctx.stroke();
        }
      }
    }
  }
}
