# ==============================================================================
# lib/11_certs.sh
# Let's Encrypt, sinkronisasi sertifikat TLS, dan request file sertifikat.
# Langkah install yang memanggil fungsi di bagian ini: 14b_cert_sync
# Fungsi: issue_letsencrypt_cert, prepare_haproxy_pem, setup_cert_sync, write_cert_request_file, disable_broken_foreign_nginx_confs
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

issue_letsencrypt_cert() {
  local certbot_email_arg cert_email="" cert_domain xray_alias_hosts alias_host
  local -a cert_extra_args cert_extra_hosts
  cert_extra_args=()
  cert_extra_hosts=()
  cert_domain="$(tls_cert_domain)"
  if [[ -z "${cert_domain}" ]]; then
    log "Domain sertifikat TLS kosong. Skip issue cert."
    return 1
  fi
  if ! ipv6_global_address_present && command -v getent >/dev/null 2>&1 && \
     timeout 10 getent ahostsv6 "${cert_domain}" >/dev/null 2>&1; then
    log "PERINGATAN: domain ${cert_domain} memiliki record AAAA tetapi VPS ini tidak punya IPv6 global yang usable. Klien IPv6 bisa gagal konek."
  fi

  if [[ -z "${EMAIL}" || "${EMAIL}" == "admin@example.com" || "${EMAIL}" == *"@example.com" ]]; then
    certbot_email_arg="--register-unsafely-without-email"
  else
    certbot_email_arg="-m ${EMAIL}"
    cert_email="${EMAIL}"
  fi

  if flag_enabled "${WILDCARD_ENABLE:-0}"; then
    if [[ -z "${WILDCARD_BASE_DOMAIN:-}" ]]; then
      log "WILDCARD_ENABLE=1 tapi WILDCARD_BASE_DOMAIN kosong."
      return 1
    fi
    if [[ -z "${WILDCARD_CF_EMAIL:-}" || -z "${WILDCARD_CF_API_KEY:-}" ]]; then
      log "WILDCARD_ENABLE=1 tapi kredensial Cloudflare kosong. Isi WILDCARD_CF_EMAIL + WILDCARD_CF_API_KEY."
      return 1
    fi
    if ! certbot --help plugins 2>/dev/null | grep -qi 'dns-cloudflare'; then
      log "Plugin certbot dns-cloudflare belum tersedia."
      return 1
    fi
    if ! write_cloudflare_certbot_credentials /root/.secrets/certbot/cloudflare.ini; then
      log "Kredensial Cloudflare belum valid untuk certbot."
      return 1
    fi
    xray_alias_hosts="$(build_xray_alias_hosts)"
    IFS=',' read -ra __cert_alias_hosts <<< "${xray_alias_hosts}"
    for alias_host in "${__cert_alias_hosts[@]}"; do
      [[ -z "${alias_host}" || "${alias_host}" == "${WILDCARD_BASE_DOMAIN}" ]] && continue
      if ! certificate_dns_host_valid "${alias_host}"; then
        log "Lewati SAN alias Xray non-domain: ${alias_host}"
        continue
      fi
      if ! domain_covered_by_one_label_wildcard "${alias_host}" "${WILDCARD_BASE_DOMAIN}"; then
        cert_extra_args+=(-d "${alias_host}")
        cert_extra_hosts+=("${alias_host}")
        log "Tambahkan SAN exact untuk alias Xray wildcard: ${alias_host}"
      fi
    done
    write_cert_request_file cloudflare "${WILDCARD_BASE_DOMAIN}" "${cert_email}" \
      "${WILDCARD_BASE_DOMAIN}" "*.${WILDCARD_BASE_DOMAIN}" "${cert_extra_hosts[@]}"
    log "Issue wildcard cert Let's Encrypt untuk *.${WILDCARD_BASE_DOMAIN} (DNS-01 Cloudflare)..."
    certbot certonly \
      --dns-cloudflare \
      --dns-cloudflare-credentials /root/.secrets/certbot/cloudflare.ini \
      --dns-cloudflare-propagation-seconds 30 \
      --cert-name "${WILDCARD_BASE_DOMAIN}" \
      --expand \
      -d "${WILDCARD_BASE_DOMAIN}" \
      -d "*.${WILDCARD_BASE_DOMAIN}" \
      "${cert_extra_args[@]}" \
      --non-interactive --agree-tos ${certbot_email_arg}
    return $?
  fi

  xray_alias_hosts="$(build_xray_alias_hosts)"
  IFS=',' read -ra __cert_alias_hosts <<< "${xray_alias_hosts}"
  for alias_host in "${__cert_alias_hosts[@]}"; do
    [[ -z "${alias_host}" || "${alias_host}" == "${DOMAIN}" ]] && continue
    if ! certificate_dns_host_valid "${alias_host}"; then
      log "Lewati SAN alias Xray non-domain: ${alias_host}"
      continue
    fi
    cert_extra_args+=(-d "${alias_host}")
    cert_extra_hosts+=("${alias_host}")
    log "Tambahkan SAN exact untuk alias Xray: ${alias_host}"
  done
  write_cert_request_file webroot "${cert_domain}" "${cert_email}" "${DOMAIN}" "${cert_extra_hosts[@]}"
  log "Issue cert Let's Encrypt (webroot) untuk ${DOMAIN}..."
  certbot certonly --webroot -w /var/www/html \
    --cert-name "${cert_domain}" \
    --expand \
    -d "${DOMAIN}" "${cert_extra_args[@]}" \
    --non-interactive --agree-tos ${certbot_email_arg}
}

