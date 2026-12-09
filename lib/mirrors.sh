#!/usr/bin/env bash
# =============================================================================
#  lib/mirrors.sh — APT / npm / pip / yarn / docker mirror management
#
#  Each mirror type has a list of "Name|URL" candidates. Add new providers
#  (Liara, Kargadan, Arvan, ...) to the arrays below.
# =============================================================================

# --- Ubuntu / Debian APT ---
APT_MIRRORS=(
  "Official|http://archive.ubuntu.com/ubuntu"
  "ArvanCloud|https://mirror.arvancloud.ir/ubuntu"
  "Liara|https://mirror.liara.ir/ubuntu"
  "Kargadan|https://mirror.kargadan.com/ubuntu"
)

# --- npm ---
NPM_MIRRORS=(
  "Official|https://registry.npmjs.org"
  "ArvanCloud|https://npm.arvancloud.ir"
  "Liara|https://npm.liara.ir"
  "Kargadan|https://npm.kargadan.com"
)

# --- pip / PyPI ---
PIP_MIRRORS=(
  "Official|https://pypi.org/simple"
  "ArvanCloud|https://pypi.arvancloud.ir/simple"
  "Liara|https://pypi.liara.ir/simple"
  "Kargadan|https://pypi.kargadan.com/simple"
)

# --- Yarn ---
YARN_MIRRORS=(
  "Official|https://registry.yarnpkg.com"
  "ArvanCloud|https://npm.arvancloud.ir"
  "Liara|https://npm.liara.ir"
  "Kargadan|https://npm.kargadan.com"
)

# --- Docker registry ---
DOCKER_MIRRORS=(
  "ArvanCloud|https://docker.arvancloud.ir"
  "Liara|https://docker.liara.ir"
  "Kargadan|https://docker.kargadan.com"
)

# ---------------------------------------------------------------------------
#  Testing / selection
# ---------------------------------------------------------------------------
# Test a mirror URL. Returns latency in seconds on success, empty on failure.
# Usage: mirror_test <url> [probe_path]
mirror_test() {
  local url="$1"
  local probe="${2:-/}"
  local result code t
  result=$(curl -o /dev/null -s -w '%{http_code} %{time_total}' \
    --connect-timeout 5 --max-time 10 "${url}${probe}" 2>/dev/null)
  code="${result%% *}"
  t="${result##* }"
  if [[ "$code" =~ ^(200|301|302|401|403)$ && -n "$t" ]]; then
    echo "$t"
  fi
}

# Pick the fastest reachable mirror from a list.
# Usage: mirror_pick <probe_path> "Name|URL" ...
# Sets globals: MIRROR_BEST_NAME, MIRROR_BEST_URL, MIRROR_BEST_TIME
mirror_pick() {
  local probe="$1"; shift
  MIRROR_BEST_NAME=""
  MIRROR_BEST_URL=""
  MIRROR_BEST_TIME=""

  local entry name url t
  for entry in "$@"; do
    name="${entry%%|*}"
    url="${entry##*|}"
    printf " %-14s → " "$name"
    t=$(mirror_test "$url" "$probe")
    if [ -n "$t" ]; then
      echo -e "${GREEN}OK${NC} (${t}s)"
      if [[ -z "$MIRROR_BEST_TIME" ]] || awk "BEGIN{exit !($t < $MIRROR_BEST_TIME)}"; then
        MIRROR_BEST_TIME="$t"
        MIRROR_BEST_NAME="$name"
        MIRROR_BEST_URL="$url"
      fi
    else
      echo -e "${RED}FAILED${NC}"
    fi
  done

  [ -n "$MIRROR_BEST_URL" ]
}

