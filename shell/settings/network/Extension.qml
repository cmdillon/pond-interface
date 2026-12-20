import QtQuick
import Quickshell
import "." as Network

// The parent map exposes only pages that can be launched without a profile.
Scope {
  readonly property var parents: ({
    network: "system", wifi: "network", ethernet: "network", vpn: "network"
  })
  readonly property var pages: ({
    network: networkPage, ethernet: ethernetPage, wifi: wifiPage, vpn: vpnPage,
    joinWifi: joinWifiPage, connection: connectionPage, dns: dnsPage
  })

  Component { id: networkPage; Network.Panel {} }
  Component { id: ethernetPage; Network.Profiles { kind: "Ethernet" } }
  Component { id: wifiPage; Network.Profiles { kind: "Wi-Fi" } }
  Component { id: vpnPage; Network.Profiles { kind: "VPN" } }
  Component { id: joinWifiPage; Network.JoinWifi {} }
  Component { id: connectionPage; Network.Connection {} }
  Component { id: dnsPage; Network.DnsPage {} }
}
