#!/usr/bin/env bash
# =============================================================================
#  EZ-RUN — lightweight bootstrap
#
#  This file is intentionally small. It only:
#    1. defines the environment (paths, repo bases, cache),
#    2. provides the lazy module loader (ezrun_load),
#    3. loads lib/common.sh + lib/net.sh + menus/main.sh,
#    4. starts the main menu.
#
#  Everything else lives in lib/ and menus/ and is downloaded from GitHub on
#  demand (and cached), so the entry point stays fast to fetch and easy to read.
#
#  See AGENTS.md for the full architecture and the network rules.
# =============================================================================
set -o pipefail

EZRUN_VERSION="0.2.1"

EZRUN_REPO_OWNER="sirpasha"
EZRUN_REPO_NAME="ez-run"
EZRUN_REPO_BRANCH="master"

# --- where this script lives (empty when piped through `bash -c`) ------------
# Only trust a directory that is a real checkout (it must contain this very
# file). Otherwise a stray ./lib/common.sh in the user's cwd could be sourced.
EZRUN_ROOT=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  _ezrun_self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [ -f "$_ezrun_self_dir/ez-run.sh" ]; then
    EZRUN_ROOT="$_ezrun_self_dir"
  fi
  unset _ezrun_self_dir
fi

# --- tunables (all overridable from the environment) -------------------------
EZRUN_CACHE_DIR="${EZRUN_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/ez-run}"
EZRUN_CACHE_TTL="${EZRUN_CACHE_TTL:-86400}"
EZRUN_OFFLINE="${EZRUN_OFFLINE:-0}"
EZRUN_NO_STATUS="${EZRUN_NO_STATUS:-0}"
EZRUN_FRESH="${EZRUN_FRESH:-0}"
EZRUN_DEBUG="${EZRUN_DEBUG:-0}"

_RAW_BASE="https://raw.githubusercontent.com/${EZRUN_REPO_OWNER}/${EZRUN_REPO_NAME}/refs/heads/${EZRUN_REPO_BRANCH}"

# Primary base first, then two public GitHub mirrors for blocked networks.
EZRUN_BASES=(
  "${EZRUN_REPO_RAW:-$_RAW_BASE}"
  "https://ghproxy.net/${_RAW_BASE}"
  "https://raw.gitmirror.com/${EZRUN_REPO_OWNER}/${EZRUN_REPO_NAME}/refs/heads/${EZRUN_REPO_BRANCH}"
)

# =============================================================================
#  Download helpers (self-contained: they run before any module is loaded)
# =============================================================================

# If Xray is already connected, route module downloads through it.
_ezrun_autoproxy() {
  [ -n "${EZRUN_HTTP_PROXY:-}" ] && return 0
  if command -v systemctl > /dev/null 2>&1 && systemctl is-active --quiet xray 2>/dev/null; then
    EZRUN_HTTP_PROXY="http://127.0.0.1:10809"
  fi
}

_ezrun_curl() {
  local -a pargs=()
  [ -n "${EZRUN_HTTP_PROXY:-}" ] && pargs=(--proxy "$EZRUN_HTTP_PROXY")
  curl -fsSL --connect-timeout 8 --max-time 60 \
    -H 'Cache-Control: no-cache, no-store, max-age=0' \
    -H 'Pragma: no-cache' \
    "${pargs[@]}" "$@"
}

# Reject HTML error pages that a proxy/CDN may return with HTTP 200.
_ezrun_looks_like_script() {
  local f="$1"
  [ -s "$f" ] || return 1
  head -c 300 "$f" 2>/dev/null | grep -qiE '<!doctype|<html|<head|<body' && return 1
  return 0
}

# Download <rel> from the first base that works. Returns 0 on success.
_ezrun_dl_path() {
  local rel="$1" out="$2" base sep bust
  bust="ezrun_nocache=$(date +%s)-$RANDOM"
  for base in "${EZRUN_BASES[@]}"; do
    [ -z "$base" ] && continue
    sep="?"
    [[ "$base/$rel" == *"?"* ]] && sep="&"
    rm -f "$out" 2>/dev/null
    if _ezrun_curl "${base}/${rel}${sep}${bust}" -o "$out" 2>/dev/null \
       && _ezrun_looks_like_script "$out"; then
      return 0
    fi
  done
  rm -f "$out" 2>/dev/null
  return 1
}

_ezrun_cache_fresh() {
  local f="$1" mtime now
  [ -f "$f" ] || return 1
  # A version bump marks every cached module stale, so a pushed fix is fetched
  # again instead of being served from a 24h-old copy.
  [ "${EZRUN_CACHE_STALE:-0}" = "1" ] && return 1
  mtime=$(stat -c %Y "$f" 2>/dev/null || echo 0)
  now=$(date +%s)
  [ $((now - mtime)) -lt "$EZRUN_CACHE_TTL" ]
}

