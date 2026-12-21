# Network settings

The Network extension ships enabled in Pond. To hide its Settings page, Wi-Fi shortcut and IPC routes, start Quickshell with `POND_NETWORK_SETTINGS=0`. Unset the variable and restart Quickshell to enable it again. Disabling the interface leaves saved profiles and running DNS proxies unchanged.

Open **Settings → System → Network** or use the settings icon on the Wi-Fi panel.

Choose **Ethernet**, **Wi-Fi**, or **VPN** to see active and saved connections. Select a connection to edit its settings. Use the back arrow to return to the list.

On the **Ethernet** page, select **+ Add profile** beside **Saved profiles**. Enter a name and press **Enter** or click **✓**. Pond opens the new profile’s settings and leaves the current connection in place. Use **Connected** to switch to the new profile or enable **Connect automatically** to let NetworkManager use it automatically.

To delete an Ethernet or VPN profile, open it, select **Remove profile**, then confirm with **Remove**. For an active connection, turn off **Connected** first. Pond returns to the list after removing the profile.

On the **Wi-Fi** page, **Visible networks** refreshes when you open the page and every 15 seconds while Wi-Fi is on. The spinner beside the heading shows when a scan is in progress. Select a nearby network to connect. Pond uses the saved profile when available and asks for credentials when needed.

For a network that doesn’t broadcast its name, choose **Connect to hidden network** below the Wi-Fi switch. Enter the exact network name (SSID), select the security type, and fill in any required credentials. **Connect automatically** is on by default. Select **Connect** to join.

**Saved networks** includes disconnected profiles even when they’re out of range. Open a saved profile and select **Forget network**, then **Forget** to remove its settings and saved password.

To rename a saved connection, open it and select **Connection name**. Press **Enter** or click **✓** to save. Press **Escape** or click **×** beside the name to cancel. Renaming a Wi-Fi profile leaves the network’s SSID unchanged.

## DNS

Choose a saved Ethernet or Wi-Fi connection, then **DNS**. Changes take effect when you select **Apply**. To undo a manual DNS choice, select **Automatic** and apply again.

The **DNS mode** menu selects one mode per NetworkManager profile. Other active connections, VPNs, and applications with their own resolvers may still use different DNS servers.

| Mode | What to enter |
| --- | --- |
| Automatic | Use the network and system defaults. This clears manual servers on the enabled IP families. |
| Plain DNS | Choose a provider or enter comma-separated server IP addresses. |
| DNS over TLS | Choose a provider or supply server IP addresses and a certificate hostname. |
| DNS over HTTPS | Choose a provider or supply one server IP and an HTTPS endpoint with a path. Requires the optional proxy and IPv4. |

For **NextDNS**, choose TLS or HTTPS, then enter the six-character profile ID from [NextDNS Setup](https://my.nextdns.io/). Pond constructs the hostname or URL automatically. For plain DNS with a linked IP, use **Custom** with the addresses assigned by NextDNS.

## Compare DNS latency

Choose Plain DNS, DNS over TLS, or DNS over HTTPS. **Test latency** measures the selected provider. **Select fastest** compares Cisco OpenDNS, Cloudflare, Google, Quad9, and any valid custom endpoint. NextDNS joins encrypted comparisons when a profile ID is filled in. Open the provider menu to see the results. **Apply** saves the selection.

Each test sends three lookups for `example.com` to the first eligible IP address of each provider using the selected protocol and the current system route. Results can differ on another network or VPN. The median time wins, with failed attempts counted as timeouts. A provider must answer at least twice. If none qualify, the selection stays unchanged. Latency does not account for filtering or privacy differences.

The tests use `dig` (the `bind` package on Pond) for plain DNS and TLS, and `curl` for HTTPS. HTTPS tests work without installing the local proxy.

## Dependencies

The page uses NetworkManager, nmcli, and Python 3. Encrypted modes require NetworkManager to use systemd-resolved. Install the optional `nm-connection-editor` package for VPN creation and advanced profile editing.

### Optional DNS over HTTPS service

On Pond or Arch Linux, install the proxy and the systemd template from the project root. These steps install support without changing DNS.

```sh
sudo pacman -S --needed dnsproxy
cmake -S . -B build -DCMAKE_INSTALL_PREFIX=/usr
sudo cmake --install build --component pond-doh
sudo systemctl daemon-reload
```

Reopen Network settings. Applying HTTPS may prompt for administrator authorization. Pond starts a persistent, loopback-only dnsproxy instance for the selected profile and checks its listener before saving the profile. The IP in the DNS stamp avoids a plaintext bootstrap lookup. The proxy uses the system routing table for outbound HTTPS.

The systemd instance name encodes the upstream address and endpoint, including any NextDNS profile ID. This information is visible to local users. Avoid URLs containing secrets. Switching modes through Pond normally disables the previous instance. If a profile is removed externally or reapplying fails, check for unused instances with `systemctl list-unit-files 'pond-doh@*'`. After confirming a unit is unused, remove it with `sudo systemctl disable --now UNIT`, replacing `UNIT` with its full name.

Use `resolvectl status` to inspect active per-link DNS. HTTPS profiles show a local proxy address. If prompted to reconnect after saving, reconnect the profile before verifying the change.
