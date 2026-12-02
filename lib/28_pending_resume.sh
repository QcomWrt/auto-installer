# ==============================================================================
# lib/28_pending_resume.sh
# Status pending, checkpoint langkah, dan resume install yang terputus.
# Langkah install yang memanggil fungsi di bagian ini: 31_summary_api
# Fungsi: set_pending_operation, clear_pending_operation, persist_pending_install_env, install_pending_resume_helper, install_pending_login_prompt, install_step_done, mark_install_step_done, set_current_install_step, run_install_step, install_summary_api_optional, clear_install_resume_state, resume_pending_operation_prompt
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

set_pending_operation() {
  local type="$1" cmd="$2" note="$3"
  mkdir -p /var/lib/sc-qproject >/dev/null 2>&1 || true
  {
    printf 'PENDING_TYPE=%q\n' "${type}"
    printf 'PENDING_CMD=%q\n' "${cmd}"
    printf 'PENDING_NOTE=%q\n' "${note}"
    printf 'PENDING_TIME=%q\n' "$(date '+%F %T')"
  } > "${PENDING_OP_FILE}"
  chmod 600 "${PENDING_OP_FILE}" >/dev/null 2>&1 || true
}

clear_pending_operation() {
  rm -f "${PENDING_OP_FILE}" >/dev/null 2>&1 || true
}