# Invalidate the module cache when the entry-point version changes.
#
# This is what makes a pushed fix actually reach the user. Without it a module
# cached 24h ago keeps running, the fix appears to "not work", and the only
# cure is a manual `rm -rf ~/.cache/ez-run`.
#
# The cache is NOT deleted: it is only marked stale, so every module is
# re-downloaded while the old copy stays available as the last-resort fallback
# in ezrun_load step 5. Deleting it would leave a blocked server with nothing.
_ezrun_cache_sync() {
  local vf="$EZRUN_CACHE_DIR/.version" cur=""
  [ -n "$EZRUN_CACHE_DIR" ] && [ "$EZRUN_CACHE_DIR" != "/" ] || return 0
  [ -f "$vf" ] && cur=$(cat "$vf" 2>/dev/null)
  [ "$cur" = "$EZRUN_VERSION" ] && return 0
  EZRUN_CACHE_STALE=1
  mkdir -p "$EZRUN_CACHE_DIR" 2>/dev/null
  printf '%s' "$EZRUN_VERSION" > "$vf" 2>/dev/null
  [ "$EZRUN_DEBUG" = "1" ] && echo "ez-run: cache marked stale for version $EZRUN_VERSION" >&2
  return 0
}

# =============================================================================
#  Lazy module loader
#  Usage: ezrun_load lib/xray.sh   |   ezrun_load menus/panels.sh
# =============================================================================
ezrun_load() {
  local rel="$1"
  local key="EZRUN_LOADED_$(printf '%s' "$rel" | tr -c 'A-Za-z0-9' '_')"
  [ "${!key:-0}" = "1" ] && return 0

  local local_path="$EZRUN_ROOT/$rel"
  local cache_path="$EZRUN_CACHE_DIR/$rel"
  local _dbg=""
  [ "$EZRUN_DEBUG" = "1" ] && _dbg=1

  # 1) local checkout (development)
  if [ -f "$local_path" ]; then
    # shellcheck disable=SC1090
    if . "$local_path"; then
      printf -v "$key" '%s' 1
      [ -n "$_dbg" ] && echo "ez-run: $rel <- local ($local_path)" >&2
      return 0
    fi
    return 1
  fi

  # 2) fresh cache (skipped when EZRUN_FRESH=1)
  if [ "$EZRUN_FRESH" != "1" ] && [ -f "$cache_path" ] && _ezrun_cache_fresh "$cache_path"; then
    # shellcheck disable=SC1090
    if . "$cache_path"; then
      printf -v "$key" '%s' 1
      [ -n "$_dbg" ] && echo "ez-run: $rel <- cache ($cache_path)" >&2
      return 0
    fi
  fi

  # 3) offline mode: only the cache is allowed
  if [ "$EZRUN_OFFLINE" = "1" ]; then
    if [ -f "$cache_path" ]; then
      # shellcheck disable=SC1090
      . "$cache_path" && {
        printf -v "$key" '%s' 1
        [ -n "$_dbg" ] && echo "ez-run: $rel <- stale cache (offline)" >&2
        return 0
      }
    fi
    echo "ez-run: offline mode and '$rel' is not cached" >&2
    return 1
  fi

  # 4) download
  mkdir -p "$(dirname "$cache_path")" 2>/dev/null
  local tmp="$cache_path.tmp.$$"
  if _ezrun_dl_path "$rel" "$tmp"; then
    mv -f "$tmp" "$cache_path" 2>/dev/null
    # shellcheck disable=SC1090
    if . "$cache_path"; then
      printf -v "$key" '%s' 1
      [ -n "$_dbg" ] && echo "ez-run: $rel <- download" >&2
      return 0
    fi
  fi
  rm -f "$tmp" 2>/dev/null

  # 5) stale cache as a last resort
  if [ -f "$cache_path" ]; then
    # shellcheck disable=SC1090
    . "$cache_path" && {
      printf -v "$key" '%s' 1
      [ -n "$_dbg" ] && echo "ez-run: $rel <- stale cache (fallback)" >&2
      return 0
    }
  fi

  echo "ez-run: failed to load '$rel'" >&2
  return 1
}

# =============================================================================
#  Entry point
# =============================================================================
# --fresh: ignore the module cache for this run (useful right after an update).
if [ "${1:-}" = "--fresh" ]; then
  EZRUN_FRESH=1
  shift
fi

case "${1:-}" in
  -v|--version)
    echo "ez-run $EZRUN_VERSION"
    exit 0
    ;;
  -h|--help)
    cat <<EOF
ez-run $EZRUN_VERSION — all-in-one server toolkit

Usage: sudo ./ez-run.sh [option]

Options:
  -h, --help      show this help
  -v, --version   show the version
  --fresh         ignore the module cache for this run

Environment:
  EZRUN_REPO_RAW     override the primary download base
  EZRUN_CACHE_DIR    module cache directory (default: ~/.cache/ez-run)
  EZRUN_CACHE_TTL    cache lifetime in seconds (default: 86400)
  EZRUN_OFFLINE=1    never download, use the cache only
  EZRUN_FRESH=1      same as --fresh
  EZRUN_DEBUG=1      print where each module was loaded from
  EZRUN_HTTP_PROXY   proxy used for module downloads
  EZRUN_NO_STATUS=1  hide the Xray status line under the title
EOF
    exit 0
    ;;
esac

_ezrun_autoproxy
_ezrun_cache_sync

ezrun_load lib/common.sh || { echo "ez-run: cannot load lib/common.sh" >&2; exit 1; }
ezrun_load lib/net.sh    || { echo "ez-run: cannot load lib/net.sh" >&2; exit 1; }
ezrun_load menus/main.sh || { echo "ez-run: cannot load menus/main.sh" >&2; exit 1; }

# First run: the IP lookup can take a few seconds. Show a friendly message
# instead of a frozen screen (bounded, then the menu opens anyway).
[ "${EZRUN_NO_STATUS:-0}" != "1" ] && net_wait_ip_info 8

main_menu