prepare_haproxy_pem() {
  local cert_domain fullchain privkey pem
  cert_domain="$(tls_cert_domain)"
  fullchain="/etc/letsencrypt/live/${cert_domain}/fullchain.pem"
  privkey="/etc/letsencrypt/live/${cert_domain}/privkey.pem"
  pem="/etc/haproxy/certs/${cert_domain}.pem"

  mkdir -p /etc/haproxy/certs
  if [[ -s "${fullchain}" && -s "${privkey}" ]]; then
    cat "${fullchain}" "${privkey}" > "${pem}" || return 1
    chmod 600 "${pem}" || true
    echo "${pem}"
    return 0
  fi

  log "Cert Let's Encrypt untuk ${cert_domain} belum ada. Pakai self-signed sementara agar 443 tetap aktif." >&2
  openssl req -x509 -nodes -newkey rsa:2048 -sha256 -days 3 \
    -subj "/CN=${cert_domain}" \
    -keyout "/etc/haproxy/certs/${cert_domain}.key" \
    -out "/etc/haproxy/certs/${cert_domain}.crt" >/dev/null 2>&1 || return 1
  cat "/etc/haproxy/certs/${cert_domain}.crt" "/etc/haproxy/certs/${cert_domain}.key" > "${pem}" || return 1
  chmod 600 "${pem}" || true
  echo "${pem}"
  return 0
}

