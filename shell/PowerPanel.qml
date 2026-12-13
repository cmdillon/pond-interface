pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.UPower
import "battery" as Battery
import "settings" as Settings
import "updates" as Updates

CardStack {
  id: root
  pageComponents: ({drawer: drawer, confirm: confirm})
  onPanelOpened: forceActiveFocus()
  Keys.onEscapePressed: pop()

  function activate(button) {
    if (!opened || transitionRunning) return;
    if (button.action === "reboot" || button.action === "shutdown") {
      const updating = Updates.State.status === "updating";
      if (updating && Updates.State.pending === button.action) {
        Updates.State.after(button.action);
        return;
      }
      push("confirm", {action: button.action, name: button.name, updating: updating});
    } else {
      closeAll();
      Settings.State.requestSessionAction(button.action);
    }
  }

  component Page: Item {
    property var stackController
    property bool interactive: false
    property string title
    implicitWidth: PanelStyle.width
    enabled: interactive && root.opened

    Text {
      x: 20; y: 20
      text: parent.title
      color: Theme.colors.text
      font.family: Theme.titleFontFamily
      font.pixelSize: 20
    }
  }

  component Label: Text {
    color: Theme.colors.text
    font.family: Theme.fontFamily
    font.weight: Font.Medium
    font.pixelSize: 13
  }

  Component {
    id: drawer
    Page {
      id: page
      title: "Power"
      implicitHeight: actions.y + actions.height + 8
      onInteractiveChanged: if (interactive) root.forceActiveFocus()
      property var highlightedProfile: null
      readonly property var profile: highlightedProfile ?? Battery.State.profiles.find(
          p => p.profile === PowerProfiles.profile)

      Label {
        x: 20; y: 64; height: 52
        verticalAlignment: Text.AlignVCenter
        text: page.profile?.name ?? "Power mode"
        color: page.highlightedProfile?.accent ?? Theme.colors.text
      }
      Row {
        anchors.right: parent.right
        anchors.rightMargin: 20
        y: 70
        Repeater {
          model: Battery.State.profiles
          delegate: Battery.ProfileIcon {
            onHighlightedChanged: {
              if (highlighted) page.highlightedProfile = modelData;
              else if (page.highlightedProfile === modelData) page.highlightedProfile = null;
            }
          }
        }
      }
      Rectangle {
        x: 20; y: 115
        width: PanelStyle.fieldWidth; height: 1
        color: PanelStyle.outline
      }

      Column {
        id: actions
        x: 8; y: 120
        Repeater {
          model: Settings.State.sessionButtons
          delegate: Rectangle {
            id: row
            required property var modelData
            readonly property bool updating: Updates.State.status === "updating" && !!modelData.updatingName
            width: PanelStyle.rowWidth
            height: PanelStyle.rowHeight
            radius: PanelStyle.rowRadius
            color: hover.hovered || activeFocus ? PanelStyle.drawerRowHover : "transparent"
            Behavior on color { ColorAnimation { duration: PanelStyle.controlDuration } }

            Image {
              x: 12; y: 12; width: 20; height: 20
              source: row.modelData.source
            }
            Label {
              id: label
              x: 40
              anchors.verticalCenter: parent.verticalCenter
              text: !row.updating ? row.modelData.name
                  : Updates.State.pending === row.modelData.action ? row.modelData.pendingName : row.modelData.updatingName
            }
            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: root.activate(row.modelData) }
            activeFocusOnTab: true
            Keys.onReturnPressed: root.activate(modelData)
            Keys.onSpacePressed: root.activate(modelData)
            Accessible.role: Accessible.Button
            Accessible.name: label.text
            Accessible.onPressAction: root.activate(modelData)
          }
        }
      }
    }
  }

  Component {
    id: confirm
    Page {
      id: prompt
      property var selection: ({})
      onInteractiveChanged: if (interactive) cancel.forceActiveFocus()
      implicitHeight: 160
      title: (selection.name ?? "") + (selection.updating ? " after update?" : " this computer?")

      // Never turn a queued operation into an immediate shutdown, or vice versa.
      readonly property bool changed: selection.updating !== (Updates.State.status === "updating")
          || (selection.updating && Updates.State.pending === selection.action)
      Label {
        x: 20; y: 76
        text: prompt.changed ? "Update status changed. Choose again." : "Save any open work first."
      }
      Row {
        x: 8; y: 112; spacing: 8
        ActionButton {
          activeFocusOnTab: interactive
          id: cancel
          text: "Cancel"
          onClicked: root.pop()
        }
        ActionButton {
          activeFocusOnTab: interactive
          text: prompt.selection.name ?? ""
          interactive: !prompt.changed
          onClicked: {
            if (!prompt.enabled || prompt.changed) return;
            root.closeAll();
            if (prompt.selection.updating) Updates.State.after(prompt.selection.action);
            else Settings.State.requestSessionAction(prompt.selection.action);
          }
        }
      }
    }
  }
}
