# ==============================================================================
# lib/08_dropbear_ssh.sh
# Dropbear SSH (setup, banner, fallback URL).
# Langkah install yang memanggil fungsi di bagian ini: 10_dropbear, 12_harden_shells
# Fungsi: dropbear_runtime_args, dropbear_safe_banner, dropbear_fallback_urls, setup_dropbear, heal_dropbear_banner_override, install_tunnel_hold_shell, resolve_tunnel_shell, ensure_tunnel_shell_allowed, harden_ssh_tunnel_shells
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

dropbear_runtime_args() {
  local keepalive idle
  keepalive="$(echo "${DROPBEAR_KEEPALIVE_SECONDS:-30}" | tr -cd '0-9')"
  idle="$(echo "${DROPBEAR_IDLE_TIMEOUT_SECONDS:-300}" | tr -cd '0-9')"
  [[ -z "${keepalive}" || "${keepalive}" -gt 3600 ]] && keepalive="30"
  [[ -z "${idle}" || "${idle}" -gt 86400 ]] && idle="300"
  # -w: tolak login root (admin lewat sshd); -k: tolak remote port forwarding.
  printf -- '-w -k -K %s -I %s' "${keepalive}" "${idle}"
}

dropbear_safe_banner() {
  local src="$1" compact="/etc/sc-qproject/banner-dropbear.html" size orig
  [[ -n "${src}" && -s "${src}" ]] || return 0
  orig="$(wc -c < "${src}" 2>/dev/null | tr -cd '0-9' || true)"
  if (( ${orig:-0} <= DROPBEAR_BANNER_MAX_BYTES )); then
    printf '%s' "${src}"
    return 0
  fi
  mkdir -p "$(dirname "${compact}")" >/dev/null 2>&1 || true
  { tr -d '\r' < "${src}" | tr '\n\t' '  ' | sed -E 's/<!--([^-]|-[^-])*-->//g; s/ +/ /g; s/^ //; s/ $//'; } > "${compact}.tmp" 2>/dev/null || true
  size="$(wc -c < "${compact}.tmp" 2>/dev/null | tr -cd '0-9' || true)"
  if [[ -s "${compact}.tmp" ]] && (( ${size:-0} <= DROPBEAR_BANNER_MAX_BYTES )); then
    mv -f "${compact}.tmp" "${compact}"
    chmod 644 "${compact}" >/dev/null 2>&1 || true
    echo "Catatan: banner ${orig} byte melebihi batas Dropbear 2000 byte; Dropbear memakai salinan padat ${size} byte." >&2
    printf '%s' "${compact}"
    return 0
  fi
  rm -f "${compact}.tmp" "${compact}" >/dev/null 2>&1 || true
  echo "Peringatan: banner ${orig} byte melebihi batas Dropbear 2000 byte. Dropbear jalan tanpa banner (SSH port 22 tetap memakai banner). Perkecil banner supaya tampil di Dropbear." >&2
  return 0
}

dropbear_fallback_urls() {
  local ver="$1"
  # Sumber utama kadang mati (HTTP 525). Fallback:
  # GitHub mirror resmi mkj/dropbear + pool Debian/Ubuntu.
  printf '%s\n' \
    "https://matt.ucc.asn.au/dropbear/releases/dropbear-${ver}.tar.bz2" \
    "https://github.com/mkj/dropbear/releases/download/DROPBEAR_${ver}/dropbear-${ver}.tar.bz2" \
    "http://deb.debian.org/debian/pool/main/d/dropbear/dropbear_${ver}.orig.tar.bz2" \
    "http://archive.ubuntu.com/ubuntu/pool/universe/d/dropbear/dropbear_${ver}.orig.tar.bz2"
}

