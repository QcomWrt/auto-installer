# ==============================================================================
# lib/26_update_helpers.sh
# Helper update env, Summary API, sinkronisasi token ZIVPN, dan layanan update aman.
# Langkah install yang memanggil fungsi di bagian ini: 35_sync_token
# Fungsi: update_sc_env_var, update_app_env_var, install_summary_api_qproject, mask_secret, restart_update_safe_services, sync_xray_runtime_after_update, activate_sshws_realip_runtime_if_needed, activate_haproxy_connection_hardening_if_needed, install_legacy_runtime_command_shims, sync_zivpn_auth_token_with_api_runtime
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

update_sc_env_var() {
  local key="$1" value="$2" tmp
  [[ -z "${key}" ]] && return 0
  if [[ -f /etc/sc-qproject.env ]]; then
    tmp="$(mktemp)"
    awk '
      /^[[:space:]]*$/ { print; next }
      /^[[:space:]]*#/ { print; next }
      /^[A-Za-z_][A-Za-z0-9_]*=.*/ { print; next }
      { next }
    ' /etc/sc-qproject.env > "${tmp}" && mv -f "${tmp}" /etc/sc-qproject.env
  fi
  tmp="$(mktemp)"
  awk -v k="${key}" -v v="${value}" '
    BEGIN { done=0 }
    $0 ~ ("^" k "=") { print k "=" v; done=1; next }
    { print }
    END { if (!done) print k "=" v }
  ' /etc/sc-qproject.env > "${tmp}" && mv -f "${tmp}" /etc/sc-qproject.env
  chmod 600 /etc/sc-qproject.env >/dev/null 2>&1 || true
}

update_app_env_var() {
  local key="$1" value="$2" app_env tmp
  [[ -z "${key}" ]] && return 0
  app_env="/opt/sc-qproject/.env"
  [[ ! -f "${app_env}" ]] && app_env="/opt/potato-compat/.env"
  [[ ! -f "${app_env}" ]] && return 0
  tmp="$(mktemp)"
  awk '
    /^[[:space:]]*$/ { print; next }
    /^[[:space:]]*#/ { print; next }
    /^[A-Za-z_][A-Za-z0-9_]*=.*/ { print; next }
    { next }
  ' "${app_env}" > "${tmp}" && mv -f "${tmp}" "${app_env}"
  tmp="$(mktemp)"
  awk -v k="${key}" -v v="${value}" '
    BEGIN { done=0 }
    $0 ~ ("^" k "=") { print k "=" v; done=1; next }
    { print }
    END { if (!done) print k "=" v }
  ' "${app_env}" > "${tmp}" && mv -f "${tmp}" "${app_env}"
}

