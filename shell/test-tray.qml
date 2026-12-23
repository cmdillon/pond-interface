// Run with QT_QPA_PLATFORM=offscreen qs -p shell/test-tray.qml. Set POND_TRAY_SHOTS
// to a folder to also save pictures. Reads the running tray apps' menus but never triggers them.
import QtQuick
import Quickshell
import "." as Shell
import "tray" as Tray

ShellRoot {
  id: root
  property int saves: 0
  readonly property string shots: Quickshell.env("POND_TRAY_SHOTS") || ""
  readonly property var fakes: ["a", "b", "c", "d", "e"].map(name =>
      ({id: name, title: name.toUpperCase(), tooltipTitle: "", icon: "image://icon/vicinae", hasMenu: false}))

  function expect(actual, expected, what) {
    if (JSON.stringify(actual) !== JSON.stringify(expected))
      throw new Error(what + ": expected " + JSON.stringify(expected) + ", got " + JSON.stringify(actual));
  }

  function checkState() {
    const state = Tray.State;
    state.load({});
    expect([state.showInSidebar, state.hidden], [false, []], "Defaults");
    state.load({showTray: "yes", hiddenTray: "a"});
    expect([state.showInSidebar, state.hidden], [false, []], "Invalid settings");
    state.load({showTray: true, hiddenTray: ["a", 3]});
    expect([state.showInSidebar, state.hidden], [true, ["a"]], "Saved settings");
    state.setHidden(fakes[1], true);
    state.setHidden(fakes[1], true);
    expect(state.hidden, ["a", "b"], "Hide");
    state.setHidden(fakes[0], false);
    expect([state.hidden, state.isHidden(fakes[0]), state.isHidden(fakes[1])], [["b"], false, true], "Unhide");
    state.showAll();
    expect([state.hidden, saves], [[], 4], "Show all");
    expect([state.label(fakes[0]), state.label({title: "", tooltipTitle: "App (idle)\nHost: running", id: "app"}),
            state.label({title: "", tooltipTitle: "", id: "app"})], ["A", "App (idle)", "app"], "Labels");
    const electron = title => state.key({id: "chrome_status_icon_1", tooltipTitle: title});
    if (electron("Slack") === electron("Signal")) throw new Error("Electron apps share a key");
  }

  function checkCard() {
    for (const [count, overflow] of [[1, 0], [3, 0], [4, 2], [5, 3]]) {
      card.items = fakes.slice(0, count);
      expect([card.visible, card.overflow], [true, overflow], count + " icons");
    }
    card.items = [];
    expect(card.visible, false, "Empty card");
    card.items = fakes;
    Tray.State.showInSidebar = false;
    expect(card.visible, false, "Card turned off");
    Tray.State.showInSidebar = true;
  }

  function checkMenu() {
    const labels = menu.options.map(option => option.label);
    expect(labels[labels.length - 1], "Hide from sidebar", "Visibility action");
    if (menu.requestedItem?.hasMenu && labels.length < 3) throw new Error("The app's menu did not load");
    console.log("Menu of", Tray.State.label(menu.item) + ":", labels.filter(Boolean).join(", "));
    const parent = menu.options.find(option => option.submenu);
    if (parent) {
      menu.choose(parent.value);
      expect(menu.options[0].label, "Back", "Submenu");
      menu.choose(-1);
      expect(menu.menuPath.length, 1, "Back");
    }
    menu.choose(menu.visibilityAction);
    expect([Tray.State.isHidden(menu.item), menu.opened], [true, false], "Hide from the menu");
    menu.open();
  }

  Connections { target: Tray.State; function onSaveRequested() { root.saves++; } }

  FloatingWindow {
    implicitWidth: 860
    implicitHeight: 420
    color: "#3a463c"
    Item {
      id: scene
      anchors.fill: parent
      Rectangle { anchors.fill: parent; color: "#3a463c" }
      Tray.SidebarCard { id: card; x: 10; y: 10; width: implicitWidth || 156 }
      Tray.SidebarCard { x: 10; y: 70; width: 156 }
      Tray.SidebarCard { x: 10; y: 130; width: 48; collapseProgress: 1 }
      Tray.Menu { id: menu; x: 190; y: 10 }
      Tray.Panel { id: panel; x: 450; y: 10 }
    }
  }

  Timer {
    running: true
    interval: 1500
    onTriggered: root.attempt(() => {
      root.checkState();
      root.checkCard();
      menu.requestedItem = Tray.State.items.find(item => item.id === "hex") ?? Tray.State.items[0] ?? null;
      menu.open();
      panel.open();
      later.start();
    })
  }
  Timer {
    id: later
    interval: 1500
    onTriggered: root.attempt(() => {
      if (menu.requestedItem) root.checkMenu();
      else console.log("No tray apps are running, so the menu was not checked");
      root.expect(panel.height > 100, true, "Tray list");
      finish.start();
    })
  }
  Timer {
    id: finish
    interval: 800
    onTriggered: {
      const done = () => { console.log("Tray checks passed"); Qt.quit(); };
      if (!root.shots) return done();
      scene.grabToImage(result => { result.saveToFile(root.shots + "/tray.png"); done(); }, Qt.size(1720, 840));
    }
  }

  function attempt(check) {
    try { check(); } catch (error) { console.error(error); Qt.exit(1); }
  }
}
