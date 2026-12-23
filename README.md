# wg-mgr.sh — POSIX WireGuard / AmneziaWG & nftables Deployment Manager

*[Читать на русском](README.md)*

A lightweight suite of shell scripts for automating the deployment and management of a **WireGuard** (`wg`) or **AmneziaWG** (`awg`) VPN server with advanced DPI obfuscation and perimeter firewall protection powered by **nftables**.

The core management script (`wg-mgr.sh`) is written in pure POSIX `/bin/sh` with zero `bash` dependencies, ensuring compatibility across both full-featured distributions (**Debian 10+**, **Ubuntu 18.04+**, **Raspbian 10+**) and minimal environments (**Alpine Linux**, LXC/LXD containers, BusyBox `ash`).

---

## Project Structure

* **`wg-mgr.sh`** — main POSIX manager for preparing configs, installing packages, configuring the `wg-quick`/`awg-quick` service, and managing peers.
* **`nft.rules`** *(template for `-r`)* — comprehensive `nftables` ruleset generator featuring atomic syntax validation (`nft -c`), automatic backup/rollback on errors, and custom rule hooks (`custom_rules.sh`).
* **`apply_rules.sh`** — firewall script automatically assembled during installation and hooked into the VPN interface via `PostUp` / `PostDown`.

---

## Key Features

### 1. VPN Management (`wg-mgr.sh`)
* **WireGuard & AmneziaWG (including v2 parameters):** Unified CLI for standard `wg` and DPI-resistant `awg` supporting header obfuscation (`S1–S4`, `H1–H4`), junk packets (`Jc`, `Jmin`, `Jmax`), QUIC/DNS mimicry chains (`I1–I5`), `HeaderProtectionKey`, `RandomTrailers`, `ContentPaddingAddition`, `DisableCookies`, and custom session timers.
* **Two-Stage Deployment (`prepare` → `install`):** Pre-generate and review `vars4install.conf` before applying changes to the system.
* **Full Client Lifecycle (`client`):**
  * Generates client (`<name>-client.conf`) and server (`<name>-server.conf`) config snippets.
  * Outputs QR codes in both PNG and terminal ANSI UTF-8 formats (`<name>-qrcode.png`, `<name>-qrcode.png.ansiutf8`).
  * Lists peers (`list`, including manually added peers via `--all`), counts active sessions with handshakes within the last 3 minutes (`count`), and safely removes clients (`del`).
* **Simulation & Debugging:** Dry-run mode to preview actions without modifying the system (`--dry-run`), automatic masking of private keys and secrets in logs (`--debug`), and a built-in unit test runner (`test <func>`).

### 2. Firewall Architecture (`nft.rules` → `apply_rules.sh`)
When passing the `nft.rules` template via `-r`, the installer injects paths to `params.conf` and `hand_params.conf`, strips any preamble lines before the first shebang, and wires `apply_rules.sh add` / `apply_rules.sh delete` into the VPN interface configuration:

* **Atomic Application & Rollback (`safe_apply_rules`):** Validates rules via `nft -c -f`, backs up the active ruleset, and automatically restores it if loading fails.
* **Traffic Segmentation via Bitwise Marks (`awg_mangle` + `ct mark`):**
  * `0x100` — allows outbound internet access (SNAT/Masquerade).
  * `0x200` — allows access to local networks / inter-client VPN routing.
  * Combining bitmasks isolates clients into distinct access tiers: *internet only*, *internet + LAN* (`NFT_LIST_VPN`), *LAN only without internet* (`NFT_LIST_VPN_ONLY`), and *WAN blocked* (`NFT_LIST_INET_DROP`).
* **Port Scan Protection & Auto-Unban:**
  * Probing closed ports on either the WAN or VPN interface—as well as malformed TCP flags (FIN/Xmas/Null scans)—adds the source IP to the dynamic `awg_portscan` set for **24 hours**.
  * Source whitelist exceptions (`NFT_MAP_ALLOWED_SERVICE_SRC`, e.g., for QUIC/HTTP3 responses from `udp/443`).
  * **Smart Auto-Unban (`FLAG_REMOVE_BAN_AFTER_RESPONSE=1`):** If a legitimate client ends up in `awg_portscan` but subsequently completes a valid WG/AWG handshake, a rule in the `output` chain automatically removes its IP from the ban set upon sending the server response.
