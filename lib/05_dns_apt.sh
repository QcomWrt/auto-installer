# ==============================================================================
# lib/05_dns_apt.sh
# Validasi OS, IPv6, resolver DNS, repo & lock apt, paket Nginx default.
# Langkah install yang memanggil fungsi di bagian ini: 01_check_os, 02b_dns_guard
# Fungsi: check_supported_os, ipv6_supported, ipv6_global_address_present, timer_substate_ok, write_dns_resolver_guard, ensure_dns_resolver_if_needed, setup_dns_resolver_guard, install_optional_pkg_if_available, package_manager_busy, wait_for_apt_locks, repair_dpkg_state, is_debian_bullseye, bullseye_http_code, bullseye_security_active_lines, bullseye_security_pool_missing, bullseye_security_use_snapshot, ensure_bullseye_security_repo, apt_get_safe, apt_update_tolerant, apt_refresh_lists_hard, apt_install_with_refresh, neutralize_nginx_package_default_site
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

check_supported_os() {
  local reason pretty
  reason="$(unsupported_os_reason)"
  if [[ -n "${reason}" ]]; then
    # Fungsi ini juga jalan di jalur update. VPS yang sudah terpasang di OS
    # lama tidak boleh ikut ditolak, kalau tidak update-nya gagal selamanya.
    if ! sc_is_installed; then
      echo "${reason}"
      exit 1
    fi
    log "PERINGATAN: ${reason} SC yang sudah terpasang tetap dilanjutkan."
  fi
  pretty="$(. /etc/os-release 2>/dev/null; printf '%s' "${PRETTY_NAME:-}")" || pretty=""
  log "OS terdeteksi: ${pretty:-tidak dikenal}"
}

ipv6_supported() {
  # 1) Kernel tidak menonaktifkan IPv6.
  [[ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null || echo 1)" == "0" ]] || return 1
  # 2) Kernel mengenali minimal satu interface IPv6.
  grep -q . /proc/net/if_inet6 2>/dev/null || return 1
  # 3) Socket AF_INET6 benar-benar bisa dibuat. Ada VPS yang punya /proc/net/if_inet6
  #    tetapi socket IPv6 gagal (nginx: socket() [::]:80 failed (97: Address family
  #    not supported by protocol)).
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import socket; socket.socket(socket.AF_INET6, socket.SOCK_STREAM)' >/dev/null 2>&1 || return 1
  elif command -v ip >/dev/null 2>&1; then
    ip -6 addr replace ::1/128 dev lo >/dev/null 2>&1 || return 1
  fi
  return 0
}

ipv6_global_address_present() {
  ip -6 addr show scope global 2>/dev/null | grep -q .
}

timer_substate_ok() {
  case "${1:-}" in
    waiting|running|elapsed) return 0 ;;
    *) return 1 ;;
  esac
}

write_dns_resolver_guard() {
  mkdir -p /usr/local/sbin
  cat > /usr/local/sbin/sc-qproject-dns-guard <<'DNS_GUARD_SCRIPT_EOF'
#!/usr/bin/env bash
set -u

ENV_FILE="/etc/sc-qproject.env"
BACKUP_DIR="/var/backups/sc-qproject/dns"
DNS_TEST_HOSTS=(deb.debian.org github.com ipinfo.io)

guard_enabled() {
  local raw="1"
  if [[ -r "${ENV_FILE}" ]]; then
    raw="$(sed -n 's/^DNS_GUARD_ENABLE=//p' "${ENV_FILE}" | tail -n1 | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    [[ -z "${raw}" ]] && raw="1"
  fi
  case "${raw}" in
    0|false|no|off) return 1 ;;
    *) return 0 ;;
  esac
}

dns_resolution_healthy() {
  local host
  for host in "${DNS_TEST_HOSTS[@]}"; do
    if timeout 6 getent ahostsv4 "${host}" 2>/dev/null |
      grep -qE '^[0-9]{1,3}(\.[0-9]{1,3}){3}[[:space:]]'; then
      return 0
    fi
  done
  return 1
}

dns_guard_log() {
  logger -t sc-qproject-dns-guard -- "$*" 2>/dev/null || true
  printf '[dns-guard] %s\n' "$*" >&2
}

