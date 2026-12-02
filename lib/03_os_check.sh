# ==============================================================================
# lib/03_os_check.sh
# Cek OS, kapasitas Nginx, dan path Xray.
# Langkah install yang memanggil fungsi di bagian ini: (tidak dipanggil langsung; dipakai fungsi lain)
# Fungsi: sc_is_installed, unsupported_os_reason, tune_nginx_capacity, normalize_xray_paths_csv, build_nginx_ws_locations, tls_cert_domain
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

sc_is_installed() {
  if [[ "${UPDATE_SAFE_MODE:-0}" == "1" ]]; then return 0; fi
  [[ -f /etc/sc-qproject.env && -x /usr/local/sbin/menu-sc-qproject ]]
}

unsupported_os_reason() {
  local id ver major
  if [[ ! -f /etc/os-release ]]; then
    echo "OS tidak dikenali (/etc/os-release tidak ditemukan)."
    return 0
  fi
  id="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID:-}")" || id=""
  ver="$(. /etc/os-release 2>/dev/null; printf '%s' "${VERSION_ID:-0}")" || ver="0"
  major="${ver%%.*}"
  if [[ ! "${major}" =~ ^[0-9]+$ ]]; then major=0; fi
  case "${id}" in
    debian)
      if (( major < 12 )); then
        echo "Debian ${ver} tidak didukung. Pakai Debian 12 atau 13."
      fi
      ;;
    ubuntu)
      if (( major < 20 )); then
        echo "Ubuntu ${ver} tidak didukung. Minimal Ubuntu 20.04."
      fi
      ;;
    *)
      echo "OS ${id:-tidak dikenal} belum didukung. Pakai Debian 12 atau 13, atau Ubuntu 20.04 ke atas."
      ;;
  esac
  return 0
}

tune_nginx_capacity() {
  local nginx_conf wc rl nof
  nginx_conf="/etc/nginx/nginx.conf"
  [[ -f "${nginx_conf}" ]] || return 0

  wc="$(echo "${NGINX_WORKER_CONNECTIONS:-8192}" | tr -cd '0-9')"
  rl="$(echo "${NGINX_WORKER_RLIMIT_NOFILE:-200000}" | tr -cd '0-9')"
  nof="$(echo "${NGINX_SERVICE_LIMIT_NOFILE:-200000}" | tr -cd '0-9')"
  [[ -z "${wc}" || "${wc}" -lt 1024 ]] && wc="8192"
  [[ -z "${rl}" || "${rl}" -lt 65536 ]] && rl="200000"
  [[ -z "${nof}" || "${nof}" -lt 65536 ]] && nof="200000"

  # Biar adaptif ke core CPU server.
  sed -ri 's/^[[:space:]]*worker_processes[[:space:]]+[^;]+;/worker_processes auto;/' "${nginx_conf}" || true

  if grep -qE '^[[:space:]]*worker_rlimit_nofile[[:space:]]+[0-9]+;' "${nginx_conf}"; then
    sed -ri "s/^[[:space:]]*worker_rlimit_nofile[[:space:]]+[0-9]+;/worker_rlimit_nofile ${rl};/" "${nginx_conf}" || true
  else
    sed -ri "/^[[:space:]]*worker_processes[[:space:]]+auto;/a worker_rlimit_nofile ${rl};" "${nginx_conf}" || true
  fi

  sed -ri "0,/worker_connections[[:space:]]+[0-9]+[[:space:]]*;/{s/worker_connections[[:space:]]+[0-9]+[[:space:]]*;/worker_connections ${wc};/}" "${nginx_conf}" || true
  if ! grep -qE '^[[:space:]]*multi_accept[[:space:]]+on;' "${nginx_conf}"; then
    sed -ri "/worker_connections[[:space:]]+${wc}[[:space:]]*;/a\\    multi_accept on;" "${nginx_conf}" || true
  fi
  if ! grep -qE '^[[:space:]]*use[[:space:]]+epoll;' "${nginx_conf}"; then
    sed -ri "/worker_connections[[:space:]]+${wc}[[:space:]]*;/a\\    use epoll;" "${nginx_conf}" || true
  fi

  mkdir -p /etc/systemd/system/nginx.service.d
  cat > /etc/systemd/system/nginx.service.d/limits.conf <<EOF
[Service]
LimitNOFILE=${nof}
EOF
  systemctl daemon-reload || true
}

normalize_xray_paths_csv() {
  local raw fallback p normalized out
  raw="${1:-}"
  fallback="${2:-/}"
  out=""
  IFS=',' read -ra __xray_paths <<< "${raw}"
  for p in "${__xray_paths[@]}"; do
    normalized="$(echo "${p}" | tr -d '\r' | xargs)"
    [[ -z "${normalized}" ]] && continue
    [[ "${normalized}" != /* ]] && normalized="/${normalized}"
    normalized="/$(echo "${normalized}" | sed -E 's#^/+##; s#/+#/#g')"
    if [[ -z "${out}" ]]; then
      out="${normalized}"
    elif [[ ",${out}," != *",${normalized},"* ]]; then
      out="${out},${normalized}"
    fi
  done
  if [[ -z "${out}" ]]; then
    normalized="$(echo "${fallback}" | tr -d '\r' | xargs)"
    [[ -z "${normalized}" ]] && normalized="/"
    [[ "${normalized}" != /* ]] && normalized="/${normalized}"
    normalized="/$(echo "${normalized}" | sed -E 's#^/+##; s#/+#/#g')"
    out="${normalized}"
  fi
  echo "${out}"
}

build_nginx_ws_locations() {
  local paths_csv backend canonical path out
  paths_csv="${1:-}"
  backend="${2:-}"
  canonical="${3:-}"
  out=""
  [[ -z "${backend}" || -z "${canonical}" ]] && return 0
  IFS=',' read -ra __ws_paths <<< "${paths_csv}"
  for path in "${__ws_paths[@]}"; do
    path="$(echo "${path}" | xargs)"
    [[ -z "${path}" ]] && continue
    out+=$'    location '"${path}"$' {\n'
    out+=$'        access_log off;\n'
    out+=$'        proxy_redirect off;\n'
    if [[ "${path}" != "${canonical}" ]]; then
      out+=$'        rewrite ^ '"${canonical}"$' break;\n'
    fi
    out+=$'        proxy_pass http://127.0.0.1:'"${backend}"$';\n'
    out+=$'        proxy_http_version 1.1;\n'
    out+=$'        proxy_method GET;\n'
    out+=$'        proxy_set_header Upgrade "websocket";\n'
    out+=$'        proxy_set_header Connection "Upgrade";\n'
    out+=$'        proxy_set_header Host \\$host;\n'
    if flag_enabled "${XRAY_REAL_IP_ENABLE:-0}"; then
      out+=$'        proxy_set_header X-Forwarded-For \\$sc_xray_real_ip;\n'
      out+=$'        proxy_set_header X-SC-Real-IP-Proxy "1";\n'
    fi
    out+=$'        proxy_read_timeout 3600s;\n'
    out+=$'        proxy_send_timeout 3600s;\n'
    out+=$'        proxy_connect_timeout 60s;\n'
    out+=$'        proxy_buffering off;\n'
    out+=$'    }\n\n'
  done
  printf '%s' "${out}"
}

tls_cert_domain() {
  if flag_enabled "${WILDCARD_ENABLE:-0}" && [[ -n "${WILDCARD_BASE_DOMAIN:-}" ]]; then
    echo "${WILDCARD_BASE_DOMAIN}"
    return 0
  fi
  echo "${DOMAIN}"
  return 0
}