* **SSH Brute-Force Protection:** Limits concurrent connections (`ct count`) and new connection rates (`meter ssh_meter`), banning offending IPs in `awg_ssh_ban` for **4 hours**.
* **ARP Spoofing Protection (`arp awg_table_arp`):** Optional ARP reply filtering (`NFT_USE_ARP_TABLE=1`) that accepts `arp reply` packets exclusively from the upstream gateway's MAC address (`PROVIDER_GW_MAC`).
* **Port Forwarding (DNAT) with Auto-ACL:** From a single `NFT_MAP_DNAT` definition, the script generates both `ip nat prerouting` DNAT rules and the matching `map_forward_acl_dnat` verdict map in `inet filter forward`, alongside `BEFORE_DNAT` and `AFTER_DNAT` ACL hooks.
* **`systemd-resolved` & `custom_rules.sh` Integration:** Automatically binds local DNS servers (`NFT_DNS_LOCALNET`) and search domains (`NFT_SEARCH_DOMAIN_LOCALNET`) to the VPN interface, and sources `custom_rules.sh` for advanced routing (such as multi-hop or split-tunneling setups).

---

## Requirements

* **OS:** Debian 10+, Ubuntu 18.04+, Raspbian 10+, or Alpine Linux.
* **Virtualization:** KVM / dedicated server / VM. OpenVZ is blocked; LXC/LXD requires the `-x` (`--allow-lxc`) flag.
* **Privileges:** Must be executed as `root`.
* **Dependencies:** `wireguard` / `amneziawg`, `nftables`, `iptables`, `qrencode`, `ipcalc`, `coreutils` (missing packages are installed automatically via `apt-get` or `apk`).

---

## Quick Start

1. Make the main script executable:
   ```sh
   chmod +x wg-mgr.sh
   ```

2. **(Optional)** Pre-generate installation variables for AmneziaWG:
   ```sh
   ./wg-mgr.sh prepare -s awg -i awg0 --ip4 10.9.8.1/24 -u
   ```

3. Install the server and attach the `nft.rules` firewall template:
   ```sh
   ./wg-mgr.sh install -s awg -i awg0 \
     --ip4 10.9.8.1/24 \
     -m 1280 \
     -r ./nft.rules \
     -t "SSH_PORT=22; NFT_USE_ARP_TABLE=1; FLAG_REMOVE_BAN_AFTER_RESPONSE=1" \
     -u
   ```
   > **Note:** The `-u` (`--update-args`) flag saves the selected service (`-s awg`), paths, and base arguments into `./last-args.conf` so you don't have to repeat them on subsequent runs.

4. Create your first client:
   ```sh
   ./wg-mgr.sh client -a add -n phone_user --ip4 10.9.8.2/32 -k 25
   ```

5. Restart the VPN service to trigger `PostUp` (`apply_rules.sh`):
   ```sh
   systemctl restart awg-quick@awg0
   # Or on Alpine Linux:
   # rc-service awg-quick.awg0 restart
   ```

---

## Usage Examples

### Client Management (`client`)
* **Add a client** with custom DNS and PersistentKeepalive:
  ```sh
  ./wg-mgr.sh client -a add -n laptop --ip4 10.9.8.3/32 --dns 1.1.1.1,9.9.9.9 -k 25 -m 1280
  ```
  *Note: Adding a client with an existing name automatically replaces its previous `[Peer]` block in the server config.*

* **List managed clients** (or all peers in the server config with `--all`):
  ```sh
  ./wg-mgr.sh client -a list
  ./wg-mgr.sh client -a list --all
  ```

* **Count active connections** (handshake within the last 3 minutes):
  ```sh
  ./wg-mgr.sh client -a count
  ```

* **Delete a client** from the server config and `clients/` directory:
  ```sh
  ./wg-mgr.sh client -a del -n laptop
  ```

