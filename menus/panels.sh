#!/usr/bin/env bash
# =============================================================================
#  menus/panels.sh — Panels menu (3X-UI, X-UI, Marzban, S-UI, PasarGuard)
# =============================================================================

menu_3x_ui() {
  while true; do
    clear
    title_box "📅 3X-UI/Sanaei Menu"
    echo -e "${YELLOW} [1] → ${NC} Install"
    echo -e "${YELLOW} [2] → ${NC} View Settings"
    echo -e "${YELLOW} [3] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Choose One: " cntype
    case "$cntype" in
      1) clear; install_3x_ui; ezrun_pause ;;
      2) clear; x-ui settings; ezrun_pause ;;
      3) clear; x-ui uninstall; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}

menu_x_ui_alireza() {
  while true; do
    clear
    title_box "📅 X-UI/Alireza Menu"
    echo -e "${YELLOW} [1] → ${NC} Install"
    echo -e "${YELLOW} [2] → ${NC} View Settings"
    echo -e "${YELLOW} [3] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Choose One: " cntype
    case "$cntype" in
      1) clear; install_xui_alireza; ezrun_pause ;;
      2) clear; x-ui settings; ezrun_pause ;;
      3) clear; x-ui uninstall; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}

menu_marzban() {
  while true; do
    clear
    title_box "📅 Marzban Menu"
    echo -e "${YELLOW} [1] → ${NC} Install [SQLite]"
    echo -e "${YELLOW} [2] → ${NC} Install [MySQL]"
    echo -e "${YELLOW} [3] → ${NC} Install [MariaDB]"
    echo -e "${YELLOW} [4] → ${NC} Nodes"
    echo -e "${YELLOW} [5] → ${NC} Create Admin"
    echo -e "${YELLOW} [6] → ${NC} Instant Backup"
    echo -e "${YELLOW} [7] → ${NC} Marzban Status"
    echo -e "${YELLOW} [8] → ${NC} Marzban Restart"
    echo -e "${YELLOW} [9] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Choose One: " cntype
    case "$cntype" in
      1) clear; install_marzban_sqlite; ezrun_pause ;;
      2) clear; install_marzban_mysql; ezrun_pause ;;
      3) clear; install_marzban_mariadb; ezrun_pause ;;
      4) clear; install_marzban_node; ezrun_pause ;;
      5) clear; marzban cli admin create; ezrun_pause ;;
      6) clear; marzban backup; ezrun_pause ;;
      7) clear; marzban status; ezrun_pause ;;
      8) clear; marzban restart; ezrun_pause ;;
      9) clear; marzban uninstall; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}

menu_pasarguard() {
  while true; do
    clear
    title_box "📅 PasarGuard Menu"
    echo -e "${YELLOW} [1] → ${NC} Install [TimescaleDB - Recommended]"
    echo -e "${YELLOW} [2] → ${NC} Install [PostgreSQL]"
    echo -e "${YELLOW} [3] → ${NC} Install [MySQL]"
    echo -e "${YELLOW} [4] → ${NC} Install [MariaDB]"
    echo -e "${YELLOW} [5] → ${NC} Install [SQLite]"
    echo -e "${YELLOW} [6] → ${NC} View Help"
    echo -e "${YELLOW} [7] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Choose One: " cntype
    case "$cntype" in
      1) install_pasarguard "timescaledb"; ezrun_pause ;;
      2) install_pasarguard "postgresql"; ezrun_pause ;;
      3) install_pasarguard "mysql"; ezrun_pause ;;
      4) install_pasarguard "mariadb"; ezrun_pause ;;
      5) install_pasarguard ""; ezrun_pause ;;
      6) clear; pasarguard_help; ezrun_pause ;;
      7) uninstall_pasarguard; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}

panels_menu() {
  ezrun_load lib/panels.sh || { echo "cannot load panels module"; return 1; }

  while true; do
    clear
    title_box "📅 Panels Menu"
    echo -e "${YELLOW} [1] → ${NC} 3X-UI/Sanaei"
    echo -e "${YELLOW} [2] → ${NC} X-UI/Alireza"
    echo -e "${YELLOW} [3] → ${NC} Marzban"
    echo -e "${YELLOW} [4] → ${NC} Marzneshin [Coming Soon!]"
    echo -e "${YELLOW} [5] → ${NC} S-UI"
    echo -e "${YELLOW} [6] → ${NC} PasarGuard"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Choose One: " cntype
    case "$cntype" in
      1) clear; menu_3x_ui ;;
      2) clear; menu_x_ui_alireza ;;
      3) clear; menu_marzban ;;
      4) clear; echo "Marzneshin will be added soon"; ezrun_pause ;;
      5) clear; install_s_ui; ezrun_pause ;;
      6) clear; menu_pasarguard ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
