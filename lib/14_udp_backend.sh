# ==============================================================================
# lib/14_udp_backend.sh
# Firewall/NAT UDP, guard SSHWS, dan backend UDP (ZIVPN/UDP Custom).
# Langkah install yang memanggil fungsi di bagian ini: 36_sshws_guard, 16_zivpn_nat, 17_udpcustom_service, 18_udpcustom_nat, 20_udp_backend
# Fungsi: fw_backend_kind, fw_allow_udp_input, fw_add_udp_dnat_range, fw_delete_udp_dnat_range, udpcustom_port_range_rule, setup_zivpn_extra_udp_ports, cleanup_zivpn_extra_udp_ports_to_port, fw_persist_rules, apply_sshws_loop_guard_rules, clear_sshws_loop_guard_rules, ensure_sshws_firewall_allow_rules, setup_zivpn_udp_nat_rules, setup_udpcustom_service_if_possible, setup_udpcustom_udp_nat_rules, udp_backend_active_state, wait_udp_backend_quiescent, stop_disable_udp_backend, setup_udp_firewall_guard, write_udp_backend_exclusive_dropins, enforce_single_udp_backend
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

fw_backend_kind() {
  if command -v iptables >/dev/null 2>&1; then
    echo "iptables"
    return 0
  fi
  if command -v nft >/dev/null 2>&1; then
    echo "nft"
    return 0
  fi
  echo "none"
}

fw_allow_udp_input() {
  local port="$1" fw
  fw="$(fw_backend_kind)"
  case "${fw}" in
    iptables)
      iptables -w 10 -C INPUT -p udp --dport "${port}" -j ACCEPT >/dev/null 2>&1 || \
        iptables -w 10 -I INPUT -p udp --dport "${port}" -j ACCEPT
      ;;
    nft)
      if nft list chain inet filter input >/dev/null 2>&1; then
        nft list chain inet filter input | grep -F -- "udp dport ${port} accept" >/dev/null 2>&1 || \
          nft add rule inet filter input udp dport "${port}" accept
      elif nft list chain ip filter input >/dev/null 2>&1; then
        nft list chain ip filter input | grep -F -- "udp dport ${port} accept" >/dev/null 2>&1 || \
          nft add rule ip filter input udp dport "${port}" accept
      else
        log "Chain filter input tidak ditemukan di nftables. Rule allow UDP ${port} dilewati."
      fi
      ;;
  esac
}

fw_add_udp_dnat_range() {
  local range="$1" to_port="$2" fw
  fw="$(fw_backend_kind)"
  case "${fw}" in
    iptables)
      iptables -w 10 -t nat -C PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}" >/dev/null 2>&1 || \
        iptables -w 10 -t nat -I PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}"
      ;;
    nft)
      nft add table ip nat >/dev/null 2>&1 || true
      nft 'add chain ip nat prerouting { type nat hook prerouting priority dstnat; }' >/dev/null 2>&1 || true
      nft list chain ip nat prerouting 2>/dev/null | grep -F -- "udp dport ${range} dnat to :${to_port}" >/dev/null 2>&1 || \
        nft add rule ip nat prerouting udp dport "${range}" dnat to ":${to_port}"
      ;;
  esac
}

fw_delete_udp_dnat_range() {
  local range="$1" to_port="$2" fw range_nft handle
  fw="$(fw_backend_kind)"
  case "${fw}" in
    iptables)
      while iptables -w 10 -t nat -C PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}" >/dev/null 2>&1; do
        iptables -w 10 -t nat -D PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}" >/dev/null 2>&1 || break
      done
      ;;
    nft)
      range_nft="${range/:/-}"
      while IFS= read -r handle; do
        [[ -z "${handle}" ]] && continue
        nft delete rule ip nat prerouting handle "${handle}" >/dev/null 2>&1 || true
      done < <(
        nft -a list chain ip nat prerouting 2>/dev/null | \
          awk -v sig="udp dport ${range_nft} dnat to :${to_port}" '$0 ~ sig {for (i=1;i<=NF;i++) if ($i=="handle") print $(i+1)}'
      )
      ;;
  esac
}