setup_cert_sync() {
  mkdir -p /usr/local/sbin /var/lib/sc-qproject /etc/letsencrypt/renewal-hooks/deploy
  cat > /usr/local/sbin/sc-qproject-cert-sync <<'CERT_SYNC_EOF'
#!/usr/bin/env bash
# sc-qproject-cert-sync {sync|ensure|status}
#
# - sync   : kalau cert di /etc/letsencrypt/live lebih baru dari pem HAProxy,
#            bangun ulang pem, cek dengan haproxy -c, lalu reload HAProxy
#            (graceful; koneksi aktif tetap dilayani proses lama). Gagal = pem
#            lama dipulihkan. Dipanggil deploy hook certbot, install/update, dan
#            timer.
# - ensure : sync, lalu kalau cert tinggal <= RENEW_DAYS hari (atau cert LE belum
#            ada dan HAProxy masih memakai self-signed sementara), minta certbot
#            renew atau terbitkan ulang. Paling sering sekali per 12 jam supaya
#            tidak kena batas Let's Encrypt. Dipanggil timer tiap 12 jam.
# - status : cetak masa berlaku cert yang disajikan HAProxy dan cert di live.
#
# Script ini tidak memanggil daemon-reload dan tidak me-restart service apa pun.
set -uo pipefail

HAPROXY_CFG="${CERT_SYNC_HAPROXY_CFG:-/etc/haproxy/haproxy.cfg}"
LIVE_DIR="${CERT_SYNC_LIVE_DIR:-/etc/letsencrypt/live}"
STATE_DIR="${CERT_SYNC_STATE_DIR:-/var/lib/sc-qproject}"
REQUEST_FILE="${STATE_DIR}/cert-request"
ATTEMPT_FILE="${STATE_DIR}/cert-attempt"
LOCK_FILE="${CERT_SYNC_LOCK_FILE:-/run/sc-qproject-cert-sync.lock}"
WEBROOT="${CERT_SYNC_WEBROOT:-/var/www/html}"
CF_CREDENTIALS="${CERT_SYNC_CF_CREDENTIALS:-/root/.secrets/certbot/cloudflare.ini}"
RENEW_DAYS=30
RETRY_SECONDS=$((12 * 3600))

say() { echo "[cert-sync] $*"; }

# Path pem diambil dari config HAProxy, jadi ikut berubah saat domain diganti.
haproxy_pem() {
  local pem
  [[ -f "${HAPROXY_CFG}" ]] || return 1
  pem="$(awk '$1 == "bind" && / ssl / { for (i = 1; i < NF; i++) if ($i == "crt") { print $(i + 1); exit } }' "${HAPROXY_CFG}")"
  [[ -n "${pem}" ]] || return 1
  echo "${pem}"
}

# Epoch akhir masa berlaku cert pertama di file; kosong kalau tidak terbaca.
cert_end() {
  local end
  end="$(openssl x509 -noout -enddate -in "$1" 2>/dev/null)" || return 1
  date -d "${end#notAfter=}" +%s 2>/dev/null
}

fmt_date() { date -u -d "@$1" '+%Y-%m-%d %H:%M UTC' 2>/dev/null || echo "$1"; }

describe_end() {
  local end="$1" now="$2"
  if [[ -z "${end}" ]]; then
    echo "tidak terbaca"
  elif (( end <= now )); then
    echo "$(fmt_date "${end}") (KEDALUWARSA)"
  else
    echo "$(fmt_date "${end}") ($(( (end - now) / 86400 )) hari lagi)"
  fi
}

# Cert dan kunci privat harus satu pasang; pem dari pasangan yang salah membuat
# HAProxy gagal memuat config.
same_key() {
  local a b
  a="$(openssl x509 -noout -pubkey -in "$1" 2>/dev/null)"
  b="$(openssl pkey -pubout -in "$2" 2>/dev/null)"
  [[ -n "${a}" && "${a}" == "${b}" ]]
}

# Lock dilepas sebelum certbot jalan, karena deploy hook certbot memanggil
# `sync` lagi dan akan menunggu lock yang sama.
take_lock() {
  command -v flock >/dev/null 2>&1 || return 0
  exec 9>"${LOCK_FILE}" || return 0
  flock -w 120 9
}

release_lock() {
  command -v flock >/dev/null 2>&1 || return 0
  flock -u 9 2>/dev/null || true
  exec 9>&-
  return 0
}

do_sync() {
  local pem name fullchain privkey live_end pem_end backup
  if ! pem="$(haproxy_pem)"; then
    say "Config HAProxy tanpa cert TLS; tidak ada yang disinkronkan."
    return 0
  fi
  name="$(basename "${pem}" .pem)"
  fullchain="${LIVE_DIR}/${name}/fullchain.pem"
  privkey="${LIVE_DIR}/${name}/privkey.pem"
  [[ -s "${fullchain}" && -s "${privkey}" ]] || return 0
  live_end="$(cert_end "${fullchain}")"
  if [[ -z "${live_end}" ]]; then
    say "Cert Let's Encrypt ${name} tidak terbaca; pem HAProxy tidak diubah."
    return 1
  fi
  pem_end="$(cert_end "${pem}")"
  if [[ -n "${pem_end}" ]] && (( live_end <= pem_end )); then
    return 0
  fi
  if ! same_key "${fullchain}" "${privkey}"; then
    say "Kunci privat ${name} tidak cocok dengan cert-nya; pem HAProxy tidak diubah."
    return 1
  fi
  backup="${pem}.sc-bak"
  mkdir -p "$(dirname "${pem}")"
  if [[ -f "${pem}" ]]; then
    cp -p "${pem}" "${backup}" || return 1
  fi
  if ! ( umask 077; cat "${fullchain}" "${privkey}" > "${pem}.new" ); then
    rm -f "${pem}.new"
    return 1
  fi
  if ! mv -f "${pem}.new" "${pem}"; then
    rm -f "${pem}.new"
    return 1
  fi
  chmod 600 "${pem}" 2>/dev/null || true
  if ! haproxy -c -f "${HAPROXY_CFG}" >/dev/null 2>&1; then
    [[ -f "${backup}" ]] && mv -f "${backup}" "${pem}"
    say "haproxy -c menolak pem baru ${name}; pem lama dipulihkan."
    return 1
  fi
  rm -f "${backup}"
  say "Cert HAProxy diperbarui: ${name}, berlaku sampai $(fmt_date "${live_end}")."
  if systemctl is-active --quiet haproxy 2>/dev/null && ! systemctl reload haproxy >/dev/null 2>&1; then
    say "PERINGATAN: reload HAProxy gagal; cert baru dipakai saat HAProxy restart berikutnya."
    return 1
  fi
  return 0
}

sync_locked() {
  local rc
  if ! take_lock; then
    say "Sinkron cert lain masih berjalan; dilewati."
    return 0
  fi
  do_sync
  rc=$?
  release_lock
  return "${rc}"
}

read_request() {
  local key value
  REQ_MODE=""
  REQ_NAME=""
  REQ_DOMAINS=""
  REQ_EMAIL=""
  [[ -f "${REQUEST_FILE}" ]] || return 1
  while IFS='=' read -r key value; do
    case "${key}" in
      MODE) REQ_MODE="${value}" ;;
      NAME) REQ_NAME="${value}" ;;
      DOMAINS) REQ_DOMAINS="${value}" ;;
      EMAIL) REQ_EMAIL="${value}" ;;
    esac
  done < "${REQUEST_FILE}"
  [[ -n "${REQ_NAME}" && -n "${REQ_DOMAINS}" ]]
}