setup_dropbear() {
  log "Setup Dropbear..."

  local main_port alt_port banner_file dropbear_args
  main_port="$(echo "${DROPBEAR_PORT}" | tr -cd '0-9')"
  alt_port="$(echo "${DROPBEAR_ALT_PORT}" | tr -cd '0-9')"
  [[ -z "${main_port}" ]] && main_port="109"
  [[ -z "${alt_port}" ]] && alt_port="143"
  if [[ "${main_port}" -lt 1 || "${main_port}" -gt 65535 ]]; then main_port="109"; fi
  if [[ "${alt_port}" -lt 1 || "${alt_port}" -gt 65535 ]]; then alt_port="143"; fi
  banner_file="/etc/sc-qproject/banner.html"
  if [[ ! -s "${banner_file}" ]]; then
    banner_file=""
  fi
  dropbear_args="$(dropbear_runtime_args)"

  if [[ -n "${banner_file}" ]]; then
    if grep -qE '^[[:space:]]*Banner[[:space:]]+' /etc/ssh/sshd_config 2>/dev/null; then
      sed -i "s|^[[:space:]]*Banner[[:space:]].*|Banner ${banner_file}|g" /etc/ssh/sshd_config
    else
      echo "Banner ${banner_file}" >> /etc/ssh/sshd_config
    fi
  fi
  # Dropbear punya batas ukuran banner sendiri; sshd tetap memakai file asli.
  banner_file="$(dropbear_safe_banner "${banner_file}")"

  cat > /etc/default/dropbear <<EOF
NO_START=0
DROPBEAR_PORT=${main_port}
DROPBEAR_EXTRA_ARGS="${dropbear_args} -p ${alt_port}"
DROPBEAR_BANNER="${banner_file}"
DROPBEAR_RECEIVE_WINDOW=65536
EOF

  local src_dir archive_url archive_path build_dir custom_bin dropbear_bin
  src_dir="/usr/local/src"
  archive_url="https://matt.ucc.asn.au/dropbear/releases/dropbear-${DROPBEAR_VERSION}.tar.bz2"
  archive_path="${src_dir}/dropbear-${DROPBEAR_VERSION}.tar.bz2"
  build_dir="${src_dir}/dropbear-${DROPBEAR_VERSION}"
  custom_bin="/usr/local/sbin/dropbear-${DROPBEAR_VERSION}"
  dropbear_bin="${custom_bin}"

  if [[ ! -x "${custom_bin}" ]]; then
    log "Build Dropbear ${DROPBEAR_VERSION} from source..."
    mkdir -p "${src_dir}"
    rm -rf "${build_dir}"
    local dl_ok=0 dl_url
    while IFS= read -r dl_url; do
      [[ -n "${dl_url}" ]] || continue
      log "Coba download source Dropbear: ${dl_url}"
      if curl -fL --connect-timeout 15 --max-time 300 --retry 3 --retry-delay 2 "${dl_url}" -o "${archive_path}"; then
        dl_ok=1
        break
      fi
      rm -f "${archive_path}" >/dev/null 2>&1 || true
    done < <(dropbear_fallback_urls "${DROPBEAR_VERSION}")
    if [[ "${dl_ok}" == "1" ]]; then
      if tar -xjf "${archive_path}" -C "${src_dir}"; then
        (
          cd "${build_dir}"
          ./configure --prefix=/usr/local --sysconfdir=/etc/dropbear
          make -j"$(nproc || echo 1)"
          cp -f dropbear "${custom_bin}"
          if [[ -x ./dropbearkey ]]; then
            cp -f ./dropbearkey /usr/local/bin/dropbearkey-sc1
          fi
        ) || log "Warning: build Dropbear ${DROPBEAR_VERSION} gagal (kemungkinan toolchain baru). Fallback ke binary bawaan sistem."
        if [[ -x "${custom_bin}" ]]; then
          chmod 755 "${custom_bin}"
        fi
      else
        log "Warning: gagal extract source Dropbear. Fallback ke binary bawaan sistem."
      fi
    else
      log "Warning: gagal download source Dropbear. Fallback ke binary bawaan sistem."
    fi
  fi

  if [[ ! -x "${dropbear_bin}" ]]; then
    if command -v dropbear >/dev/null 2>&1; then
      dropbear_bin="$(command -v dropbear)"
    else
      dropbear_bin="/usr/sbin/dropbear"
    fi
  fi

  mkdir -p /etc/dropbear
  if [[ -x /usr/local/bin/dropbearkey-sc1 ]]; then
    [[ -s /etc/dropbear/dropbear_rsa_host_key ]] || /usr/local/bin/dropbearkey-sc1 -t rsa -f /etc/dropbear/dropbear_rsa_host_key >/dev/null 2>&1 || true
    [[ -s /etc/dropbear/dropbear_ecdsa_host_key ]] || /usr/local/bin/dropbearkey-sc1 -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key >/dev/null 2>&1 || true
    [[ -s /etc/dropbear/dropbear_ed25519_host_key ]] || /usr/local/bin/dropbearkey-sc1 -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key >/dev/null 2>&1 || true
  elif command -v dropbearkey >/dev/null 2>&1; then
    [[ -s /etc/dropbear/dropbear_rsa_host_key ]] || dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key >/dev/null 2>&1 || true
    [[ -s /etc/dropbear/dropbear_ecdsa_host_key ]] || dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key >/dev/null 2>&1 || true
    [[ -s /etc/dropbear/dropbear_ed25519_host_key ]] || dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key >/dev/null 2>&1 || true
  fi

  mkdir -p /etc/systemd/system/dropbear.service.d
  if [[ -n "${banner_file}" ]]; then
    cat > /etc/systemd/system/dropbear.service.d/override.conf <<EOF
[Service]
Type=simple
KillMode=control-group
TimeoutStopSec=5
Restart=on-failure
LimitNOFILE=65536
TasksMax=8192
ExecStart=
ExecStart=${dropbear_bin} -R -E -F ${dropbear_args} -p ${main_port} -p ${alt_port} -b ${banner_file}
EOF
  else
    cat > /etc/systemd/system/dropbear.service.d/override.conf <<EOF
[Service]
Type=simple
KillMode=control-group
TimeoutStopSec=5
Restart=on-failure
LimitNOFILE=65536
TasksMax=8192
ExecStart=
ExecStart=${dropbear_bin} -R -E -F ${dropbear_args} -p ${main_port} -p ${alt_port}
EOF
  fi

  systemctl daemon-reload
  systemctl restart ssh >/dev/null 2>&1 || true
  systemctl enable dropbear >/dev/null 2>&1 || true
  systemctl restart dropbear >/dev/null 2>&1 || true
}

