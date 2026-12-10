#!/usr/bin/env bash
# =============================================================================
#  lib/ipv6.sh — IPv6 enable/disable via sysctl + connectivity test
#
#  Safety first: disabling IPv6 while connected over IPv6, or when sshd only
#  listens on IPv6, would lock you out. Both cases are refused.
#
#  The setting is written to a drop-in file (/etc/sysctl.d/zz-ezrun-ipv6.conf)
#  instead of appending to /etc/sysctl.conf. The "zz-" prefix makes it sort
#  AFTER every other drop-in (cloud-init, 99-*, …), so our value is the one
#  that actually wins on `sysctl --system`. The value is also applied directly
#  with `sysctl -w` so it takes effect immediately, without a network restart.
#
#  There is NO post-change check and NO automatic rollback: the setting is
#  written and applied, and that is all. A leftover rollback timer from an
#  older version is still cleared on every run so it can never re-enable IPv6
#  behind the user's back.
# =============================================================================

IPV6_SYSCTL_FILE="${IPV6_SYSCTL_FILE:-/etc/sysctl.d/zz-ezrun-ipv6.conf}"
IPV6_LEGACY_FILE="/etc/sysctl.d/99-ezrun-ipv6.conf"

ipv6_status() {
  local val
  val=$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null)
  if [ "$val" = "1" ]; then
    echo -e "${RED}Disabled${NC}"
  elif [ "$val" = "0" ]; then
    echo -e "${GREEN}Enabled${NC}"
  else
    echo -e "${YELLOW}Unknown${NC}"
  fi
}

ipv6_ping_test() {
  local state
  state=$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null)
  if [ "$state" = "1" ]; then
    echo -e "\n${YELLOW}IPv6 is disabled, skipping connectivity test.${NC}"
    return 0
  fi

  echo -e "\n${YELLOW}Running IPv6 connectivity tests...${NC}"

  # Prefer 'ping -6'; fall back to 'ping6' if the old binary exists.
  local pingcmd=""
  if command -v ping > /dev/null 2>&1; then
    pingcmd="ping -6"
  elif command -v ping6 > /dev/null 2>&1; then
    pingcmd="ping6"
  else
    echo -e "${RED}ping is not available. Install iputils-ping.${NC}"
    return 1
  fi

  local targets=("2606:4700:4700::1111" "2001:4860:4860::8888")
  local ok=0 t
  for t in "${targets[@]}"; do
    printf " %-24s → " "$t"
    # 'timeout' guarantees we never hang, even if DNS/route stalls.
    if timeout 6 $pingcmd -c 2 -W 2 "$t" > /dev/null 2>&1; then
      echo -e "${GREEN}OK${NC}"
      ((ok++))
    else
      echo -e "${RED}FAILED${NC}"
    fi
  done

  # Hostname test is done last and with a hard timeout, since DNS may hang.
  printf " %-24s → " "ipv6.google.com"
  if timeout 8 $pingcmd -c 2 -W 2 "ipv6.google.com" > /dev/null 2>&1; then
    echo -e "${GREEN}OK${NC}"
    ((ok++))
  else
    echo -e "${RED}FAILED${NC}"
  fi

  echo ""
  if [ "$ok" -eq 0 ]; then
    echo -e "${RED}No IPv6 connectivity detected.${NC}"
  else
    echo -e "${GREEN}$ok/3 IPv6 targets reachable.${NC}"
  fi
}

ipv6_ssh_is_v6() {
  # $SSH_CONNECTION = "client_ip client_port server_ip server_port"
  local server_ip
  server_ip=$(echo "${SSH_CONNECTION:-}" | awk '{print $3}')
  [[ "$server_ip" == *:* ]]
}

ipv6_sshd_v6_only() {
  # True when sshd listens on IPv6 but NOT on IPv4. Disabling IPv6 in that
  # state locks you out of the server completely.
  local v4 v6
  v4=$(ss -tlnH 2>/dev/null | awk '{print $4}' | grep -cE '^(0\.0\.0\.0|\*|127\.0\.0\.1):22$')
  v6=$(ss -tlnH 2>/dev/null | awk '{print $4}' | grep -cE '^\[::\]:22$')
  [ "$v6" -gt 0 ] && [ "$v4" -eq 0 ]
}

# True when the server has at least one global IPv4 address.
ipv6_has_ipv4() {
  ip -4 addr show scope global 2>/dev/null | grep -q 'inet '
}