do_ensure() {
  local pem name live now target_end last out rc d
  local -a doms args
  sync_locked || true
  pem="$(haproxy_pem)" || return 0
  name="$(basename "${pem}" .pem)"
  live="${LIVE_DIR}/${name}/fullchain.pem"
  now="$(date +%s)"
  if [[ -s "${live}" ]]; then
    target_end="$(cert_end "${live}")"
  else
    target_end="$(cert_end "${pem}")"
  fi
  target_end="${target_end:-0}"
  (( target_end - now > RENEW_DAYS * 86400 )) && return 0
  if ! command -v certbot >/dev/null 2>&1; then
    say "certbot tidak ada; cert ${name} tidak bisa diperbarui otomatis."
    return 0
  fi
  last="$(tr -cd '0-9' < "${ATTEMPT_FILE}" 2>/dev/null)"
  if [[ -n "${last}" ]] && (( now - last < RETRY_SECONDS )); then
    return 0
  fi

  if [[ -s "${live}" ]]; then
    say "Cert ${name} berakhir $(fmt_date "${target_end}"); minta certbot renew."
    args=(renew --cert-name "${name}" --non-interactive)
  else
    if ! read_request; then
      say "Cert Let's Encrypt ${name} belum ada dan data permintaannya tidak tersimpan; jalankan update SC."
      return 0
    fi
    if [[ "${REQ_NAME}" != "${name}" ]]; then
      say "Data permintaan cert (${REQ_NAME}) bukan untuk domain HAProxy (${name}); dilewati."
      return 0
    fi
    # read tidak melakukan glob, jadi *.domain wildcard tetap utuh.
    read -ra doms <<< "${REQ_DOMAINS}"
    (( ${#doms[@]} > 0 )) || return 0
    args=(certonly --cert-name "${REQ_NAME}" --expand --non-interactive --agree-tos)
    if [[ "${REQ_MODE}" == "cloudflare" ]]; then
      if [[ ! -s "${CF_CREDENTIALS}" ]]; then
        say "Kredensial Cloudflare untuk cert wildcard ${name} tidak ada; dilewati."
        return 0
      fi
      args+=(--dns-cloudflare --dns-cloudflare-credentials "${CF_CREDENTIALS}" --dns-cloudflare-propagation-seconds 30)
    else
      args+=(--webroot -w "${WEBROOT}")
    fi
    for d in "${doms[@]}"; do
      args+=(-d "${d}")
    done
    if [[ -n "${REQ_EMAIL}" ]]; then
      args+=(-m "${REQ_EMAIL}")
    else
      args+=(--register-unsafely-without-email)
    fi
    say "Cert Let's Encrypt ${name} belum ada (HAProxy memakai cert sementara); coba terbitkan lagi."
  fi

  echo "${now}" > "${ATTEMPT_FILE}" 2>/dev/null || true
  if out="$(certbot "${args[@]}" 2>&1)"; then
    say "certbot selesai."
  else
    rc=$?
    say "certbot gagal (kode ${rc}); dicoba lagi paling cepat 12 jam lagi. Pesan terakhir:"
    printf '%s\n' "${out}" | tail -n 5 | sed 's/^/[cert-sync]   /'
    return 0
  fi
  sync_locked
}

do_status() {
  local pem name now end issuer subject last
  now="$(date +%s)"
  if ! pem="$(haproxy_pem)"; then
    echo "Cert HAProxy : tidak ada di config"
    return 0
  fi
  name="$(basename "${pem}" .pem)"
  end="$(cert_end "${pem}")"
  issuer="$(openssl x509 -noout -issuer -in "${pem}" 2>/dev/null | sed 's/^issuer= *//')"
  subject="$(openssl x509 -noout -subject -in "${pem}" 2>/dev/null | sed 's/^subject= *//')"
  echo "Cert HAProxy : ${pem}"
  echo "Berlaku s/d  : $(describe_end "${end}" "${now}")"
  if [[ -n "${issuer}" && "${issuer}" == "${subject}" ]]; then
    echo "Penerbit     : self-signed (sementara)"
  else
    echo "Penerbit     : ${issuer:-tidak terbaca}"
  fi
  if [[ -s "${LIVE_DIR}/${name}/fullchain.pem" ]]; then
    echo "Cert LE live : $(describe_end "$(cert_end "${LIVE_DIR}/${name}/fullchain.pem")" "${now}")"
  else
    echo "Cert LE live : belum ada"
  fi
  last="$(tr -cd '0-9' < "${ATTEMPT_FILE}" 2>/dev/null)"
  if [[ -n "${last}" ]]; then
    echo "Coba certbot : $(fmt_date "${last}")"
  fi
  return 0
}

case "${1:-sync}" in
  sync) sync_locked ;;
  ensure) do_ensure ;;
  status) do_status ;;
  *)
    echo "Pakai: sc-qproject-cert-sync {sync|ensure|status}" >&2
    exit 2
    ;;