### Manual Firewall Control (`apply_rules.sh`)
`apply_rules.sh` can be invoked directly to reload or flush firewall rules without restarting the VPN tunnel:
```sh
# Apply firewall rules (creates awg_table_arp, awg_mangle, and filter/nat chains)
/etc/amnezia/amneziawg/apply_rules.sh add

# Flush and remove all VPN firewall tables/sets (restores policy accept)
/etc/amnezia/amneziawg/apply_rules.sh del

# Reload only custom user rules (custom_rules.sh)
ONLY_CUSTOM=1 /etc/amnezia/amneziawg/apply_rules.sh del
/etc/amnezia/amneziawg/apply_rules.sh add
```

### Simulation & Unit Testing
```sh
# Preview client creation without modifying server files
./wg-mgr.sh client -a add -n test_user --ip4 10.9.8.99/32 --dry-run --debug

# Run an internal script function directly for debugging
./wg-mgr.sh test check_ip_addr_mask_4 10.9.8.1/24
```

---

## CLI Options Reference (`wg-mgr.sh`)

| Option | Description |
| :--- | :--- |
| `-s, --service <wg\|awg>` | Protocol selection: `wg` (WireGuard, default) or `awg` (AmneziaWG). |
| `-i, --wg-nic <name>` | VPN network interface name (default: `wg0`). |
| `--ip4 <addr/mask>` | Server or client IPv4 address/mask (default server: `10.66.66.1/24`). |
| `--ip6 <addr/mask>` | Server or client IPv6 address/mask. |
| `-6, --use-ipv6` | Enable IPv6 in client configurations *(firewall IPv6 support in progress)*. |
| `-a, --action <act>` | Subcommand for `client`: `add` (`a`, `new`), `del` (`d`, `delete`), `list` (`l`), `count` (`c`). |
| `-n, --name <name>` | Client identifier (stored in server config as `# NAME = <name>`). |
| `-m, --mtu <value>` | `MTU` value (`576–9000`, or `1280–9000` when IPv6 is enabled). |
| `-k, --keepalive <sec>` | `PersistentKeepalive` interval in seconds (default: `0` — disabled). |
| `--dns <dns1,dns2>` | DNS servers pushed to clients (default: `1.1.1.1,1.0.0.1`). |
| `-e, --allowed-ips <net>` | Additional subnets appended to the peer's `AllowedIPs` on the server (useful for site-to-site routing). |
| `-t, --option "K=V; ..."` | Override arbitrary variables (`SERVER_PORT`, `AWG_*`, `NFT_*`). Wrap values containing `;` or spaces in single quotes. |
| `-w, --wg-path <path>` | Configuration base directory (default: `/etc/wireguard` or `/etc/amnezia/amneziawg`). |
| `-o, --out-path <path>` | Output directory for client configs and QR codes (default: `./clients` inside `wg-path`). |
| `-c, --config <file>` | Pre-installation configuration file (default: `vars4install.conf`). |
| `-p, --params <file>` | Generated server parameters file (default: `params.conf`). |
| `-d, --hand-params <file>` | Manual overrides and firewall policy file (default: `hand_params.conf`). |
| `-r, --rules-iptables <file>` | Path to the firewall rules template (`nft.rules`). |
| `-u, --update-args` | Save current CLI arguments into `./last-args.conf`. |
| `-x, --allow-lxc` | Allow installation inside LXC/LXD containers. |
| `--all` | Show all peers in `client -a list`, including unmanaged ones without `# NAME`. |
| `--dry-run` | Simulation mode; prints commands without modifying the system. |
| `--debug` | Verbose debug logging (private keys and secrets are automatically redacted). |

---

## Configuration Files (`params.conf` & `hand_params.conf`)

### 1. `params.conf` — Server & Obfuscation Parameters
Automatically generated during `install`:
* **Network & Keys:** `SERVER_PUB_NIC`, `SERVER_PUB_IP`, `SERVER_WG_NIC`, `SERVER_WG_IPV4`, `SERVER_WG_IPV4_MASK`, `SERVER_PORT`, `SERVER_PRIV_KEY`, `SERVER_PUB_KEY`, `CLIENT_DNS`, `ALLOWED_IPS`, `CLIENT_MTU`.
* **AmneziaWG Directives (`AWG_*`):**
  * Shared (must match on server and client): `AWG_S1–S4`, `AWG_H1–H4`, `AWG_HeaderProtectionKey`, `AWG_RandomTrailers`.
  * Client-specific (can be overridden per client via `-t`): `AWG_Jc`, `AWG_Jmin`, `AWG_Jmax`, `AWG_I1–I5`, `AWG_ContentPaddingAddition`, `AWG_DisableCookies`.
  * Session timers: `AWG_RekeyAfterTime`, `AWG_RekeyTimeout`, `AWG_RejectAfterTime`, `AWG_KeepaliveTimeout`, `AWG_MaxHandshakeAttempts`.

