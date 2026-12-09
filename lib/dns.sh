#!/usr/bin/env bash
# =============================================================================
#  lib/dns.sh — DNS profiles, auto-select, resolv.conf handling
#
#  NEVER chattr +i /etc/resolv.conf. Locking it is what previously made servers
#  unrecoverable. Prefer the systemd-resolved drop-in when available.
# =============================================================================

DNS_DROPIN="/etc/systemd/resolved.conf.d/99-ezrun-dns.conf"
DNS_BACKUP="/etc/resolv.conf.ezrun.bak"

# "Name|ip1 ip2" — used by the auto-selector and the menu.
DNS_CANDIDATES=(
  "Google + Cloudflare|8.8.8.8 1.1.1.1"
  "Google|8.8.8.8 8.8.4.4"
  "Cloudflare|1.1.1.1 1.0.0.1"
  "Shecan|185.51.200.2 178.22.122.100"
  "Online 403|194.5.205.205 23.239.26.16"
  "Radar Game|10.202.10.10 10.202.10.11"
  "Begzar|185.55.226.26 185.55.226.25"
  "Pishgaman|5.202.100.100 5.202.100.101"
  "Kargadan|194.59.215.59 91.186.193.186"
)

# ---------------------------------------------------------------------------
#  Verification
# ---------------------------------------------------------------------------
dns_works() {
  # Only real name resolution counts. A TCP/53 probe is NOT used: it succeeds
  # whenever the server is reachable even if the resolver is broken, which
  # would mask a bad configuration and prevent the rollback.
  timeout 6 getent hosts one.one.one.one > /dev/null 2>&1 && return 0
  timeout 6 getent hosts cloudflare.com > /dev/null 2>&1 && return 0
  return 1
}

verify_dns() {
  echo -e "\n${YELLOW}Verifying DNS resolution...${NC}"
  if run_loading "Resolving a test name" dns_works; then
    echo -e "${GREEN}DNS OK: names resolve correctly.${NC}"
    return 0
  fi
  echo -e "${RED}DNS check failed: names did not resolve.${NC}"
  return 1
}

# ---------------------------------------------------------------------------
#  Writing configuration
# ---------------------------------------------------------------------------
# Write the DNS config only. No verification, no rollback, no output.
dns_write_config() {
  local servers=("$@")
  if [ -L /etc/resolv.conf ] && systemctl list-unit-files 2>/dev/null | grep -q '^systemd-resolved\.service'; then
    sudo mkdir -p /etc/systemd/resolved.conf.d
    {
      echo "[Resolve]"
      echo "DNS=${servers[*]}"
      echo "FallbackDNS=1.1.1.1 8.8.8.8"
      echo "DNSStubListener=yes"
    } | sudo tee "$DNS_DROPIN" > /dev/null
    sudo systemctl restart systemd-resolved &> /dev/null
    command -v resolvectl > /dev/null && sudo resolvectl flush-caches &> /dev/null
  else
    sudo chattr -i /etc/resolv.conf &> /dev/null
    {
      for s in "${servers[@]}"; do
        echo "nameserver $s"
      done
      echo "options timeout:2 attempts:2"
    } | sudo tee /etc/resolv.conf > /dev/null
  fi
}

# Apply nameservers with a backup and automatic rollback if DNS breaks.
apply_nameservers() {
  local servers=("$@")

  # Keep a copy of the current state so we can roll back if DNS breaks.
  if [ -f /etc/resolv.conf ] && [ ! -L /etc/resolv.conf ]; then
    sudo cp -a /etc/resolv.conf "$DNS_BACKUP" &> /dev/null
  fi

  if [ -L /etc/resolv.conf ] && systemctl list-unit-files 2>/dev/null | grep -q '^systemd-resolved\.service'; then
    # systemd-resolved owns /etc/resolv.conf. Configure it the supported way
    # and NEVER delete the symlink or lock the file with chattr.
    sudo mkdir -p /etc/systemd/resolved.conf.d
    {
      echo "[Resolve]"
      echo "DNS=${servers[*]}"
      echo "FallbackDNS=1.1.1.1 8.8.8.8"
      echo "DNSStubListener=yes"
    } | sudo tee "$DNS_DROPIN" > /dev/null
    run_loading "Restarting systemd-resolved" sudo systemctl restart systemd-resolved
    command -v resolvectl > /dev/null && sudo resolvectl flush-caches &> /dev/null
    echo -e "${YELLOW}[INFO]: DNS set via systemd-resolved drop-in (resolv.conf untouched).${NC}"
  else
    # Plain file: write it, but never chattr +i.
    sudo chattr -i /etc/resolv.conf &> /dev/null
    {
      for s in "${servers[@]}"; do
        echo "nameserver $s"
      done
      echo "options timeout:2 attempts:2"
    } | sudo tee /etc/resolv.conf > /dev/null
    echo -e "${YELLOW}[INFO]: /etc/resolv.conf written (not locked).${NC}"
  fi

  if systemctl list-unit-files 2>/dev/null | grep -q '^dnsmasq\.service'; then
    run_loading "Restarting dnsmasq" sudo systemctl restart dnsmasq
  fi
  if systemctl list-unit-files 2>/dev/null | grep -q '^nscd\.service'; then
    run_loading "Restarting nscd" sudo systemctl restart nscd
  fi

  # Verify, and roll back automatically if DNS is broken.
  if ! run_loading "Verifying DNS" dns_works "${servers[0]}"; then
    echo -e "${RED}DNS verification failed. Rolling back...${NC}"
    sudo rm -f "$DNS_DROPIN"
    if [ -f "$DNS_BACKUP" ]; then
      sudo chattr -i /etc/resolv.conf &> /dev/null
      sudo cp -a "$DNS_BACKUP" /etc/resolv.conf
    fi
    run_loading "Restoring previous DNS" sudo systemctl restart systemd-resolved
    echo -e "${YELLOW}Rolled back to the previous DNS configuration.${NC}"
    return 1
  fi
  echo -e "${GREEN}DNS verified.${NC}"
}