esac
CERT_SYNC_EOF
  if ! bash -n /usr/local/sbin/sc-qproject-cert-sync; then
    log "PERINGATAN: script sinkron cert tidak valid; dilewati."
    return 0
  fi
  chmod 700 /usr/local/sbin/sc-qproject-cert-sync

  cat > /etc/letsencrypt/renewal-hooks/deploy/sc-qproject-haproxy <<'EOF'
#!/bin/sh
# Dipasang SC QPROJECT. certbot menjalankan hook ini setiap kali renew berhasil,
# supaya pem HAProxy langsung dibangun ulang dan cert baru disajikan di 443.
exec /usr/local/sbin/sc-qproject-cert-sync sync
EOF
  chmod 755 /etc/letsencrypt/renewal-hooks/deploy/sc-qproject-haproxy

  cat > /etc/systemd/system/sc-qproject-cert-sync.service <<'EOF'
[Unit]
Description=SC QPROJECT TLS Certificate Sync
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-cert-sync ensure
# certbot renew bisa menunggu acak beberapa menit sebelum menghubungi Let's Encrypt.
TimeoutStartSec=20min
Nice=10
CPUQuota=50%
MemoryMax=256M
EOF

  cat > /etc/systemd/system/sc-qproject-cert-sync.timer <<'EOF'
