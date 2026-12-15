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
- While Network Monitor is enabled, macOS `nettop` reports per-process transfers even with
  the panel closed. Keep the latest app speeds in memory so opening the panel shows them
  immediately after the first two samples. If the reader exits unexpectedly, clear the stale
  speeds and restart it after five seconds. Calculate changes for each process ID before
  adding traffic to the owning app. New processes start with a fresh
  baseline. Group nested helpers under the outer app bundle. For executables outside a bundle,
  check the parent chain. Show the app's localized name and icon. If no app can be identified,
  group by process name. Separate apps with the same display name keep separate rows.
  Show names in batches as rows arrive. Dashes stand in for speeds until a second reading arrives.
  Once the first rates are complete, rank apps by combined traffic once per sample.
  Socket statistics can differ from hardware counters, particularly with a VPN.
  Latency and jitter estimate TCP round-trip time and its variation across existing connections.
  No active probes run. Missing samples appear as a dash.
- Keep an idle input pipe open for the lifetime of `nettop`. Inheriting a closed input can make
  the helper spin between samples. Give stdout a raw pseudo-terminal so the helper flushes
  each line. A pipe can hold several seconds of output on quiet connections. Combine rows
  that arrive in a burst and carry a partial row into the next read. Publish rates as soon
  as the second sample arrives. Skip intervals between headers delivered together.
- The monitor writes no per-process history, hostnames or IP addresses to disk.
  When enabled and connected, the monitor requests the public IP and country from Cloudflare
  in the background. Cache a successful response in memory without polling. Clear it when
  the interface, Wi-Fi name, local address, primary route or VPN tunnel addresses change,
  when the connection drops or when the monitor is disabled. Retry failed requests after
  five seconds, doubling the delay up to five minutes.
  The header shows the Wi-Fi name when macOS makes it available.
  Otherwise it uses the interface name without prompting for location access.
