pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "." as Network
import "../.." as Shell

Column {
  id: root
  required property string uuid
  required property string profileName
  required property var initial
  property string mode: initial.mode
  property string provider: initial.mode === "auto" ? "" : initial.provider
  readonly property var preset: Network.State.providers[provider]
  readonly property var modes: [
    {value: "auto", label: "Automatic"}, {value: "plain", label: "Plain DNS"},
    {value: "tls", label: "DNS over TLS"}, {value: "https", label: "DNS over HTTPS"}
  ]
  readonly property bool custom: provider === "Custom"
  readonly property bool nextDns: provider === "NextDNS"
  readonly property string profileId: nextId.text.trim().toLowerCase()
  readonly property bool validId: /^[a-z0-9]{6}$/.test(profileId)
  readonly property bool manual: ["plain", "tls", "https"].includes(mode)
  readonly property bool encrypted: mode === "tls" || mode === "https"
  readonly property string unavailable: mode === "other" ? "Select a mode to replace the existing advanced DNS settings."
      : !initial.families.length ? "Enable IPv4 or IPv6 before changing DNS."
      : encrypted && !Network.State.tls ? "Encrypted DNS requires NetworkManager with systemd-resolved."
      : mode === "https" && !initial.families.includes(4) ? "The local HTTPS proxy requires IPv4."
      : mode === "https" && !Network.State.https ? "Install dnsproxy and the Pond HTTPS service to use DNS over HTTPS."
      : ""
  readonly property bool complete: !!provider && (!nextDns || validId) && (!custom ||
      (!!addresses.text.trim() && (mode !== "tls" || !!host.text.trim()) && (mode !== "https" || !!url.text.trim())))
  readonly property var draft: ({mode: mode, provider: provider, addresses: addresses.text, host: host.text,
                                 url: url.text, profileId: profileId, snapshot: initial.snapshot})
  property var timings: ({})
  property string result
  onModeChanged: resetTests()
  onProfileIdChanged: resetTests()
  onProviderChanged: result = ""

  function resetTests() {
    timings = {};
    result = "";
  }
  function measuredName(name) {
    const ms = timings[name];
    if (ms === undefined) return name;
    return name + " · " + (ms === null ? "No reply" : ms.toFixed(1) + " ms");
  }
  function test(compare) {
    if (probe.running) return;
    Network.State.error = "";
    result = "";
    if (compare) timings = {};
    probe.compare = compare;
    probe.stdinEnabled = true;
    probe.running = true;
  }

  Process {
    id: probe
    property bool compare
    command: ["python3", Network.State.helper, "latency", root.uuid, compare ? "fastest" : "selected"]
    environment: ({LC_ALL: "C.UTF-8"})
    onStarted: { write(JSON.stringify(root.draft)); stdinEnabled = false; }
    stdout: StdioCollector {
      onStreamFinished: {
        const data = Network.State.parse(text);
        if (data.error) { root.result = data.error; return; }
        root.timings = Object.assign({}, root.timings, data.timings);
        const count = Object.values(data.timings).filter(ms => ms !== null).length;
        if (!data.best) {
          root.result = "No reliable DNS reply. Selection unchanged.";
          return;
        }
        if (probe.compare) root.provider = data.best;
        const summary = count === 1 ? "Only reply" : "Fastest of " + count + " providers";
        root.result = root.measuredName(data.best) + (probe.compare ? " · " + summary : "");
      }
    }
  }
  signal choose(Item field)
  signal apply(var request)
  signal cancel
  enabled: !Network.State.busy
  spacing: 10

  component Label: Text {
    width: root.width
    textFormat: Text.PlainText; wrapMode: Text.Wrap
    color: Shell.Theme.colors.text; opacity: 0.7
    font.family: Shell.Theme.fontFamily; font.pixelSize: 13
  }
  Label {
    text: root.profileName; font.pixelSize: 15; opacity: 0.9
    elide: Text.ElideRight; maximumLineCount: 1
  }
  Network.Choice {
    id: modeField
    enabled: !probe.running
    width: root.width
    onClicked: root.choose(modeField)
    objectName: "dnsMode"
    title: "DNS mode"
    choices: root.modes
    current: root.mode
    value: choices.find(item => item.value === current)?.label || "Advanced"
    onSelected: value => {
      root.mode = value;
      if (value === "plain" && root.nextDns) root.provider = "";
    }
  }
  Label {
    visible: !root.manual && root.mode === "auto"
    text: "Use the DNS settings supplied by this network and the system defaults."
  }
  Column {
    visible: root.manual
    width: parent.width; spacing: 8
    Network.Choice {
      id: providerField
      enabled: !probe.running
      width: root.width
      onClicked: root.choose(providerField)
      objectName: "dnsProvider"
      title: "Provider"
      current: root.provider
      value: root.provider || "Choose a provider"
      choices: Object.keys(Network.State.providers).filter(name => name !== "NextDNS" || root.encrypted)
          .concat("Custom").map(name => ({value: name, label: root.measuredName(name)}))
      onSelected: value => root.provider = value
    }
    Column {
      visible: root.nextDns && root.encrypted
      width: parent.width; spacing: 8
      Label { text: "NextDNS profile ID"; topPadding: 6 }
      Shell.Field {
        id: nextId
        enabled: !probe.running
        objectName: "nextDnsId"
        width: parent.width
        text: root.initial.profileId
        placeholderText: "Six characters from my.nextdns.io → Setup"
      }
      Label {
        visible: !!nextId.text && !root.validId
        text: "Enter six letters or digits, without the rest of the URL."
      }
    }
    Column {
      visible: root.custom
      width: parent.width; spacing: 8
      Label {
        topPadding: 6
        text: root.mode === "https" ? "HTTPS server IP address" : "DNS server addresses, separated by commas"
      }
      Shell.Field {
        id: addresses
        enabled: !probe.running
        onTextChanged: root.resetTests()
        width: parent.width; objectName: "dnsAddresses"
        text: root.initial.provider === "Custom" ? root.initial.addresses : ""
        placeholderText: root.mode === "https" ? "9.9.9.9" : "9.9.9.9, 149.112.112.112"
      }
      Label {
        visible: root.encrypted
        text: root.mode === "tls" ? "TLS server name" : "HTTPS endpoint"
      }
      Shell.Field {
        id: host
        enabled: !probe.running
        onTextChanged: root.resetTests()
        width: parent.width; visible: root.mode === "tls"
        text: root.initial.provider === "Custom" ? root.initial.host : ""
        placeholderText: "dns.quad9.net"
      }
      Shell.Field {
        id: url
        enabled: !probe.running
        onTextChanged: root.resetTests()
        width: parent.width; visible: root.mode === "https"
        text: root.initial.provider === "Custom" ? root.initial.url : ""
        placeholderText: "https://dns.quad9.net/dns-query"
      }
    }
    Label {
      topPadding: 4
      visible: !!text
      text: {
        if (!root.preset || (root.nextDns && !root.validId)) return "";
        if (!root.encrypted) return root.preset[0].split(" ").filter(ip =>
            root.initial.families.includes(ip.includes(":") ? 6 : 4)).join(", ");
        return root.preset[root.mode === "https" ? 2 : 1].replace("{id}", root.profileId);
      }
      opacity: 0.95
    }
    Row {
      width: parent.width; spacing: 8; topPadding: 6
      Shell.ActionButton {
        objectName: "testDnsLatency"; text: "Test latency"
        width: (parent.width - parent.spacing) / 2
        activeFocusOnTab: interactive
        interactive: root.complete && !probe.running
        onClicked: root.test(false)
      }
      Shell.ActionButton {
        objectName: "selectFastestDns"; text: "Select fastest"
        width: (parent.width - parent.spacing) / 2
        activeFocusOnTab: interactive
        interactive: !probe.running
        onClicked: root.test(true)
      }
    }
    Label {
      objectName: "dnsTestStatus"
      text: probe.running ? (probe.compare ? "Comparing providers…" : "Testing latency…")
          : root.result || "Tests use your current network route. Select Apply to save the choice."
      opacity: root.result || probe.running ? 1 : 0.7
    }
    Label {
      text: "Applies to this connection only. Other connections and VPNs may use different DNS servers."
    }
  }
  Label { visible: !!text; text: root.unavailable; opacity: 1 }
  Row {
    anchors.right: parent.right; spacing: 8; topPadding: 8
    Shell.ActionButton {
      text: "Cancel"; activeFocusOnTab: true
      onClicked: root.cancel()
    }
    Shell.ActionButton {
      objectName: "applyDns"; text: "Apply"; activeFocusOnTab: true
      interactive: !probe.running && !root.unavailable && (!root.manual || root.complete)
          && !(root.mode === "auto" && root.initial.mode === "auto")
      onClicked: root.apply(root.draft)
    }
  }
}
