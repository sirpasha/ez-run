# EZ-RUN
 ℹ️ All-in-one handy tools. Run this script and configure your server easily.
 
 #### 💻 Copy and Run...
 ~~~
 sudo bash -c "$(curl -sL https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh)"
 ~~~

Or download it first, then run:
 ~~~
 curl -fsSL https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh -o ez-run.sh
 chmod +x ez-run.sh
 sudo ./ez-run.sh
 ~~~

#### 🌐 If GitHub is blocked (Iran servers)
Use one of these mirrors to download the script:

**ghproxy**
~~~
 sudo bash -c "$(curl -sL https://ghproxy.net/https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh)"
~~~

**gitmirror**
~~~
 sudo bash -c "$(curl -sL https://raw.gitmirror.com/sirpasha/ez-run/refs/heads/master/ez-run.sh)"
~~~

#### ☑️ To-Do
+ Main Menu
   - [x] Loading indicator (spinner + elapsed time) for all internal operations
+ Mirrors
   - [x] Auto Select (tests every mirror, picks the fastest)
   - [x] Ubuntu / Debian APT (Official, ArvanCloud, Liara, Kargadan)
   - [x] npm (Official, ArvanCloud, Liara, Kargadan)
   - [x] pip / PyPI (Official, ArvanCloud, Liara, Kargadan)
   - [x] Yarn (Official, ArvanCloud, Liara, Kargadan)
   - [x] Docker Registry (ArvanCloud, Liara, Kargadan)
+ System Settings
   - [x] Update/Upgrade
   - [x] DNS Settings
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