# ---------------------------------------------------------------------------
#  Auto-select
# ---------------------------------------------------------------------------
# Returns a score in milliseconds (lower is better) or 999999 on failure.
# Timeouts are deliberately short: a dead DNS must fail fast, not stall the UI.
dns_measure() {
  local total=0
  local host start end elapsed

  for host in registry-1.docker.io docker.arvancloud.ir; do
    start=$(date +%s%N)
    if ! timeout 4 getent hosts "$host" > /dev/null 2>&1; then
      echo 999999
      return
    fi
    end=$(date +%s%N)
    elapsed=$(( (end - start) / 1000000 ))
    total=$(( total + elapsed ))
  done

  # Real-world check: can we actually open a TLS connection to the registry?
  start=$(date +%s%N)
  if ! timeout 4 bash -c 'cat < /dev/null > /dev/tcp/registry-1.docker.io/443' 2>/dev/null; then
    echo 999999
    return
  fi
  end=$(date +%s%N)
  total=$(( total + (end - start) / 1000000 ))

  echo "$total"
}

# Apply a candidate DNS and measure it, with a spinner. Prints only the score
# on stdout; the spinner goes to stderr so `score=$(...)` stays clean.
_dns_try_spin() {
  local label="$1"; shift
  local out pid spin='|/-\' idx=0
  out=$(mktemp 2>/dev/null || echo "/tmp/ezrun-dns.$$")
  ( dns_write_config "$@" > /dev/null 2>&1; dns_measure > "$out" 2>/dev/null ) &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    printf "\r %-20s → ${BLUE}[%s]${NC} testing... " "$label" "${spin:idx%4:1}" >&2
    sleep 0.1
    idx=$((idx + 1))
  done
  wait "$pid" 2>/dev/null
  printf "\r\033[K" >&2
  cat "$out" 2>/dev/null
  rm -f "$out" 2>/dev/null
}

# Restore the DNS state saved by dns_auto_select. Safe to call more than once.
dns_auto_restore() {
  sudo rm -f "$DNS_DROPIN"
  if [ -f "${DNS_DROPIN}.test.bak" ]; then
    sudo mv "${DNS_DROPIN}.test.bak" "$DNS_DROPIN" &> /dev/null
  fi
  if [ -f "${DNS_BACKUP}.test" ]; then
    sudo chattr -i /etc/resolv.conf &> /dev/null
    if [ -L /etc/resolv.conf ]; then
      sudo tee /etc/resolv.conf < "${DNS_BACKUP}.test" > /dev/null 2>&1
    else
      sudo cp -a "${DNS_BACKUP}.test" /etc/resolv.conf &> /dev/null
    fi
    sudo rm -f "${DNS_BACKUP}.test" &> /dev/null
  fi
  sudo systemctl restart systemd-resolved &> /dev/null
  command -v resolvectl > /dev/null && sudo resolvectl flush-caches &> /dev/null
}