persist_pending_install_env() {
  local vars key
  mkdir -p /var/lib/sc-qproject >/dev/null 2>&1 || true
  vars=(
    DOMAIN EMAIL INSTALL_AUTH_TOKEN API_AUTH_TOKEN AUTH_TOKEN API_PORT APP_DIR DB_PATH INSTALL_ANIMATION
    UPDATE_SCRIPT_URL AUTO_INSTALL_SUMMARY_API API_DOCS_ENABLE BACKUP_WEB_ENABLE SUMMARY_API_SETUP_URL
    WILDCARD_ENABLE WILDCARD_BASE_DOMAIN WILDCARD_CF_API_TOKEN WILDCARD_CF_EMAIL WILDCARD_CF_API_KEY
    WILDCARD_BUG_PREFIX WILDCARD_BUG_PREFIXES WILDCARD_XRAY_HOST WILDCARD_XRAY_HOSTS XRAY_PUBLIC_HOST
    XRAY_FRONT_DOMAIN XRAY_FRONT_DOMAINS
    ZIVPN_BIN_URL ZIVPN_RELEASE_TAG ZIVPN_SERVICE_NAME ZIVPN_RELOAD_ON_AUTH_CHANGE
    ZIVPN_AUTH_APPLY_MODE ZIVPN_AUTH_MODE ZIVPN_HTTP_AUTH_URL ZIVPN_HTTP_AUTH_TOKEN
    ZIVPN_LIVE_TTL_SECONDS ZIVPN_ACTIVE_WINDOW_SECONDS ZIVPN_HANDOFF_GRACE_SECONDS
    ZIVPN_LISTEN_PORT ZIVPN_DNAT_RANGE ZIVPN_EXTRA_UDP_PORTS ZIVPN_DNAT_IFACE
    UDPCUSTOM_BIN_URL UDPCUSTOM_SERVICE_NAME UDPCUSTOM_LISTEN_PORT
    UDPCUSTOM_DNAT_RANGE UDPCUSTOM_DNAT_AUTO_RANGE UDPCUSTOM_DEFAULT_USER
    SSHWS_UDPGW_PORTS SSHWS_UDPGW_SINGLE_PROCESS SSHWS_UDPGW_MAX_CLIENTS SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT SSHWS_UDPGW_MEMORY_MAX
    SSHWS_UDPGW_BIND_ADDR SSHWS_UDPGW_CLIENT_SNDBUF SSHWS_ACCOUNT_SESSION_HARD_LIMIT
    SSH_TUNNEL_SHELL SSH_TUNNEL_BLOCK_OUTBOUND_SSH
    SSH_TUNNEL_BLOCK_OUTBOUND_PORTS TUNNEL_ABUSE_GUARD_ENABLE TUNNEL_ABUSE_BLOCK_TCP_PORTS ACTIVE_UDP_BACKEND
    DROPBEAR_PORT DROPBEAR_ALT_PORT DROPBEAR_VERSION DROPBEAR_KEEPALIVE_SECONDS DROPBEAR_IDLE_TIMEOUT_SECONDS
    SERVICE_HEALTH_INTERVAL_MINUTES SERVICE_HEALTH_REPAIR_COOLDOWN_MINUTES
    TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID BOT_ACCOUNT_EVENT_WEBHOOK_URL BOT_ACCOUNT_EVENT_WEBHOOK_TOKEN
    BOT_PANEL_ENABLE BOT_PANEL_TOKEN BOT_PANEL_ADMIN_IDS BOT_PANEL_MEMORY_MAX
    SLOWDNS_ENABLE SLOWDNS_NS_DOMAIN SLOWDNS_LISTEN_PORT SLOWDNS_MTU SLOWDNS_MEMORY_MAX SLOWDNS_KCP_WINDOW SLOWDNS_KCP_INTERVAL SLOWDNS_KCP_ACK_NODELAY SLOWDNS_DIRECT_BIND SLOWDNS_UDP_BATCH SLOWDNS_RECORD_QUEUE SLOWDNS_GOMAXPROCS SLOWDNS_GOGC SLOWDNS_AUTO_LOCK_ENABLE SLOWDNS_SSH_ENABLE SLOWDNS_HC_ENABLE SLOWDNS_HC_USE_PRIMARY SLOWDNS_XRAY_ENABLE SLOWDNS_XRAY_NS_DOMAIN SLOWDNS_BIN_URL SLOWDNS_BIN_SHA256 SLOWDNS_HC_PACKAGE_URL
    AUTO_BACKUP_ENABLE AUTO_BACKUP_DIR AUTO_BACKUP_KEEP_DAYS AUTO_BACKUP_INTERVAL_MINUTES AUTO_BACKUP_SCHEDULE_MODE AUTO_BACKUP_WIB_HOUR
    AUTO_REBOOT_ENABLE AUTO_REBOOT_INTERVAL_MINUTES AUTO_REBOOT_SCHEDULE_MODE AUTO_REBOOT_WIB_HOUR ONLINE_NOTIFY_ENABLE ONLINE_NOTIFY_INTERVAL_HOURS ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS
    RESOURCE_AUTOTUNE_ENABLE RESOURCE_TARGET_USAGE_PERCENT RESOURCE_AUTOTUNE_INTERVAL_MINUTES RESOURCE_CAPACITY_STATE_FILE
    EXPIRED_ACCOUNT_RETENTION_DAYS
    IPLIMIT_CHECK_INTERVAL_MINUTES IPLIMIT_LOCK_MINUTES IPLIMIT_LOCK_HISTORY_RETENTION_DAYS IPLIMIT_AUTO_LOCK_ENABLE QUOTA_LOCK_ENABLE IPLIMIT_AUTO_TUNE IPLIMIT_DEBUG
    SSHWS_TCP_KEEPALIVE_SECONDS SSHWS_LOOP_GUARD_ENABLE SSHWS_LOOP_GUARD_PORTS SSHWS_LOOP_GUARD_NEW_ABOVE SSHWS_LOOP_GUARD_BURST SSHWS_LOOP_GUARD_CONNLIMIT_ABOVE
    SSHWS_NGINX_LIMIT_ENABLE SSHWS_NGINX_LIMIT_RATE SSHWS_NGINX_LIMIT_BURST SSHWS_NGINX_LIMIT_CONN
    NGINX_WORKER_CONNECTIONS NGINX_WORKER_RLIMIT_NOFILE NGINX_SERVICE_LIMIT_NOFILE SC_API_MEMORY_MAX SSHWS_SERVICE_MEMORY_MAX
    DROPBEAR_LOG_MAX_LINES DROPBEAR_RECENT_LOG_MAX_LINES UDPHC_LOG_LINES_HISTORY UDPHC_LOG_LINES_REALTIME UDPHC_LOG_LINES_CHECKER
    XRAY_BLOCK_TCP_PORTS XRAY_RECENT_WINDOW_MINUTES XRAY_ACTIVE_WINDOW_SECONDS XRAY_MIN_HITS_PER_IP XRAY_REAL_IP_ENABLE XRAY_XHTTP_ENABLE XRAY_MULTIPATH_ENABLE EXTRA_TLS_PORTS EXTRA_NTLS_PORTS TUNNEL_LOCAL_GUARD_ENABLE TUNNEL_ADMIN_SSH_ALLOW SSH_BRUTE_GUARD_ENABLE SSHD_HARDEN_ENABLE XRAY_LIVE_IP_TTL_SECONDS
    SERVICE_SSH_ENABLE SERVICE_VMESS_ENABLE SERVICE_VLESS_ENABLE SERVICE_TROJAN_ENABLE SERVICE_UDP_ENABLE
    XRAY_PATHS_VMESS XRAY_PATHS_VLESS XRAY_PATHS_TROJAN
    NETWORK_COMPAT_ENABLE NETWORK_TCP_MSS DNS_GUARD_ENABLE DNS_GUARD_INTERVAL_MINUTES XRAY_OUTBOUND_DOMAIN_STRATEGY
    VMESS_BUG_PROFILE_ADDRESS VMESS_BUG_PROFILE_SNI VMESS_BUG_PROFILE_HOST VMESS_BUG_PROFILE_ALLOW_INSECURE
    SSH_HC_AUTH_LOOKBACK_HOURS SCRIPT_VERSION
  )
  : > "${PENDING_INSTALL_ENV}"
  for key in "${vars[@]}"; do
    if [[ -v "${key}" ]]; then
      printf '%s=%q\n' "${key}" "${!key}" >> "${PENDING_INSTALL_ENV}"
    fi
  done
  chmod 600 "${PENDING_INSTALL_ENV}" >/dev/null 2>&1 || true
}