recovery_resolver_configured() {
  if [[ -r /etc/resolv.conf ]] &&
     grep -qE '^[[:space:]]*nameserver[[:space:]]+8\.8\.8\.8([[:space:]]|$)' /etc/resolv.conf &&
     grep -qE '^[[:space:]]*nameserver[[:space:]]+1\.1\.1\.1([[:space:]]|$)' /etc/resolv.conf; then
    return 0
  fi
  if [[ -r /etc/systemd/resolved.conf.d/sc-qproject-dns.conf ]] &&
     grep -qF 'DNS=8.8.8.8 1.1.1.1' /etc/systemd/resolved.conf.d/sc-qproject-dns.conf; then
    return 0
  fi
  return 1
}

backup_resolver() {
  local stamp
  stamp="$(date +%Y%m%d-%H%M%S)"
  mkdir -p "${BACKUP_DIR}"
  if [[ -e /etc/resolv.conf || -L /etc/resolv.conf ]]; then
    cp -a /etc/resolv.conf "${BACKUP_DIR}/resolv.conf.${stamp}.link" 2>/dev/null || true
    cp -L /etc/resolv.conf "${BACKUP_DIR}/resolv.conf.${stamp}.content" 2>/dev/null || true
  fi
}

write_static_resolver() {
  rm -f /etc/resolv.conf || return 1
  cat > /etc/resolv.conf <<'RESOLV_CONF_EOF'
nameserver 8.8.8.8
nameserver 1.1.1.1
options timeout:2 attempts:3 rotate single-request-reopen
RESOLV_CONF_EOF
  chmod 644 /etc/resolv.conf || true
}

repair_resolver() {
  if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    mkdir -p /etc/systemd/resolved.conf.d
    cat > /etc/systemd/resolved.conf.d/sc-qproject-dns.conf <<'RESOLVED_CONF_EOF'
[Resolve]
DNS=8.8.8.8 1.1.1.1
FallbackDNS=1.1.1.1 8.8.8.8
DNSSEC=no
Domains=~.
RESOLVED_CONF_EOF
    if systemctl restart systemd-resolved; then
      if [[ -e /run/systemd/resolve/stub-resolv.conf ]]; then
        ln -sfn /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
        return 0
      fi
      if [[ -e /run/systemd/resolve/resolv.conf ]]; then
        ln -sfn /run/systemd/resolve/resolv.conf /etc/resolv.conf
        return 0
      fi
    fi
    dns_guard_log "systemd-resolved tidak menyediakan resolv.conf; gunakan resolver statis."
  fi
  write_static_resolver
}

main() {
  guard_enabled || exit 0
  dns_resolution_healthy && exit 0

  sleep 3
  dns_resolution_healthy && exit 0

  if recovery_resolver_configured; then
    dns_guard_log "DNS tetap gagal walau resolver pemulihan sudah aktif; periksa koneksi dan firewall provider."
    exit 1
  fi

  dns_guard_log "Resolusi DNS gagal dua kali; backup dan pasang resolver pemulihan."
  backup_resolver
  if ! repair_resolver; then
    dns_guard_log "Gagal menulis konfigurasi resolver pemulihan."
    exit 1
  fi

  sleep 2
  if dns_resolution_healthy; then
    dns_guard_log "DNS pulih menggunakan 8.8.8.8 dan 1.1.1.1."
    exit 0
  fi

  dns_guard_log "Resolver sudah diperbaiki tetapi tes DNS masih gagal; periksa firewall UDP/TCP 53 provider."
  exit 1
}

main "$@"
DNS_GUARD_SCRIPT_EOF
  chmod 700 /usr/local/sbin/sc-qproject-dns-guard
  bash -n /usr/local/sbin/sc-qproject-dns-guard
}

ensure_dns_resolver_if_needed() {
  flag_enabled "${DNS_GUARD_ENABLE:-1}" || return 0
  write_dns_resolver_guard
  /usr/local/sbin/sc-qproject-dns-guard
}

