# EZ-RUN
 ℹ️ All-in-one handy tools. Run this script and configure your server easily.
 
 #### 💻 Copy and Run...
Always fetches the latest version (cache-busting headers + unique query string):
 ~~~
 sudo bash -c "$(curl -fsSL -H 'Cache-Control: no-cache, no-store, max-age=0' -H 'Pragma: no-cache' "https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)")"
 ~~~

Or download it first, then run:
 ~~~
 curl -fsSL -H 'Cache-Control: no-cache, no-store, max-age=0' -H 'Pragma: no-cache' "https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)" -o ez-run.sh
 chmod +x ez-run.sh
 sudo ./ez-run.sh
 ~~~

#### 🌐 If GitHub is blocked (Iran servers)
Use one of these mirrors to download the script:

**ghproxy**
~~~
 sudo bash -c "$(curl -fsSL -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "https://ghproxy.net/https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)")"
~~~

**gitmirror**
~~~
 sudo bash -c "$(curl -fsSL -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "https://raw.gitmirror.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)")"
~~~

#### ☑️ To-Do
+ Main Menu
   - [x] Loading indicator (spinner + elapsed time) for all internal operations
   - [x] Always downloads the latest script version (no CDN/proxy caching)
   - [x] Dynamic header: green + proxy IP when Xray is connected, neutral + server IP when not
   - [x] Header never blocks: IPs come from cache, refreshed in the background
+ Xray Core (background proxy) — optional, highlighted as a separate block in the main menu
   - [x] No forced first-run setup; install only if you want it (e.g. blocked servers)
   - [x] After a fresh install it offers to paste a config link right away
   - [x] Paste a config link: vless://, vmess://, ss://, socks:// (plain or base64-wrapped)
   - [x] Transports: tcp, ws, grpc, h2 + TLS / REALITY
   - [x] Runs as a systemd service in the background (survives menu exit)
   - [x] Local-only inbounds (SOCKS 127.0.0.1:10808, HTTP 127.0.0.1:10809) — SSH is never touched
   - [x] Connect / Disconnect / Test connection / Show proxy env / Uninstall
   - [x] Downloads inside the script automatically use the proxy when connected
+ Mirrors
   - [x] Shows the currently active mirror in every mirror menu
   - [x] Auto Select (tests every mirror, picks the fastest)
   - [x] Ubuntu / Debian APT (Official, ArvanCloud, Liara, Kargadan)
   - [x] npm (Official, ArvanCloud, Liara, Kargadan)
   - [x] pip / PyPI (Official, ArvanCloud, Liara, Kargadan)
   - [x] Yarn (Official, ArvanCloud, Liara, Kargadan)
   - [x] Docker Registry (ArvanCloud, Liara, Kargadan)
+ System Settings
   - [x] Update/Upgrade
   - [x] DNS Settings
      - [x] Shows the currently active DNS profile in the menu
      - [x] Auto Select Best DNS (tests every DNS against Docker registries, measures speed, recommends the fastest)
      - [x] Google + Cloudflare
      - [x] Google
      - [x] Cloudflare
      - [x] Shecan
      - [x] Online 403
      - [x] Radar Game
      - [x] Begzar
      - [x] Pishgaman
      - [x] Kargadan
      - [x] Unlock resolv.conf (manual edit)
      - [x] Auto restart resolver + flush cache + DNS verification
   - [x] Hostname Settings
   - [x] Timezone IRST
   - [x] Change Password
   - [x] Certificate Management
   - [x] Network Information
   - [x] Software Installation [docker, haproxy, nginx, apache, ufw, jq, netplan]
      - [x] Internal Docker Registries (auto-picks fastest mirror)
   - [x] IPv6 Settings (enable/disable via sysctl.conf + connectivity ping test)
+ Tunnels
   - [ ] 6TO4 using rc.local
   - [ ] Chisel SIT + Netplan
   - [ ] ipvsadm
+ Reverse Tunnels
   - [x] Backhaul Freemium
   - [ ] RTT Radkesvat [Armanibash]
   - [ ] Rathole
+ Panels
   - [x] 3XUI By MHSanaei
   - [x] XUI By Alireza0
   - [x] Marzban
   - [ ] Marzneshin
   - [x] S-UI By Alireza0
   - [x] PasarGuard [TimescaleDB, PostgreSQL, MySQL, MariaDB, SQLite]
 + Firewall and Security
   - [ ] TBD!
  
 #### ©️ Credits
 - [Backhaul](https://github.com/musixal/)
 - [RTT](https://github.com/radkesvat)
 - [Armanibash](https://github.com/armanibash)
 - [MHSanaei](https://github.com/MHSanaei)
 - [Alireza0](https://github.com/Alireza0)
 - [Marzban](https://github.com/Gozargah)
 - [PasarGuard](https://github.com/PasarGuard)
