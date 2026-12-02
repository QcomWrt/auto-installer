# ==============================================================================
# lib/20_realip_gates_ports.sh
# Manager real-IP Xray, service gate ON/OFF, port tambahan.
# Langkah install yang memanggil fungsi di bagian ini: 38b_service_gate
# Fungsi: install_xray_realip_manager, install_service_gate_manager, apply_service_gates, install_extra_ports_manager
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

install_xray_realip_manager() {
  cat > /usr/local/sbin/sc-qproject-xray-realip <<'XRAY_REALIP_MANAGER_EOF'
#!/usr/bin/env bash
set -euo pipefail

NGINX_CONF="/etc/nginx/sites-available/sc-qproject.conf"
HAPROXY_CONF="/etc/haproxy/haproxy.cfg"
XRAY_CONF="/usr/local/etc/xray/config.json"
SC_ENV="/etc/sc-qproject.env"
APP_ENV="/opt/sc-qproject/.env"
BACKUP_ROOT="/var/lib/sc-qproject/xray-realip-backups"
LATEST_FILE="${BACKUP_ROOT}/LATEST"

die() { echo "[xray-realip] ERROR: $*" >&2; exit 1; }
log_realip() { echo "[xray-realip] $*"; }

require_root() {
  [[ "$(id -u)" -eq 0 ]] || die "jalankan sebagai root"
}

set_env_value() {
  local file="$1" key="$2" value="$3" tmp
  mkdir -p "$(dirname "${file}")"
  [[ -f "${file}" ]] || : > "${file}"
  tmp="$(mktemp "$(dirname "${file}")/.xray-realip-env.XXXXXX")"
  awk -F= -v key="${key}" -v value="${value}" '
    BEGIN { done=0 }
    $1==key { if (!done) print key "=" value; done=1; next }
    { print }
    END { if (!done) print key "=" value }
  ' "${file}" > "${tmp}"
  chmod --reference="${file}" "${tmp}" 2>/dev/null || chmod 600 "${tmp}"
  chown --reference="${file}" "${tmp}" 2>/dev/null || true
  mv -f "${tmp}" "${file}"
}

create_backup() {
  local reason="${1:-manual}" stamp dir
  stamp="$(date -u +%Y%m%dT%H%M%SZ)-$$"
  dir="${BACKUP_ROOT}/${stamp}"
  mkdir -p "${dir}"
  [[ -f "${NGINX_CONF}" ]] && cp -a "${NGINX_CONF}" "${dir}/nginx.conf"
  [[ -f "${HAPROXY_CONF}" ]] && cp -a "${HAPROXY_CONF}" "${dir}/haproxy.cfg"
  [[ -f "${XRAY_CONF}" ]] && cp -a "${XRAY_CONF}" "${dir}/xray-config.json"
  [[ -f "${SC_ENV}" ]] && cp -a "${SC_ENV}" "${dir}/sc.env"
  [[ -f "${APP_ENV}" ]] && cp -a "${APP_ENV}" "${dir}/app.env"
  printf 'reason=%s\ncreated_at=%s\n' "${reason}" "$(date -u +%FT%TZ)" > "${dir}/meta"
  printf '%s\n' "${dir}" > "${LATEST_FILE}"
  chmod 700 "${dir}"
  printf '%s\n' "${dir}"
}

xray_test_config() {
  local bin=""
  for candidate in /usr/local/bin/xray /usr/bin/xray "$(command -v xray 2>/dev/null || true)"; do
    if [[ -n "${candidate}" && -x "${candidate}" ]]; then bin="${candidate}"; break; fi
  done
  [[ -n "${bin}" ]] || return 1
  "${bin}" run -test -config "${XRAY_CONF}" >/dev/null 2>&1 || \
    "${bin}" -test -config "${XRAY_CONF}" >/dev/null 2>&1
}

validate_all() {
  nginx -t >/dev/null 2>&1 || return 1
  haproxy -c -f "${HAPROXY_CONF}" >/dev/null 2>&1 || return 1
  jq -e . "${XRAY_CONF}" >/dev/null 2>&1 || return 1
  xray_test_config || return 1
}

reload_stack() {
  systemctl reload nginx >/dev/null 2>&1 || return 1
  systemctl reload haproxy >/dev/null 2>&1 || systemctl restart haproxy >/dev/null 2>&1 || return 1
  systemctl restart xray >/dev/null 2>&1 || return 1
  systemctl try-restart sc-qproject-api >/dev/null 2>&1 || true
  systemctl is-active --quiet nginx haproxy xray
}

restore_backup() {
  local dir="$1" resolved
  [[ -n "${dir}" && -d "${dir}" ]] || die "backup tidak ditemukan: ${dir:-kosong}"
  resolved="$(realpath -e "${dir}")"
  case "${resolved}" in
    "$(realpath -m "${BACKUP_ROOT}")"/*) ;;
    *) die "path backup di luar ${BACKUP_ROOT}" ;;
  esac
  [[ -f "${resolved}/nginx.conf" ]] && cp -a "${resolved}/nginx.conf" "${NGINX_CONF}"
  [[ -f "${resolved}/haproxy.cfg" ]] && cp -a "${resolved}/haproxy.cfg" "${HAPROXY_CONF}"
  [[ -f "${resolved}/xray-config.json" ]] && cp -a "${resolved}/xray-config.json" "${XRAY_CONF}"
  [[ -f "${resolved}/sc.env" ]] && cp -a "${resolved}/sc.env" "${SC_ENV}"
  [[ -f "${resolved}/app.env" ]] && cp -a "${resolved}/app.env" "${APP_ENV}"
  validate_all || die "config backup tidak valid; service tidak direload"
  reload_stack || die "config kembali tetapi reload service belum sehat"
  log_realip "Rollback berhasil: ${resolved}"
}

patch_nginx_realip() {
  local tmp have_map have_ws have_grpc
  have_map=0; have_ws=0; have_grpc=0
  grep -q 'map[[:space:]]\+\$sc_sshws_real_ip[[:space:]]\+\$sc_xray_real_ip' "${NGINX_CONF}" && have_map=1 || true
  grep -q 'listen[[:space:]]\+127\.0\.0\.1:8083[[:space:]].*proxy_protocol' "${NGINX_CONF}" && have_ws=1 || true
  grep -q 'listen[[:space:]]\+127\.0\.0\.1:8082[[:space:]].*proxy_protocol' "${NGINX_CONF}" && have_grpc=1 || true
  tmp="$(mktemp "$(dirname "${NGINX_CONF}")/.sc-xray-realip-nginx.XXXXXX")"
  awk -v have_map="${have_map}" -v have_ws="${have_ws}" -v have_grpc="${have_grpc}" '
    function print_map() {
      print "map $sc_sshws_real_ip $sc_xray_real_ip {";
      print "    default $sc_sshws_real_ip;";
      print "}";
      print "";
    }
    # Semua location yang diteruskan ke Xray: ws, grpc, httpupgrade (/up*),
    # XHTTP (/xhvless), dan /yourbug. Location yang terlewat tidak mendapat
    # header IP asli, padahal inbound-nya sudah mempercayai header itu.
    function is_xray_location(line) {
      return line ~ /^[[:space:]]*location[[:space:]]+\/(up)?(vmess|vless|trojan)(-grpc)?([[:space:]]|\{)/ ||
        line ~ /^[[:space:]]*location[[:space:]]+\/xhvless([[:space:]]|\{)/ ||
        line ~ /^[[:space:]]*location[[:space:]]+\/yourbug(\/(vless|trojan))?([[:space:]]|\{)/;
    }
    function brace_delta(line, work, opens, closes) {
      work=line; opens=gsub(/\{/, "", work);
      work=line; closes=gsub(/\}/, "", work);
      return opens-closes;
    }
    {
      # Buang dua map Xray lama yang mempercayai CF-Connecting-IP tanpa
      # memverifikasi bahwa peer memang berasal dari jaringan Cloudflare.
      if (!skip_old_map && ($0 ~ /^map[[:space:]]+\$proxy_protocol_addr[[:space:]]+\$sc_xray_client_ip[[:space:]]*\{/ ||
                            $0 ~ /^map[[:space:]]+\$http_cf_connecting_ip[[:space:]]+\$sc_xray_real_ip[[:space:]]*\{/)) {
        skip_old_map=1;
        next;
      }
      if (skip_old_map) {
        if ($0 ~ /^}[[:space:]]*$/) skip_old_map=0;
        next;
      }
      if ($0 ~ /^[[:space:]]*location[[:space:]]+/) {
        in_xray_location=is_xray_location($0);
        location_depth=0;
      }
      if (in_xray_location && $0 ~ /^[[:space:]]*(proxy_set_header|grpc_set_header)[[:space:]]+X-Forwarded-For[[:space:]]+/) {
        next;
      }
      if (in_xray_location && $0 ~ /^[[:space:]]*(proxy_set_header|grpc_set_header)[[:space:]]+X-SC-Real-IP-Proxy[[:space:]]+/) {
        next;
      }
      if (!have_map && !map_added && $0 ~ /^server[[:space:]]*\{/) { print_map(); map_added=1; }
      print;
      if (!have_ws && !ws_added && $0 ~ /^[[:space:]]*listen[[:space:]]+80[[:space:]]*;/) {
        print "    listen 127.0.0.1:8083 proxy_protocol;"; ws_added=1;
      }
      if (!have_grpc && !grpc_added && $0 ~ /^[[:space:]]*listen[[:space:]]+127\.0\.0\.1:8081([[:space:]]|;)/) {
        print "    listen 127.0.0.1:8082 proxy_protocol http2;"; grpc_added=1;
      }
      if (in_xray_location && $0 ~ /^[[:space:]]*proxy_set_header[[:space:]]+Host[[:space:]]+/) {
        print "        proxy_set_header X-Forwarded-For $sc_xray_real_ip;";
        print "        proxy_set_header X-SC-Real-IP-Proxy \"1\";";
      }
      if (in_xray_location && $0 ~ /^[[:space:]]*grpc_set_header[[:space:]]+Host[[:space:]]+/) {
        print "        grpc_set_header X-Forwarded-For $sc_xray_real_ip;";
        print "        grpc_set_header X-SC-Real-IP-Proxy \"1\";";
      }
      if (in_xray_location) {
        location_depth+=brace_delta($0);
        if (location_depth<=0) { in_xray_location=0; location_depth=0; }
      }
    }
  ' "${NGINX_CONF}" > "${tmp}"
  chmod --reference="${NGINX_CONF}" "${tmp}" 2>/dev/null || chmod 644 "${tmp}"
  chown --reference="${NGINX_CONF}" "${tmp}" 2>/dev/null || true
  mv -f "${tmp}" "${NGINX_CONF}"
}

patch_haproxy_mode() {
  local mode="$1" tmp
  tmp="$(mktemp "$(dirname "${HAPROXY_CONF}")/.sc-xray-realip-haproxy.XXXXXX")"
  awk -v mode="${mode}" '
    $1=="server" && $2=="nginx_local" {
      print "    server nginx_local 127.0.0.1:8083 check inter 2s fall 3 rise 2 send-proxy-v2";
      next;
    }
    $1=="server" && $2=="nginx_grpc" {
      if (mode=="enable") print "    server nginx_grpc 127.0.0.1:8082 check inter 2s fall 3 rise 2 send-proxy-v2";
      else print "    server nginx_grpc 127.0.0.1:8081 check inter 2s fall 3 rise 2";
      next;
    }
    { print }
  ' "${HAPROXY_CONF}" > "${tmp}"
  chmod --reference="${HAPROXY_CONF}" "${tmp}" 2>/dev/null || chmod 644 "${tmp}"
  chown --reference="${HAPROXY_CONF}" "${tmp}" 2>/dev/null || true
  mv -f "${tmp}" "${HAPROXY_CONF}"
}

patch_xray_mode() {
  local mode="$1" tmp filter
  tmp="$(mktemp "$(dirname "${XRAY_CONF}")/.sc-xray-realip-xray.XXXXXX")"
  if [[ "${mode}" == "enable" ]]; then
    filter='.inbounds |= map(if ((.streamSettings.network // "") == "ws") or ((.streamSettings.network // "") == "grpc") or ((.streamSettings.network // "") == "httpupgrade") or ((.streamSettings.network // "") == "xhttp") then .streamSettings.sockopt = ((.streamSettings.sockopt // {}) + {"trustedXForwardedFor":["X-SC-Real-IP-Proxy"]}) else . end)'
  else
    filter='.inbounds |= map(if ((.streamSettings.network // "") == "ws") or ((.streamSettings.network // "") == "grpc") or ((.streamSettings.network // "") == "httpupgrade") or ((.streamSettings.network // "") == "xhttp") then del(.streamSettings.sockopt.trustedXForwardedFor) else . end)'
  fi
  jq "${filter}" "${XRAY_CONF}" > "${tmp}"
  chmod --reference="${XRAY_CONF}" "${tmp}" 2>/dev/null || chmod 644 "${tmp}"
  chown --reference="${XRAY_CONF}" "${tmp}" 2>/dev/null || true
  mv -f "${tmp}" "${XRAY_CONF}"
}

apply_mode() {
  local mode="$1" backup
  require_root
  command -v jq >/dev/null 2>&1 || die "jq tidak tersedia"
  command -v nginx >/dev/null 2>&1 || die "nginx tidak tersedia"
  command -v haproxy >/dev/null 2>&1 || die "haproxy tidak tersedia"
  [[ -f "${NGINX_CONF}" && -f "${HAPROXY_CONF}" && -f "${XRAY_CONF}" ]] || die "config Nginx/HAProxy/Xray belum lengkap"

  backup="$(create_backup "xray-realip-${mode}")"
  log_realip "Backup: ${backup}"
  if [[ "${mode}" == "enable" ]]; then
    for port in 8083 8082; do
      if ss -H -lntp 2>/dev/null | awk -v p=":${port}" '$4 ~ (p "$") && $0 !~ /nginx/ { found=1 } END { exit(found ? 0 : 1) }'; then
        restore_backup "${backup}" >/dev/null 2>&1 || true
        die "port internal ${port} sedang dipakai proses lain"
      fi
    done
    patch_nginx_realip
  fi
  patch_haproxy_mode "${mode}"
  patch_xray_mode "${mode}"

  if ! validate_all; then
    restore_backup "${backup}" >/dev/null 2>&1 || true
    die "validasi config gagal; otomatis dikembalikan ke backup"
  fi
  set_env_value "${SC_ENV}" XRAY_REAL_IP_ENABLE "$([[ "${mode}" == "enable" ]] && echo 1 || echo 0)"
  set_env_value "${APP_ENV}" XRAY_REAL_IP_ENABLE "$([[ "${mode}" == "enable" ]] && echo 1 || echo 0)"
  if ! reload_stack; then
    restore_backup "${backup}" >/dev/null 2>&1 || true
    die "reload service gagal; rollback otomatis sudah dicoba"
  fi
  rm -f /run/sc-qproject/xray-live.* >/dev/null 2>&1 || true
  log_realip "Mode ${mode} berhasil diterapkan. Xray direstart satu kali agar sesi reconnect dengan IP asli."
}

show_status() {
  local env_mode="0" route="legacy" trusted="no" cf_trust="no" ws_listener="no" grpc_listener="no"
  if [[ -f "${SC_ENV}" ]]; then
    env_mode="$(awk -F= '$1=="XRAY_REAL_IP_ENABLE" {v=$2} END {print v+0}' "${SC_ENV}")"
  fi
  grep -q 'server nginx_local 127\.0\.0\.1:8083 .*send-proxy' "${HAPROXY_CONF}" 2>/dev/null && route="proxy-ip" || true
  [[ "${env_mode}" == "1" && "${route}" == "proxy-ip" ]] && route="real-ip"
  jq -e '.inbounds[]? | select(((.streamSettings.network // "") == "ws") or ((.streamSettings.network // "") == "grpc") or ((.streamSettings.network // "") == "httpupgrade") or ((.streamSettings.network // "") == "xhttp")) | select((.streamSettings.sockopt.trustedXForwardedFor // []) | index("X-SC-Real-IP-Proxy"))' "${XRAY_CONF}" >/dev/null 2>&1 && trusted="yes" || true
  grep -q 'sc-qproject-trusted-realip-v2' "${NGINX_CONF}" 2>/dev/null && cf_trust="cloudflare-only" || true
  ss -H -lnt 2>/dev/null | awk '$4 ~ /:8083$/ {ok=1} END {exit(ok?0:1)}' && ws_listener="yes" || true
  ss -H -lnt 2>/dev/null | awk '$4 ~ /:8082$/ {ok=1} END {exit(ok?0:1)}' && grpc_listener="yes" || true
  echo "XRAY_REAL_IP_ENABLE=${env_mode}"
  echo "haproxy_route=${route}"
  echo "xray_trusted_header=${trusted}"
  echo "nginx_cf_header_trust=${cf_trust}"
  echo "nginx_proxy_listener_8083=${ws_listener}"
  echo "nginx_grpc_listener_8082=${grpc_listener}"
  echo "nginx=$(systemctl is-active nginx 2>/dev/null || true) haproxy=$(systemctl is-active haproxy 2>/dev/null || true) xray=$(systemctl is-active xray 2>/dev/null || true)"
}

case "${1:-status}" in
  enable) apply_mode enable ;;
  disable) apply_mode disable ;;
  status) show_status ;;
  test)
    validate_all || die "validasi config gagal"
    show_status
    if [[ -x /usr/local/sbin/sc-qproject-xray-live ]]; then
      echo "--- akun/IP terbaru ---"
      /usr/local/sbin/sc-qproject-xray-live rows-v2 2>/dev/null || true
    fi
    ;;
  rollback)
    require_root
    target="${2:-}"
    if [[ -z "${target}" && -f "${LATEST_FILE}" ]]; then target="$(head -n1 "${LATEST_FILE}")"; fi
    restore_backup "${target}"
    ;;
  *)
    echo "Usage: sc-qproject-xray-realip {enable|disable|status|test|rollback [backup-dir]}"
    exit 1
    ;;
esac
XRAY_REALIP_MANAGER_EOF
  bash -n /usr/local/sbin/sc-qproject-xray-realip
  chmod 700 /usr/local/sbin/sc-qproject-xray-realip
}

install_service_gate_manager() {
  cat > /usr/local/sbin/sc-qproject-service-gate <<'SERVICE_GATE_EOF'
#!/usr/bin/env bash
# ON/OFF layanan SC QPROJECT (menu ON/OFF LAYANAN).
#
# Layanan dimatikan dengan menolak trafiknya di iptables, bukan dengan
# stop/mask service systemd. Watchdog, update, dan restart chain tetap melihat
# semua service sehat sehingga tidak ada yang menyalakannya lagi, dan layanan
# lain tidak ikut terputus:
# - ssh    : 127.0.0.1:2082 (sshws: SSH-WS dan SSL/CONNECT lewat HAProxy/nginx),
#            port Dropbear publik, dan port listen SlowDNS (kalau aktif).
#            Port sshd (22) tidak pernah ditutup supaya admin tetap bisa masuk.
# - vmess/vless/trojan : port inbound Xray lokal (ws, grpc, httpupgrade,
#            xhttp) yang dituju nginx. Xray tidak direstart.
# - udp    : port listen ZIVPN/UDP Custom.
# - xhttp  : bukan gerbang firewall. XRAY_XHTTP_ENABLE menambah/menghapus
#            inbound, jadi Xray direstart sekali lewat API.
# Semua layanan ON berarti tidak ada rule sama sekali.
set -euo pipefail

SC_ENV="/etc/sc-qproject.env"
XRAY_CONF="/usr/local/etc/xray/config.json"
LOCK_FILE="/run/sc-qproject-service-gate.lock"
CHAIN_OUT="SCQPROJECT_SVC_OUT"
CHAIN_IN="SCQPROJECT_SVC_IN"
SERVICES=(ssh vmess vless trojan udp xhttp)
SSHWS_PORT="2082"
VMESS_PORTS="10001,11001,10004"
VLESS_PORTS="10002,11002,10005,12002"
TROJAN_PORTS="10003,11003,10006"
RULES_OUT=()
RULES_IN=()

die() { echo "Gagal: $*" >&2; exit 1; }

acquire_lock() {
  command -v flock >/dev/null 2>&1 || return 0
  exec 9>"${LOCK_FILE}"
  flock -w 60 9 || die "proses lain sedang mengubah status layanan"
}

app_env_path() {
  local dir
  dir="$(systemctl show sc-qproject-api -p WorkingDirectory --value 2>/dev/null || true)"
  if [[ -n "${dir}" && -f "${dir}/.env" ]]; then
    echo "${dir}/.env"
    return 0
  fi
  for dir in /opt/sc-qproject /opt/potato-compat; do
    if [[ -f "${dir}/.env" ]]; then
      echo "${dir}/.env"
      return 0
    fi
  done
  echo ""
}

env_get() {
  local file="$1" key="$2"
  [[ -n "${file}" && -r "${file}" ]] || return 0
  sed -n "s/^${key}=//p" "${file}" | tail -n1 | tr -d "\r\"'[:space:]"
}

set_env_value() {
  local file="$1" key="$2" value="$3" tmp
  [[ -n "${file}" ]] || return 0
  mkdir -p "$(dirname "${file}")"
  [[ -f "${file}" ]] || : > "${file}"
  tmp="$(mktemp "$(dirname "${file}")/.sc-service-gate-env.XXXXXX")"
  awk -F= -v key="${key}" -v value="${value}" '
    BEGIN { done=0 }
    $1==key { if (!done) print key "=" value; done=1; next }
    { print }
    END { if (!done) print key "=" value }
  ' "${file}" > "${tmp}"
  chmod --reference="${file}" "${tmp}" 2>/dev/null || chmod 600 "${tmp}"
  chown --reference="${file}" "${tmp}" 2>/dev/null || true
  mv -f "${tmp}" "${file}"
}

write_flag() {
  local key="$1" value="$2"
  set_env_value "${SC_ENV}" "${key}" "${value}"
  set_env_value "$(app_env_path)" "${key}" "${value}"
}

flag_on() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    1|true|yes|on) return 0 ;;
  esac
  return 1
}

service_key() {
  case "$1" in
    ssh) echo "SERVICE_SSH_ENABLE" ;;
    vmess) echo "SERVICE_VMESS_ENABLE" ;;
    vless) echo "SERVICE_VLESS_ENABLE" ;;
    trojan) echo "SERVICE_TROJAN_ENABLE" ;;
    udp) echo "SERVICE_UDP_ENABLE" ;;
    xhttp) echo "XRAY_XHTTP_ENABLE" ;;
    *) return 1 ;;
  esac
}

service_enabled() {
  local key value
  key="$(service_key "$1")" || return 1
  value="$(env_get "${SC_ENV}" "${key}")"
  if [[ -z "${value}" ]]; then
    if [[ "$1" == "xhttp" ]]; then value="0"; else value="1"; fi
  fi
  flag_on "${value}"
}

listen_ports_of() {
  local out
  out="$(ss -H -lntp 2>/dev/null || true)"
  awk -v proc="\"$1\"" 'index($0, proc) { a=$4; sub(/^.*:/, "", a); print a }' <<< "${out}"
}

tcp_listening() {
  local out
  out="$(ss -H -lnt 2>/dev/null || true)"
  awk -v want="$1" '{ a=$4; sub(/^.*:/, "", a); if (a == want) f=1 } END { exit(f ? 0 : 1) }' <<< "${out}"
}

# stdin: satu port per baris. Hasil: "a,b,c" urut, unik, valid, tanpa port
# yang dilindungi ($1, dipisah spasi).
join_ports() {
  sort -n | awk -v prot=" $1 " '
    /^[0-9]+$/ && $1 >= 1 && $1 <= 65535 && index(prot, " " $1 " ") == 0 && !seen[$1]++ {
      out = out (out == "" ? "" : ",") $1
    }
    END { print out }'
}

# DROPBEAR_PORT=22 atau salah konfigurasi lain tidak boleh mengunci admin
# dari VPS, jadi port yang dipakai sshd selalu dikecualikan.
dropbear_ports() {
  local app_env main alt protected
  app_env="$(app_env_path)"
  main="$(env_get "${SC_ENV}" DROPBEAR_PORT)"
  alt="$(env_get "${app_env}" DROPBEAR_ALT_PORT)"
  protected="22 $(listen_ports_of sshd | tr '\n' ' ')"
  {
    printf '%s\n%s\n' "${main:-109}" "${alt:-143}"
    listen_ports_of dropbear
  } | join_ports "${protected}"
}

udp_ports() {
  local f p found=""
  for f in /etc/zivpn/config.json /root/udp/config.json; do
    [[ -r "${f}" ]] || continue
    p="$(sed -n 's/.*"listen"[[:space:]]*:[[:space:]]*"[^"]*:\([0-9][0-9]*\)".*/\1/p' "${f}" | head -n1)"
    if [[ -n "${p}" ]]; then found+="${p}"$'\n'; fi
  done
  if [[ -z "${found}" ]]; then found="5667"$'\n'; fi
  printf '%s' "${found}" | join_ports "53 67 68 123"
}

# SlowDNS membawa sesi SSH, jadi ikut tertutup saat SSH OFF. UDP 53 publik
# dialihkan ke port listen dnstt sebelum INPUT, jadi port itu yang ditolak.
slowdns_port() {
  local f="${SLOWDNS_STATE_FILE:-/var/lib/sc-qproject/slowdns.state}" port
  [[ -r "${f}" ]] || return 0
  [[ "$(sed -n 's/^ENABLED=//p' "${f}" | tail -n1)" == "1" ]] || return 0
  # Port dipakai bersama SlowDNS Xray (sc-fast12): jangan ditutup. Jalur SSH
  # ditolak dnstt sendiri lewat ROUTE_SSH=0 di file state, tanpa restart.
  if [[ "$(sed -n 's/^ROUTE_XRAY=//p' "${f}" | tail -n1)" == "1" ]]; then
    return 0
  fi
  port="$(sed -n 's/^LISTEN=//p' "${f}" | tail -n1 | tr -cd '0-9')"
  printf '%s' "${port}" | join_ports "53 67 68 123"
}

# Bind langsung SlowDNS (V.QPJ.136): query ke IP:53 tidak lewat REDIRECT, jadi
# tidak tertutup oleh rule port listen. Yang ditolak hanya query UDP 53 yang
# di-NOTRACK helper SlowDNS (UNTRACKED), bukan DNS lain di VPS.
slowdns_direct_active() {
  local f="${SLOWDNS_STATE_FILE:-/var/lib/sc-qproject/slowdns.state}"
  [[ -r "${f}" ]] || return 1
  [[ "$(sed -n 's/^ENABLED=//p' "${f}" | tail -n1)" == "1" ]] || return 1
  [[ "$(sed -n 's/^ROUTE_XRAY=//p' "${f}" | tail -n1)" != "1" ]] || return 1
  [[ -n "$(sed -n 's/^DIRECT=//p' "${f}" | tail -n1 | tr -cd '0-9.,')" ]]
}

xray_rule() {
  printf -- '-o lo -p tcp -d 127.0.0.1 -m multiport --dports %s -m comment --comment sc-svc-%s -j REJECT --reject-with tcp-reset' "$2" "$1"
}

# Nama komentar hanya [a-z0-9-] supaya iptables -S mencetaknya tanpa kutip.
build_rules() {
  local ports
  RULES_OUT=()
  RULES_IN=()
  if ! service_enabled ssh; then
    RULES_OUT+=("-o lo -p tcp -d 127.0.0.1 --dport ${SSHWS_PORT} -m comment --comment sc-svc-ssh -j REJECT --reject-with tcp-reset")
    ports="$(dropbear_ports)"
    if [[ -n "${ports}" ]]; then
      RULES_IN+=("! -i lo -p tcp -m multiport --dports ${ports} -m comment --comment sc-svc-ssh -j REJECT --reject-with tcp-reset")
    fi
    ports="$(slowdns_port)"
    if [[ -n "${ports}" ]]; then
      RULES_IN+=("! -i lo -p udp -m multiport --dports ${ports} -m comment --comment sc-svc-ssh -j DROP")
    fi
    if slowdns_direct_active; then
      RULES_IN+=("! -i lo -p udp -m udp --dport 53 -m conntrack --ctstate UNTRACKED -m comment --comment sc-svc-ssh -j DROP")
    fi
  fi
  if ! service_enabled vmess; then RULES_OUT+=("$(xray_rule vmess "${VMESS_PORTS}")"); fi
  if ! service_enabled vless; then RULES_OUT+=("$(xray_rule vless "${VLESS_PORTS}")"); fi
  if ! service_enabled trojan; then RULES_OUT+=("$(xray_rule trojan "${TROJAN_PORTS}")"); fi
  if ! service_enabled udp; then
    ports="$(udp_ports)"
    if [[ -n "${ports}" ]]; then
      RULES_IN+=("! -i lo -p udp -m multiport --dports ${ports} -m comment --comment sc-svc-udp -j DROP")
    fi
  fi
}

remove_chain() {
  local ipt="$1" parent="$2" chain="$3"
  "${ipt}" -w 10 -S "${chain}" >/dev/null 2>&1 || return 0
  while "${ipt}" -w 10 -D "${parent}" -j "${chain}" >/dev/null 2>&1; do :; done
  "${ipt}" -w 10 -F "${chain}" >/dev/null 2>&1 || true
  "${ipt}" -w 10 -X "${chain}" >/dev/null 2>&1 || true
}

# Rule lain (loop guard SSHWS, ACCEPT 80/443/109/143, ESTABLISHED) disisipkan
# di puncak chain. Gerbang harus di atas semuanya supaya sesi yang sudah
# tersambung juga terputus, jadi posisinya dicek tiap kali apply.
ensure_jump_first() {
  local ipt="$1" parent="$2" chain="$3" first
  first="$("${ipt}" -w 10 -S "${parent}" 2>/dev/null | sed -n '2p' || true)"
  [[ "${first}" == "-A ${parent} -j ${chain}" ]] && return 0
  while "${ipt}" -w 10 -D "${parent}" -j "${chain}" >/dev/null 2>&1; do :; done
  "${ipt}" -w 10 -I "${parent}" 1 -j "${chain}" || return 1
}

# sync_chain <iptables|ip6tables> <INPUT|OUTPUT> <chain> [spec...]
# Chain dibangun ulang hanya kalau tanda tangan isinya berubah, jadi apply
# berkala dari watchdog tidak membuka celah tanpa rule.
sync_chain() {
  local ipt="$1" parent="$2" chain="$3" sig current spec
  shift 3
  if (( $# == 0 )); then
    remove_chain "${ipt}" "${parent}" "${chain}"
    return 0
  fi
  sig="sc-svc-sig-$(printf '%s\n' "$@" | cksum | awk '{print $1}')"
  current="$("${ipt}" -w 10 -S "${chain}" 2>/dev/null || true)"
  if [[ "${current}" != *"${sig}"* ]]; then
    if [[ -z "${current}" ]]; then
      "${ipt}" -w 10 -N "${chain}" || return 1
    fi
    "${ipt}" -w 10 -F "${chain}" || return 1
    for spec in "$@"; do
      # shellcheck disable=SC2086
      "${ipt}" -w 10 -A "${chain}" ${spec} || return 1
    done
    "${ipt}" -w 10 -A "${chain}" -m comment --comment "${sig}" -j RETURN || return 1
  fi
  ensure_jump_first "${ipt}" "${parent}" "${chain}" || return 1
}

cmd_apply() {
  build_rules
  if ! command -v iptables >/dev/null 2>&1; then
    if (( ${#RULES_OUT[@]} + ${#RULES_IN[@]} > 0 )); then
      echo "Gagal: iptables tidak tersedia; layanan yang OFF belum bisa ditutup." >&2
      return 1
    fi
    return 0
  fi
  sync_chain iptables OUTPUT "${CHAIN_OUT}" ${RULES_OUT[@]+"${RULES_OUT[@]}"} || return 1
  sync_chain iptables INPUT "${CHAIN_IN}" ${RULES_IN[@]+"${RULES_IN[@]}"} || return 1
  # VPS dengan IPv6 mati di kernel tidak punya tabel ip6tables; lewati saja.
  if command -v ip6tables >/dev/null 2>&1 && ip6tables -w 10 -S INPUT >/dev/null 2>&1; then
    if ! sync_chain ip6tables INPUT "${CHAIN_IN}" ${RULES_IN[@]+"${RULES_IN[@]}"}; then
      echo "Peringatan: rule IPv6 layanan belum terpasang." >&2
    fi
  fi
  return 0
}

persist_rules() {
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
  fi
}

xray_bin() {
  local bin
  for bin in /usr/local/bin/xray /usr/bin/xray "$(command -v xray 2>/dev/null || true)"; do
    if [[ -n "${bin}" && -x "${bin}" ]]; then
      echo "${bin}"
      return 0
    fi
  done
  return 1
}

# Xray menentukan format config dari ekstensi file, jadi file uji wajib
# berakhiran .json (tanpa itu "run -test" selalu gagal).
xray_supports_xhttp() {
  local bin dir ok=1
  bin="$(xray_bin)" || return 1
  dir="$(mktemp -d /tmp/sc-xhttp-test.XXXXXX)"
  printf '%s\n' '{"inbounds":[{"listen":"127.0.0.1","port":12002,"protocol":"vless","settings":{"clients":[{"id":"00000000-0000-4000-8000-000000000000"}],"decryption":"none"},"streamSettings":{"network":"xhttp","security":"none","xhttpSettings":{"path":"/xhvless","scMaxBufferedPosts":16}}}],"outbounds":[{"protocol":"freedom"}]}' > "${dir}/config.json"
  if "${bin}" run -test -config "${dir}/config.json" >/dev/null 2>&1; then ok=0; fi
  rm -rf "${dir}"
  return "${ok}"
}

xhttp_in_config() {
  [[ -r "${XRAY_CONF}" ]] && grep -qF '"vless-xhttp"' "${XRAY_CONF}"
}

# XHTTP mengubah daftar inbound dan Xray tidak punya reload. Restart API
# membaca .env baru, lalu sinkronisasi saat start merender config dan
# me-restart Xray sekali. Ditunggu sampai Xray benar-benar memuatnya.
reload_xray_structure() {
  local want="$1" i
  systemctl restart sc-qproject-api >/dev/null 2>&1 || return 1
  for i in $(seq 1 45); do
    sleep 1
    systemctl is-active --quiet xray 2>/dev/null || continue
    tcp_listening 10001 || continue
    if [[ "${want}" == "1" ]]; then
      if xhttp_in_config && tcp_listening 12002; then return 0; fi
    else
      if ! xhttp_in_config && ! tcp_listening 12002; then return 0; fi
    fi
  done
  return 1
}

set_xhttp() {
  local value="$1" previous="$2"
  if [[ "${value}" == "${previous}" ]]; then
    echo "XHTTP sudah $([[ "${value}" == "1" ]] && echo ON || echo OFF)."
    return 0
  fi
  if [[ "${value}" == "1" ]] && ! xray_supports_xhttp; then
    die "binary Xray belum mendukung XHTTP (xray run -test menolak config); update Xray dulu"
  fi
  write_flag XRAY_XHTTP_ENABLE "${value}"
  if reload_xray_structure "${value}"; then
    echo "XHTTP sekarang $([[ "${value}" == "1" ]] && echo ON || echo OFF)."
    return 0
  fi
  write_flag XRAY_XHTTP_ENABLE "${previous}"
  reload_xray_structure "${previous}" || true
  die "Xray tidak sehat setelah XHTTP diubah; pengaturan dikembalikan ke semula"
}

# Jalur SlowDNS SSH/Xray mengikuti saklar layanan. Helper menulis ROUTE_* ke
# file state (dibaca dnstt tanpa restart) sebelum rule gerbang disusun, jadi
# keputusan menutup port SlowDNS memakai status jalur terbaru. Helper apply
# tidak memanggil gerbang, jadi tidak ada putaran saling panggil.
slowdns_routes_apply() {
  local bin="${SERVICE_GATE_SLOWDNS_BIN:-/usr/local/sbin/sc-qproject-slowdns}"
  if [[ -x "${bin}" ]]; then
    "${bin}" apply >/dev/null 2>&1 || true
  fi
  return 0
}

cmd_set() {
  local svc="${1:-}" want="${2:-}" key value previous
  key="$(service_key "${svc}")" || die "layanan tidak dikenal: ${svc:-kosong} (pilih: ${SERVICES[*]})"
  case "$(printf '%s' "${want}" | tr '[:upper:]' '[:lower:]')" in
    on|1|enable) value="1" ;;
    off|0|disable) value="0" ;;
    *) die "status harus on atau off" ;;
  esac
  if service_enabled "${svc}"; then previous="1"; else previous="0"; fi
  if [[ "${svc}" == "xhttp" ]]; then
    set_xhttp "${value}" "${previous}"
    return 0
  fi
  if [[ "${value}" == "0" ]] && ! command -v iptables >/dev/null 2>&1; then
    die "iptables tidak tersedia, layanan tidak bisa ditutup"
  fi
  write_flag "${key}" "${value}"
  slowdns_routes_apply
  if ! cmd_apply; then
    write_flag "${key}" "${previous}"
    slowdns_routes_apply
    cmd_apply || true
    die "rule iptables gagal dipasang; status ${svc} dikembalikan"
  fi
  persist_rules
  echo "Layanan ${svc} sekarang $([[ "${value}" == "1" ]] && echo ON || echo OFF)."
}

# Satu baris per layanan: "<nama> <ON|OFF> <detail>". Detail untuk layanan
# OFF: TERPASANG/BELUM (rule benar-benar aktif); untuk xhttp: INBOUND/-.
cmd_status() {
  local svc state detail rules parent chain
  rules=""
  if command -v iptables >/dev/null 2>&1; then
    rules="$(iptables -w 10 -S 2>/dev/null || true)"
  fi
  for svc in "${SERVICES[@]}"; do
    if service_enabled "${svc}"; then state="ON"; else state="OFF"; fi
    detail="-"
    if [[ "${svc}" == "xhttp" ]]; then
      if xhttp_in_config; then detail="INBOUND"; fi
    elif [[ "${state}" == "OFF" ]]; then
      if [[ "${svc}" == "udp" ]]; then parent="INPUT"; chain="${CHAIN_IN}"; else parent="OUTPUT"; chain="${CHAIN_OUT}"; fi
      if [[ "${rules}" == *"sc-svc-${svc}"* && "${rules}" == *"-A ${parent} -j ${chain}"* ]]; then
        detail="TERPASANG"
      else
        detail="BELUM"
      fi
    fi
    printf '%s %s %s\n' "${svc}" "${state}" "${detail}"
  done
}

case "${1:-status}" in
  status) cmd_status ;;
  apply) acquire_lock; cmd_apply ;;
  set) acquire_lock; cmd_set "${2:-}" "${3:-}" ;;
  *)
    echo "Usage: sc-qproject-service-gate {status|apply|set <ssh|vmess|vless|trojan|udp|xhttp> <on|off>}"
    exit 1
    ;;