setup_dns_resolver_guard() {
  if ! flag_enabled "${DNS_GUARD_ENABLE:-1}"; then
    systemctl disable --now sc-qproject-dns-guard.timer >/dev/null 2>&1 || true
    return 0
  fi

  write_dns_resolver_guard
  cat > /etc/systemd/system/sc-qproject-dns-guard.service <<'EOF'
[Unit]
Description=SC QPROJECT DNS Resolver Guard
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-dns-guard
EOF

  cat > /etc/systemd/system/sc-qproject-dns-guard.timer <<EOF
[Unit]
Description=Periodic SC QPROJECT DNS Resolver Check

[Timer]
OnBootSec=2min
OnUnitActiveSec=${DNS_GUARD_INTERVAL_MINUTES}min
AccuracySec=1min
RandomizedDelaySec=30s
Persistent=true
Unit=sc-qproject-dns-guard.service

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload
  systemctl enable --now sc-qproject-dns-guard.timer >/dev/null
  systemctl start sc-qproject-dns-guard.service
}

install_optional_pkg_if_available() {
  local pkg="$1"
  if apt-cache show "${pkg}" >/dev/null 2>&1; then
    apt_get_safe install -y "${pkg}"
    return 0
  fi
  log "Paket opsional '${pkg}' tidak tersedia di repo, skip."
  return 1
}

package_manager_busy() {
  local proc comm state
  if command -v fuser >/dev/null 2>&1; then
    if fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock >/dev/null 2>&1; then
      return 0
    fi
    return 1
  fi
  for proc in /proc/[0-9]*/comm; do
    [[ -r "${proc}" ]] || continue
    IFS= read -r comm < "${proc}" || continue
    state="$(awk '{print $3}' "${proc%/comm}/stat" 2>/dev/null || true)"
    [[ "${state}" == "Z" ]] && continue
    case "${comm}" in
      apt|apt-get|dpkg|unattended-upgr*) return 0 ;;
    esac
  done
  return 1
}

wait_for_apt_locks() {
  local waited=0 max_wait=900
  while true; do
    if package_manager_busy; then
      if (( waited == 0 )); then
        log "Menunggu lock apt/dpkg dilepas (apt/unattended-upgrades sedang jalan)..."
      fi
      sleep 5
      waited=$((waited + 5))
      if (( waited >= max_wait )); then
        log "Timeout menunggu lock apt/dpkg (${max_wait}s)."
        return 1
      fi
      continue
    fi
    return 0
  done
}

repair_dpkg_state() {
  wait_for_apt_locks || return 1
  neutralize_nginx_package_default_site || true
  if ! DEBIAN_FRONTEND=noninteractive dpkg --configure -a; then
    log "dpkg --configure -a gagal. Selesaikan masalah dpkg lalu jalankan installer lagi."
    return 1
  fi
  wait_for_apt_locks || return 1
}

is_debian_bullseye() {
  local info
  [[ -r "${BULLSEYE_OS_RELEASE}" ]] || return 1
  # shellcheck disable=SC1090
  info="$(. "${BULLSEYE_OS_RELEASE}" 2>/dev/null; printf '%s|%s|%s' "${ID:-}" "${VERSION_CODENAME:-}" "${VERSION_ID:-}")" || return 1
  [[ "${info}" == "debian|bullseye|"* || "${info}" == "debian|"*"|11" ]]
}

bullseye_http_code() {
  local url="$1" code=""
  if command -v curl >/dev/null 2>&1; then
    code="$(curl -s -o /dev/null -I -L --connect-timeout 10 --max-time 25 -w '%{http_code}' "${url}" 2>/dev/null || true)"
  elif command -v wget >/dev/null 2>&1; then
    code="$(wget --spider -S -T 25 -t 1 "${url}" 2>&1 | awk '/^[[:space:]]*HTTP\//{c=$2} END{print c}' || true)"
  fi
  printf '%s' "${code}"
}