# ---------------------------------------------------------------------------
#  Apply functions
# ---------------------------------------------------------------------------
apply_apt_mirror() {
  local url="$1"
  local codename distro_id
  codename=$(. /etc/os-release 2>/dev/null; echo "${VERSION_CODENAME:-stable}")
  distro_id=$(. /etc/os-release 2>/dev/null; echo "${ID:-ubuntu}")

  # Back up whatever exists before touching it.
  [ -f /etc/apt/sources.list ] && sudo cp -a /etc/apt/sources.list "/etc/apt/sources.list.ezrun.bak" 2>/dev/null
  if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    sudo cp -a /etc/apt/sources.list.d/ubuntu.sources "/etc/apt/sources.list.d/ubuntu.sources.ezrun.bak" 2>/dev/null
  fi
  if [ -f /etc/apt/sources.list.d/debian.sources ]; then
    sudo cp -a /etc/apt/sources.list.d/debian.sources "/etc/apt/sources.list.d/debian.sources.ezrun.bak" 2>/dev/null
  fi

  if [ "$distro_id" = "ubuntu" ] && [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    # Ubuntu 24.04+ deb822 format
    sudo tee /etc/apt/sources.list.d/ubuntu.sources > /dev/null <<EOF
Types: deb
URIs: $url
Suites: $codename $codename-updates $codename-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: $url
Suites: $codename-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
  elif [ "$distro_id" = "debian" ]; then
    sudo tee /etc/apt/sources.list > /dev/null <<EOF
deb $url $codename main contrib non-free non-free-firmware
deb $url $codename-updates main contrib non-free non-free-firmware
deb $url $codename-backports main contrib non-free non-free-firmware
deb $url ${codename}-security main contrib non-free non-free-firmware
EOF
  else
    sudo tee /etc/apt/sources.list > /dev/null <<EOF
deb $url $codename main restricted universe multiverse
deb $url $codename-updates main restricted universe multiverse
deb $url $codename-backports main restricted universe multiverse
deb $url $codename-security main restricted universe multiverse
EOF
  fi

  echo -e "${YELLOW}[INFO]: APT mirror set to $url ($distro_id/$codename).${NC}"
  run_loading "Refreshing APT index" sudo apt update
}

apply_npm_mirror() {
  local url="$1"
  if ! command -v npm > /dev/null 2>&1; then
    echo -e "${RED}npm is not installed. Install Node.js/npm first.${NC}"
    return 1
  fi
  npm config set registry "$url"
  echo -e "${GREEN}npm registry set to $url${NC}"
  echo -e "${YELLOW}Current: $(npm config get registry)${NC}"
}

apply_pip_mirror() {
  local url="$1"
  sudo mkdir -p /etc/pip
  sudo tee /etc/pip.conf > /dev/null <<EOF
[global]
index-url = $url
trusted-host = $(echo "$url" | awk -F/ '{print $3}')
EOF
  echo -e "${GREEN}pip index set to $url (/etc/pip.conf)${NC}"
}

apply_yarn_mirror() {
  local url="$1"
  if ! command -v yarn > /dev/null 2>&1; then
    echo -e "${RED}yarn is not installed. Install yarn first.${NC}"
    return 1
  fi
  yarn config set registry "$url"
  echo -e "${GREEN}yarn registry set to $url${NC}"
}

apply_docker_mirror() {
  local url="$1"
  if ! check_installed "docker"; then
    echo -e "${RED}Docker is not installed. Install Docker first.${NC}"
    return 1
  fi
  sudo mkdir -p /etc/docker
  if [[ -f /etc/docker/daemon.json ]]; then
    sudo cp /etc/docker/daemon.json /etc/docker/daemon.json.bak
    echo -e "${YELLOW}[BACKUP]: /etc/docker/daemon.json${NC}"
  fi
  if check_installed "jq" && [[ -f /etc/docker/daemon.json ]]; then
    sudo jq --arg m "$url" '.["registry-mirrors"] = [$m]' /etc/docker/daemon.json | sudo tee /etc/docker/daemon.json.tmp > /dev/null \
      && sudo mv /etc/docker/daemon.json.tmp /etc/docker/daemon.json
  else
    printf '{\n  "registry-mirrors": ["%s"]\n}\n' "$url" | sudo tee /etc/docker/daemon.json > /dev/null
  fi
  run_loading "Restarting Docker" sudo systemctl restart docker
  echo -e "${GREEN}Docker registry mirror set to $url${NC}"
}

# ---------------------------------------------------------------------------
#  Current value / name lookup
# ---------------------------------------------------------------------------
# Print the currently configured URL for a mirror type.
# Usage: mirror_current <apt|npm|pip|yarn|docker>
mirror_current() {
  local kind="$1" url=""
  case "$kind" in
    apt)
      if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
        url=$(grep -m1 '^URIs:' /etc/apt/sources.list.d/ubuntu.sources 2>/dev/null | awk '{print $2}')
      fi
      if [ -z "$url" ] && [ -f /etc/apt/sources.list ]; then
        url=$(grep -m1 '^deb ' /etc/apt/sources.list 2>/dev/null | awk '{print $2}')
      fi
      ;;
    npm)
      command -v npm > /dev/null 2>&1 && url=$(npm config get registry 2>/dev/null)
      ;;
    pip)
      [ -f /etc/pip.conf ] && url=$(grep -m1 '^index-url' /etc/pip.conf 2>/dev/null | awk -F'= *' '{print $2}')
      ;;
    yarn)
      command -v yarn > /dev/null 2>&1 && url=$(yarn config get registry 2>/dev/null)
      ;;
    docker)
      if [ -f /etc/docker/daemon.json ]; then
        url=$(grep -o '"registry-mirrors"[^]]*' /etc/docker/daemon.json 2>/dev/null | grep -o 'https\?://[^"]*' | head -n1)
      fi
      ;;
  esac
  echo "$url"
}

