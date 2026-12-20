import QtQuick
import Quickshell
import Quickshell.Wayland
import "." as Overview
import ".." as Shell
import "../WorkspaceGrid.js" as Grid
import "../zones" as Zones
import "../settings/appearance" as Appearance

// The extension receives Pond services here so it can live in a separate repo.
Loader {
  id: host
  required property string outputName
  readonly property var theme: Shell.Theme
  readonly property var desktop: Shell.NiriMsg
  readonly property var overview: Overview.State
  readonly property var zones: Zones.State
  readonly property string wallpaper: Appearance.State.wallpaperMode === "custom"
      ? Appearance.State.wallpaperUrl : ""
  readonly property Component preview: Component {
    ScreencopyView {
      // The capture size also sets the displayed size. The grid handles zoom.
      constraintSize: parent.bounds
      captureSource: parent.windowData ? Overview.State.waylandToplevelFor(parent.windowData.address) : null
      live: true
      visible: hasContent
    }
  }
  Connections {
    target: Overview.State
    function onSpatialNavigation(key) {
      if (!host.active || !host.item) return;
      if (host.item.swipe) host.item.swipe(key);
      else host.item.key({key: key});
    }
  }
  function column(id) { return Grid.column(id); }
  function row(id) { return Grid.row(id); }
  function cell(x, y) { return Grid.cell(x, y); }
  function icon(appId) { return desktop._appInfo(appId).iconSource; }

  function snap(win, destination, rect) {
    zones.snapToNormalized(outputName, rect, win.address, host, destination);
  }

  Component.onCompleted: {
    const overrideDir = Quickshell.env("POND_SPATIAL_OVERVIEW_DIR") || "";
    const config = Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config";
    const directory = overrideDir.startsWith("/") ? overrideDir : config + "/quickshell/pond-spatial-overview";
    const sourceUrl = "file://" + directory.split("/").map(encodeURIComponent).join("/") + "/Extension.qml";
    setSource(sourceUrl, { host: host });
  }
  onStatusChanged: if (status === Loader.Error) Qt.callLater(fallback)
  function fallback() {
    overview.spatialAvailable = false;
    if (active) overview.openOverview();
  }
}
