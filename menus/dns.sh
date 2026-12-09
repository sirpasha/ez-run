#!/usr/bin/env bash
# =============================================================================
#  menus/dns.sh — DNS Settings menu
# =============================================================================

dns_menu() {
  ezrun_load lib/dns.sh || { echo "cannot load dns module"; return 1; }

  while true; do
    clear
    title_box "🌐 DNS Settings"
    local cur cur_name cur_ips
    cur=$(dns_current_profile)
    cur_name="${cur%%|*}"
    cur_ips="${cur##*|}"
    if [ "$cur_name" = "Unknown" ]; then
      echo -e " Current  : ${RED}not detected${NC}"
    elif [ "$cur_name" = "Custom" ]; then
      echo -e " Current  : ${YELLOW}Custom${NC} (${cur_ips})"
    else
      echo -e " Current  : ${GREEN}$cur_name${NC} (${cur_ips})"
    fi
    echo ""
    echo -e "${GREEN} [1] → ${NC} Auto Select Best DNS (Recommended)"
    echo -e "${YELLOW} [2] → ${NC} Google + Cloudflare"
    echo -e "${YELLOW} [3] → ${NC} Google"
    echo -e "${YELLOW} [4] → ${NC} Cloudflare"
    echo -e "${YELLOW} [5] → ${NC} Shecan"
    echo -e "${YELLOW} [6] → ${NC} Online 403"
    echo -e "${YELLOW} [7] → ${NC} Radar Game"
    echo -e "${YELLOW} [8] → ${NC} Begzar"
    echo -e "${YELLOW} [9] → ${NC} Pishgaman"
    echo -e "${YELLOW} [10] → ${NC} Kargadan"
    echo -e "${YELLOW} [11] → ${NC} Unlock resolv.conf (Manual Edit)"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) dns_auto_select; ezrun_pause ;;
      2) dns_apply_profile "Google + Cloudflare"; ezrun_pause ;;
      3) dns_apply_profile "Google"; ezrun_pause ;;
      4) dns_apply_profile "Cloudflare"; ezrun_pause ;;
      5) dns_apply_profile "Shecan"; ezrun_pause ;;
      6) dns_apply_profile "Online 403"; ezrun_pause ;;
      7) dns_apply_profile "Radar Game"; ezrun_pause ;;
      8) dns_apply_profile "Begzar"; ezrun_pause ;;
      9) dns_apply_profile "Pishgaman"; ezrun_pause ;;
      10) dns_apply_profile "Kargadan"; ezrun_pause ;;
      11) unlock_resolv; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
