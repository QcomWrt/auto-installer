# ==============================================================================
# lib/13_haproxy_zivpn.sh
# HAProxy TLS mux dan setup ZIVPN (binary, TLS, config).
# Langkah install yang memanggil fungsi di bagian ini: 14_haproxy_upgrade_paths, 15_zivpn_service
# Fungsi: setup_haproxy_tls_mux, resolve_zivpn_bin_url, ensure_zivpn_tls_assets, ensure_zivpn_config_schema, setup_zivpn_service_if_possible
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

setup_haproxy_tls_mux() {
  local pem haproxy_maxconn haproxy_nbthread haproxy_limit_nofile haproxy_log_option cores
  local xray_ws_backend_line xray_grpc_backend_line
  pem="$(prepare_haproxy_pem)" || {
    log "Gagal menyiapkan sertifikat HAProxy."
    return 1
  }
  haproxy_maxconn="$(echo "${HAPROXY_MAXCONN:-4096}" | tr -cd '0-9')"
  [[ -z "${haproxy_maxconn}" || "${haproxy_maxconn}" -lt 1024 ]] && haproxy_maxconn="4096"
  haproxy_nbthread="$(echo "${HAPROXY_NBTHREAD:-1}" | tr -cd '0-9')"
  [[ -z "${haproxy_nbthread}" || "${haproxy_nbthread}" -lt 1 ]] && haproxy_nbthread="1"
  cores="$(get_cpu_cores)"
  [[ -z "${cores}" || ! "${cores}" =~ ^[0-9]+$ || "${cores}" -lt 1 ]] && cores="1"
  [[ "${haproxy_nbthread}" -gt "${cores}" ]] && haproxy_nbthread="${cores}"
  [[ "${haproxy_nbthread}" -gt 8 ]] && haproxy_nbthread="8"
  [[ -z "${haproxy_nbthread}" || ! "${haproxy_nbthread}" =~ ^[0-9]+$ || "${haproxy_nbthread}" -lt 1 ]] && haproxy_nbthread="1"
  haproxy_limit_nofile="$(echo "${HAPROXY_SERVICE_LIMIT_NOFILE:-65536}" | tr -cd '0-9')"
  [[ -z "${haproxy_limit_nofile}" || "${haproxy_limit_nofile}" -lt 32768 ]] && haproxy_limit_nofile="65536"
  if flag_enabled "${HAPROXY_TCPLOG_ENABLE:-0}"; then
    haproxy_log_option="    option tcplog"
  else
    haproxy_log_option="    option dontlog-normal
    option log-separate-errors"
  fi
  if flag_enabled "${XRAY_REAL_IP_ENABLE:-0}"; then
    xray_ws_backend_line="    server nginx_local 127.0.0.1:8083 check inter 2s fall 3 rise 2 send-proxy-v2"
    if grep -q 'listen 127\.0\.0\.1:8082' /etc/nginx/sites-available/sc-qproject.conf 2>/dev/null; then
      xray_grpc_backend_line="    server nginx_grpc 127.0.0.1:8082 check inter 2s fall 3 rise 2 send-proxy-v2"
    else
      log "PERINGATAN: XRAY_REAL_IP_ENABLE=1 tapi Nginx belum punya listener 8082; HAProxy bk_grpc sementara memakai 8081."
      xray_grpc_backend_line="    server nginx_grpc 127.0.0.1:8081 check inter 2s fall 3 rise 2"
    fi
  else
    xray_ws_backend_line="    server nginx_local 127.0.0.1:8083 check inter 2s fall 3 rise 2 send-proxy-v2"
    xray_grpc_backend_line="    server nginx_grpc 127.0.0.1:8081 check inter 2s fall 3 rise 2"
  fi

  log "Setup HAProxy TLS mux di 443..."

  cat > /etc/haproxy/haproxy.cfg <<EOF
global
    # Level paling parah dibatasi ke alert. Tanpa itu, "backend ... has no server
    # available!" dikirim sebagai emerg dan journald menyiarkannya ke semua
    # terminal yang sedang login, termasuk layar menu dan layar install.
    log /dev/log local0 notice alert
    daemon
    maxconn ${haproxy_maxconn}
    nbthread ${haproxy_nbthread}
    # Kompatibilitas TLS maksimum (security lebih lemah) untuk klien lawas/HC.
    ssl-default-bind-ciphers DEFAULT:@SECLEVEL=0
    ssl-default-bind-ciphersuites TLS_AES_256_GCM_SHA384:TLS_AES_128_GCM_SHA256:TLS_CHACHA20_POLY1305_SHA256
    ssl-default-bind-options no-sslv3

defaults
    log global
    mode tcp
${haproxy_log_option}
    option dontlognull
    # Deteksi peer yang hilang tanpa memangkas timeout tunnel aktif 12 jam.
    option clitcpka
    option srvtcpka
    timeout connect 30s
    # WS tunnel perlu timeout panjang; 2m sering bikin koneksi putus sendiri.
    timeout client  12h
    timeout server  12h

frontend ft_443
    # Tetap longgar TLS, tapi paksa HTTP/1.1 agar WS (sshws/v2ray ws) tidak negosiasi h2.
    bind *:443 ssl crt ${pem} alpn h2,http/1.1 ssl-min-ver TLSv1.0 ssl-max-ver TLSv1.3
    tcp-request inspect-delay 5s
    tcp-request content accept if HTTP
    tcp-request content accept if WAIT_END
    acl is_h2_preface req.payload(0,14) -m str "PRI * HTTP/2.0"
    acl is_ssh_banner req.payload(0,4) -m str "SSH-"
    acl is_xray_httpupgrade req.payload(0,14) -m beg "GET /upvmess " "GET /upvmess?" "GET /upvless " "GET /upvless?" "GET /uptrojan " "GET /uptrojan?"
    acl is_xray_vmess req.payload(0,256),lower -m sub "get /vmess"
    acl is_xray_vmess_bug req.payload(0,256),lower -m sub "get /yourbug"
    acl is_xray_vless req.payload(0,256),lower -m sub "get /vless"
    acl is_xray_vless_bug req.payload(0,256),lower -m sub "get /yourbug/vless"
    acl is_xray_trojan req.payload(0,256),lower -m sub "get /trojan"
    acl is_xray_trojan_bug req.payload(0,256),lower -m sub "get /yourbug/trojan"
    acl is_api_vps req.payload(0,256),lower -m sub " /vps/"
    # Beberapa client HC mengirim baris CONNECT terfragmentasi / tidak persis di awal payload.
    # Gunakan deteksi lebih longgar agar SSL-only tetap masuk backend sshws.
    acl is_hc_connect req.payload(0,512),lower -m sub "connect "
    use_backend bk_grpc if is_h2_preface
    use_backend bk_mux if is_h2_preface || is_xray_vmess || is_xray_vmess_bug || is_xray_vless || is_xray_vless_bug || is_xray_trojan || is_xray_trojan_bug || is_api_vps
    use_backend bk_mux if is_xray_httpupgrade
    use_backend bk_sshws_tls if is_hc_connect
    use_backend bk_sshws_tls if is_ssh_banner
    # Default 443 diarahkan ke mux agar VMESS/VLESS/TROJAN WS tidak nyasar ke sshws.
    # SSH SSL-only tetap ditangani via route CONNECT (is_hc_connect) dan fallback nginx / -> 2082.
    default_backend bk_mux

backend bk_mux
    mode tcp
    # TLS terminasi di HAProxy, lalu HTTP/WS diteruskan langsung ke Nginx.
    # Ini menjaga jalur VMESS/VLESS WS stabil tanpa lewat sshws mux.
${xray_ws_backend_line}

backend bk_grpc
    mode tcp
    # Jalur khusus gRPC (HTTP/2) ke listener Nginx internal agar tidak mengganggu WS existing.
${xray_grpc_backend_line}

backend bk_sshws_tls
    mode tcp
    # Jalur khusus HTTP Custom SSL-only (payload CONNECT) langsung ke sshws mux.
    server sshws_local 127.0.0.1:2082 check inter 2s fall 3 rise 2 send-proxy
EOF

  if ! haproxy -c -f /etc/haproxy/haproxy.cfg; then
    log "ERROR: konfigurasi HAProxy tidak valid. HAProxy tidak di-reload/start; jalankan haproxy -c secara manual untuk melihat detailnya."
    return 1
  fi
  mkdir -p /etc/systemd/system/haproxy.service.d
  cat > /etc/systemd/system/haproxy.service.d/sc-qproject-order.conf <<EOF
[Unit]
After=network-online.target nginx.service sc-qproject-sshws.service
Wants=network-online.target nginx.service sc-qproject-sshws.service

[Service]
LimitNOFILE=${haproxy_limit_nofile}
EOF
  systemctl daemon-reload >/dev/null 2>&1 || true
  systemctl disable stunnel4 >/dev/null 2>&1 || true
  systemctl stop stunnel4 >/dev/null 2>&1 || true
  systemctl enable haproxy >/dev/null 2>&1 || true
  if systemctl is-active --quiet haproxy; then
    systemctl reload haproxy >/dev/null 2>&1 || systemctl restart haproxy >/dev/null 2>&1 || true
  else
    systemctl start haproxy >/dev/null 2>&1 || true
  fi
}

