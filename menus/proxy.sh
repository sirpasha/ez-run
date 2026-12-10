#!/usr/bin/env bash
# =============================================================================
#  menus/proxy.sh — Connect to Proxy/VPN
#
#  Two ways to route this server's traffic through a proxy:
#    [1] Direct SOCKS5 — paste an upstream socks5:// link (client mode).
#    [2] Xray          — full Xray menu (vless / vmess / ss / trojan / socks).
# =============================================================================

proxy_menu() {
  ezrun_load lib/xray.sh || { echo "cannot load xray module"; return 1; }

  while true; do
    clear
    title_box "🔌 Connect to Proxy/VPN"
    echo -e "${YELLOW} [1] → ${NC}  Direct SOCKS5 (paste socks5:// link)"
    echo -e "${YELLOW} [2] → ${NC}  Xray (vless / vmess / ss / trojan)"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) clear; xray_direct_socks; ezrun_pause ;;
      2) clear; ezrun_load menus/xray.sh && xray_menu ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
