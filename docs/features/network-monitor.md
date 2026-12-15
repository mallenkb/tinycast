# Network monitor

Turn on **Settings → Network Monitor → Show in menu bar** to show download and upload speeds in the
menu bar. The two rows share a fixed 58-point width so nearby icons stay in place as speeds change.
Click the speeds for **Activity** and **Usage**. The monitor starts off.

## Invariants

- AppCore owns one NetworkMonitorCoordinator. Disabling the preference cancels sampling, closes
  the process reader, cancels a pending lookup and saves outstanding totals. Disabling does not
  erase history. The preference is mirrored as `general.networkMonitorEnabled`. The history stays local.
- Once a second, NetworkSampler reads 64-bit interface counters. Count each active Ethernet,
  Wi-Fi or cellular interface (`en*` or `pdp_ip*`) once. Exclude tunnels, loopback and peer links.
  Read names from the routing messages and reuse the buffer between samples. Refresh connection
  details when System Configuration reports a change or the set of interfaces changes.
  Local network transfers count. These totals can differ from a provider's bill.
- Each new interface starts with a fresh baseline. A falling counter contributes zero for that
  direction. Long pauses clear the graph and suppress a misleading speed spike. Bytes observed
  across a pause belong to the day of the next sample.
- SQLite stores one row per local Gregorian calendar day in `NetworkUsage.sqlite` under shared
  Application Support. Save changed rows about once per minute, at rollover and on clean shutdown.
  A forced quit may lose the latest interval. Only time with the monitor running is covered.
  The last seven days include today. Both custom dates are inclusive.
- While the panel is open, macOS `nettop` reports per-process transfers. Activity combines
  processes with the same name and ranks them by combined traffic. New processes start with
  a fresh baseline. Compute changes for each process ID before combining them by name. Socket statistics can differ from hardware counters, particularly with a VPN.
  Latency and jitter estimate TCP round-trip time and its variation across existing connections.
  No active probes run. Missing samples appear as a dash.
- Keep an idle input pipe open for the lifetime of `nettop`. Inheriting a closed input can make
  the helper spin between samples. Consume available output immediately and carry a partial row
  into the next read. Waiting for a full buffer delays app updates on quiet connections.
- The monitor stores no per-process history, hostnames or IP addresses. Only **Look up** sends
  a request to ipinfo.io for the public IP and country. Closing the panel or changing the local
  address clears that result. The header shows the Wi-Fi name when macOS makes it available.
  Otherwise it uses the interface name without prompting for location access.