udpcustom_port_range_rule() {
  local action="${1:-}" port="${2:-}" line
  local binary_rule='^-A PREROUTING -i [^ ]+ -p udp -m udp --dport 1:65535 -j DNAT --to-destination [0-9.]*:[0-9]+$'
  local -a rule
  command -v iptables >/dev/null 2>&1 || return 0
  [[ "${action}" == "add" && "${port}" =~ ^[0-9]+$ ]] || port=""
  while IFS= read -r line; do
    line="${line//\"/}"
    if [[ "${line} " == *" sc-udpcustom-range "* ]]; then
      [[ -n "${port}" && "${line} " == *" --to-destination :${port} "* ]] && continue
    elif [[ "${action}" != "del" || ! "${line}" =~ ${binary_rule} ]]; then
      continue
    fi
    # shellcheck disable=SC2086
    iptables -w 10 -t nat -D ${line#-A } >/dev/null 2>&1 || true
  done < <(iptables -w 10 -t nat -S PREROUTING 2>/dev/null | grep -F -e 'sc-udpcustom-range' -e '--dport 1:65535 -j DNAT' || true)
  [[ -n "${port}" ]] || return 0
  rule=(-p udp -m udp --dport 1:65535 -m addrtype --dst-type LOCAL -m comment --comment sc-udpcustom-range -j DNAT --to-destination ":${port}")
  iptables -w 10 -t nat -C PREROUTING "${rule[@]}" >/dev/null 2>&1 || \
    iptables -w 10 -t nat -A PREROUTING "${rule[@]}" >/dev/null 2>&1 || true
}

setup_zivpn_extra_udp_ports() {
  local listen_port="$1" ports p
  ports="$(echo "${ZIVPN_EXTRA_UDP_PORTS:-}" | tr ',' ' ')"
  for p in ${ports}; do
    p="$(echo "${p}" | tr -cd '0-9')"
    [[ -z "${p}" || "${p}" -lt 1 || "${p}" -gt 65535 ]] && continue
    fw_allow_udp_input "${p}"
    [[ "${p}" == "${listen_port}" ]] && continue
    fw_add_udp_dnat_range "${p}" "${listen_port}"
  done
}

cleanup_zivpn_extra_udp_ports_to_port() {
  local to_port="$1" ports p
  ports="$(echo "${ZIVPN_EXTRA_UDP_PORTS:-}" | tr ',' ' ')"
  for p in ${ports}; do
    p="$(echo "${p}" | tr -cd '0-9')"
    [[ -z "${p}" || "${p}" -lt 1 || "${p}" -gt 65535 ]] && continue
    [[ "${p}" == "${to_port}" ]] && continue
    fw_delete_udp_dnat_range "${p}" "${to_port}"
  done
}

fw_persist_rules() {
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
    systemctl enable netfilter-persistent >/dev/null 2>&1 || true
    return 0
  fi
  if command -v nft >/dev/null 2>&1 && systemctl is-enabled --quiet nftables 2>/dev/null; then
    nft list ruleset >/etc/nftables.conf 2>/dev/null || true
  fi
  return 0
}

apply_sshws_loop_guard_rules() {
  local enabled ports rate burst connlimit
  enabled="$(echo "${SSHWS_LOOP_GUARD_ENABLE:-1}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${enabled}" in
    1|true|yes|on) ;;
    *)
      clear_sshws_loop_guard_rules
      fw_persist_rules
      log "SSHWS loop guard nonaktif (SSHWS_LOOP_GUARD_ENABLE=${SSHWS_LOOP_GUARD_ENABLE:-0}), rule burst dibersihkan."
      return 0
      ;;
  esac

  if ! command -v iptables >/dev/null 2>&1; then
    log "iptables tidak tersedia, skip SSHWS loop guard."
    return 0
  fi

  ports="$(echo "${SSHWS_LOOP_GUARD_PORTS:-109,143}" | tr -cd '0-9,')"
  [[ -z "${ports}" ]] && ports="109,143"

  rate="$(echo "${SSHWS_LOOP_GUARD_NEW_ABOVE:-80/second}" | tr -d '[:space:]')"
  if ! [[ "${rate}" =~ ^[0-9]+/(second|minute|hour|day)$ ]]; then
    rate="80/second"
  fi

  burst="$(echo "${SSHWS_LOOP_GUARD_BURST:-200}" | tr -cd '0-9')"
  [[ -z "${burst}" || "${burst}" -lt 1 ]] && burst="200"

  connlimit="$(echo "${SSHWS_LOOP_GUARD_CONNLIMIT_ABOVE:-200}" | tr -cd '0-9')"
  [[ -z "${connlimit}" || "${connlimit}" -lt 1 ]] && connlimit="200"

  # Cleanup legacy aggressive guards that included 80/443 and caused HC/CDN
  # reconnect storms to be rejected before nginx/ssh-ws could handle them.
  while iptables -w 10 -D INPUT -p tcp -m multiport --dports 80,443,109,143 -m conntrack --ctstate NEW \
    -m hashlimit --hashlimit-name sc_sshws_new --hashlimit-above 8/second --hashlimit-burst 16 \
    --hashlimit-mode srcip --hashlimit-srcmask 32 -j DROP >/dev/null 2>&1; do :; done
  while iptables -w 10 -D INPUT -p tcp -m multiport --dports 80,443,109,143 \
    -m connlimit --connlimit-above 12 --connlimit-mask 32 -j REJECT --reject-with tcp-reset >/dev/null 2>&1; do :; done

  # Bypass aman agar trafik valid tidak ikut ke-drop oleh guard.
  iptables -w 10 -C INPUT -i lo -j ACCEPT >/dev/null 2>&1 || iptables -w 10 -I INPUT -i lo -j ACCEPT
  iptables -w 10 -C INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT >/dev/null 2>&1 || \
    iptables -w 10 -I INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
  iptables -w 10 -C INPUT -p tcp -m multiport --dports 80,443,109,143 -j ACCEPT >/dev/null 2>&1 || \
    iptables -w 10 -I INPUT -p tcp -m multiport --dports 80,443,109,143 -j ACCEPT

  # Rule 1: drop NEW connection spikes per source IP.
  if ! iptables -w 10 -C INPUT -p tcp -m multiport --dports "${ports}" -m conntrack --ctstate NEW \
    -m hashlimit --hashlimit-name sc_sshws_new --hashlimit-above "${rate}" --hashlimit-burst "${burst}" \
    --hashlimit-mode srcip --hashlimit-srcmask 32 -j DROP >/dev/null 2>&1; then
    iptables -w 10 -I INPUT -p tcp -m multiport --dports "${ports}" -m conntrack --ctstate NEW \
      -m hashlimit --hashlimit-name sc_sshws_new --hashlimit-above "${rate}" --hashlimit-burst "${burst}" \
      --hashlimit-mode srcip --hashlimit-srcmask 32 -j DROP
  fi

  # Rule 2: cap concurrent TCP sessions per source IP.
  if ! iptables -w 10 -C INPUT -p tcp -m multiport --dports "${ports}" \
    -m connlimit --connlimit-above "${connlimit}" --connlimit-mask 32 -j REJECT --reject-with tcp-reset >/dev/null 2>&1; then
    iptables -w 10 -I INPUT -p tcp -m multiport --dports "${ports}" \
      -m connlimit --connlimit-above "${connlimit}" --connlimit-mask 32 -j REJECT --reject-with tcp-reset
  fi

  if ! command -v netfilter-persistent >/dev/null 2>&1; then
    log "Install netfilter-persistent agar rule SSHWS loop guard tidak hilang saat reboot..."
    apt_get_safe install -y netfilter-persistent iptables-persistent >/dev/null 2>&1 || true
  fi
  fw_persist_rules
  log "SSHWS loop guard aktif: ports=${ports}, new_above=${rate}, burst=${burst}, connlimit_above=${connlimit}"
}

