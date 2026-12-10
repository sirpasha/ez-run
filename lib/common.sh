#!/usr/bin/env bash
# =============================================================================
#  lib/common.sh — colors, boxes, spinner, loading runner, download helpers
#
#  Side-effect free at source time: only definitions and constants.
# =============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

EZRUN_VERSION="${EZRUN_VERSION:-0.2.0}"

# ---------------------------------------------------------------------------
#  Terminal helpers
# ---------------------------------------------------------------------------
_ezrun_term_width() {
  local w
  w=$(tput cols 2>/dev/null)
  [[ "$w" =~ ^[0-9]+$ ]] || w=80
  [ "$w" -lt 20 ] && w=80
  printf '%s' "$w"
}

# Draw a title box. When the status line is enabled, the Xray state is drawn as
# a separate row inside the same frame (title_box closes the box in that case).
title_box() {
  local title="$1"
  local width inner title_len guess left_pad right_pad top_line
  width=$(_ezrun_term_width)
  inner=$((width - 2))
  title_len=$(printf '%s' "$title" | wc -m)
  guess=$((title_len + 2))
  left_pad=$(((inner - guess) / 2))
  [ "$left_pad" -lt 0 ] && left_pad=0
  right_pad=$((inner - guess - left_pad + 1))
  [ "$right_pad" -lt 0 ] && right_pad=0
  top_line=$(printf '─%.0s' $(seq 1 "$inner"))

  echo -e "${BLUE}┌${top_line}┐${NC}"
  printf '│%*s%s%*s│\n' "$left_pad" '' "$title" "$right_pad" ''

  if [ "${EZRUN_NO_STATUS:-0}" != "1" ] && declare -F xray_status_line > /dev/null 2>&1; then
    echo -e "${BLUE}├${top_line}┤${NC}"
    xray_status_line
  else
    echo -e "${BLUE}└${top_line}┘${NC}"
  fi
}

footer_box() {
  local title="©️  Allrights reserved by github.com/sirpasha | 2025 | ${EZRUN_VERSION}"
  local width inner title_len guess left_pad right_pad top_line
  width=$(_ezrun_term_width)
  inner=$((width - 2))
  title_len=$(printf '%s' "$title" | wc -m)
  guess=$((title_len + 2))
  left_pad=$(((inner - guess) / 2))
  [ "$left_pad" -lt 0 ] && left_pad=0
  right_pad=$((inner - guess - left_pad + 3))
  [ "$right_pad" -lt 0 ] && right_pad=0
  top_line=$(printf '─%.0s' $(seq 1 "$inner"))

  echo -e "${BLUE}┌${top_line}┐${NC}"
  printf '│%*s%s%*s│\n' "$left_pad" '' "$title" "$right_pad" ''
  echo -e "${BLUE}└${top_line}┘${NC}"
}

# Pause helper — never use a bare `read -p` in menus.
ezrun_pause() {
  local msg="${1:-Press Enter to continue...}"
  read -r -p "$msg" _ 2>/dev/null || true
}

# ---------------------------------------------------------------------------
#  Spinner
# ---------------------------------------------------------------------------
show_progress() {
  local pid="$1"
  local spinstr='|/-\'
  local idx=0
  while kill -0 "$pid" 2>/dev/null; do
    printf '[%s]\r' "${spinstr:idx%4:1}"
    sleep 0.1
    ((idx++))
  done
  printf ' \r'
}

# ---------------------------------------------------------------------------
#  Download helpers
# ---------------------------------------------------------------------------

# Populate EZRUN_CURL_PROXY with --proxy args when the Xray proxy is up.
_ezrun_proxy_flags() {
  EZRUN_CURL_PROXY=()
  if declare -F xray_is_running > /dev/null 2>&1 && xray_is_running; then
    EZRUN_CURL_PROXY=(--proxy "http://127.0.0.1:${XRAY_HTTP_PORT:-10809}")
  fi
}

# Download a URL bypassing every cache layer (CDN, proxy, local).
# Usage: fetch_fresh <url> <output>
fetch_fresh() {
  local url="$1" out="$2" sep="?" bust
  [[ "$url" == *"?"* ]] && sep="&"
  bust="ezrun_nocache=$(date +%s)-$RANDOM"
  _ezrun_proxy_flags
  curl -fsSL --connect-timeout 8 --max-time 120 \
    -H 'Cache-Control: no-cache, no-store, max-age=0' \
    -H 'Pragma: no-cache' \
    -H 'Expires: 0' \
    "${EZRUN_CURL_PROXY[@]}" \
    "${url}${sep}${bust}" -o "$out"
}

# Print a URL with a cache-busting query parameter.
# Usage: fresh_url <url>
fresh_url() {
  local url="$1" sep="?"
  [[ "$url" == *"?"* ]] && sep="&"
  printf '%s%s%s' "$url" "$sep" "ezrun_nocache=$(date +%s)-$RANDOM"
}

