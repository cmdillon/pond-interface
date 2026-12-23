// QT_QPA_PLATFORM=offscreen qs -p shell/test-session.qml
// Capture menu requests locally. Never connect this test to a real session action.
import QtQuick
import QtTest
import Quickshell
import "settings" as Settings

ShellRoot {
  id: root
  property var requests: []
  property bool clickedThrough: false

  FloatingWindow {
    implicitWidth: 700; implicitHeight: 400
    Item {
      id: scene
      anchors.fill: parent
      TestEvent { id: input }
      MouseArea { anchors.fill: parent; onClicked: root.clickedThrough = true }
      Settings.SessionMenu {
        id: menu
        anchors.fill: parent
        buttonX: 250; buttonY: 40
        onRequested: action => { root.requests.push(action); opened = false; }
      }
    }
  }

  function press(key) { input.keyClick(key, Qt.NoModifier, 0); }
  function check(ok, message) { if (!ok) throw new Error(message); }

  Timer {
    running: true; interval: 250
    onTriggered: {
      try {
        menu.open(true);
        root.press(Qt.Key_Down);
        root.press(Qt.Key_Return);
        root.check(menu.confirming && !root.requests.length, "Log out must ask first");
        root.press(Qt.Key_Return);
        root.check(menu.opened && !menu.confirming && !root.requests.length, "Cancel must be the default");
        root.press(Qt.Key_Space);
        root.check(menu.confirming, "Cancel must return focus to Log out");
        root.press(Qt.Key_Escape);
        root.press(Qt.Key_Escape);
        root.check(!menu.opened && !root.requests.length, "Escape must dismiss both levels");

        menu.open(true);
        root.press(Qt.Key_Return);
        root.check(root.requests.join() === "lock", "Lock must remain a separate action");

        menu.open(true);
        root.press(Qt.Key_Down);
        root.press(Qt.Key_Return);
        root.press(Qt.Key_Tab);
        root.press(Qt.Key_Return);
        root.check(root.requests.join() === "lock,logout", "Only confirmation should log out");

        menu.buttonX = 550;
        menu.open(false);
        root.check(menu.opensLeft, "No space for the menu on the right");
        input.mouseClick(scene, 590, 210, Qt.LeftButton, Qt.NoModifier, 0);
        root.check(!menu.opened && !root.clickedThrough, "Outside clicks must only dismiss the menu");
        console.log("Session menu checks passed");
        Qt.quit();
      } catch (error) {
        console.error(error);
        Qt.exit(1);
      }
    }
  }
}
