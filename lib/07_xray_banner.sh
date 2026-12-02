# ==============================================================================
# lib/07_xray_banner.sh
# Runtime Xray: install biner, log permission, banner default.
# Langkah install yang memanggil fungsi di bagian ini: 08_xray, 09_banner_assets
# Fungsi: configure_xray_managed_runtime, ensure_xray_log_permissions, install_xray, xray_arch_pkg, install_xray_manual_from_sources, setup_default_banner_assets
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

configure_xray_managed_runtime() {
  local xray_bin dropin_dir dropin_file
  xray_bin="$(command -v xray 2>/dev/null || true)"
  [[ -n "${xray_bin}" ]] || return 1

  dropin_dir="/etc/systemd/system/xray.service.d"
  dropin_file="${dropin_dir}/20-sc-managed-config.conf"
  mkdir -p "${dropin_dir}" /usr/local/etc/xray
  cat > "${dropin_file}" <<EOF
[Service]
ExecStart=
ExecStart=${xray_bin} run -config /usr/local/etc/xray/config.json
EOF
  systemctl daemon-reload >/dev/null 2>&1 || true
  ensure_xray_log_permissions
}

ensure_xray_log_permissions() {
  local xuser xgroup f
  xuser="$(systemctl show xray -p User --value 2>/dev/null | tr -d '[:space:]' || true)"
  [[ -z "${xuser}" ]] && xuser="nobody"
  xgroup="$(systemctl show xray -p Group --value 2>/dev/null | tr -d '[:space:]' || true)"
  if [[ -z "${xgroup}" ]]; then
    if getent group nogroup >/dev/null 2>&1; then
      xgroup="nogroup"
    else
      xgroup="nobody"
    fi
  fi
  mkdir -p /var/log/xray >/dev/null 2>&1 || true
  chown "${xuser}:${xgroup}" /var/log/xray >/dev/null 2>&1 || true
  chmod 755 /var/log/xray >/dev/null 2>&1 || true
  for f in /var/log/xray/access.log /var/log/xray/error.log; do
    [[ -s "${f}" ]] || : > "${f}" 2>/dev/null || true
    chown "${xuser}:${xgroup}" "${f}" >/dev/null 2>&1 || true
    chmod 644 "${f}" >/dev/null 2>&1 || true
  done
  return 0
}

install_xray() {
  local tmp
  if command -v xray >/dev/null 2>&1; then
    log "Xray sudah ada: $(xray version | head -n1)"
    configure_xray_managed_runtime
    return
  fi
  log "Install Xray..."

  # 1. Coba installer resmi (jalur normal).
  tmp="$(mktemp)"
  if curl -fsSL --connect-timeout 15 --max-time 120 --retry 5 --retry-delay 2 \
    https://github.com/XTLS/Xray-install/raw/main/install-release.sh -o "${tmp}" 2>/dev/null; then
    if bash "${tmp}" install; then
      rm -f "${tmp}" >/dev/null 2>&1 || true
      if command -v xray >/dev/null 2>&1; then
        log "Xray terpasang: $(xray version | head -n1)"
        configure_xray_managed_runtime
        return
      fi
    fi
  fi
  rm -f "${tmp}" >/dev/null 2>&1 || true

  # 2. Fallback: mirror internal (bot server) jika XRAY_MIRROR_BASE di-set.
  if [[ -n "${XRAY_MIRROR_BASE:-}" ]] && install_xray_manual_from_sources "internal"; then
    log "Xray terpasang via mirror internal: $(xray version | head -n1)"
    configure_xray_managed_runtime
    return
  fi

  # 3. Fallback terakhir: proxy mirror GitHub publik (untuk VPS yang
  #    diblok akses ke github.com/.../releases/download).
  if install_xray_manual_from_sources "public-proxy"; then
    log "Xray terpasang via proxy mirror: $(xray version | head -n1)"
    configure_xray_managed_runtime
    return
  fi

  echo "Gagal install Xray dari semua sumber. Coba lagi nanti."
  return 1
}

xray_arch_pkg() {
  case "$(uname -m)" in
    aarch64|arm64) echo "Xray-linux-arm64-v8a.zip" ;;
    armv7l|armv6l) echo "Xray-linux-arm32-v7a.zip" ;;
    *) echo "Xray-linux-64.zip" ;;
  esac
}