# Download a URL to a file and refuse HTML error pages.
# Usage: net_download <url> <output>
net_download() {
  local url="$1" out="$2"
  _ezrun_proxy_flags
  curl -fsSL --connect-timeout 8 --max-time 120 \
    "${EZRUN_CURL_PROXY[@]}" "$url" -o "$out" 2>/dev/null || { rm -f "$out"; return 1; }
  if head -c 300 "$out" 2>/dev/null | grep -qiE '<!doctype|<html|<head|<body'; then
    rm -f "$out" 2>/dev/null
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
#  run_loading — run a command with a spinner + elapsed time
#  Usage: run_loading "Message" command [args...]
# ---------------------------------------------------------------------------
run_loading() {
  local msg="$1"; shift
  local logf
  logf=$(mktemp 2>/dev/null || echo "/tmp/ezrun-loading.$$")

  local p=""
  if declare -F xray_is_running > /dev/null 2>&1 && xray_is_running; then
    p="http://127.0.0.1:${XRAY_HTTP_PORT:-10809}"
  fi

  # Run inside a subshell so shell functions (e.g. fetch_fresh) are available.
  # Using `env ...` here would break functions, since env is an external binary.
  (
    if [ -n "$p" ]; then
      export http_proxy="$p" https_proxy="$p" HTTP_PROXY="$p" HTTPS_PROXY="$p"
    fi
    export DEBIAN_FRONTEND=noninteractive
    "$@"
  ) > "$logf" 2>&1 &
  local pid=$!
  local spinstr='|/-\'
  local idx=0 start now
  start=$(date +%s)

  while kill -0 "$pid" 2>/dev/null; do
    now=$(date +%s)
    printf "\r${BLUE}[%s]${NC} %s ... %ss " "${spinstr:idx%4:1}" "$msg" "$((now - start))"
    sleep 0.1
    ((idx++))
  done

  wait "$pid"
  local rc=$?
  now=$(date +%s)
  printf "\r\033[K"

  if [ "$rc" -eq 0 ]; then
    echo -e "${GREEN}[✔]${NC} $msg ${GREEN}done${NC} ($((now - start))s)"
  else
    echo -e "${RED}[✖]${NC} $msg ${RED}failed${NC} ($((now - start))s)"
    if [ -s "$logf" ]; then
      echo -e "${YELLOW}--- last output ---${NC}"
      tail -n 15 "$logf"
      echo -e "${YELLOW}-------------------${NC}"
    fi
  fi

  rm -f "$logf" 2>/dev/null
  return "$rc"
}

# ---------------------------------------------------------------------------
#  Package helpers
# ---------------------------------------------------------------------------
check_installed() {
  local pkg="$1"
  hash -r 2>/dev/null
  if command -v "$pkg" > /dev/null 2>&1 || \
     dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
    return 0
  fi
  return 1
}

# Packages that must never be touched by the generic remover. Removing or
# disabling these locks the user out of the server (this is what used to
# disable ssh and force a manual `systemctl enable ssh` after every reboot).
EZRUN_PROTECTED_PKGS="ssh sshd openssh-server openssh-client openssh-sftp-server
systemd systemd-sysv init sudo bash coreutils libc6 libpam0g"

_ezrun_pkg_protected() {
  local p="$1" x
  for x in $EZRUN_PROTECTED_PKGS; do
    [ "$p" = "$x" ] && return 0
  done
  case "$p" in
    ssh*|openssh*|systemd*|libpam*|libc6*) return 0 ;;
  esac
  return 1
}

# Dry-run guard: refuse a purge whose plan would also remove a protected
# package (openssh-server, systemd, sudo, …). This is what used to take SSH
# down: `apt-get purge --auto-remove` collected openssh-server as an "auto"
# dependency, so after the next reboot the service was gone and had to be
# enabled by hand.
_ezrun_purge_is_safe() {
  local pkg="$1" plan
  # Fail SAFE: if the simulation cannot run, treat the purge as unsafe.
  plan=$(apt-get -s -o APT::Get::AutomaticRemove=false purge "$pkg" 2>/dev/null) || return 1
  if printf '%s\n' "$plan" \
     | grep -qE '^(Remv|Purg) (openssh-server|openssh-client|ssh|sshd|systemd|systemd-sysv|sudo|libpam0g|libc6)([ :]|$)'; then
    return 1
  fi
  return 0
}

# Safety net: no ez-run action may leave the server without SSH. Re-enable and
# start the SSH unit if it exists. Called after any package operation.
ensure_ssh_enabled() {
  local unit
  for unit in ssh sshd; do
    if systemctl list-unit-files 2>/dev/null | grep -q "^${unit}\.service"; then
      sudo systemctl enable "$unit" &> /dev/null
      sudo systemctl start "$unit" &> /dev/null
      return 0
    fi
  done
  return 0
}

uninstall_software() {
  local pkg="$1"
  if _ezrun_pkg_protected "$pkg"; then
    echo -e "${RED}Refusing to remove '$pkg': it is a protected system/SSH package.${NC}"
    echo -e "${YELLOW}Removing it would lock you out of this server.${NC}"
    return 1
  fi

  if ! _ezrun_purge_is_safe "$pkg"; then
    echo -e "${RED}Refusing to remove '$pkg': apt would also remove a protected package.${NC}"
    echo -e "${YELLOW}That is what used to disable SSH. Nothing was changed.${NC}"
    return 1
  fi

  echo -e "${YELLOW}Removing $pkg ...${NC}"

  # Deliberately NOT done here (each of these caused a broken server):
  #   * `systemctl stop "$pkg"`  — stopping a service by package name can stop
  #     an unrelated unit (e.g. ssh) when the names happen to match.
  #   * `--auto-remove`          — pulls openssh-server out as an auto dep.
  #   * `rm -rf /etc/$pkg`       — deletes config of a package that may still be
  #     installed (and /etc/ssh when the name is wrong).
  # The package manager already removes the package's own files.
  # AutomaticRemove is forced off so apt can never collect openssh-server (or
  # any other auto-installed dependency) as an "orphan" and take SSH down.
  run_loading "Purging $pkg" sudo apt-get -o APT::Get::AutomaticRemove=false purge "$pkg" -y

  hash -r 2>/dev/null
  ensure_ssh_enabled

  echo -e "${GREEN}$pkg successfully removed!${NC}"
}