install_pending_resume_helper() {
  cat > /usr/local/sbin/lanjut-install <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ -f /var/lib/sc-qproject/pending-install.env ]]; then
  set -a
  # shellcheck disable=SC1091
  source /var/lib/sc-qproject/pending-install.env
  set +a
fi
if [[ -x /var/lib/sc-qproject/pending-install.sh ]]; then
  exec bash /var/lib/sc-qproject/pending-install.sh "$@"
fi
if [[ -f /var/lib/sc-qproject/pending-op.env ]]; then
  # shellcheck disable=SC1091
  source /var/lib/sc-qproject/pending-op.env >/dev/null 2>&1 || true
  if [[ "${PENDING_TYPE:-}" == "install" && -n "${PENDING_CMD:-}" ]]; then
    if [[ "${PENDING_CMD}" != "/usr/local/sbin/lanjut-install" ]]; then
      exec bash -lc "${PENDING_CMD}" "$@"
    fi
  fi
fi
echo "Tidak ada pending install yang bisa dilanjutkan."
exit 1
EOF
  chmod +x /usr/local/sbin/lanjut-install
}

install_pending_login_prompt() {
  cat > "${PENDING_INSTALL_PROFILE}" <<'EOF'
#!/usr/bin/env bash
if [[ $- == *i* ]] && [[ "${EUID:-$(id -u)}" -eq 0 ]] && [[ -t 0 && -t 1 ]]; then
  if [[ -f /var/lib/sc-qproject/pending-op.env && -x /usr/local/sbin/lanjut-install && -z "${SC_PENDING_INSTALL_PROMPT_SHOWN:-}" ]]; then
    if grep -q '^PENDING_TYPE=install$' /var/lib/sc-qproject/pending-op.env 2>/dev/null; then
      export SC_PENDING_INSTALL_PROMPT_SHOWN=1
      echo
      echo "Install SC QPROJECT sebelumnya belum selesai."
      if [[ -f /var/lib/sc-qproject/install-current.env ]]; then
        # shellcheck disable=SC1091
        source /var/lib/sc-qproject/install-current.env >/dev/null 2>&1 || true
        echo "Terakhir: ${STEP_MESSAGE:-unknown} (${STEP_PERCENT:-?}%)"
      fi
      echo "Tekan Enter untuk lanjutkan dari checkpoint terakhir, atau ketik skip untuk nanti."
      printf "> "
      read -r _sc_pending_ans || true
      if [[ "${_sc_pending_ans,,}" != "skip" ]]; then
        /usr/local/sbin/lanjut-install || true
      else
        echo "Pending install disimpan. Jalankan lanjut-install untuk melanjutkan."
      fi
    fi
  fi
fi
EOF
  chmod 644 "${PENDING_INSTALL_PROFILE}" >/dev/null 2>&1 || true
}