# Map a URL back to a friendly name from a candidate list.
# Usage: mirror_name_for <url> "Name|URL" ...
mirror_name_for() {
  local url="$1"; shift
  local entry
  for entry in "$@"; do
    if [ "${entry##*|}" = "$url" ]; then
      echo "${entry%%|*}"
      return
    fi
  done
  echo "Custom"
}

# ---------------------------------------------------------------------------
#  Generic mirror menu
#  Usage: mirror_menu <title> <probe_path> <apply_function> <kind> "Name|URL" ...
# ---------------------------------------------------------------------------
mirror_menu() {
  local mtitle="$1"; shift
  local probe="$1"; shift
  local apply_fn="$1"; shift
  local kind="$1"; shift
  local -a list=("$@")

  while true; do
    clear
    title_box "$mtitle"
    local cur_url cur_name
    cur_url=$(mirror_current "$kind")
    if [ -n "$cur_url" ]; then
      cur_name=$(mirror_name_for "$cur_url" "${list[@]}")
      if [ "$cur_name" = "Custom" ]; then
        echo -e " Current  : ${YELLOW}Custom${NC} ($cur_url)"
      else
        echo -e " Current  : ${GREEN}$cur_name${NC} ($cur_url)"
      fi
    else
      echo -e " Current  : ${NC}not configured${NC}"
    fi
    echo ""
    echo -e "${GREEN} [1] → ${NC} Auto Select (test all, pick fastest)"
    local i=2 entry
    for entry in "${list[@]}"; do
      echo -e "${YELLOW} [$i] → ${NC} ${entry%%|*}"
      ((i++))
    done
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " choice

    case "$choice" in
      1)
        echo ""
        echo -e "${YELLOW}Testing mirrors...${NC}"
        if mirror_pick "$probe" "${list[@]}"; then
          echo ""
          echo -e "${GREEN}Fastest: $MIRROR_BEST_NAME ($MIRROR_BEST_URL) - ${MIRROR_BEST_TIME}s${NC}"
          read -r -p "Apply $MIRROR_BEST_NAME? [Y/n]: " ans
          if [[ "$ans" != "n" && "$ans" != "N" ]]; then
            "$apply_fn" "$MIRROR_BEST_URL"
          else
            echo -e "${YELLOW}Cancelled.${NC}"
          fi
        else
          echo -e "${RED}No reachable mirror found. Nothing changed.${NC}"
        fi
        ezrun_pause
        ;;
      0)
        break
        ;;
      *)
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 2 ] && [ "$choice" -le "${#list[@]}" ]; then
          local idx=$((choice - 2))
          local sel="${list[$idx]}"
          local sname="${sel%%|*}"
          local surl="${sel##*|}"
          echo ""
          echo -e "${YELLOW}Selected: $sname ($surl)${NC}"
          "$apply_fn" "$surl"
          ezrun_pause
        else
          echo "Wrong Choice!"
          ezrun_pause
        fi
        ;;
    esac
  done
}

# Convenience wrapper used by the software menu.
set_docker_mirror() {
  mirror_menu "🐳 Docker Registry Mirrors" "/v2/" apply_docker_mirror docker "${DOCKER_MIRRORS[@]}"
}
