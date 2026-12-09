#!/usr/bin/env bash
# =============================================================================
#  menus/backhaul.sh — Backhaul menu (install, manage, create configs)
# =============================================================================

# ---------------------------------------------------------------------------
#  Transport pickers
# ---------------------------------------------------------------------------
server_transport_menu() {
  while true; do
    clear
    title_box "🖥️  Backhaul Server — Choose Transport"
    echo -e "${YELLOW} [1] → ${NC} tcp"
    echo -e "${YELLOW} [2] → ${NC} tcpmux"
    echo -e "${YELLOW} [3] → ${NC} ws"
    echo -e "${YELLOW} [4] → ${NC} wss"
    echo -e "${YELLOW} [5] → ${NC} wsmux"
    echo -e "${YELLOW} [6] → ${NC} wssmux"
    echo -e "${YELLOW} [7] → ${NC} udp"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select a Transport: " item
    case "$item" in
      1) clear; create_backhaul_server "tcp"; ezrun_pause ;;
      2) clear; create_backhaul_server "tcpmux"; ezrun_pause ;;
      3) clear; create_backhaul_server "ws"; ezrun_pause ;;
      4) clear; create_backhaul_server "wss"; ezrun_pause ;;
      5) clear; create_backhaul_server "wsmux"; ezrun_pause ;;
      6) clear; create_backhaul_server "wssmux"; ezrun_pause ;;
      7) clear; create_backhaul_server "udp"; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}

client_transport_menu() {
  while true; do
    clear
    title_box "💻 Backhaul Client — Choose Transport"
    echo -e "${YELLOW} [1] → ${NC} tcp"
    echo -e "${YELLOW} [2] → ${NC} tcpmux"
    echo -e "${YELLOW} [3] → ${NC} ws"
    echo -e "${YELLOW} [4] → ${NC} wss"
    echo -e "${YELLOW} [5] → ${NC} wsmux"
    echo -e "${YELLOW} [6] → ${NC} wssmux"
    echo -e "${YELLOW} [7] → ${NC} udp"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select a Transport: " item
    case "$item" in
      1) clear; create_backhaul_client "tcp"; ezrun_pause ;;
      2) clear; create_backhaul_client "tcpmux"; ezrun_pause ;;
      3) clear; create_backhaul_client "ws"; ezrun_pause ;;
      4) clear; create_backhaul_client "wss"; ezrun_pause ;;
      5) clear; create_backhaul_client "wsmux"; ezrun_pause ;;
      6) clear; create_backhaul_client "wssmux"; ezrun_pause ;;
      7) clear; create_backhaul_client "udp"; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
#  Server / Client role picker
# ---------------------------------------------------------------------------
create_backhaul_service() {
  while true; do
    clear
    title_box "🧩 Create New Backhaul Config/Service"
    echo -e "${YELLOW} [1] → ${NC} Server (Usually Iran)"
    echo -e "${YELLOW} [2] → ${NC} Client"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select a Role: " item
    case "$item" in
      1) clear; server_transport_menu ;;
      2) clear; client_transport_menu ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
#  Backhaul main menu
# ---------------------------------------------------------------------------
backhaul_menu() {
  ezrun_load lib/backhaul.sh || { echo "cannot load backhaul module"; return 1; }

  while true; do
    clear
    title_box "🔧 Backhaul Menu"
    echo -e "${YELLOW} [1] → ${NC} Install/Update Backhaul Free Script"
    echo -e "${YELLOW} [2] → ${NC} Available Configs & Services"
    echo -e "${YELLOW} [3] → ${NC} Create New Config/Service"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) clear; backhaul_install; ezrun_pause ;;
      2) clear; get_backhaul_services ;;
      3) clear; create_backhaul_service ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
