# ==============================================================================
# lib/06_base_packages.sh
# Paket dasar, Node.js, dan Go.
# Langkah install yang memanggil fungsi di bagian ini: 02_base_packages, 06_node, 07_go
# Fungsi: install_base_packages, ensure_node_system_path, install_node_if_missing, install_go_official_binary, install_go_if_missing
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

install_base_packages() {
  log "Install paket dasar..."
  local -a base_pkgs
  base_pkgs=(
    curl wget jq sqlite3 openssl uuid-runtime ca-certificates
    gnupg lsb-release socat cron unzip
    haproxy
    nginx certbot
    openssh-server dropbear pwgen
    build-essential python3 python3-setuptools python3-packaging
    make g++ gcc libc6-dev pkg-config libsqlite3-dev bzip2 zlib1g-dev
    netfilter-persistent iptables-persistent
  )
  apt_update_tolerant
  if ! apt_get_safe install -y "${base_pkgs[@]}"; then
    log "Gagal install paket dasar. Coba recovery default site Nginx (IPv4-only) lalu ulangi..."
    neutralize_nginx_package_default_site || true
    DEBIAN_FRONTEND=noninteractive dpkg --configure -a >/dev/null 2>&1 || true
    # Kegagalan berikutnya sering karena daftar paket apt basi: apt merujuk
    # versi .deb yang sudah dihapus dari mirror sehingga muncul 404 padahal
    # paketnya ada. Ambil ulang daftar paket lalu coba sekali lagi.
    # Di Debian 11 mengambil ulang daftar tidak cukup, karena file paketnya
    # memang sudah dihapus dari mirror; pindahkan dulu repo security-nya.
    ensure_bullseye_security_repo force || true
    apt_refresh_lists_hard
    if ! apt_get_safe install -y "${base_pkgs[@]}"; then
      # Batch gagal sering kali cuma karena SATU nama paket tidak ada di rilis
      # ini, misalnya paket transisi yang sudah dihapus di Debian/Ubuntu baru.
      # apt membatalkan SELURUH transaksi kalau begitu, jadi seluruh instalasi
      # ikut mati padahal paket lain sebenarnya tersedia. Pasang satu per satu,
      # lalu putuskan lanjut/berhenti hanya berdasarkan paket kritis.
      log "Batch gagal. Pasang paket dasar satu per satu supaya satu nama yang hilang tidak menggagalkan semuanya..."
      local pkg missing_pkgs="" crit missing_crit=""
      for pkg in "${base_pkgs[@]}"; do
        if ! apt_get_safe install -y "${pkg}" >/dev/null 2>&1; then
          missing_pkgs="${missing_pkgs}${missing_pkgs:+ }${pkg}"
        fi
      done
      if [[ -n "${missing_pkgs}" ]]; then
        log "Paket dasar yang tidak terpasang di distro ini: ${missing_pkgs}"
      fi
      for crit in curl jq sqlite3 openssl nginx haproxy python3; do
        if ! command -v "${crit}" >/dev/null 2>&1 && ! dpkg -s "${crit}" >/dev/null 2>&1; then
          missing_crit="${missing_crit}${missing_crit:+ }${crit}"
        fi
      done
      if [[ -n "${missing_crit}" ]]; then
        log "Install paket dasar gagal: paket kritis tidak tersedia: ${missing_crit}"
        return 1
      fi
      log "Paket kritis lengkap, instalasi dilanjutkan."
    fi
  fi

  # Paket opsional (beberapa distro/repo lama tidak selalu menyediakan).
  install_optional_pkg_if_available python3-certbot-nginx || true
  install_optional_pkg_if_available python3-certbot-dns-cloudflare || true
  install_optional_pkg_if_available vnstat || true
  install_optional_pkg_if_available speedtest-cli || true
  install_optional_pkg_if_available badvpn || true
}

ensure_node_system_path() {
  local node_bin tool tool_bin
  node_bin="$(command -v node 2>/dev/null || true)"
  [[ -n "${node_bin}" ]] || return 0
  if [[ ! -x /usr/bin/node ]]; then
    node_bin="$(readlink -f "${node_bin}" 2>/dev/null || printf '%s' "${node_bin}")"
    [[ "${node_bin}" != "/usr/bin/node" ]] || return 0
    ln -sfn "${node_bin}" /usr/bin/node
    log "Node ada di ${node_bin}; symlink /usr/bin/node dibuat."
  fi
  for tool in npm npx; do
    [[ -e "/usr/bin/${tool}" ]] && continue
    tool_bin="$(command -v "${tool}" 2>/dev/null || true)"
    [[ -n "${tool_bin}" && "${tool_bin}" != "/usr/bin/${tool}" ]] || continue
    ln -sfn "${tool_bin}" "/usr/bin/${tool}" >/dev/null 2>&1 || true
  done
  return 0
}