resolve_zivpn_bin_url() {
  if [[ -n "${ZIVPN_BIN_URL}" ]]; then
    echo "${ZIVPN_BIN_URL}"
    return 0
  fi

  local arch raw_arch
  raw_arch="$(uname -m)"
  case "${raw_arch}" in
    x86_64|amd64) arch="amd64" ;;
    aarch64|arm64) arch="arm64" ;;
    *)
      echo ""
      return 0
      ;;
  esac

  echo "https://github.com/zahidbd2/udp-zivpn/releases/download/${ZIVPN_RELEASE_TAG}/udp-zivpn-linux-${arch}"
  return 0
}

ensure_zivpn_tls_assets() {
  local cert key
  cert="/etc/zivpn/zivpn.crt"
  key="/etc/zivpn/zivpn.key"
  mkdir -p /etc/zivpn

  if [[ -s "${cert}" && -s "${key}" ]]; then
    chmod 644 "${cert}" >/dev/null 2>&1 || true
    chmod 600 "${key}" >/dev/null 2>&1 || true
    return 0
  fi

  log "Generate self-signed TLS untuk ZIVPN..."
  openssl req -x509 -nodes -newkey rsa:2048 -sha256 -days 3650 \
    -subj "/CN=${DOMAIN}" \
    -keyout "${key}" \
    -out "${cert}" >/dev/null 2>&1
  chmod 644 "${cert}" >/dev/null 2>&1 || true
  chmod 600 "${key}" >/dev/null 2>&1 || true
}