heal_dropbear_banner_override() {
  local conf="/etc/systemd/system/dropbear.service.d/override.conf" cur safe size
  [[ -f "${conf}" ]] || return 0
  cur="$(sed -nE 's/^ExecStart=.* -b ([^ ]+).*/\1/p' "${conf}" | tail -n1)"
  [[ -n "${cur}" && -f "${cur}" ]] || return 0
  size="$(wc -c < "${cur}" 2>/dev/null | tr -cd '0-9' || true)"
  (( ${size:-0} > DROPBEAR_BANNER_MAX_BYTES )) || return 0
  safe="$(dropbear_safe_banner "${cur}" 2>/dev/null || true)"
  if [[ -n "${safe}" ]]; then
    sed -i "s| -b ${cur}| -b ${safe}|" "${conf}"
  else
    sed -i "s| -b ${cur}||" "${conf}"
  fi
  if [[ -f /etc/default/dropbear ]]; then
    sed -i "s|^DROPBEAR_BANNER=.*|DROPBEAR_BANNER=\"${safe}\"|" /etc/default/dropbear
  fi
  log "Banner Dropbear ${size} byte melebihi batas 2000 byte; override Dropbear diperbaiki."
  systemctl daemon-reload >/dev/null 2>&1 || true
  if ! systemctl is-active --quiet dropbear; then
    systemctl reset-failed dropbear >/dev/null 2>&1 || true
    systemctl restart dropbear >/dev/null 2>&1 || true
  fi
  return 0
}

install_tunnel_hold_shell() {
  local shell="/usr/local/sbin/sc-qproject-tunnel-shell"
  mkdir -p "$(dirname "${shell}")" >/dev/null 2>&1 || true
  cat > "${shell}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

trap 'exit 0' HUP INT TERM

# Beberapa client tunnel HTTP Custom membuka session shell selain port-forward.
# Shell ini tidak menjalankan command user, hanya menjaga session tetap hidup
# supaya port-forward tidak EOF setelah banner/login.
while true; do
  sleep 86400 &
  wait "$!" || true
done
EOF
  chmod 755 "${shell}" >/dev/null 2>&1 || true
}

resolve_tunnel_shell() {
  local shell="${SSH_TUNNEL_SHELL:-/usr/local/sbin/sc-qproject-tunnel-shell}"
  if [[ "${shell}" == "/usr/local/sbin/sc-qproject-tunnel-shell" ]]; then
    install_tunnel_hold_shell
  fi
  if [[ -x "${shell}" ]]; then
    printf '%s' "${shell}"
    return
  fi
  install_tunnel_hold_shell
  if [[ -x /usr/local/sbin/sc-qproject-tunnel-shell ]]; then
    printf '%s' "/usr/local/sbin/sc-qproject-tunnel-shell"
    return
  fi
  if [[ -x /usr/sbin/nologin ]]; then
    printf '%s' "/usr/sbin/nologin"
  elif [[ -x /sbin/nologin ]]; then
    printf '%s' "/sbin/nologin"
  else
    printf '%s' "/bin/false"
  fi
}

ensure_tunnel_shell_allowed() {
  local shell shells_file
  shell="$(resolve_tunnel_shell)"
  shells_file="/etc/shells"
  touch "${shells_file}" >/dev/null 2>&1 || true
  if [[ -f "${shells_file}" ]] && ! grep -Fxq "${shell}" "${shells_file}" 2>/dev/null; then
    printf '%s\n' "${shell}" >> "${shells_file}" 2>/dev/null || true
  fi
  printf '%s' "${shell}"
}

harden_ssh_tunnel_shells() {
  local shell user changed active_where
  command -v sqlite3 >/dev/null 2>&1 || return 0
  [[ -s "${DB_PATH}" ]] || return 0
  shell="$(ensure_tunnel_shell_allowed)"
  active_where="UPPER(TRIM(COALESCE(status,'')))='AKTIF' AND (TRIM(COALESCE(date_exp,''))='' OR (CASE WHEN LENGTH(TRIM(COALESCE(date_exp,''))) <= 10 THEN datetime(date(TRIM(date_exp)),'+1 day') ELSE datetime(REPLACE(TRIM(date_exp),'T',' ')) END) > datetime('now','localtime'))"
  changed=0
  while IFS= read -r user; do
    [[ -z "${user}" || "${user}" == "root" ]] && continue
    if id "${user}" >/dev/null 2>&1; then
      usermod -s "${shell}" "${user}" >/dev/null 2>&1 || true
      changed=$((changed + 1))
    fi
  done < <(sqlite3 -noheader "${DB_PATH}" "SELECT username FROM account_sshs WHERE TRIM(COALESCE(username,'')) <> '' AND ${active_where};" 2>/dev/null || true)
  log "Tunnel-only shell diterapkan ke ${changed} akun SSH/ZIVPN (${shell})."
}
