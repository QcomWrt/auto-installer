# ==============================================================================
# lib/25_post_install.sh
# Preflight akhir dan restart chain layanan inti.
# Langkah install yang memanggil fungsi di bagian ini: 39_preflight, 38_restart_chain
# Fungsi: post_install_preflight, tcp_listener_present, wait_haproxy_local_backends, apply_final_service_restart_chain
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

post_install_preflight() {
  local fw zstat ustat xstat apistat wsstat zport uport range_nft nat_ok extra_nat_ok extra_ports p udpgw7300 udpgw7200
  local udp_socket_dump tcp_socket_dump zlisten ulisten udpgw7200_listen udpgw7300_listen
  local udpgw7200_access udpgw7300_access udpgw_mode sshws_realip_status
  fw="$(fw_backend_kind)"
  zstat="$(systemctl is-active "${ZIVPN_SERVICE_NAME}" 2>/dev/null || true)"
  ustat="$(systemctl is-active "${UDPCUSTOM_SERVICE_NAME}" 2>/dev/null || true)"
  xstat="$(systemctl is-active xray 2>/dev/null || true)"
  apistat="$(systemctl is-active sc-qproject-api 2>/dev/null || true)"
  wsstat="$(systemctl is-active sc-qproject-sshws 2>/dev/null || true)"
  udpgw7300="$(systemctl is-active sc-qproject-udpgw@7300.service 2>/dev/null || true)"
  udpgw7200="$(systemctl is-active sc-qproject-udpgw@7200.service 2>/dev/null || true)"

  zport="$(jq -r '.listen // empty' /etc/zivpn/config.json 2>/dev/null | sed -E 's/^:([0-9]+)$/\1/' | tr -cd '0-9')"
  [[ -z "${zport}" ]] && zport="${ZIVPN_LISTEN_PORT}"
  uport="$(jq -r '.listen // empty' /root/udp/config.json 2>/dev/null | sed -E 's/^:([0-9]+)$/\1/' | tr -cd '0-9')"
  [[ -z "${uport}" ]] && uport="${UDPCUSTOM_LISTEN_PORT}"

  udp_socket_dump="$(ss -H -lunp 2>/dev/null || true)"
  tcp_socket_dump="$(ss -H -lntp 2>/dev/null || true)"
  zlisten="$(printf '%s\n' "${udp_socket_dump}" | awk -v p=":${zport}" '$4 ~ (p "$") && $0 ~ /"zivpn"/ {ok=1} END{print ok?"YES":"NO"}')"
  ulisten="$(printf '%s\n' "${udp_socket_dump}" | awk -v p=":${uport}" '$4 ~ (p "$") && $0 ~ /"udp-custom"/ {ok=1} END{print ok?"YES":"NO"}')"
  udpgw7200_listen="$(printf '%s\n' "${tcp_socket_dump}" | awk '$4 ~ /:7200$/ && $0 ~ /"badvpn-udpgw"/ {ok=1} END{print ok?"YES":"NO"}')"
  udpgw7300_listen="$(printf '%s\n' "${tcp_socket_dump}" | awk '$4 ~ /:7300$/ && $0 ~ /"badvpn-udpgw"/ {ok=1} END{print ok?"YES":"NO"}')"
  udpgw7200_access="NO"
  udpgw7300_access="NO"
  timeout 3 bash -c 'exec 3<>/dev/tcp/127.0.0.1/7200' >/dev/null 2>&1 && udpgw7200_access="YES"
  timeout 3 bash -c 'exec 3<>/dev/tcp/127.0.0.1/7300' >/dev/null 2>&1 && udpgw7300_access="YES"
  udpgw_mode="multi"
  if flag_enabled "${SSHWS_UDPGW_SINGLE_PROCESS:-1}" \
    && command -v iptables >/dev/null 2>&1 \
    && iptables -w 10 -t nat -C OUTPUT -p tcp -d 127.0.0.1/32 -j SCQPROJECT_UDPGW >/dev/null 2>&1; then
    if [[ "${udpgw7200}" == "active" ]]; then
      udpgw_mode="single-draining"
    else
      udpgw_mode="single"
    fi
  fi

  nat_ok="n/a"
  if [[ -n "${ZIVPN_DNAT_RANGE}" ]]; then
    case "${fw}" in
      iptables)
        if iptables -t nat -S PREROUTING 2>/dev/null | grep -F -- "--dport ${ZIVPN_DNAT_RANGE}" | grep -F -- "--to-destination :${zport}" >/dev/null 2>&1; then
          nat_ok="yes"
        else
          nat_ok="no"
        fi
        ;;
      nft)
        range_nft="${ZIVPN_DNAT_RANGE/:/-}"
        if nft list chain ip nat prerouting 2>/dev/null | grep -F -- "udp dport ${range_nft}" | grep -F -- "dnat to :${zport}" >/dev/null 2>&1; then
          nat_ok="yes"
        else
          nat_ok="no"
        fi
        ;;
      *)
        nat_ok="no-fw"
        ;;
    esac
  fi

  extra_nat_ok=""
  extra_ports="$(echo "${ZIVPN_EXTRA_UDP_PORTS:-}" | tr ',' ' ')"
  for p in ${extra_ports}; do
    p="$(echo "${p}" | tr -cd '0-9')"
    [[ -z "${p}" || "${p}" -lt 1 || "${p}" -gt 65535 || "${p}" == "${zport}" ]] && continue
    case "${fw}" in
      iptables)
        if iptables -t nat -S PREROUTING 2>/dev/null | grep -F -- "--dport ${p}" | grep -F -- "--to-destination :${zport}" >/dev/null 2>&1; then
          extra_nat_ok="${extra_nat_ok}${extra_nat_ok:+ }${p}=yes"
        else
          extra_nat_ok="${extra_nat_ok}${extra_nat_ok:+ }${p}=no"
        fi
        ;;
      nft)
        if nft list chain ip nat prerouting 2>/dev/null | grep -F -- "udp dport ${p}" | grep -F -- "dnat to :${zport}" >/dev/null 2>&1; then
          extra_nat_ok="${extra_nat_ok}${extra_nat_ok:+ }${p}=yes"
        else
          extra_nat_ok="${extra_nat_ok}${extra_nat_ok:+ }${p}=no"
        fi
        ;;
      *)
        extra_nat_ok="${extra_nat_ok}${extra_nat_ok:+ }${p}=no-fw"
        ;;
    esac
  done
  [[ -z "${extra_nat_ok}" ]] && extra_nat_ok="none"
  sshws_realip_status="NO"
  if grep -qE 'server[[:space:]]+nginx_local[[:space:]]+127\.0\.0\.1:8083.*send-proxy' /etc/haproxy/haproxy.cfg 2>/dev/null &&
     grep -qE 'server[[:space:]]+sshws_local[[:space:]]+127\.0\.0\.1:2082.*send-proxy' /etc/haproxy/haproxy.cfg 2>/dev/null &&
     grep -q 'sc-qproject-trusted-realip-v2' /etc/nginx/sites-available/sc-qproject.conf 2>/dev/null &&
     grep -q 'X-SC-SSHWS-IP' /etc/nginx/sites-available/sc-qproject.conf 2>/dev/null; then
    sshws_realip_status="READY"
  fi

  cat <<EOF