clear_sshws_loop_guard_rules() {
  local ports p
  if ! command -v iptables >/dev/null 2>&1; then
    return 0
  fi

  ports="$(echo "${SSHWS_LOOP_GUARD_PORTS:-109,143}" | tr -cd '0-9,')"
  [[ -z "${ports}" ]] && ports="109,143"

  # Hapus rule burst/connlimit dengan dports gabungan.
  while iptables -w 10 -D INPUT -p tcp -m multiport --dports "${ports}" -m conntrack --ctstate NEW \
    -m hashlimit --hashlimit-name sc_sshws_new --hashlimit-mode srcip --hashlimit-srcmask 32 -j DROP >/dev/null 2>&1; do :; done
  while iptables -w 10 -D INPUT -p tcp -m multiport --dports "${ports}" \
    -m connlimit --connlimit-mask 32 -j REJECT --reject-with tcp-reset >/dev/null 2>&1; do :; done

  # Hapus legacy rule yang pernah menyentuh 80/443.
  while iptables -w 10 -D INPUT -p tcp -m multiport --dports 80,443,109,143 -m conntrack --ctstate NEW \
    -m hashlimit --hashlimit-name sc_sshws_new --hashlimit-mode srcip --hashlimit-srcmask 32 -j DROP >/dev/null 2>&1; do :; done
  while iptables -w 10 -D INPUT -p tcp -m multiport --dports 80,443,109,143 \
    -m connlimit --connlimit-mask 32 -j REJECT --reject-with tcp-reset >/dev/null 2>&1; do :; done

  # Hapus varian per-port.
  for p in $(echo "${ports}" | tr ',' ' '); do
    [[ -z "${p}" ]] && continue
    while iptables -w 10 -D INPUT -p tcp --dport "${p}" -m conntrack --ctstate NEW \
      -m hashlimit --hashlimit-name sc_sshws_new --hashlimit-mode srcip --hashlimit-srcmask 32 -j DROP >/dev/null 2>&1; do :; done
    while iptables -w 10 -D INPUT -p tcp --dport "${p}" \
      -m connlimit --connlimit-mask 32 -j REJECT --reject-with tcp-reset >/dev/null 2>&1; do :; done
  done
}

