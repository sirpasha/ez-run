#!/usr/bin/env bash
# =============================================================================
#  lib/ipv6.sh — IPv6 enable/disable via sysctl + connectivity test
#
#  Safety first: disabling IPv6 while connected over IPv6, or when sshd only
#  listens on IPv6, would lock you out. Both cases are refused.
# =============================================================================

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

ipv6_cancel_rollback() {
  sudo systemctl stop ezrun-ipv6-rollback.timer &> /dev/null
  sudo systemctl reset-failed ezrun-ipv6-rollback.timer &> /dev/null
  sudo systemctl reset-failed ezrun-ipv6-rollback.service &> /dev/null
}

ipv6_set() {
  local state="$1"   # disable | enable
  local value
  if [ "$state" = "disable" ]; then
    value=1
  else
    value=0
  fi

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

  local conf="/etc/sysctl.conf"
  sudo cp "$conf" "${conf}.bak" &> /dev/null

  # Remove any previous lines we manage, then append the new value.
  # NOTE: loopback (lo) is intentionally left alone so local services
  # that bind to ::1 keep working.
  sudo sed -i '/^net\.ipv6\.conf\.all\.disable_ipv6/d; /^net\.ipv6\.conf\.default\.disable_ipv6/d; /^net\.ipv6\.conf\.lo\.disable_ipv6/d' "$conf"
  {
    echo "net.ipv6.conf.all.disable_ipv6 = $value"
    echo "net.ipv6.conf.default.disable_ipv6 = $value"
  } | sudo tee -a "$conf" > /dev/null

  # Apply immediately without reboot.
  run_loading "Applying IPv6 setting" sudo sysctl -w net.ipv6.conf.all.disable_ipv6=$value
  sudo sysctl -w net.ipv6.conf.default.disable_ipv6=$value > /dev/null

  if [ "$state" = "disable" ]; then
    echo -e "${GREEN}IPv6 disabled in $conf and applied.${NC}"
  else
    echo -e "${GREEN}IPv6 enabled in $conf and applied.${NC}"
  fi
  echo -e "${YELLOW}Current status:${NC} $(ipv6_status)"

  # Safety net: make sure IPv4 still works, otherwise roll back.
  if ! timeout 5 ping -4 -c 1 -W 2 1.1.1.1 > /dev/null 2>&1; then
    echo -e "${RED}IPv4 connectivity check failed after the change. Rolling back...${NC}"
    sudo sysctl -w net.ipv6.conf.all.disable_ipv6=0 > /dev/null
    sudo sysctl -w net.ipv6.conf.default.disable_ipv6=0 > /dev/null
    sudo sed -i '/^net\.ipv6\.conf\.all\.disable_ipv6/d; /^net\.ipv6\.conf\.default\.disable_ipv6/d' "$conf"
    echo -e "${YELLOW}Rolled back. IPv6 is enabled again.${NC}"
    return 1
  fi
  echo -e "${GREEN}IPv4 connectivity OK.${NC}"

  if [ "$state" = "disable" ]; then
    # Dead-man switch: if this session dies (or you lose SSH), IPv6 is
    # restored automatically after 3 minutes.
    if command -v systemd-run > /dev/null 2>&1; then
      sudo systemd-run --on-active=180 --unit=ezrun-ipv6-rollback \
        /bin/sh -c 'sysctl -w net.ipv6.conf.all.disable_ipv6=0; sysctl -w net.ipv6.conf.default.disable_ipv6=0; sed -i "/disable_ipv6/d" /etc/sysctl.conf' &> /dev/null
      echo -e "${YELLOW}Safety: IPv6 will be re-enabled automatically in 3 minutes unless you confirm.${NC}"
      read -r -p "Press Enter to KEEP IPv6 disabled (cancels the auto-rollback)... " _
      ipv6_cancel_rollback
      echo -e "${GREEN}Auto-rollback cancelled. IPv6 stays disabled.${NC}"
    fi
  else
    ipv6_cancel_rollback
  fi
}
