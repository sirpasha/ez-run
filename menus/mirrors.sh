#!/usr/bin/env bash
# =============================================================================
#  menus/mirrors.sh — Mirrors menu
# =============================================================================

mirrors_menu() {
  ezrun_load lib/mirrors.sh || { echo "cannot load mirrors module"; return 1; }

  while true; do
    clear
    title_box "🪞 Mirrors"
    echo -e "${YELLOW} [1] → ${NC} Ubuntu / Debian APT"
    echo -e "${YELLOW} [2] → ${NC} npm"
    echo -e "${YELLOW} [3] → ${NC} pip / PyPI"
    echo -e "${YELLOW} [4] → ${NC} Yarn"
    echo -e "${YELLOW} [5] → ${NC} Docker Registry"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) mirror_menu "🪞 APT Mirrors" "/" apply_apt_mirror apt "${APT_MIRRORS[@]}" ;;
      2) mirror_menu "🪞 npm Mirrors" "/" apply_npm_mirror npm "${NPM_MIRRORS[@]}" ;;
      3) mirror_menu "🪞 pip Mirrors" "/simple/" apply_pip_mirror pip "${PIP_MIRRORS[@]}" ;;
      4) mirror_menu "🪞 Yarn Mirrors" "/" apply_yarn_mirror yarn "${YARN_MIRRORS[@]}" ;;
      5) mirror_menu "🪞 Docker Mirrors" "/v2/" apply_docker_mirror docker "${DOCKER_MIRRORS[@]}" ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