install_step_done() {
  local id="$1"
  [[ -f "${INSTALL_STEP_FILE}" ]] && grep -Fxq "${id}" "${INSTALL_STEP_FILE}" 2>/dev/null
}

mark_install_step_done() {
  local id="$1"
  mkdir -p /var/lib/sc-qproject >/dev/null 2>&1 || true
  install_step_done "${id}" || printf '%s\n' "${id}" >> "${INSTALL_STEP_FILE}"
}

set_current_install_step() {
  local id="$1" pct="$2" msg="$3"
  mkdir -p /var/lib/sc-qproject >/dev/null 2>&1 || true
  {
    printf 'STEP_ID=%q\n' "${id}"
    printf 'STEP_PERCENT=%q\n' "${pct}"
    printf 'STEP_MESSAGE=%q\n' "${msg}"
    printf 'STEP_TIME=%q\n' "$(date '+%F %T')"
  } > "${INSTALL_CURRENT_FILE}"
  chmod 600 "${INSTALL_CURRENT_FILE}" >/dev/null 2>&1 || true
}

run_install_step() {
  local id="$1" pct="$2" msg="$3"
  shift 3
  if install_step_done "${id}"; then
    show_install_progress "${pct}" "Skip: ${msg}"
    return 0
  fi
  show_install_progress "${pct}" "${msg}"
  set_current_install_step "${id}" "${pct}" "${msg}"
  "$@"
  mark_install_step_done "${id}"
}

install_summary_api_optional() {
  if ! flag_enabled "${AUTO_INSTALL_SUMMARY_API}"; then
    return 0
  fi
  if ! install_summary_api_qproject; then
    echo "Peringatan: auto-install Summary API gagal. Kamu masih bisa install manual dari menu Tools."
  fi
  return 0
}

clear_install_resume_state() {
  rm -f "${INSTALL_STEP_FILE}" "${INSTALL_CURRENT_FILE}" "${PENDING_INSTALL_ENV}" "${PENDING_INSTALL_PROFILE}" >/dev/null 2>&1 || true
}

resume_pending_operation_prompt() {
  local ans cmd type note
  [[ -t 0 && -t 1 ]] || return 0
  [[ -f "${PENDING_OP_FILE}" ]] || return 0
  [[ "${SC_PENDING_PROMPT_SHOWN:-0}" == "1" ]] && return 0
  SC_PENDING_PROMPT_SHOWN=1
  # shellcheck disable=SC1090
  source "${PENDING_OP_FILE}" >/dev/null 2>&1 || true
  cmd="${PENDING_CMD:-}"
  type="${PENDING_TYPE:-unknown}"
  note="${PENDING_NOTE:-pending operation}"
  if [[ -z "${cmd}" ]]; then
    clear_pending_operation
    return 0
  fi
  echo
  echo "Ada proses ${type} yang belum selesai."
  echo "Info : ${note}"
  echo "Cmd  : ${cmd}"
  if ! prompt_input ans "Tekan Enter untuk lanjutkan, atau ketik 'skip' untuk nanti: "; then
    return 0
  fi
  [[ "${ans,,}" == "skip" ]] && return 0
  clear_pending_operation
  if ! bash -lc "${cmd}"; then
    set_pending_operation "${type}" "${cmd}" "${note}"
    echo "Proses pending masih gagal. Akan ditawarkan lagi saat login/menu berikutnya."
  fi
}