install_summary_api_qproject() {
  local url tmp derived_url manifest_base manifest_resp manifest_token url_candidates candidate_url downloaded_ok
  url="${SUMMARY_API_SETUP_URL:-}"
  derived_url=""
  if [[ -z "${url}" ]]; then
    echo "SUMMARY_API_SETUP_URL belum terdeteksi."
    echo "Contoh: https://<domain-bot>/scqproject/payload/scripts/setup-summary-api.sh"
    return 1
  fi
  tmp="/tmp/setup-summary-api.sh"
  echo "Install Summary API QPROJECT..."
  downloaded_ok="0"
  url_candidates="${SUMMARY_API_SETUP_URLS:-},${url},${derived_url}"
  while IFS= read -r candidate_url; do
    candidate_url="$(echo "${candidate_url}" | xargs)"
    [[ "${candidate_url}" =~ ^https?://[^[:space:]]+$ ]] || continue
    echo "Coba download Summary API dari: ${candidate_url}"
    if { curl -4fL --connect-timeout 15 --max-time 120 --retry 3 --retry-delay 2 "${candidate_url}" -o "${tmp}" ||
         curl -fL --connect-timeout 15 --max-time 120 --retry 3 --retry-delay 2 "${candidate_url}" -o "${tmp}"; } &&
       head -n 1 "${tmp}" | grep -q '^#!'; then
      downloaded_ok="1"
      url="${candidate_url}"
      break
    fi
  done < <(printf '%s' "${url_candidates}" | tr ', ' '\n\n' | awk 'NF && !seen[$0]++')
  if [[ "${downloaded_ok}" != "1" ]]; then
    echo "Gagal download script summary API."
    return 1
  fi
  sed -i 's/\r$//' "${tmp}"
  if ! bash -n "${tmp}"; then
    echo "Installer Summary API gagal validasi syntax."
    rm -f "${tmp}" >/dev/null 2>&1 || true
    return 1
  fi
  chmod 700 "${tmp}"
  SUMMARY_UPDATE_SAFE_MODE=1 APP_DIR="/root/tunnel-sync" POTATO_DB="${DB_PATH}" bash "${tmp}"
}

mask_secret() {
  local s="${1:-}" n
  n="${#s}"
  if [[ -z "${s}" ]]; then
    echo "-"
    return 0
  fi
  if [[ "${n}" -le 8 ]]; then
    echo "****"
    return 0
  fi
  echo "${s:0:4}****${s:n-4:4}"
}

restart_update_safe_services() {
  systemctl daemon-reload >/dev/null 2>&1 || true
  if declare -F ensure_sshws_firewall_allow_rules >/dev/null 2>&1; then
    ensure_sshws_firewall_allow_rules || true
  elif declare -F apply_sshws_loop_guard_rules >/dev/null 2>&1; then
    apply_sshws_loop_guard_rules || true
  fi

  systemctl restart sc-qproject-api >/dev/null 2>&1 || true
  systemctl restart sc-qproject-iplimit.timer >/dev/null 2>&1 || true
  if [[ "${AUTO_REBOOT_ENABLE:-0}" == "1" ]]; then
    systemctl restart sc-qproject-autoreboot.timer >/dev/null 2>&1 || true
  else
    systemctl stop sc-qproject-autoreboot.timer >/dev/null 2>&1 || true
  fi
  if [[ "${AUTO_BACKUP_ENABLE:-1}" == "1" ]]; then
    ensure_auto_backup_timer_armed
  else
    systemctl disable --now sc-qproject-autobackup.timer >/dev/null 2>&1 || true
  fi
  if [[ "${ONLINE_NOTIFY_ENABLE:-1}" == "1" ]]; then
    systemctl restart sc-qproject-online-notify.timer >/dev/null 2>&1 || true
    systemctl start sc-qproject-online-notify.service >/dev/null 2>&1 || true
  else
    systemctl stop sc-qproject-online-notify.timer >/dev/null 2>&1 || true
  fi
  if [[ "${RESOURCE_AUTOTUNE_ENABLE:-1}" == "1" ]]; then
    systemctl restart sc-qproject-capacity-tune.timer >/dev/null 2>&1 || true
    systemctl start sc-qproject-capacity-tune.service >/dev/null 2>&1 || true
  fi
}

sync_xray_runtime_after_update() {
  local port token response api_ready attempt all_ports_ready capabilities
  port="$(printf '%s' "${API_PORT:-8088}" | tr -cd '0-9')"
  [[ -z "${port}" ]] && port="8088"
  token="${API_AUTH_TOKEN:-${AUTH_TOKEN:-}}"
  [[ -n "${token}" ]] || {
    log "Sinkronisasi Xray gagal: token API lokal kosong."
    return 1
  }

  api_ready="0"
  for attempt in {1..20}; do
    if curl -fsS --connect-timeout 2 --max-time 4 "http://127.0.0.1:${port}/vps/health" >/dev/null 2>&1; then
      api_ready="1"
      break
    fi
    sleep 1
  done
  [[ "${api_ready}" == "1" ]] || {
    log "Sinkronisasi Xray gagal: API lokal belum siap."
    return 1
  }

  response="$(curl -fsS --connect-timeout 3 --max-time 45 -X POST \
    -H "Authorization: Bearer ${token}" \
    "http://127.0.0.1:${port}/vps/sync-xray" 2>/dev/null || true)"
  if ! printf '%s' "${response}" | jq -e '.meta.code == 200 and .data.synced == true' >/dev/null 2>&1; then
    log "Sinkronisasi Xray pasca-update ditolak oleh API."
    journalctl -u sc-qproject-api.service -n 20 --no-pager -o cat 2>/dev/null || true
    return 1
  fi

  all_ports_ready="0"
  for attempt in {1..20}; do
    all_ports_ready="1"
    for port in 10001 10002 10003 11001 11002 11003; do
      if ! ss -H -lnt 2>/dev/null | awk -v want="${port}" '
        { address=$4; sub(/^.*:/, "", address); if (address == want) found=1 }
        END { exit(found ? 0 : 1) }
      '; then
        all_ports_ready="0"
        break
      fi
    done
    [[ "${all_ports_ready}" == "1" ]] && break
    sleep 1
  done
  [[ "${all_ports_ready}" == "1" ]] || {
    log "Sinkronisasi Xray gagal: inbound 10001-10003/11001-11003 belum lengkap."
    return 1
  }

  [[ -x /usr/local/sbin/sc-qproject-xray-live ]] || {
    log "Sinkronisasi Xray gagal: tracker realtime belum terpasang."
    return 1
  }
  capabilities="$(/usr/local/sbin/sc-qproject-xray-live capabilities 2>/dev/null || true)"
  [[ "${capabilities}" == "rows-v3" ]] || {
    log "Sinkronisasi Xray gagal: tracker realtime tidak kompatibel (${capabilities:-unknown})."
    return 1
  }
  return 0
}

activate_sshws_realip_runtime_if_needed() {
  local haproxy_conf="/etc/haproxy/haproxy.cfg"
  if grep -qE 'server[[:space:]]+nginx_local[[:space:]]+127\.0\.0\.1:8083.*send-proxy' "${haproxy_conf}" 2>/dev/null &&
     grep -qE 'server[[:space:]]+sshws_local[[:space:]]+127\.0\.0\.1:2082.*send-proxy' "${haproxy_conf}" 2>/dev/null; then
    return 0
  fi

  log "Migrasi real-IP SSHWS: restart bridge dan HAProxy satu kali (sesi SSHWS akan reconnect)."
  systemctl restart sc-qproject-sshws.service || return 1
  setup_haproxy_tls_mux || return 1
  systemctl is-active --quiet sc-qproject-sshws.service haproxy.service nginx.service || return 1
  SSHWS_REALIP_RUNTIME_RESTARTED="1"
}

activate_haproxy_connection_hardening_if_needed() {
  local haproxy_conf="/etc/haproxy/haproxy.cfg" expected_log_option
  if flag_enabled "${HAPROXY_TCPLOG_ENABLE:-0}"; then
    expected_log_option="option tcplog"
  else
    expected_log_option="option dontlog-normal"
  fi
  if grep -qE '^[[:space:]]*option[[:space:]]+clitcpka([[:space:]]|$)' "${haproxy_conf}" 2>/dev/null &&
     grep -qE '^[[:space:]]*option[[:space:]]+srvtcpka([[:space:]]|$)' "${haproxy_conf}" 2>/dev/null &&
     grep -qF "${expected_log_option}" "${haproxy_conf}" 2>/dev/null; then
    return 0
  fi

  log "Hardening koneksi HAProxy: keepalive + log hemat, graceful reload satu kali."
  setup_haproxy_tls_mux || return 1
  systemctl is-active --quiet haproxy.service nginx.service sc-qproject-sshws.service || return 1
}

install_legacy_runtime_command_shims() {
  mkdir -p /usr/local/sbin /usr/local/bin >/dev/null 2>&1 || true

  cat > /usr/local/sbin/dropbear_runtime_args <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ -f /etc/sc-qproject.env ]]; then
  while IFS= read -r line || [[ -n "${line:-}" ]]; do
    line="${line%$'\r'}"
    [[ -z "${line//[[:space:]]/}" || "${line}" =~ ^[[:space:]]*# || "${line}" != *"="* ]] && continue
    key="${line%%=*}"
    value="${line#*=}"
    key="$(printf '%s' "${key}" | tr -d '[:space:]')"
    [[ "${key}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ "${#value}" -ge 2 ]]; then
      if [[ "${value:0:1}" == '"' && "${value: -1}" == '"' ]]; then
        value="${value:1:${#value}-2}"
      elif [[ "${value:0:1}" == "'" && "${value: -1}" == "'" ]]; then
        value="${value:1:${#value}-2}"
      fi
    fi
    printf -v "${key}" '%s' "${value}"
    export "${key}"
  done < /etc/sc-qproject.env
fi
keepalive="$(echo "${DROPBEAR_KEEPALIVE_SECONDS:-30}" | tr -cd '0-9')"
idle="$(echo "${DROPBEAR_IDLE_TIMEOUT_SECONDS:-300}" | tr -cd '0-9')"
[[ -z "${keepalive}" || "${keepalive}" -gt 3600 ]] && keepalive="30"
[[ -z "${idle}" || "${idle}" -gt 86400 ]] && idle="300"
# -w: tolak login root (admin lewat sshd); -k: tolak remote port forwarding.
printf -- '-w -k -K %s -I %s' "${keepalive}" "${idle}"
EOF
  chmod 755 /usr/local/sbin/dropbear_runtime_args >/dev/null 2>&1 || true
  ln -sf /usr/local/sbin/dropbear_runtime_args /usr/local/bin/dropbear_runtime_args >/dev/null 2>&1 || true

  cat > /usr/local/sbin/mask_secret <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
value="${1:-}"
if [[ -z "${value}" ]]; then
  echo "-"
elif [[ "${#value}" -le 8 ]]; then
  echo "****"
else
  echo "${value:0:4}****${value: -4}"
fi
EOF
  chmod 755 /usr/local/sbin/mask_secret >/dev/null 2>&1 || true
  ln -sf /usr/local/sbin/mask_secret /usr/local/bin/mask_secret >/dev/null 2>&1 || true

  cat > /usr/local/sbin/restart_update_safe_services <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl restart sc-qproject-api >/dev/null 2>&1 || true
systemctl restart sc-qproject-iplimit.timer >/dev/null 2>&1 || true
systemctl start sc-qproject-iplimit.service >/dev/null 2>&1 || true
systemctl restart sc-qproject-online-notify.timer >/dev/null 2>&1 || true
systemctl restart sc-qproject-capacity-tune.timer >/dev/null 2>&1 || true
exit 0
EOF
  chmod 755 /usr/local/sbin/restart_update_safe_services >/dev/null 2>&1 || true
  ln -sf /usr/local/sbin/restart_update_safe_services /usr/local/bin/restart_update_safe_services >/dev/null 2>&1 || true
}

sync_zivpn_auth_token_with_api_runtime() {
  local app_env api_tok api_port sql_key
  app_env="/opt/sc-qproject/.env"
  if [[ ! -f "${app_env}" ]]; then
    app_env="/opt/potato-compat/.env"
  fi

  # Token yang dibawa installer adalah sumber utama. File runtime lama hanya
  # boleh menjadi fallback agar token Potato/instalasi sebelumnya tidak menimpa key bot.
  api_tok="${INSTALL_AUTH_TOKEN:-${API_AUTH_TOKEN:-${AUTH_TOKEN:-}}}"
  if [[ -z "${api_tok}" && -f "${app_env}" ]]; then
    api_tok="$(grep -m1 '^API_AUTH_TOKEN=' "${app_env}" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ' || true)"
  fi
  if [[ -z "${api_tok}" && -f "${app_env}" ]]; then
    api_tok="$(grep -m1 '^AUTH_TOKEN=' "${app_env}" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ' || true)"
  fi
  if [[ -z "${api_tok}" ]]; then
    echo "Gagal sinkron token: token installer dan runtime kosong."
    return 1
  fi

  api_port="${API_PORT:-}"
  if [[ -z "${api_port}" && -f /etc/sc-qproject.env ]]; then
    api_port="$(grep -m1 '^API_PORT=' /etc/sc-qproject.env 2>/dev/null | cut -d= -f2- | tr -d '\r\n ' || true)"
  fi
  if [[ -z "${api_port}" && -f "${app_env}" ]]; then
    api_port="$(grep -m1 '^API_PORT=' "${app_env}" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ' || true)"
  fi
  [[ -z "${api_port}" ]] && api_port="8088"

  INSTALL_AUTH_TOKEN="${api_tok}"
  ZIVPN_HTTP_AUTH_TOKEN="${api_tok}"
  ZIVPN_HTTP_AUTH_URL="http://127.0.0.1:${api_port}/internal/zivpn-auth?token=${api_tok}"
  API_AUTH_TOKEN="${api_tok}"
  AUTH_TOKEN="${api_tok}"
  API_PORT="${api_port}"

  update_sc_env_var "API_AUTH_TOKEN" "${API_AUTH_TOKEN}"
  update_sc_env_var "AUTH_TOKEN" "${API_AUTH_TOKEN}"
  update_sc_env_var "API_PORT" "${API_PORT}"
  update_sc_env_var "ZIVPN_HTTP_AUTH_TOKEN" "${ZIVPN_HTTP_AUTH_TOKEN}"
  update_sc_env_var "ZIVPN_HTTP_AUTH_URL" "${ZIVPN_HTTP_AUTH_URL}"

  update_app_env_var "API_AUTH_TOKEN" "${API_AUTH_TOKEN}"
  update_app_env_var "AUTH_TOKEN" "${API_AUTH_TOKEN}"
  update_app_env_var "API_PORT" "${API_PORT}"

  if command -v sqlite3 >/dev/null 2>&1 && [[ -f "${DB_PATH}" ]]; then
    sql_key="$(printf '%s' "${API_AUTH_TOKEN}" | sed "s/'/''/g")"
    if ! sqlite3 "${DB_PATH}" "PRAGMA busy_timeout=10000; CREATE TABLE IF NOT EXISTS servers (id INTEGER PRIMARY KEY AUTOINCREMENT, key TEXT UNIQUE NOT NULL); DELETE FROM servers; INSERT INTO servers(\"key\") VALUES('${sql_key}');" >/dev/null; then
      echo "Peringatan: gagal menyamakan key tabel servers."
    fi
  fi

  if declare -F ensure_zivpn_config_schema >/dev/null 2>&1; then
    ensure_zivpn_config_schema || true
  fi

  echo "Sinkron token ZIVPN<->API: OK (port ${API_PORT}, token $(mask_secret "${API_AUTH_TOKEN}"))"
}