### 2. `hand_params.conf` — Firewall & Routing Policies
Sourced by `apply_rules.sh` after `params.conf`, allowing variable overrides (including `SERVER_PORT`) and granular `nftables` policy control:

| Variable | Description & Format Example |
| :--- | :--- |
| `SSH_PORT`, `WG_PROTO`, `WG_NET` | SSH port (`22`), transport protocol (`udp`), and VPN IPv4 CIDR (`10.9.8.0/24`). |
| `PROVIDER_GW_MAC`, `PROVIDER_GW_IP` | Upstream gateway MAC and IP for ARP spoofing protection (`NFT_USE_ARP_TABLE='1'`). |
| `NFT_COUNTER` | Enables packet/byte counters in `nftables` rules (`'counter'` or `''`). |
| `NFT_NAT_NET` | Comma-separated additional subnets permitted to access the internet via NAT. |
| `NFT_LIST_TRUST_WAN` | Trusted external IPs/domains exempt from WAN port-scan bans and granted SSH access. |
| `NFT_LIST_TRUST_VPN` | Trusted internal VPN/LAN IPs/subnets with unrestricted access. |
| `NFT_LIST_VPN` | VPN client IPs granted access to both the internet and local networks. |
| `NFT_LIST_VPN_ONLY` | VPN client IPs restricted **exclusively** to local networks (no internet access). |
| `NFT_LIST_INET_DROP` | IPs/subnets explicitly blocked from accessing the internet. |
| `NFT_DNS_LOCALNET` | Local DNS server IP configured via `systemd-resolved` on the VPN interface. |
| `NFT_SEARCH_DOMAIN_LOCALNET` | Space-separated local search domains (e.g., `'home.lan office.lan'`). |
| `NFT_MAP_DNAT` | Port-forwarding map: `'tcp . 443 : 192.168.15.79 . 443, tcp . 80 : 192.168.15.79 . 80'`. |
| `NFT_MAP_FORWARD_ACL_BEFORE_DNAT` | Explicit `accept`/`drop` verdicts in `forward` evaluated **before** DNAT rules (`ip . proto . port : verdict`). |
| `NFT_MAP_FORWARD_ACL_AFTER_DNAT` | Explicit `accept`/`drop` verdicts in `forward` evaluated **after** DNAT rules. |
| `NFT_ALLOWED_SERVICES` | Allowed inbound services on the WAN interface (`'tcp . 80, tcp . 443'`). |
| `NFT_ALLOWED_SERVICES_VPN` | Allowed inbound services on the internal VPN interface. |
| `NFT_MAP_ALLOWED_SERVICE_SRC` | Port-scanner whitelist map by `src_ip . proto . sport` (e.g., `'142.250.0.0/15 . udp . 443 : return'`). |
| `NFT_FILENAME_CUSTOM_RULES` | Filename for custom `nftables` rules script (default: `'custom_rules.sh'`). Invoked with `action="del"` on teardown. |
| `FLAG_REMOVE_BAN_AFTER_RESPONSE` | `1` — automatically unban an IP from `awg_portscan` when WG/AWG responds to it; `0` — disabled. |

---

## Security Notice for Public Repositories

Before pushing to GitHub, ensure your `.gitignore` excludes generated files containing private keys, server IPs, and client configs:
```gitignore
params.conf
hand_params.conf
vars4install.conf
last-args.conf
apply_rules.sh
clients/
*.conf
*.png
*.ansiutf8
```

---

## Roadmap

* Implement the `uninstall` command to cleanly remove packages and generated configurations.
* Support `--arg=value` CLI syntax alongside `--arg value`.
* Add `--update-pkg` (to gate `apt-get update` / `apk update`) and `--backup` (to snapshot server/client configs before modifications).
* Full IPv6 support across `nftables` rulesets.
