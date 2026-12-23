pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray

Singleton {
  id: root

  property bool showInSidebar: false
  // Keys of the icons hidden from the sidebar. Settings still shows them.
  property var hidden: []
  readonly property var items: SystemTray.items.values
  readonly property var shown: items.filter(item => !isHidden(item))
  signal saveRequested

  // Older Electron apps all share this id prefix, so tell them apart by tooltip.
  function key(item) {
    return item.id.startsWith("chrome_status_icon_")
        ? item.id + ":" + item.tooltipTitle : item.id;
  }
  // Apps without a title fall back to their tooltip, which can run to several lines.
  function label(item) {
    return (item.title || item.tooltipTitle || item.id).trim().split("\n")[0];
  }
  function isHidden(item) { return hidden.includes(key(item)); }

  function load(config) {
    showInSidebar = config.showTray === true;
    hidden = Array.isArray(config.hiddenTray)
        ? config.hiddenTray.filter(key => typeof key === "string") : [];
  }

  function setShown(shown) {
    showInSidebar = shown;
    saveRequested();
  }

  function setHidden(item, hide) {
    const itemKey = key(item);
    const others = hidden.filter(key => key !== itemKey);
    hidden = hide ? others.concat(itemKey) : others;
    saveRequested();
  }

  function showAll() {
    hidden = [];
    saveRequested();
  }
}
