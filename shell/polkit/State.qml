pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import ".." as Shell

Singleton {
  id: root

  readonly property alias agent: polkitAgent
  readonly property bool registered: polkitAgent.isRegistered
  readonly property bool active: polkitAgent.isActive && polkitAgent.flow !== null
  readonly property var flow: polkitAgent.flow

  property bool submitting: false
  property string errorMessage: ""
  property string targetOutputName: ""

  function focusedOutputName() {
    if (Shell.NiriMsg.focusedOutputName !== "")
      return Shell.NiriMsg.focusedOutputName;
    return Quickshell.screens.length ? Quickshell.screens[0].name : "";
  }

  function submit(response) {
    if (!active || !flow || submitting) return;
    errorMessage = "";
    submitting = true;
    flow.submit(response);
  }

  function cancel() {
    if (!flow) return;
    submitting = false;
    errorMessage = "";
    flow.cancelAuthenticationRequest();
  }

  function selectIdentity(identity) {
    if (!flow || !identity) return;
    errorMessage = "";
    submitting = false;
    flow.selectedIdentity = identity;
  }

  PolkitAgent {
    id: polkitAgent
    onAuthenticationRequestStarted: {
      root.submitting = false;
      root.errorMessage = "";
      root.targetOutputName = root.focusedOutputName();
    }
    onFlowChanged: {
      if (!flow) {
        root.submitting = false;
        root.errorMessage = "";
      } else {
        root.targetOutputName = root.focusedOutputName();
      }
    }
  }

  Connections {
    target: root.flow
    ignoreUnknownSignals: true

    function onIsResponseRequiredChanged() {
      if (root.flow && root.flow.isResponseRequired)
        root.submitting = false;
    }
    function onSupplementaryMessageChanged() {
      if (root.flow && root.flow.supplementaryIsError && root.flow.supplementaryMessage) {
        root.errorMessage = root.flow.supplementaryMessage;
        root.submitting = false;
      }
    }
    function onAuthenticationFailed() {
      root.submitting = false;
      if (root.errorMessage === "")
        root.errorMessage = "Authentication failed. Please try again.";
    }
    function onAuthenticationSucceeded() {
      root.submitting = false;
      root.errorMessage = "";
    }
    function onAuthenticationRequestCancelled() {
      root.submitting = false;
      root.errorMessage = "";
    }
  }
}