esac
SERVICE_GATE_EOF
  bash -n /usr/local/sbin/sc-qproject-service-gate
  chmod 700 /usr/local/sbin/sc-qproject-service-gate
}

apply_service_gates() {
  if [[ ! -x /usr/local/sbin/sc-qproject-service-gate ]]; then
    install_service_gate_manager
  fi
  if ! /usr/local/sbin/sc-qproject-service-gate apply; then
    log "PERINGATAN: status ON/OFF layanan belum bisa diterapkan; watchdog akan mencoba lagi."
  fi
  return 0
}

install_extra_ports_manager() {
  mkdir -p /usr/local/sbin /var/lib/sc-qproject
  cat > /usr/local/sbin/sc-qproject-extra-ports <<'EXTRA_PORTS_EOF'
#!/usr/bin/env bash
# sc-qproject-extra-ports {apply|status|clear}
#
# - apply  : pasang/rapikan aturan REDIRECT sesuai EXTRA_TLS_PORTS dan
#            EXTRA_NTLS_PORTS. Dipanggil install/update, menu, dan tiap siklus
#            watchdog. Aturan hanya ditulis ulang kalau berbeda.
# - status : cetak hasil apply terakhir (port aktif dan port yang dilewati).
# - clear  : lepas semua aturan (dipakai uninstall).
#
# Port yang sedang dipakai program lain di alamat publik dilewati, supaya
# panel atau web milik pemilik VPS tidak ikut terambil. Listener 127.0.0.1
# (misalnya mux SSH-WS di 127.0.0.1:2082) tidak bentrok, karena REDIRECT di
# PREROUTING hanya berlaku untuk paket yang datang dari luar.
set -uo pipefail

ENV_FILE="${SC_ENV_FILE:-/etc/sc-qproject.env}"
CHAIN="SCQPROJECT_PORTS"
STATE_FILE="${EXTRA_PORTS_STATE_FILE:-/var/lib/sc-qproject/extra-ports.state}"
LOCK_FILE="${EXTRA_PORTS_LOCK_FILE:-/run/sc-qproject-extra-ports.lock}"
DEFAULT_TLS="8443,2053,2083,2087,2096"
DEFAULT_NTLS="8080,8880,2052,2082,2086,2095"

if [[ -f "${ENV_FILE}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${ENV_FILE}" >/dev/null 2>&1 || true
  set +a
fi

# "off"/"0"/"none" = mati; kosong = daftar bawaan.
port_list() {
  local raw="$1" fallback="$2" p out="" seen=","
  case "$(echo "${raw}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" in
    off|0|none|no|false) return 0 ;;
    "") raw="${fallback}" ;;
  esac
  for p in $(echo "${raw}" | tr ',;' '  '); do
    p="$(echo "${p}" | tr -cd '0-9')"
    [[ -n "${p}" ]] || continue
    p=$((10#${p}))
    (( p >= 1 && p <= 65535 )) || continue
    [[ "${seen}" == *",${p},"* ]] && continue
    seen+="${p},"
    out+="${out:+ }${p}"
  done
  printf '%s' "${out}"
}

# Port publik milik SC sendiri dan port sshd tidak pernah dialihkan.
reserved_ports() {
  printf '%s\n' 22 80 443 "${DROPBEAR_PORT:-109}" "${DROPBEAR_ALT_PORT:-143}" 109 143
  awk '$1 ~ /^LISTEN/ && /"sshd"/ { a=$4; sub(/.*:/, "", a); print a }' <<< "${LISTEN_DUMP}"
}

# Listener publik per port -> "port nama_proses". Loopback dilewati.
public_listeners() {
  awk '
    $1 !~ /^LISTEN/ { next }
    {
      addr=$4; port=addr; sub(/.*:/, "", port);
      host=substr(addr, 1, length(addr) - length(port) - 1);
      gsub(/^\[|\]$/, "", host); sub(/%.*/, "", host);
      if (host ~ /^127\./ || host == "::1" || host == "::ffff:127.0.0.1") next;
      name="-";
      if (match($0, /\(\("[^"]+"/)) name=substr($0, RSTART + 3, RLENGTH - 4);
      print port, name;
    }' <<< "${LISTEN_DUMP}"
}

# Ada listener IPv6 (atau dual-stack) di port target? Dipakai untuk memutuskan
# apakah aturan ip6tables berguna (HAProxy 443 saat ini hanya IPv4).
has_v6_listener() {
  local target="$1"
  awk -v t="${target}" '
    $1 ~ /^LISTEN/ { a=$4; p=a; sub(/.*:/, "", p); if (p == t && (a ~ /^\[/ || a ~ /^\*:/)) f=1 }
    END { exit !f }' <<< "${LISTEN_DUMP}"
}

desired_pairs() {
  local kind ports p target name
  local -A reserved=() busy=() taken=()
  for p in $(reserved_ports); do [[ "${p}" =~ ^[0-9]+$ ]] && reserved["${p}"]=1; done
  while read -r p name; do
    [[ "${p}" =~ ^[0-9]+$ ]] || continue
    [[ -n "${busy[${p}]:-}" ]] || busy["${p}"]="${name}"
  done < <(public_listeners)
  ACTIVE_TLS=""; ACTIVE_NTLS=""; SKIPPED=""; PAIRS=""
  for kind in tls ntls; do
    if [[ "${kind}" == "tls" ]]; then
      ports="$(port_list "${EXTRA_TLS_PORTS:-}" "${DEFAULT_TLS}")"; target=443
    else
      ports="$(port_list "${EXTRA_NTLS_PORTS:-}" "${DEFAULT_NTLS}")"; target=80
    fi
    for p in ${ports}; do
      if [[ -n "${reserved[${p}]:-}" ]]; then
        SKIPPED+="${SKIPPED:+,}${p}:port-sc"; continue
      fi
      if [[ -n "${taken[${p}]:-}" ]]; then
        SKIPPED+="${SKIPPED:+,}${p}:ganda"; continue
      fi
      if [[ -n "${busy[${p}]:-}" ]]; then
        SKIPPED+="${SKIPPED:+,}${p}:${busy[${p}]}"; continue
      fi
      taken["${p}"]=1
      PAIRS+="${p}>${target} "
      if [[ "${kind}" == "tls" ]]; then ACTIVE_TLS+="${ACTIVE_TLS:+,}${p}"; else ACTIVE_NTLS+="${ACTIVE_NTLS:+,}${p}"; fi
    done
  done
}

# Pasangan "port>target" yang terpasang di chain, urut sama dengan input.
current_pairs() {
  local tool="$1"
  "${tool}" -w 10 -t nat -S "${CHAIN}" 2>/dev/null | awk '
    $1 == "-A" {
      d=""; t="";
      for (i = 1; i <= NF; i++) {
        if ($i == "--dport") d=$(i + 1);
        if ($i == "--to-ports") t=$(i + 1);
      }
      if (d != "" && t != "") printf "%s>%s ", d, t;
    }'
}

remove_jumps() {
  local tool="$1"
  while "${tool}" -w 10 -t nat -D PREROUTING -p tcp -m addrtype --dst-type LOCAL -j "${CHAIN}" >/dev/null 2>&1; do :; done
  while "${tool}" -w 10 -t nat -D PREROUTING -p tcp -j "${CHAIN}" >/dev/null 2>&1; do :; done
}

clear_tool() {
  local tool="$1"
  command -v "${tool}" >/dev/null 2>&1 || return 0
  remove_jumps "${tool}"
  "${tool}" -w 10 -t nat -F "${CHAIN}" >/dev/null 2>&1 || true
  "${tool}" -w 10 -t nat -X "${CHAIN}" >/dev/null 2>&1 || true
}

# Hanya paket yang tujuannya alamat VPS ini (dst-type LOCAL) yang dialihkan.
# Trafik yang diteruskan VPS (docker, VPN milik pemilik) ke port yang sama di
# server lain tidak boleh ikut berbelok ke HAProxy/nginx.
ensure_jump() {
  local tool="$1"
  if "${tool}" -w 10 -t nat -C PREROUTING -p tcp -m addrtype --dst-type LOCAL -j "${CHAIN}" >/dev/null 2>&1; then
    return 1
  fi
  if "${tool}" -w 10 -t nat -I PREROUTING 1 -p tcp -m addrtype --dst-type LOCAL -j "${CHAIN}" >/dev/null 2>&1; then
    while "${tool}" -w 10 -t nat -D PREROUTING -p tcp -j "${CHAIN}" >/dev/null 2>&1; do :; done
    return 0
  fi
  # Modul addrtype tidak ada: alihkan tanpa filter tujuan.
  if "${tool}" -w 10 -t nat -C PREROUTING -p tcp -j "${CHAIN}" >/dev/null 2>&1; then
    return 1
  fi
  "${tool}" -w 10 -t nat -I PREROUTING 1 -p tcp -j "${CHAIN}" >/dev/null 2>&1 || true
  return 0
}

# Kembalikan 0 kalau ada perubahan.
apply_tool() {
  local tool="$1" pairs="$2" pair changed=1
  command -v "${tool}" >/dev/null 2>&1 || return 1
  "${tool}" -w 10 -t nat -S PREROUTING >/dev/null 2>&1 || return 1
  if [[ -z "${pairs// /}" ]]; then
    if "${tool}" -w 10 -t nat -S "${CHAIN}" >/dev/null 2>&1; then
      clear_tool "${tool}"
      return 0
    fi
    return 1
  fi
  "${tool}" -w 10 -t nat -S "${CHAIN}" >/dev/null 2>&1 || "${tool}" -w 10 -t nat -N "${CHAIN}" >/dev/null 2>&1 || true
  if [[ "$(current_pairs "${tool}")" != "${pairs}" ]]; then
    "${tool}" -w 10 -t nat -F "${CHAIN}" >/dev/null 2>&1 || return 1
    for pair in ${pairs}; do
      "${tool}" -w 10 -t nat -A "${CHAIN}" -p tcp --dport "${pair%%>*}" -j REDIRECT --to-ports "${pair##*>}" >/dev/null 2>&1 || true
    done
    changed=0
  fi
  if ensure_jump "${tool}"; then changed=0; fi
  return "${changed}"
}

write_state() {
  local tmp body
  body="TLS_ACTIVE=${ACTIVE_TLS}
NTLS_ACTIVE=${ACTIVE_NTLS}
SKIPPED=${SKIPPED}
IPV6_TARGETS=${V6_TARGETS}"
  if [[ -f "${STATE_FILE}" && "$(cat "${STATE_FILE}" 2>/dev/null)" == "${body}" ]]; then
    return 0
  fi
  mkdir -p "$(dirname "${STATE_FILE}")" >/dev/null 2>&1 || true
  tmp="${STATE_FILE}.tmp.$$"
  printf '%s\n' "${body}" > "${tmp}" && chmod 644 "${tmp}" && mv -f "${tmp}" "${STATE_FILE}"
}

persist_rules() {
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
  fi
}

cmd_apply() {
  local changed=1 v6_pairs="" pair target
  if ! command -v iptables >/dev/null 2>&1; then
    echo "iptables tidak tersedia."
    return 1
  fi
  LISTEN_DUMP="$(ss -Htlnp 2>/dev/null || true)"
  desired_pairs
  if apply_tool iptables "${PAIRS}"; then changed=0; fi
  # IPv6 hanya untuk target yang memang listen di IPv6 (nginx [::]:80 kalau
  # VPS punya IPv6; HAProxy 443 saat ini IPv4 saja).
  V6_TARGETS=""
  for target in 443 80; do
    has_v6_listener "${target}" || continue
    V6_TARGETS+="${V6_TARGETS:+,}${target}"
    for pair in ${PAIRS}; do
      if [[ "${pair##*>}" == "${target}" ]]; then v6_pairs+="${pair} "; fi
    done
  done
  if apply_tool ip6tables "${v6_pairs}"; then changed=0; fi
  write_state
  if (( changed == 0 )); then persist_rules; fi
  return 0
}

cmd_status() {
  local key value
  if [[ ! -f "${STATE_FILE}" ]]; then
    echo "Belum pernah diterapkan."
    return 0
  fi
  while IFS='=' read -r key value; do
    case "${key}" in
      TLS_ACTIVE) echo "TLS tambahan  : ${value:--}" ;;
      NTLS_ACTIVE) echo "NTLS tambahan : ${value:--}" ;;
      SKIPPED) echo "Dilewati      : ${value:--}" ;;
    esac
  done < "${STATE_FILE}"
}

{ exec 9>"${LOCK_FILE}"; } 2>/dev/null || true
if command -v flock >/dev/null 2>&1; then
  flock -w 20 9 >/dev/null 2>&1 || { echo "Port tambahan sedang diproses."; exit 1; }
fi

case "${1:-status}" in
  apply) cmd_apply ;;
  status) cmd_status ;;
  clear)
    clear_tool iptables
    clear_tool ip6tables
    rm -f "${STATE_FILE}" >/dev/null 2>&1 || true
    persist_rules
    ;;
  *)
    echo "Usage: sc-qproject-extra-ports {apply|status|clear}"
    exit 1
    ;;
esac
EXTRA_PORTS_EOF
  bash -n /usr/local/sbin/sc-qproject-extra-ports
  chmod 700 /usr/local/sbin/sc-qproject-extra-ports
}
