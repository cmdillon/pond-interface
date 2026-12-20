// Run with qs -p shell/test-network.qml, then repeat with POND_NETWORK_SETTINGS=0.
import QtQuick
import Quickshell
import "settings" as Settings

ShellRoot {
  Item { id: container }
  Component { id: settingsWindow; Settings.Window { menuScreen: null } }

  function check() {
    const state = Settings.State;
    const enabled = Quickshell.env("POND_NETWORK_SETTINGS") !== "0";
    if (!!state.networkExtension !== enabled || !state.pages.includes("system"))
      throw new Error("Unexpected extension state");
    for (const name of ["network", "ethernet", "wifi", "vpn"]) {
      if (state.pages.includes(name) !== enabled)
        throw new Error("Unexpected IPC route for " + name);
    }
    for (const name of ["connection", "dns", "joinWifi"]) {
      if (state.pages.includes(name)) throw new Error("Missing arguments for " + name);
    }
    if (!enabled) return;

    // Create the pages off screen without connecting or saving any changes.
    const pages = state.networkExtension.pages;
    for (const name of ["network", "ethernet", "wifi", "vpn", "joinWifi", "connection", "dns"]) {
      const props = ["connection", "dns"].includes(name)
          ? {uuid: "test", details: {families: [4], mode: "auto", addresses: "", url: "", profileId: "", host: ""}}
          : name === "joinWifi" ? {network: null} : {};
      const view = pages[name].createObject(container, props);
      if (!view?.title) throw new Error("Failed to create " + name);
      if (name === "ethernet" && !Array.isArray(view.profiles))
        throw new Error("Network state is unavailable");
      view.destroy();
    }
  }
  Component.onCompleted: Qt.callLater(() => {
    try {
      check();
      console.log("Network extension checks passed");
      Qt.quit();
    } catch (error) {
      console.error(error);
      Qt.exit(1);
    }
  })
}