dns_auto_select() {
  clear
  title_box "🎯 Auto Select Best DNS"

  echo -e "${YELLOW}Each DNS will be applied, tested against Docker registries, then removed.${NC}"
  echo -e "${YELLOW}This takes about a minute. Your current DNS is restored at the end.${NC}"
  echo ""

  # Remember the current state so we can restore it after testing.
  if [ -f "$DNS_DROPIN" ]; then
    sudo cp -a "$DNS_DROPIN" "${DNS_DROPIN}.test.bak" &> /dev/null
  fi
  # Always snapshot the effective resolv.conf content (follows symlinks).
  if [ -r /etc/resolv.conf ]; then
    sudo cp -L /etc/resolv.conf "${DNS_BACKUP}.test" &> /dev/null
  fi

  # If the user interrupts the test, put the previous DNS back immediately.
  trap 'echo ""; echo -e "${YELLOW}Interrupted. Restoring previous DNS...${NC}"; dns_auto_restore; trap - INT TERM; return 130' INT TERM

  local best_name="" best_ips="" best_score=999999
  local entry name ips score

  for entry in "${DNS_CANDIDATES[@]}"; do
    name="${entry%%|*}"
    ips="${entry##*|}"
    # Apply + measure under one spinner: applying restarts systemd-resolved
    # (slow and silent) and a dead DNS can take a few seconds to time out.
    score=$(_dns_try_spin "$name" $ips)
    score=${score:-999999}
    [[ "$score" =~ ^[0-9]+$ ]] || score=999999

    if [ "$score" -ge 999999 ]; then
      printf " %-20s → ${RED}FAILED${NC}\n" "$name"
    else
      printf " %-20s → ${GREEN}%s ms${NC}\n" "$name" "$score"
      if [ "$score" -lt "$best_score" ]; then
        best_score="$score"
        best_name="$name"
        best_ips="$ips"
      fi
    fi
  done

  # Restore whatever the user had before the test.
  dns_auto_restore
  trap - INT TERM

  echo ""
  if [ -z "$best_name" ]; then
    echo -e "${RED}No working DNS found. Your previous configuration was restored.${NC}"
    return 1
  fi

  echo -e "${GREEN}Best result: $best_name ($best_ips) — ${best_score} ms${NC}"
  echo -e "${YELLOW}Previous DNS configuration has been restored for now.${NC}"
  echo ""
  read -r -p "Apply $best_name now? [Y/n]: " ans
  if [[ "$ans" == "n" || "$ans" == "N" ]]; then
    echo -e "${YELLOW}Cancelled. Nothing changed.${NC}"
    return 0
  fi

  apply_nameservers $best_ips
  echo -e "${GREEN}$best_name applied.${NC}"
}

# ---------------------------------------------------------------------------
#  Profile detection / apply by key
# ---------------------------------------------------------------------------
# Detect which known DNS profile is currently active.
# Prints "Name|ip1 ip2" or "Custom|ip1 ip2" or "Unknown|".
dns_current_profile() {
  local line=""

  # Prefer the systemd-resolved drop-in we manage, then the live resolv.conf.
  if [ -f "$DNS_DROPIN" ]; then
    line=$(grep -m1 '^DNS=' "$DNS_DROPIN" 2>/dev/null | cut -d= -f2-)
  fi
  if [ -z "$line" ] && [ -r /etc/resolv.conf ]; then
    line=$(awk '/^nameserver/{printf "%s ", $2}' /etc/resolv.conf 2>/dev/null)
  fi
  if [ -z "$line" ] && command -v resolvectl > /dev/null 2>&1; then
    line=$(resolvectl dns 2>/dev/null | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | tr '\n' ' ')
  fi

  line=$(echo "$line" | tr -s ' ' | sed 's/^ //; s/ $//')
  [ -z "$line" ] && { echo "Unknown|"; return; }

  local entry name entry_ips
  for entry in "${DNS_CANDIDATES[@]}"; do
    name="${entry%%|*}"
    entry_ips="${entry##*|}"
    if [ "$line" = "$entry_ips" ]; then
      echo "$name|$line"
      return
    fi
  done

  echo "Custom|$line"
}

# Apply a DNS profile by its candidate name (e.g. "Shecan").
# Usage: dns_apply_profile "Shecan"
dns_apply_profile() {
  local want="$1" entry name ips
  for entry in "${DNS_CANDIDATES[@]}"; do
    name="${entry%%|*}"
    ips="${entry##*|}"
    if [ "$name" = "$want" ]; then
      apply_nameservers $ips
      echo -e "${GREEN}$name Chosen.${NC}"
      # Show the real upstreams, not the 127.0.0.53 stub that systemd-resolved
      # puts in /etc/resolv.conf.
      echo -e "\n${YELLOW}Active nameservers:${NC} $ips"
      verify_dns
      return 0
    fi
  done
  echo -e "${RED}Unknown DNS profile: $want${NC}"
  return 1
}

unlock_resolv() {
  sudo chattr -i /etc/resolv.conf &> /dev/null
  echo -e "${GREEN}resolv.conf is now unlocked. You can edit it manually.${NC}"
  echo -e "${YELLOW}Note: do NOT lock it again with chattr +i — that can make the server unrecoverable.${NC}"
}