ensure_sshws_firewall_allow_rules() {
  if command -v iptables >/dev/null 2>&1; then
    iptables -w 10 -C INPUT -i lo -j ACCEPT >/dev/null 2>&1 || iptables -w 10 -I INPUT -i lo -j ACCEPT
    iptables -w 10 -C INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT >/dev/null 2>&1 || \
      iptables -w 10 -I INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    iptables -w 10 -C INPUT -p tcp -m multiport --dports 80,443,109,143 -j ACCEPT >/dev/null 2>&1 || \
      iptables -w 10 -I INPUT -p tcp -m multiport --dports 80,443,109,143 -j ACCEPT
  fi
  fw_persist_rules
}

setup_zivpn_udp_nat_rules() {
  if ! command -v zivpn >/dev/null 2>&1; then
    return 0
  fi
  if [[ "$(fw_backend_kind)" == "none" ]]; then
    log "iptables/nft tidak ditemukan. Skip rule DNAT ZIVPN."
    return 0
  fi

  local listen_port
  listen_port="$(jq -r '.listen // empty' /etc/zivpn/config.json 2>/dev/null | sed -E 's/^:([0-9]+)$/\1/' | tr -cd '0-9')"
  if [[ -z "${listen_port}" ]]; then
    listen_port="$(echo "${ZIVPN_LISTEN_PORT}" | tr -cd '0-9')"
  fi
  if [[ -z "${listen_port}" ]]; then
    listen_port="5667"
  fi

  log "Set rule UDP ZIVPN: listen=${listen_port}, dnat_range=${ZIVPN_DNAT_RANGE}"

  fw_allow_udp_input "${listen_port}"
  fw_add_udp_dnat_range "${ZIVPN_DNAT_RANGE}" "${listen_port}"
  setup_zivpn_extra_udp_ports "${listen_port}"

  if ! command -v netfilter-persistent >/dev/null 2>&1; then
    log "Install netfilter-persistent agar rule iptables tidak hilang saat reboot..."
    apt_get_safe install -y netfilter-persistent iptables-persistent >/dev/null 2>&1 || true
  fi
  fw_persist_rules
}