=== PREFLIGHT CHECK ===
- firewall backend : ${fw}
- xray/api/sshws   : ${xstat}/${apistat}/${wsstat}
- sshws real-ip    : ${sshws_realip_status}
- zivpn/udphc      : ${zstat}/${ustat}
- udpgw 7200/7300 : ${udpgw7200}/${udpgw7300}
- udpgw mode       : ${udpgw_mode}
- zivpn listen     : ${zport} (${zlisten})
- udphc listen     : ${uport} (${ulisten})
- udpgw listen     : 7200=${udpgw7200_listen} 7300=${udpgw7300_listen}
- udpgw access     : 7200=${udpgw7200_access} 7300=${udpgw7300_access}
- network compat  : ${NETWORK_COMPAT_ENABLE} (MSS $(network_effective_tcp_mss), Xray ${XRAY_OUTBOUND_DOMAIN_STRATEGY})
- zivpn cert/key   : $( [[ -s /etc/zivpn/zivpn.crt && -s /etc/zivpn/zivpn.key ]] && echo OK || echo MISSING )
- dnat ${ZIVPN_DNAT_RANGE:-none}->${zport} : ${nat_ok}
- extra udp ${ZIVPN_EXTRA_UDP_PORTS:-none}->${zport} : ${extra_nat_ok}
=======================
EOF
}

tcp_listener_present() {
  local port="${1:-}"
  [[ "${port}" =~ ^[0-9]+$ && "${port}" -ge 1 && "${port}" -le 65535 ]] || return 1
  ss -H -lnt 2>/dev/null | awk -v want="${port}" '
    {
      local_addr=$4;
      sub(/^.*:/, "", local_addr);
      if (local_addr == want) found=1;
    }
    END { exit(found ? 0 : 1) }
  '
}

wait_haproxy_local_backends() {
  local timeout_seconds="${1:-30}" deadline port all_ready
  local backend_ports=()
  [[ "${timeout_seconds}" =~ ^[0-9]+$ ]] || timeout_seconds="30"
  if [[ -f /etc/haproxy/haproxy.cfg ]]; then
    mapfile -t backend_ports < <(awk '
      $1 == "server" && ($2 == "nginx_local" || $2 == "nginx_grpc" || $2 == "sshws_local") {
        count=split($3, address, ":");
        port=address[count];
        if (port ~ /^[0-9]+$/ && !seen[port]++) print port;
      }
    ' /etc/haproxy/haproxy.cfg)
  fi
  [[ "${#backend_ports[@]}" -gt 0 ]] || {
    log "Backend lokal HAProxy tidak ditemukan di konfigurasi."
    return 1
  }

  deadline=$((SECONDS + timeout_seconds))
  while (( SECONDS < deadline )); do
    all_ready="1"
    for port in "${backend_ports[@]}"; do
      if ! tcp_listener_present "${port}"; then
        all_ready="0"
        break
      fi
    done
    [[ "${all_ready}" == "1" ]] && return 0
    sleep 1
  done
  log "Backend lokal HAProxy belum siap pada port: ${backend_ports[*]}"
  return 1
}

apply_final_service_restart_chain() {
  local unit backend_ready="0"
  echo "Menerapkan restart berurutan layanan inti..."
  systemctl restart sc-qproject-api >/dev/null 2>&1 || true
  sleep 2
  systemctl restart "${ZIVPN_SERVICE_NAME}" >/dev/null 2>&1 || true
  systemctl stop haproxy >/dev/null 2>&1 || true
  for unit in sc-qproject-sshws sc-qproject-xray-payload-shim xray nginx; do
    if ! systemctl restart "${unit}" >/dev/null 2>&1; then
      log "Gagal restart layanan inti: ${unit}"
      systemctl start haproxy >/dev/null 2>&1 || true
      return 1
    fi
  done
  if wait_haproxy_local_backends 30; then
    backend_ready="1"
  fi
  systemctl start haproxy >/dev/null 2>&1 || return 1
  [[ "${backend_ready}" == "1" ]] || return 1
}
