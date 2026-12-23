pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "." as Tray
import ".." as Shell
import "../settings" as Settings

// An app's own tray menu beside the sidebar, plus its sidebar visibility.
FocusScope {
  id: root
  // Taken up by open(), so the menu fading out keeps its own entries.
  property var requestedItem: null
  property var item: null
  property var menuPath: []
  property bool opened: false
  property real maximumHeight: 600
  readonly property bool present: Tray.State.items.includes(item)
  readonly property int visibilityAction: -2
  readonly property var entries: {
    const level = openers.instances[openers.instances.length - 1];
    return level ? level.children.values : [];
  }
  readonly property var options: {
    const rows = entries.map((entry, index) => ({
      value: index, label: entry.text, separator: entry.isSeparator,
      disabled: entry.isSeparator || !entry.enabled,
      checked: entry.checkState === Qt.Checked, submenu: entry.hasChildren
    }));
    if (menuPath.length > 1) return [{value: -1, label: "Back"}].concat(rows);
    if (!present) return rows;
    return rows.concat(rows.length ? [{value: "", label: "", separator: true, disabled: true}] : [],
        [{value: visibilityAction, label: Tray.State.isHidden(item) ? "Show in sidebar" : "Hide from sidebar"}]);
  }

  function open() {
    item = requestedItem;
    menuPath = item?.hasMenu ? [item.menu] : [];
    opened = true;
  }
  function closeAll() { opened = false; }
  function back() {
    if (menuPath.length > 1) menuPath = menuPath.slice(0, -1);
    else closeAll();
  }
  function choose(value) {
    if (value === visibilityAction) {
      Tray.State.setHidden(item, !Tray.State.isHidden(item));
      closeAll();
      return;
    }
    const entry = entries[value];
    if (!entry) {
      back();
    } else if (entry.hasChildren) {
      menuPath = menuPath.concat(entry);
    } else {
      entry.triggered();
      closeAll();
    }
  }

  width: 236
  height: menu.height
  visible: opened || opacity > 0
  opacity: opened ? 1 : 0
  Behavior on opacity { Shell.HoverAnimation {} }
  onPresentChanged: if (!present) closeAll()
  onVisibleChanged: {
    if (visible) return;
    menuPath = [];
    item = null;
  }

  // One opener per level. Releasing a parent tears down the menus under it.
  Variants {
    id: openers
    model: root.menuPath
    delegate: QsMenuOpener {
      required property var modelData
      menu: modelData
    }
  }

  Loader {
    id: menu
    active: root.visible
    focus: true
    onLoaded: item.forceActiveFocus()
    sourceComponent: Component {
      Settings.Dropdown {
        width: root.width
        maximumHeight: root.maximumHeight
        actionMenu: true
        // Hyprland blurs behind every pixel above ignore_alpha (0.05) on pond-sidebar.
        shadows: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ? [] : Shell.PanelStyle.frontShadows.slice(-1)
        options: root.options
        onDismissed: root.back()
        onSelected: value => root.choose(Number(value))
      }
    }
  }
}
