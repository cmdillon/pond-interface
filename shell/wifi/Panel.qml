import QtQuick
import "." as Wifi
import ".."

CardStack {
  id: root
  pageComponents: ({drawer: drawerComponent, join: joinComponent, add: addComponent,
                    status: statusComponent})
  onOpenedChanged: {
    closeDelay.stop();
    passwordErrorDelay.stop();
    Wifi.State.panelOpen = opened;
  }
  onPagePopping: passwordErrorDelay.stop()
  function showStatus() {
    if (currentPage !== "status")
      push("status", null);
  }
  function connectNetwork(ssid, password, hidden, securityMode, enterprise) {
    closeDelay.stop();
    passwordErrorDelay.stop();
    Wifi.State.connectNetwork(ssid, password, hidden, securityMode, enterprise);
    showStatus();
  }

  Connections {
    target: Wifi.State
    function onActionFinished(kind, success, message) {
      if (!root.opened || kind !== "connect" || root.currentPage !== "status")
        return;
      if (success) {
        closeDelay.restart();
      } else if (message === "Incorrect password") {
        passwordErrorDelay.restart();
      }
    }
  }

  Timer {
    id: closeDelay
    interval: 1500
    onTriggered: root.closeAll()
  }
  Timer {
    id: passwordErrorDelay
    interval: 1000
    onTriggered: if (root.currentPage === "status") root.pop()
  }
  Component { id: drawerComponent; Networks {} }
  Component { id: joinComponent; Join {} }
  Component { id: addComponent; AddNetwork {} }
  Component { id: statusComponent; Connection {} }
}