[Unit]
Description=Run SC QPROJECT TLS Certificate Sync every 12 hours

[Timer]
OnBootSec=10min
OnUnitInactiveSec=12h
RandomizedDelaySec=20min
Persistent=false
Unit=sc-qproject-cert-sync.service

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload >/dev/null 2>&1 || true
  systemctl enable --now sc-qproject-cert-sync.timer >/dev/null 2>&1 || true
  if ! /usr/local/sbin/sc-qproject-cert-sync sync; then
    log "PERINGATAN: sinkron cert HAProxy belum berhasil; timer sc-qproject-cert-sync akan mencoba lagi."
  fi
  return 0
}

write_cert_request_file() {
  local mode="$1" name="$2" email="$3"
  shift 3
  mkdir -p /var/lib/sc-qproject 2>/dev/null || true
  {
    echo "MODE=${mode}"
    echo "NAME=${name}"
    echo "DOMAINS=$*"
    echo "EMAIL=${email}"
  } > /var/lib/sc-qproject/cert-request 2>/dev/null || true
  date +%s > /var/lib/sc-qproject/cert-attempt 2>/dev/null || true
  return 0
}

disable_broken_foreign_nginx_confs() {
  local f cert bad backup_dir moved=0
  backup_dir="/var/lib/sc-qproject/backup/nginx/foreign-$(date +%s)"
  for f in /etc/nginx/conf.d/*.conf /etc/nginx/sites-enabled/*; do
    [[ -e "${f}" ]] || continue
    case "$(basename "${f}")" in sc-qproject*) continue ;; esac
    bad=""
    while read -r cert; do
      cert="${cert%;}"
      cert="${cert//\"/}"
      cert="${cert//\'/}"
      [[ -n "${cert}" && "${cert}" != *'$'* && "${cert}" == /* ]] || continue
      if [[ ! -e "${cert}" ]]; then bad="${cert}"; break; fi
    done < <(awk '$1 ~ /^ssl_(certificate|certificate_key|trusted_certificate)$/ {print $2}' "${f}" 2>/dev/null || true)
    [[ -n "${bad}" ]] || continue
    mkdir -p "${backup_dir}"
    if mv -f "${f}" "${backup_dir}/" 2>/dev/null; then
      log "Config nginx sisa script lain dinonaktifkan: ${f} (sertifikat ${bad} tidak ada). Salinan: ${backup_dir}"
      moved=$(( moved + 1 ))
    fi
  done
  return 0
}