setup_udpcustom_service_if_possible() {
  local active_udp_backend
  mkdir -p /root/udp

  if [[ ! -x /root/udp/udp-custom ]]; then
    log "Download binary udp-custom: ${UDPCUSTOM_BIN_URL}"
    if curl -fL --retry 5 --retry-delay 2 "${UDPCUSTOM_BIN_URL}" -o /root/udp/udp-custom; then
      chmod +x /root/udp/udp-custom
    else
      log "Gagal download udp-custom. Lanjut tanpa service UDP Custom."
      return 0
    fi
  fi

  if [[ ! -f /root/udp/config.json ]]; then
    cat > /root/udp/config.json <<EOF
{
  "listen": ":${UDPCUSTOM_LISTEN_PORT}",
  "stream_buffer": 33554432,
  "receive_buffer": 83886080,
  "auth": {
    "mode": "passwords",
    "config": [
      "${UDPCUSTOM_DEFAULT_USER}"
    ]
  }
}
EOF
  fi

  cat > /etc/systemd/system/${UDPCUSTOM_SERVICE_NAME}.service <<EOF
[Unit]
Description=SC QPROJECT UDP Custom Core
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/root/udp
ExecStart=/root/udp/udp-custom server
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  active_udp_backend="$(printf '%s' "${ACTIVE_UDP_BACKEND:-zivpn}" | tr '[:upper:]' '[:lower:]')"
  if [[ "${active_udp_backend}" == "udpcustom" || "${active_udp_backend}" == "udp-custom" || "${active_udp_backend}" == "udphc" ]]; then
    systemctl enable "${UDPCUSTOM_SERVICE_NAME}" >/dev/null 2>&1 || true
    systemctl restart "${UDPCUSTOM_SERVICE_NAME}" >/dev/null 2>&1 || true
  else
    log "Unit UDP Custom diperbarui tanpa dinyalakan karena backend aktif adalah ZIVPN."
  fi
}

setup_udpcustom_udp_nat_rules() {
  if [[ ! -x /root/udp/udp-custom ]]; then
    return 0
  fi
  if [[ "$(fw_backend_kind)" == "none" ]]; then
    log "iptables/nft tidak ditemukan. Skip rule DNAT UDP Custom."
    return 0
  fi

  local listen_port backend
  backend="$(echo "${ACTIVE_UDP_BACKEND:-}" | tr '[:upper:]' '[:lower:]')"
  listen_port="$(jq -r '.listen // empty' /root/udp/config.json 2>/dev/null | sed -E 's/^:([0-9]+)$/\1/' | tr -cd '0-9')"
  if [[ -z "${listen_port}" ]]; then
    listen_port="$(echo "${UDPCUSTOM_LISTEN_PORT}" | tr -cd '0-9')"
  fi
  if [[ -z "${listen_port}" ]]; then
    listen_port="5667"
  fi

  log "Set rule UDP UDPHC: listen=${listen_port}, port range=1:65535"

  fw_allow_udp_input "${listen_port}"

  # DNAT milik ZIVPN dibersihkan. DNAT lain ke port ini dibiarkan, karena binary
  # udp-custom memasang DNAT 1:65535 miliknya sendiri ke port yang sama.
  if [[ "${backend}" == "udpcustom" || "${backend}" == "udp-custom" || "${backend}" == "udphc" ]]; then
    fw_delete_udp_dnat_range "${ZIVPN_DNAT_RANGE}" "${listen_port}"
    cleanup_zivpn_extra_udp_ports_to_port "${listen_port}"
    udpcustom_port_range_rule add "${listen_port}"
    log "Port UDP 1:65535 dialihkan ke port ${listen_port} (backend UDPHC aktif)."
  fi

  if ! command -v netfilter-persistent >/dev/null 2>&1; then
    log "Install netfilter-persistent agar rule iptables tidak hilang saat reboot..."
    apt_get_safe install -y netfilter-persistent iptables-persistent >/dev/null 2>&1 || true
  fi
  fw_persist_rules
}

udp_backend_active_state() {
  local unit="${1:-}"
  [[ -n "${unit}" ]] || return 0
  systemctl show "${unit}" --property=ActiveState --value 2>/dev/null || true
}

wait_udp_backend_quiescent() {
  local unit="${1:-}" timeout_seconds="${2:-15}" state consecutive_quiet=0
  [[ -n "${unit}" ]] || return 0
  while (( timeout_seconds > 0 )); do
    state="$(udp_backend_active_state "${unit}")"
    case "${state}" in
      inactive|failed|not-found|"")
        consecutive_quiet=$((consecutive_quiet + 1))
        if (( consecutive_quiet >= 2 )); then
          return 0
        fi
        ;;
      *)
        consecutive_quiet=0
        ;;
    esac
    sleep 1
    timeout_seconds=$((timeout_seconds - 1))
  done
  return 1
}

