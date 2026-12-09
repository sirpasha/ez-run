#!/usr/bin/env bash
# =============================================================================
#  menus/system.sh — System Settings menu
# =============================================================================

system_settings() {
  ezrun_load lib/system.sh || { echo "cannot load system module"; return 1; }

  while true; do
    clear
    title_box "💻 System Settings"
    echo -e "${YELLOW} [1] → ${NC} Update"
    echo -e "${YELLOW} [2] → ${NC} Update & Upgrade"
    echo -e "${YELLOW} [3] → ${NC} DNS Settings"
    echo -e "${YELLOW} [4] → ${NC} Hostname Settings"
    echo -e "${YELLOW} [5] → ${NC} Timezone Settings"
    echo -e "${YELLOW} [6] → ${NC} Password Settings"
    echo -e "${YELLOW} [7] → ${NC} Certificate Management"
    echo -e "${YELLOW} [8] → ${NC} Network Information"
    echo -e "${YELLOW} [9] → ${NC} Install Softwares"
    echo -e "${YELLOW} [10] → ${NC} IPv6 Settings"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) clear; update_system; ezrun_pause ;;
      2) clear; upgrade_system; ezrun_pause ;;
      3) clear; ezrun_load menus/dns.sh && dns_menu ;;
      4) clear; setHostname; ezrun_pause ;;
      5) clear; set_timezone; ezrun_pause ;;
      6) clear; change_password; ezrun_pause ;;
      7) clear; install_certbot; getCert; ezrun_pause ;;
      8) clear; network_information; ezrun_pause ;;
      9) clear; ezrun_load menus/software.sh && install_software ;;
      10) clear; ezrun_load menus/ipv6.sh && ipv6_menu ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
