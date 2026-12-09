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
#  Why it used to "roll back" on its own:
#    * a leftover ezrun-ipv6-rollback.timer from an earlier attempt fired three
#      minutes later and re-enabled IPv6;
#    * the IPv4 health check used the internet, so a blocked ICMP/TCP made the
#      code think IPv4 was dead and it rolled back a perfectly good change.
#  Both are fixed: stale timers are cleared on every run, and the IPv4 check is
#  purely local (default route + global IPv4 address).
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

# Reload the network stack. This is a RECOVERY step only: restarting networkd
# briefly drops the IPv4 address, so it must never run on the happy path.
ipv6_reload_network() {
  if systemctl is-active --quiet systemd-networkd 2>/dev/null; then
    sudo systemctl restart systemd-networkd
  elif command -v netplan > /dev/null 2>&1; then
    sudo netplan apply
  elif systemctl is-active --quiet NetworkManager 2>/dev/null; then
    sudo systemctl restart NetworkManager
  fi
}

# Local-only IPv4 health check. It deliberately does NOT touch the internet:
# many providers block ICMP and some block outbound TCP, and a failed probe
# there used to trigger a false rollback. A default route plus a global IPv4
# address is proof enough that IPv4 is still up.
ipv6_ipv4_ok() {
  ip -4 route show default 2>/dev/null | grep -q . || return 1
  ip -4 addr show scope global 2>/dev/null | grep -q 'inet ' || return 1
  return 0
}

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
  local value ans
  if [ "$state" = "disable" ]; then
    value=1
  else
    value=0
  fi

  # Clear any timer left over from a previous attempt before doing anything.
  ipv6_cancel_rollback

  # Disabling IPv6 while connected over IPv6 kills the SSH session instantly.
  if [ "$state" = "disable" ] && ipv6_ssh_is_v6; then
    echo -e "${RED}You are connected to this server over IPv6.${NC}"
    echo -e "${RED}Disabling IPv6 now would drop your SSH session.${NC}"
    echo -e "${YELLOW}Connect over IPv4 first, then run this again.${NC}"
    return 1
  fi

  # If sshd only listens on IPv6, disabling IPv6 makes the server unreachable.
  if [ "$state" = "disable" ] && ipv6_sshd_v6_only; then
    echo -e "${RED}sshd is listening on IPv6 only.${NC}"
    echo -e "${RED}Disabling IPv6 would lock you out of this server.${NC}"
    echo -e "${YELLOW}Fix /etc/ssh/sshd_config first: set 'ListenAddress 0.0.0.0' and 'AddressFamily any', then restart ssh.${NC}"
    return 1
  fi

  # An IPv6-only server has no IPv4 to fall back to.
  if [ "$state" = "disable" ] && ! ipv6_has_ipv4; then
    echo -e "${RED}This server has no global IPv4 address.${NC}"
    echo -e "${RED}Disabling IPv6 would make it unreachable.${NC}"
    return 1
  fi

  sudo cp /etc/sysctl.conf /etc/sysctl.conf.bak &> /dev/null

  # Apply the sysctl values only. No network restart here: restarting
  # systemd-networkd is what used to drop the IPv4 address and kill the box.
  run_loading "Applying IPv6 setting" ipv6_write_sysctl "$value"
  sleep 1

  if [ "$state" = "disable" ]; then
    echo -e "${GREEN}IPv6 disabled in $IPV6_SYSCTL_FILE and applied.${NC}"
  else
    echo -e "${GREEN}IPv6 enabled in $IPV6_SYSCTL_FILE and applied.${NC}"
  fi
  echo -e "${YELLOW}Current status:${NC} $(ipv6_status)"

  # Safety net: if IPv4 is gone, restore IPv6 and reload the network stack.
  # The check is local-only, so a blocked internet probe cannot trigger it.
  if ! ipv6_ipv4_ok; then
    echo -e "${RED}IPv4 connectivity check failed after the change. Rolling back...${NC}"
    ipv6_write_sysctl 0
    ipv6_reload_network
    sleep 2
    echo -e "${YELLOW}Rolled back. IPv6 is enabled again.${NC}"
    return 1
  fi
  echo -e "${GREEN}IPv4 connectivity OK.${NC}"

  if [ "$state" = "disable" ]; then
    # Optional dead-man switch. It is NOT armed automatically, because an
    # automatic timer is what made the setting look like it "rolled back".
    echo ""
    echo -e "${YELLOW}Optional safety: re-enable IPv6 automatically after 3 minutes${NC}"
    echo -e "${YELLOW}in case you lose SSH. Only useful if you are unsure.${NC}"
    read -r -p "Arm the 3-minute auto-rollback? [y/N]: " ans || ans=""
    if [[ "$ans" = "y" || "$ans" = "Y" ]] && command -v systemd-run > /dev/null 2>&1; then
      sudo systemd-run --on-active=180 --unit=ezrun-ipv6-rollback \
        /bin/sh -c "sysctl -w net.ipv6.conf.all.disable_ipv6=0; sysctl -w net.ipv6.conf.default.disable_ipv6=0; rm -f '$IPV6_SYSCTL_FILE'; systemctl restart systemd-networkd 2>/dev/null || true" &> /dev/null
      echo -e "${YELLOW}Armed. IPv6 will be re-enabled in 3 minutes unless you confirm.${NC}"
      read -r -p "Press Enter to KEEP IPv6 disabled (cancels the auto-rollback)... " _ || true
      ipv6_cancel_rollback
      echo -e "${GREEN}Auto-rollback cancelled. IPv6 stays disabled.${NC}"
    else
      echo -e "${GREEN}IPv6 stays disabled. No auto-rollback armed.${NC}"
    fi
  else
    ipv6_cancel_rollback
  fi
}