stop_disable_udp_backend() {
  local unit="${1:-}" process_name="${2:-}" state
  [[ -n "${unit}" ]] || return 0

  # Disable lebih dulu, lalu kirim stop eksplisit supaya Restart=always tidak
  # menghidupkan backend lawan lagi saat installer mendekati health-check.
  systemctl disable "${unit}" >/dev/null 2>&1 || true
  systemctl stop --no-block "${unit}" >/dev/null 2>&1 || true
  if wait_udp_backend_quiescent "${unit}" 15; then
    systemctl reset-failed "${unit}" >/dev/null 2>&1 || true
    return 0
  fi

  # SIGKILL hanya fallback terakhir untuk proses yang benar-benar macet.
  systemctl kill --kill-who=all --signal=SIGKILL "${unit}" >/dev/null 2>&1 || true
  if [[ -n "${process_name}" ]]; then
    pkill -KILL -x "${process_name}" >/dev/null 2>&1 || true
  fi
  systemctl stop --no-block "${unit}" >/dev/null 2>&1 || true
  if wait_udp_backend_quiescent "${unit}" 10; then
    systemctl reset-failed "${unit}" >/dev/null 2>&1 || true
    return 0
  fi

  state="$(udp_backend_active_state "${unit}")"
  log "Gagal menghentikan backend UDP lawan: ${unit} (state=${state:-unknown})."
  return 1
}

