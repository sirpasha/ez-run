#!/usr/bin/env bash
# =============================================================================
#  menus/health.sh — Health Check menu
# =============================================================================

health_menu() {
  ezrun_load lib/health.sh || { echo "cannot load health module"; return 1; }

  while true; do
    clear
    title_box "🩺 Health Check"
    echo -e "${YELLOW} [1] → ${NC} Run all checks (summary)"
    echo -e "${YELLOW} [2] → ${NC} Xray service status"
    echo -e "${YELLOW} [3] → ${NC} Ping / latency"
    echo -e "${YELLOW} [4] → ${NC} DNS resolution"
    echo -e "${YELLOW} [5] → ${NC} Disk usage"
    echo -e "${YELLOW} [6] → ${NC} RAM / CPU"
    echo -e "${YELLOW} [7] → ${NC} Proxy traffic test"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) health_all; ezrun_pause ;;
      2) health_xray_service; ezrun_pause ;;
      3) health_ping; ezrun_pause ;;
      4) health_dns; ezrun_pause ;;
      5) health_disk; ezrun_pause ;;
      6) health_ram_cpu; ezrun_pause ;;
      7) health_proxy; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