install_xray_manual_from_sources() {
  local mode="$1" pkg ver urls url tmpdir geo_url downloaded
  pkg="$(xray_arch_pkg)"
  tmpdir="$(mktemp -d)"

  ver="${XRAY_VERSION:-}"
  if [[ -z "${ver}" ]]; then
    ver="$(curl -fsSL --connect-timeout 10 --max-time 30 \
      https://api.github.com/repos/XTLS/Xray-core/releases/latest 2>/dev/null \
      | grep -o '"tag_name":[[:space:]]*"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')"
  fi
  [[ -z "${ver}" ]] && ver="v26.3.27"

  urls=""
  if [[ "${mode}" == "internal" ]]; then
    urls="${XRAY_MIRROR_BASE%/}/${pkg}"
  else
    urls="
https://github.com/XTLS/Xray-core/releases/download/${ver}/${pkg}
https://ghfast.top/https://github.com/XTLS/Xray-core/releases/download/${ver}/${pkg}
https://gh-proxy.com/https://github.com/XTLS/Xray-core/releases/download/${ver}/${pkg}
https://ghproxy.net/https://github.com/XTLS/Xray-core/releases/download/${ver}/${pkg}
https://gh.llkk.cc/https://github.com/XTLS/Xray-core/releases/download/${ver}/${pkg}
"
  fi

  downloaded=0
  for url in ${urls}; do
    [[ -n "${url}" ]] || continue
    log "Coba download Xray binary: ${url}"
    if curl -fsSL --connect-timeout 15 --max-time 300 --retry 5 --retry-delay 3 \
      "${url}" -o "${tmpdir}/${pkg}" 2>/dev/null; then
      if unzip -tq "${tmpdir}/${pkg}" >/dev/null 2>&1; then
        downloaded=1
        break
      fi
    fi
    rm -f "${tmpdir}/${pkg}" >/dev/null 2>&1 || true
  done

  if [[ "${downloaded}" != "1" ]]; then
    rm -rf "${tmpdir}" >/dev/null 2>&1 || true
    return 1
  fi

  unzip -oq "${tmpdir}/${pkg}" -d "${tmpdir}/bin" || { rm -rf "${tmpdir}" >/dev/null 2>&1 || true; return 1; }
  install -m 755 "${tmpdir}/bin/xray" /usr/local/bin/xray || { rm -rf "${tmpdir}" >/dev/null 2>&1 || true; return 1; }

  # Geodata opsional: config SC tidak pakai routing geoip/geosite,
  # jadi gagal download geodata tidak membatalkan instalasi.
  mkdir -p /usr/local/share/xray >/dev/null 2>&1 || true
  for geo in geoip.dat geosite.dat; do
    [[ -s "/usr/local/share/xray/${geo}" ]] && continue
    for url in ${urls}; do
      [[ -n "${url}" ]] || continue
      geo_url="${url%/${pkg}}/${geo}"
      curl -fsSL --connect-timeout 10 --max-time 120 --retry 3 \
        "${geo_url}" -o "/usr/local/share/xray/${geo}" 2>/dev/null && break
      rm -f "/usr/local/share/xray/${geo}" >/dev/null 2>&1 || true
    done
  done

  # Systemd unit (replika installer resmi) bila belum ada.
  if [[ ! -f /etc/systemd/system/xray.service ]]; then
    cat > /etc/systemd/system/xray.service <<'XRAY_UNIT_EOF'
[Unit]
Description=Xray Service
Documentation=https://github.com/xtls
After=network.target nss-lookup.target

[Service]
User=nobody
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=/usr/local/bin/xray run -config /usr/local/etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target
XRAY_UNIT_EOF
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable xray >/dev/null 2>&1 || true
  fi

  mkdir -p /usr/local/etc/xray >/dev/null 2>&1 || true
  # Placeholder config sementara agar xray.service tidak crash-loop
  # sebelum checker/API menulis config lengkap (inbound 10001-11003).
  if [[ ! -s /usr/local/etc/xray/config.json ]]; then
    cat > /usr/local/etc/xray/config.json <<'XRAY_PLACEHOLDER_EOF'
{
  "log": { "access": "/var/log/xray/access.log", "error": "/var/log/xray/error.log", "loglevel": "warning" },
  "inbounds": [],
  "outbounds": []
}
XRAY_PLACEHOLDER_EOF
  fi
  mkdir -p /var/log/xray >/dev/null 2>&1 || true
  rm -rf "${tmpdir}" >/dev/null 2>&1 || true
  command -v xray >/dev/null 2>&1
}

setup_default_banner_assets() {
  log "Menyiapkan banner default umum..."
  mkdir -p /etc/sc-qproject

  if [[ ! -s /etc/sc-qproject/banner.html || "${BANNER_FORCE_DEFAULT:-0}" == "1" ]]; then
    cat > /etc/sc-qproject/banner.html <<'EOF'
<div style="text-align:center; line-height:1.6; font-family: monospace;">

<font color="#00ffff">=======================</font><br>
<font color="#17e8ff">SECURE SSH SERVICE</font><br>
<font color="#00ffff">=======================</font><br>

<font color="#ff45ba"><b>ATURAN PEMAKAIAN</b></font><br>
<font color="#84ecdb">
Gunakan akun sesuai limit perangkat.<br>
Jangan membagikan akun ke pengguna lain.<br>
Hubungi admin layanan jika butuh bantuan.<br>
</font><br>

<font color="red"><b>Akun dapat dikunci otomatis jika melanggar limit.</b></font><br><br>
<font color="#84ecdb"><i>Terima kasih telah menggunakan layanan kami.</i></font><br>
<font color="#00ffff">=========================</font><br>

</div>
EOF
  else
    log "Banner HTML sudah ada, tidak ditimpa."
  fi

  if [[ ! -s /etc/sc-qproject/banner.txt || "${BANNER_FORCE_DEFAULT:-0}" == "1" ]]; then
    cat > /etc/sc-qproject/banner.txt <<'EOF'
=================================
       SECURE SSH SERVICE
=================================
INFORMASI LAYANAN:
- Gunakan akun sesuai limit perangkat.
- Jangan membagikan akun ke pengguna lain.
- Akun dapat dikunci otomatis jika melanggar limit.

Hubungi admin layanan jika butuh bantuan.
=================================
EOF
  else
    log "Banner TXT sudah ada, tidak ditimpa."
  fi

  chmod 644 /etc/sc-qproject/banner.html /etc/sc-qproject/banner.txt >/dev/null 2>&1 || true
}