setup_udp_firewall_guard() {
  cat > /usr/local/sbin/sc-qproject-udp-firewall <<'UDP_FIREWALL_EOF'
#!/usr/bin/env bash
set -euo pipefail

# Binary backend dapat memasang ACCEPT lagi saat restart. Hanya rapatkan run
# pertama rule ACCEPT polos yang identik dan bersebelahan. Menghapus menurut
# spesifikasi selalu menghapus salinan pertama: aman bila salinan berikutnya
# tepat di belakangnya. Duplikat yang diselingi gate/DROP/rule lain dibiarkan,
# supaya posisi efektif ACCEPT tidak bergeser melewati aturan keamanan.
[[ "${1:-cleanup}" == "cleanup" ]] || exit 2
(( $# == 0 )) || shift
if ! command -v iptables >/dev/null 2>&1 && ! command -v ip6tables >/dev/null 2>&1; then
  exit 0
fi
umask 077
state_dir="${UDP_FIREWALL_STATE_DIR:-/run/sc-qproject}"
mkdir -p "${state_dir}" || exit 0
exec 9>"${state_dir}/udp-firewall.lock"
command -v flock >/dev/null 2>&1 || exit 0
flock -n 9 || exit 0

declare -A ports=()
add_port() {
  local p="${1##*:}"
  [[ "${p}" =~ ^[0-9]{1,5}$ ]] || return 0
  p=$((10#${p}))
  if (( p >= 1 && p <= 65535 )); then ports[${p}]=1; fi
}
if (( $# )); then
  for p in "$@"; do add_port "${p}"; done
else
  # Hanya port listen milik backend SC. Tidak menyentuh NAT maupun port lain.
  zivpn_port="${ZIVPN_LISTEN_PORT:-5667}"
  udpcustom_port="${UDPCUSTOM_LISTEN_PORT:-5667}"
  while IFS='=' read -r key value; do
    value="${value//\"/}"; value="${value//\'/}"
    case "${key}" in
      ZIVPN_LISTEN_PORT) zivpn_port="${value}" ;;
      UDPCUSTOM_LISTEN_PORT) udpcustom_port="${value}" ;;
    esac
  done < <(cat "${SC_ENV_FILE:-/etc/sc-qproject.env}" 2>/dev/null || true)
  if command -v jq >/dev/null 2>&1; then
    if [[ -r /etc/zivpn/config.json ]]; then
      zivpn_port="$(jq -r '.listen // empty' /etc/zivpn/config.json 2>/dev/null || true)"
    fi
    if [[ -r /root/udp/config.json ]]; then
      udpcustom_port="$(jq -r '.listen // empty' /root/udp/config.json 2>/dev/null || true)"
    fi
  fi
  add_port "${zivpn_port}"
  add_port "${udpcustom_port}"
fi

first_run_has_duplicate() {
  local line seen=0
  while IFS= read -r line; do
    if [[ "${line}" == "${spec}" ]]; then
      if (( seen )); then return 0; fi
      seen=1
    elif (( seen )); then
      return 1
    fi
  done <<< "${snapshot}"
  return 1
}

changed=0
for fw in iptables ip6tables; do
  command -v "${fw}" >/dev/null 2>&1 || continue
  snapshot="$("${fw}" -w 2 -S INPUT 2>/dev/null)" || continue
  for p in "${!ports[@]}"; do
    spec="-A INPUT -p udp -m udp --dport ${p} -j ACCEPT"
    while (( changed < 32 )) && first_run_has_duplicate; do
      "${fw}" -w 2 -D INPUT -p udp -m udp --dport "${p}" -j ACCEPT >/dev/null 2>&1 || break
      changed=$((changed + 1))
      # Baca ulang setelah setiap penghapusan; jika chain berubah atau gagal
      # dibaca, hentikan. Tidak pernah menghapus lewat nomor baris atau flush.
      if ! snapshot="$("${fw}" -w 2 -S INPUT 2>/dev/null)"; then
        snapshot=""
        break
      fi
    done
  done
done
if (( changed )) && command -v netfilter-persistent >/dev/null 2>&1; then
  netfilter-persistent save >/dev/null 2>&1 || true
fi
exit 0
UDP_FIREWALL_EOF
  bash -n /usr/local/sbin/sc-qproject-udp-firewall || return 1
  chmod 755 /usr/local/sbin/sc-qproject-udp-firewall
  /usr/local/sbin/sc-qproject-udp-firewall cleanup >/dev/null 2>&1 || true
}

write_udp_backend_exclusive_dropins() {
  local unit other dropin_file content changed=0
  setup_udp_firewall_guard || return 1
  for unit in "${ZIVPN_SERVICE_NAME}" "${UDPCUSTOM_SERVICE_NAME}"; do
    other="${ZIVPN_SERVICE_NAME}"
    [[ "${unit}" == "${ZIVPN_SERVICE_NAME}" ]] && other="${UDPCUSTOM_SERVICE_NAME}"
    dropin_file="/etc/systemd/system/${unit}.service.d/20-sc-udp-exclusive.conf"
    content="[Service]
ExecCondition=/bin/sh -c '! systemctl is-active --quiet ${other}.service'
ExecStartPost=-/usr/local/sbin/sc-qproject-udp-firewall cleanup"
    if [[ "$(cat "${dropin_file}" 2>/dev/null || true)" != "${content}" ]]; then
      mkdir -p "$(dirname "${dropin_file}")"
      printf '%s\n' "${content}" > "${dropin_file}"
      changed=1
    fi
  done
  if [[ "${changed}" == "1" ]]; then
    systemctl daemon-reload >/dev/null 2>&1 || true
  fi
}

enforce_single_udp_backend() {
  local backend
  write_udp_backend_exclusive_dropins
  backend="$(echo "${ACTIVE_UDP_BACKEND}" | tr '[:upper:]' '[:lower:]')"
  case "${backend}" in
    udpcustom|udp-custom|udphc)
      if ! stop_disable_udp_backend "${ZIVPN_SERVICE_NAME}" "zivpn"; then
        return 1
      fi
      systemctl enable "${UDPCUSTOM_SERVICE_NAME}" >/dev/null 2>&1 || true
      if [[ "${UPDATE_SAFE_MODE:-0}" == "1" ]] && systemctl is-active --quiet "${UDPCUSTOM_SERVICE_NAME}"; then
        systemctl start "${UDPCUSTOM_SERVICE_NAME}" >/dev/null 2>&1 || true
      else
        systemctl restart "${UDPCUSTOM_SERVICE_NAME}" >/dev/null 2>&1 || true
      fi
      setup_udpcustom_udp_nat_rules
      log "Backend UDP aktif: UDP Custom (${UDPCUSTOM_SERVICE_NAME})"
      ;;
    zivpn|*)
      if ! stop_disable_udp_backend "${UDPCUSTOM_SERVICE_NAME}" "udp-custom"; then
        return 1
      fi
      systemctl enable "${ZIVPN_SERVICE_NAME}" >/dev/null 2>&1 || true
      if [[ "${UPDATE_SAFE_MODE:-0}" == "1" ]] && systemctl is-active --quiet "${ZIVPN_SERVICE_NAME}"; then
        systemctl start "${ZIVPN_SERVICE_NAME}" >/dev/null 2>&1 || true
      else
        systemctl restart "${ZIVPN_SERVICE_NAME}" >/dev/null 2>&1 || true
      fi
      setup_zivpn_udp_nat_rules
      udpcustom_port_range_rule del
      log "Backend UDP aktif: ZIVPN (${ZIVPN_SERVICE_NAME})"
      ;;
  esac
}