# Remove any pending auto-rollback timer/service. This is called at the start
# of every change so a timer armed in a previous attempt can never fire later
# and silently re-enable IPv6 (that is what looked like a spontaneous rollback).
ipv6_cancel_rollback() {
  sudo systemctl stop ezrun-ipv6-rollback.timer &> /dev/null
  sudo systemctl reset-failed ezrun-ipv6-rollback.timer &> /dev/null
  sudo systemctl reset-failed ezrun-ipv6-rollback.service &> /dev/null
  sudo rm -f /etc/systemd/system/ezrun-ipv6-rollback.timer \
             /etc/systemd/system/ezrun-ipv6-rollback.service 2>/dev/null
  sudo systemctl daemon-reload &> /dev/null
}

# (No network reload and no IPv4 health check: the setting is applied directly
#  and never rolled back. See ipv6_set below.)

# Write the persistent drop-in and apply it. Loopback IPv6 is kept enabled so
# local services that bind to ::1 keep working.
ipv6_write_sysctl() {
  local value="$1" label
  [ "$value" = "1" ] && label="disabled" || label="enabled"

  sudo mkdir -p "$(dirname "$IPV6_SYSCTL_FILE")" 2>/dev/null
  sudo tee "$IPV6_SYSCTL_FILE" > /dev/null <<EOF
# Managed by ez-run — IPv6 $label
net.ipv6.conf.all.disable_ipv6 = $value
net.ipv6.conf.default.disable_ipv6 = $value
net.ipv6.conf.lo.disable_ipv6 = 0
EOF

  # Drop the old drop-in name and any legacy lines in /etc/sysctl.conf.
  sudo rm -f "$IPV6_LEGACY_FILE" 2>/dev/null
  sudo sed -i \
    '/^net\.ipv6\.conf\.all\.disable_ipv6/d; /^net\.ipv6\.conf\.default\.disable_ipv6/d; /^net\.ipv6\.conf\.lo\.disable_ipv6/d' \
    /etc/sysctl.conf 2>/dev/null

  # Apply immediately. `sysctl -w` is used in addition to `--system` because
  # some images (cloud-init) re-apply their own value during `--system`; we
  # re-assert ours afterwards so the live value always matches the file.
  sudo sysctl -w "net.ipv6.conf.all.disable_ipv6=$value" > /dev/null 2>&1
  sudo sysctl -w "net.ipv6.conf.default.disable_ipv6=$value" > /dev/null 2>&1
  sudo sysctl -w "net.ipv6.conf.lo.disable_ipv6=0" > /dev/null 2>&1
  sudo sysctl --system > /dev/null 2>&1 || true
  sudo sysctl -w "net.ipv6.conf.all.disable_ipv6=$value" > /dev/null 2>&1
  sudo sysctl -w "net.ipv6.conf.default.disable_ipv6=$value" > /dev/null 2>&1
}

ipv6_set() {
  local state="$1"   # disable | enable
  local value
  if [ "$state" = "disable" ]; then
    value=1
  else
    value=0
  fi

  # Clear any timer left over from an older version before doing anything.
  ipv6_cancel_rollback

  # Safety pre-checks (only when disabling): never lock yourself out.
  if [ "$state" = "disable" ] && ipv6_ssh_is_v6; then
    echo -e "${RED}You are connected to this server over IPv6.${NC}"
    echo -e "${RED}Disabling IPv6 now would drop your SSH session.${NC}"
    echo -e "${YELLOW}Connect over IPv4 first, then run this again.${NC}"
    return 1
  fi

  if [ "$state" = "disable" ] && ipv6_sshd_v6_only; then
    echo -e "${RED}sshd is listening on IPv6 only.${NC}"
    echo -e "${RED}Disabling IPv6 would lock you out of this server.${NC}"
    echo -e "${YELLOW}Fix /etc/ssh/sshd_config first: set 'ListenAddress 0.0.0.0' and 'AddressFamily any', then restart ssh.${NC}"
    return 1
  fi

  if [ "$state" = "disable" ] && ! ipv6_has_ipv4; then
    echo -e "${RED}This server has no global IPv4 address.${NC}"
    echo -e "${RED}Disabling IPv6 would make it unreachable.${NC}"
    return 1
  fi

  sudo cp /etc/sysctl.conf /etc/sysctl.conf.bak &> /dev/null

  # Apply the sysctl values only. No network restart, no post-change check and
  # no rollback: the setting is written and applied, and that is all.
  run_loading "Applying IPv6 setting" ipv6_write_sysctl "$value"
  sleep 1

  if [ "$state" = "disable" ]; then
    echo -e "${GREEN}IPv6 disabled in $IPV6_SYSCTL_FILE and applied.${NC}"
  else
    echo -e "${GREEN}IPv6 enabled in $IPV6_SYSCTL_FILE and applied.${NC}"
  fi
  echo -e "${YELLOW}Current status:${NC} $(ipv6_status)"
}