install_node_if_missing() {
  local node_major node_arch node_ver node_url tmpdir
  if command -v node >/dev/null 2>&1; then
    log "Node sudah ada: $(node -v)"
    ensure_node_system_path
    return
  fi
  log "Install Node.js (prioritas NodeSource 20, fallback 22/18)..."
  apt_update_tolerant
  apt_get_safe install -y curl ca-certificates gnupg
  ensure_apt_noninteractive
  for node_major in 20 22 18; do
    log "Coba install Node.js ${node_major} (NodeSource)..."
    if curl -fsSL --connect-timeout 15 --max-time 90 "https://deb.nodesource.com/setup_${node_major}.x" | DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 bash - && apt_get_safe install -y nodejs; then
      log "Node terpasang: $(node -v)"
      return
    fi
    log "Node ${node_major} gagal/tidak tersedia, coba versi berikutnya..."
    apt_get_safe purge -y nodejs >/dev/null 2>&1 || true
    rm -f /etc/apt/sources.list.d/nodesource.list
  done

  log "NodeSource tidak mendukung distro ini. Fallback: paket nodejs dari repo distro..."
  apt_update_tolerant
  if apt-cache show nodejs >/dev/null 2>&1 && apt_get_safe install -y nodejs npm; then
    if command -v node >/dev/null 2>&1; then
      log "Node terpasang dari repo distro: $(node -v)"
      return
    fi
  fi

  log "Fallback terakhir: binary resmi Node.js dari nodejs.org (linux)..."
  case "$(uname -m)" in
    x86_64) node_arch="x64" ;;
    aarch64|arm64) node_arch="arm64" ;;
    *) node_arch="" ;;
  esac
  if [[ -n "${node_arch}" ]]; then
    if node_ver="$(curl -fsSL --connect-timeout 15 --max-time 60 "https://nodejs.org/dist/latest-v22.x/" 2>/dev/null | grep -oE "node-v22\.[0-9]+\.[0-9]+-linux-${node_arch}\.tar\.xz" | head -n1)"; then
      node_url="https://nodejs.org/dist/latest-v22.x/${node_ver}"
      tmpdir="$(mktemp -d)"
      log "Download ${node_url}"
      if curl -fL --connect-timeout 15 --max-time 300 --retry 3 "${node_url}" -o "${tmpdir}/${node_ver}" \
        && tar -xJf "${tmpdir}/${node_ver}" -C "${tmpdir}" \
        && cp -a "${tmpdir}"/node-v22.*-linux-"${node_arch}"/. /usr/local/; then
        rm -rf "${tmpdir}" >/dev/null 2>&1 || true
        hash -r
        if command -v node >/dev/null 2>&1; then
          log "Node terpasang dari binary resmi: $(node -v)"
          ensure_node_system_path
          return
        fi
      else
        rm -rf "${tmpdir}" >/dev/null 2>&1 || true
      fi
    fi
  fi

  echo "Gagal install Node.js (NodeSource 20/22/18, repo distro, dan binary resmi)."
  exit 1
}

install_go_official_binary() {
  local go_arch go_ver tmpdir
  case "$(uname -m)" in
    x86_64) go_arch="amd64" ;;
    aarch64|arm64) go_arch="arm64" ;;
    *) return 1 ;;
  esac
  go_ver="$(curl -fsSL --connect-timeout 15 --max-time 30 "https://go.dev/VERSION?m=text" 2>/dev/null | head -n1 | tr -d '\r' || true)"
  [[ "${go_ver}" =~ ^go[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || go_ver="go1.22.12"
  tmpdir="$(mktemp -d)"
  log "Download Go ${go_ver} (${go_arch}) dari go.dev..."
  if curl -fL --connect-timeout 15 --max-time 600 --retry 3 \
      "https://go.dev/dl/${go_ver}.linux-${go_arch}.tar.gz" -o "${tmpdir}/go.tar.gz" \
    && tar -xzf "${tmpdir}/go.tar.gz" -C "${tmpdir}" \
    && [[ -x "${tmpdir}/go/bin/go" ]]; then
    rm -rf /usr/local/go
    mv "${tmpdir}/go" /usr/local/go
    ln -sfn /usr/local/go/bin/go /usr/local/bin/go
    ln -sfn /usr/local/go/bin/gofmt /usr/local/bin/gofmt
    rm -rf "${tmpdir}" >/dev/null 2>&1 || true
    hash -r
    command -v go >/dev/null 2>&1
    return
  fi
  rm -rf "${tmpdir}" >/dev/null 2>&1 || true
  return 1
}

install_go_if_missing() {
  if command -v go >/dev/null 2>&1; then
    log "Go sudah ada: $(go version)"
    return
  fi
  log "Install Go..."
  apt_update_tolerant
  if apt_get_safe install -y golang-go; then
    log "Go installed: $(go version)"
    return
  fi
  log "Install golang-go dari repo gagal (mirror tidak terjangkau?). Ambil ulang daftar paket lalu coba lagi..."
  apt_refresh_lists_hard
  if apt_get_safe install -y golang-go; then
    log "Go installed: $(go version)"
    return
  fi
  log "Repo distro masih gagal. Fallback: binary resmi Go dari go.dev..."
  if install_go_official_binary; then
    log "Go installed dari binary resmi: $(go version)"
    return
  fi
  echo "Gagal install Go (repo distro dan binary resmi go.dev). Cek koneksi VPS ke deb.debian.org dan go.dev."
  return 1
}