ensure_zivpn_config_schema() {
  local cfg listen cert key tmp auth_mode
  cfg="/etc/zivpn/config.json"
  cert="/etc/zivpn/zivpn.crt"
  key="/etc/zivpn/zivpn.key"
  listen=":${ZIVPN_LISTEN_PORT}"
  auth_mode="$(echo "${ZIVPN_AUTH_MODE:-http}" | tr '[:upper:]' '[:lower:]')"
  if [[ "${auth_mode}" != "passwords" ]]; then
    auth_mode="http"
  fi

  if [[ ! -f "${cfg}" ]]; then
    if [[ "${auth_mode}" == "http" ]]; then
      cat > "${cfg}" <<EOF
{
  "listen": "${listen}",
  "cert": "${cert}",
  "key": "${key}",
  "obfs": "zivpn",
  "auth": {
    "mode": "http",
    "type": "http",
    "url": "${ZIVPN_HTTP_AUTH_URL}",
    "http": {
      "url": "${ZIVPN_HTTP_AUTH_URL}",
      "insecure": true
    },
    "config": {
      "url": "${ZIVPN_HTTP_AUTH_URL}",
      "insecure": true
    }
  }
}
EOF
    else
      cat > "${cfg}" <<EOF
{
  "listen": "${listen}",
  "cert": "${cert}",
  "key": "${key}",
  "obfs": "zivpn",
  "auth": {
    "mode": "passwords",
    "config": []
  }
}
EOF
    fi
    return 0
  fi

  if ! command -v jq >/dev/null 2>&1; then
    log "jq tidak tersedia, skip auto-patch schema config ZIVPN."
    return 0
  fi

  tmp="$(mktemp)"
  if jq \
    --arg listen "${listen}" \
    --arg cert "${cert}" \
    --arg key "${key}" \
    --arg auth_mode "${auth_mode}" \
    --arg auth_url "${ZIVPN_HTTP_AUTH_URL}" \
    '
      .auth = (.auth // {}) |
      (
        if $auth_mode == "http" then
          .auth.mode = "http" |
          .auth.type = "http" |
          .auth.url = $auth_url |
          .auth.http = (.auth.http // {}) |
          .auth.http.url = $auth_url |
          .auth.http.insecure = true |
          .auth.config = (if (.auth.config | type) == "object" then .auth.config else {} end) |
          .auth.config.url = $auth_url |
          .auth.config.insecure = true
        else
          .auth.mode = (if ((.auth.mode | type) == "string" and .auth.mode != "") then .auth.mode else "passwords" end) |
          .auth.config = (if (.auth.config | type) == "array" then .auth.config else [] end)
        end
      ) |
      .listen = (if ((.listen | type) == "string" and .listen != "") then .listen else $listen end) |
      .cert = $cert |
      .key = $key |
      .obfs = (if ((.obfs | type) == "string" and .obfs != "") then .obfs else "zivpn" end) |
      del(.zivpn_udp)
    ' "${cfg}" > "${tmp}" 2>/dev/null; then
    mv -f "${tmp}" "${cfg}"
  else
    rm -f "${tmp}" >/dev/null 2>&1 || true
    log "Gagal patch schema config ZIVPN via jq, gunakan config lama."
  fi
}

setup_zivpn_service_if_possible() {
  local active_udp_backend
  mkdir -p /etc/zivpn
  ensure_zivpn_tls_assets
  ensure_zivpn_config_schema

  if command -v zivpn >/dev/null 2>&1; then
    log "Binary zivpn sudah ada."
  else
    local resolved_url
    resolved_url="$(resolve_zivpn_bin_url)"
    if [[ -z "${resolved_url}" ]]; then
      log "Arsitektur $(uname -m) belum didukung auto-download ZIVPN. Isi ZIVPN_BIN_URL manual."
    else
      log "Download binary zivpn: ${resolved_url}"
      if curl -fL --retry 5 --retry-delay 2 "${resolved_url}" -o /usr/local/bin/zivpn; then
        chmod +x /usr/local/bin/zivpn
      else
        log "Gagal download binary zivpn. Lanjut tanpa service ZIVPN."
      fi
    fi
  fi

  if command -v zivpn >/dev/null 2>&1; then
    if ! /usr/local/bin/zivpn --help >/dev/null 2>&1; then
      log "Peringatan: binary /usr/local/bin/zivpn terdeteksi tapi tidak bisa dijalankan normal."
    fi
  else
    log "Binary zivpn belum ada. Service ZIVPN tidak diaktifkan."
  fi

  if command -v zivpn >/dev/null 2>&1; then
    cat > /etc/systemd/system/${ZIVPN_SERVICE_NAME}.service <<EOF
[Unit]
Description=zivpn VPN Server
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/etc/zivpn
ExecStart=/usr/local/bin/zivpn server -c /etc/zivpn/config.json
Restart=always
RestartSec=3
Environment=ZIVPN_LOG_LEVEL=info
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    active_udp_backend="$(printf '%s' "${ACTIVE_UDP_BACKEND:-zivpn}" | tr '[:upper:]' '[:lower:]')"
    if [[ "${active_udp_backend}" != "udpcustom" && "${active_udp_backend}" != "udp-custom" && "${active_udp_backend}" != "udphc" ]]; then
      systemctl enable "${ZIVPN_SERVICE_NAME}" || true
      systemctl restart "${ZIVPN_SERVICE_NAME}" || true
    else
      log "Unit ZIVPN diperbarui tanpa dinyalakan karena backend aktif adalah UDPHC."
    fi
  fi
}