bullseye_security_active_lines() {
  local f
  for f in "${BULLSEYE_APT_DIR}/sources.list" "${BULLSEYE_APT_DIR}"/sources.list.d/*.list; do
    [[ -f "${f}" ]] || continue
    awk '
      $1 == "deb" {
        i = 2
        if ($i ~ /^\[/) { while (i <= NF && $i !~ /\]$/) i++; i++ }
        if ($(i + 1) !~ /^bullseye-security\/?$/ || $i ~ /snapshot\.debian\.org/) next
        comps = ""
        for (j = i + 2; j <= NF && $j !~ /^#/; j++) comps = comps (comps == "" ? "" : " ") $j
        print $i "\t" comps
      }' "${f}" 2>/dev/null || true
  done
  return 0
}

bullseye_security_pool_missing() {
  local lines="$1" arg uris base uri code
  local -a pkgs=()
  shift
  for arg in "$@"; do
    case "${arg}" in
      install|-*) ;;
      *) pkgs+=("${arg}") ;;
    esac
  done
  (( ${#pkgs[@]} > 0 )) || return 1
  uris="$(DEBIAN_FRONTEND=noninteractive apt-get install --print-uris -y -qq "${pkgs[@]}" 2>/dev/null | awk -F"'" 'NF >= 3 { print $2 }' || true)"
  [[ -n "${uris}" ]] || return 1
  while IFS=$'\t' read -r base _; do
    [[ -n "${base}" ]] || continue
    uri="$(printf '%s\n' "${uris}" | grep -F -m1 "${base%/}/pool/" || true)"
    [[ -n "${uri}" ]] || continue
    code="$(bullseye_http_code "${uri}")"
    if [[ "${code}" == "404" ]]; then
      return 0
    fi
    if [[ "${code}" == "200" ]]; then
      BULLSEYE_SECURITY_REPO_OK=1
    fi
  done <<< "${lines}"
  return 1
}

bullseye_security_use_snapshot() {
  local lines="$1" snapshot_url code comps f list_file
  snapshot_url="http://snapshot.debian.org/archive/debian-security/${BULLSEYE_SECURITY_SNAPSHOT}"
  # Jangan lepas repo lama kalau penggantinya tidak bisa dijangkau dari VPS ini.
  code="$(bullseye_http_code "${snapshot_url}/dists/bullseye-security/InRelease")"
  if [[ "${code}" != "200" ]]; then
    log "PERINGATAN: snapshot.debian.org tidak terjangkau (HTTP ${code:-tanpa respons}). Sumber apt tidak diubah."
    return 1
  fi
  comps="$(printf '%s\n' "${lines}" | awk -F'\t' '
    { n = split($2, a, " "); for (k = 1; k <= n; k++) if (!(a[k] in seen)) { seen[a[k]] = 1; out = out (out == "" ? "" : " ") a[k] } }
    END { print out }')"
  [[ -n "${comps}" ]] || comps="main"
  list_file="${BULLSEYE_APT_DIR}/sources.list.d/sc-qproject-bullseye-security.list"
  mkdir -p "${BULLSEYE_APT_DIR}/sources.list.d" || return 1
  # Indeks snapshot sudah lewat Valid-Until, jadi pemeriksaan itu dimatikan
  # khusus untuk baris ini. Tanda tangan GPG-nya tetap diperiksa apt.
  {
    printf '%s\n' "# Dibuat installer SC QPROJECT. Debian 11 sudah habis masa dukungnya dan file"
    printf '%s\n' "# paket di repo security resminya sudah dihapus, jadi dipakai arsip snapshot."
    printf 'deb [check-valid-until=no] %s bullseye-security %s\n' "${snapshot_url}" "${comps}"
  } > "${list_file}" || return 1
  # Baris lama dijadikan komentar, bukan dihapus, supaya bisa dikembalikan.
  for f in "${BULLSEYE_APT_DIR}/sources.list" "${BULLSEYE_APT_DIR}"/sources.list.d/*.list; do
    [[ -f "${f}" && "${f}" != "${list_file}" ]] || continue
    sed -i -E '/snapshot\.debian\.org/!s/^[[:space:]]*deb(-src)?[[:space:]].*[[:space:]]bullseye-security\/?([[:space:]].*)?$/# sc-qproject, repo ini sudah kosong: &/' "${f}" || return 1
  done
  log "Repo security Debian 11 dipindah ke ${snapshot_url}"
  DEBIAN_FRONTEND=noninteractive apt-get update -y >/dev/null 2>&1 || true
  return 0
}

ensure_bullseye_security_repo() {
  local mode="${1:-probe}" lines
  if (( $# > 0 )); then
    shift
  fi
  is_debian_bullseye || return 0
  if [[ "${mode}" != "force" && "${BULLSEYE_SECURITY_REPO_OK}" == "1" ]]; then
    return 0
  fi
  lines="$(bullseye_security_active_lines)"
  [[ -n "${lines}" ]] || return 0
  if [[ "${mode}" != "force" ]]; then
    bullseye_security_pool_missing "${lines}" "$@" || return 0
  fi
  log "Debian 11 sudah habis masa dukungnya dan repo security-nya tidak lagi menyimpan file paket. Pindah ke arsip snapshot.debian.org..."
  bullseye_security_use_snapshot "${lines}"
}

ensure_apt_noninteractive() {
  export DEBIAN_FRONTEND=noninteractive
  export NEEDRESTART_MODE=a
  export NEEDRESTART_SUSPEND=1
  if [[ -d /etc/needrestart/conf.d && ! -f /etc/needrestart/conf.d/99-qproject.conf ]]; then
    printf '$nrconf{restart} = '"'"'a'"'"';\n' > /etc/needrestart/conf.d/99-qproject.conf 2>/dev/null || true
  fi
}

apt_get_safe() {
  ensure_apt_noninteractive
  repair_dpkg_state || return 1
  if [[ "${1:-}" == "install" ]]; then
    ensure_bullseye_security_repo probe "$@" || true
  fi
  DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
    apt-get -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" "$@"
}

apt_update_tolerant() {
  local out rc=0
  repair_dpkg_state || true
  out="$(DEBIAN_FRONTEND=noninteractive apt-get update -y 2>&1)" || rc=$?
  if (( rc != 0 )); then
    log "PERINGATAN: apt-get update tidak bersih (rc=${rc}). Repo bermasalah diabaikan, instalasi tetap dilanjutkan."
    # WAJIB diakhiri '|| true'. Script ini memakai set -o pipefail, jadi grep
    # yang tidak menemukan baris cocok (exit 1) atau head yang menutup pipe
    # lebih dulu akan membuat pipeline gagal, dan set -e akan mematikan
    # installer - persis masalah yang fungsi ini coba hindari.
    printf '%s\n' "${out}" | grep -E '^(E|W):' | head -n 5 || true
  fi
  return 0
}

apt_refresh_lists_hard() {
  log "Daftar paket apt kemungkinan basi. Bersihkan cache dan ambil ulang daftar paket..."
  DEBIAN_FRONTEND=noninteractive apt-get clean >/dev/null 2>&1 || true
  rm -rf /var/lib/apt/lists/* >/dev/null 2>&1 || true
  mkdir -p /var/lib/apt/lists/partial >/dev/null 2>&1 || true
  apt_update_tolerant
  return 0
}

apt_install_with_refresh() {
  ensure_bullseye_security_repo probe "$@" || true
  if DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" >/dev/null 2>&1; then
    return 0
  fi
  ensure_bullseye_security_repo force || true
  apt_refresh_lists_hard
  if DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" >/dev/null 2>&1; then
    return 0
  fi
  # Upaya terakhir: abaikan arsip yang memang tidak bisa diambil.
  DEBIAN_FRONTEND=noninteractive apt-get install -y --fix-missing "$@" >/dev/null 2>&1
}

neutralize_nginx_package_default_site() {
  # Recovery targeted untuk VPS IPv4-only: postinst nginx gagal bind [::]:80 di
  # default site bawaan paket. Hanya menyentuh default site bawaan paket
  # (bukan vhost SC) dan hanya jika site tersebut masih memuat [::]:80.
  ipv6_supported && return 0
  local available_site enabled_site real backup_dir backup_name
  available_site="/etc/nginx/sites-available/default"
  enabled_site="/etc/nginx/sites-enabled/default"
  [[ -e "${available_site}" ]] || return 0
  grep -q '\[::\]:80' "${available_site}" 2>/dev/null || return 0
  if [[ -e "${enabled_site}" || -L "${enabled_site}" ]]; then
    real="$(readlink -f "${enabled_site}" 2>/dev/null || true)"
    [[ -z "${real}" || "${real}" == "${available_site}" ]] || return 0
  fi
  backup_dir="/var/lib/sc-qproject/backup/nginx"
  mkdir -p "${backup_dir}"
  backup_name="${backup_dir}/default-site.pre-$(date +%s).conf"
  cp -a "${available_site}" "${backup_name}" >/dev/null 2>&1 || true
  cat > "${available_site}" <<'EOF_NGINX_DEFAULT'
server {
    listen 80 default_server;
    root /var/www/html;
    index index.html;
    server_name _;
}
EOF_NGINX_DEFAULT
  log "Default site Nginx bawaan paket diubah menjadi IPv4-only (backup: ${backup_name})."
}
