# ==============================================================================
# lib/10_network_tuning.sh
# MSS, IPv4 preference, conntrack, optimasi sistem, logrotate, vnStat.
# Langkah install yang memanggil fungsi di bagian ini: 04_system_optimizations, 05_logrotate, 03_vnstat
# Fungsi: network_effective_tcp_mss, clear_network_mss_rules, apply_network_mss_rules, apply_network_ipv4_preference, apply_network_compatibility, conntrack_target_max, apply_conntrack_tuning, apply_system_optimizations, setup_logrotate_optimizations, setup_vnstat
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

network_effective_tcp_mss() {
  local requested iface mtu route_max
  requested="$(echo "${NETWORK_TCP_MSS:-1360}" | tr -cd '0-9')"
  [[ -z "${requested}" || "${requested}" -lt 536 || "${requested}" -gt 1460 ]] && requested="1360"
  iface="$(ip -4 route show default 2>/dev/null | awk 'NR==1 {print $5}')"
  mtu=""
  if [[ -n "${iface}" && -r "/sys/class/net/${iface}/mtu" ]]; then
    mtu="$(tr -cd '0-9' < "/sys/class/net/${iface}/mtu")"
  fi
  if [[ -n "${mtu}" && "${mtu}" -gt 576 ]]; then
    route_max=$((mtu - 40))
    [[ "${route_max}" -lt "${requested}" ]] && requested="${route_max}"
  fi
  [[ "${requested}" -lt 536 ]] && requested="536"
  printf '%s\n' "${requested}"
}

clear_network_mss_rules() {
  local parent
  command -v iptables >/dev/null 2>&1 || return 0
  for parent in INPUT OUTPUT FORWARD; do
    while iptables -w 10 -t mangle -C "${parent}" -p tcp --tcp-flags SYN,RST SYN \
      -j SCQPROJECT_MSS >/dev/null 2>&1; do
      iptables -w 10 -t mangle -D "${parent}" -p tcp --tcp-flags SYN,RST SYN \
        -j SCQPROJECT_MSS >/dev/null 2>&1 || break
    done
  done
  iptables -w 10 -t mangle -F SCQPROJECT_MSS >/dev/null 2>&1 || true
  iptables -w 10 -t mangle -X SCQPROJECT_MSS >/dev/null 2>&1 || true
}

apply_network_mss_rules() {
  local effective_mss min_match parent
  command -v iptables >/dev/null 2>&1 || {
    log "iptables tidak tersedia, rule MSS compatibility dilewati."
    return 0
  }

  effective_mss="$(network_effective_tcp_mss)"
  min_match=$((effective_mss + 1))
  clear_network_mss_rules
  iptables -w 10 -t mangle -N SCQPROJECT_MSS >/dev/null 2>&1 || true
  iptables -w 10 -t mangle -A SCQPROJECT_MSS -p tcp --tcp-flags SYN,RST SYN \
    -m tcpmss --mss "${min_match}:65535" \
    -j TCPMSS --set-mss "${effective_mss}" >/dev/null 2>&1 || {
      log "Gagal memasang target TCPMSS; cek dukungan modul netfilter VPS."
      return 0
    }

  for parent in INPUT OUTPUT FORWARD; do
    while iptables -w 10 -t mangle -C "${parent}" -p tcp --tcp-flags SYN,RST SYN \
      -j SCQPROJECT_MSS >/dev/null 2>&1; do
      iptables -w 10 -t mangle -D "${parent}" -p tcp --tcp-flags SYN,RST SYN \
        -j SCQPROJECT_MSS >/dev/null 2>&1 || break
    done
    iptables -w 10 -t mangle -I "${parent}" 1 -p tcp --tcp-flags SYN,RST SYN \
      -j SCQPROJECT_MSS >/dev/null 2>&1 || true
  done
  fw_persist_rules
  log "Network compatibility MSS aktif: ${effective_mss} (interface default mengikuti MTU VPS)."
}

apply_network_ipv4_preference() {
  touch /etc/gai.conf
  sed -i '/^# BEGIN SC-QPROJECT NETWORK COMPAT$/,/^# END SC-QPROJECT NETWORK COMPAT$/d' /etc/gai.conf
  cat >> /etc/gai.conf <<'EOF'
# BEGIN SC-QPROJECT NETWORK COMPAT
precedence ::1/128       50
precedence ::/0          40
precedence 2002::/16     30
precedence ::/96         20
precedence ::ffff:0:0/96  100
# END SC-QPROJECT NETWORK COMPAT
EOF
}

apply_network_compatibility() {
  if ! flag_enabled "${NETWORK_COMPAT_ENABLE:-0}"; then
    clear_network_mss_rules
    fw_persist_rules
    if [[ -f /etc/gai.conf ]]; then
      sed -i '/^# BEGIN SC-QPROJECT NETWORK COMPAT$/,/^# END SC-QPROJECT NETWORK COMPAT$/d' /etc/gai.conf
    fi
    rm -f /etc/sysctl.d/99-sc-qproject-network.conf
    sysctl -w net.ipv4.tcp_mtu_probing=0 >/dev/null 2>&1 || true
    log "Network compatibility nonaktif."
    return 0
  fi

  log "Apply network compatibility (IPv4 preference + PMTU/MSS)..."
  cat > /etc/sysctl.d/99-sc-qproject-network.conf <<'EOF'
# Pulihkan koneksi TCP saat ICMP packet-too-big diblok oleh jaringan provider.
net.ipv4.tcp_mtu_probing=1
EOF
  sysctl -p /etc/sysctl.d/99-sc-qproject-network.conf >/dev/null 2>&1 || true
  apply_network_ipv4_preference
  apply_network_mss_rules
}

conntrack_target_max() {
  local gb
  gb="$(ram_mib_to_nominal_gb "$(get_total_ram_mib)")"
  if (( gb >= 4 )); then
    echo 524288
  elif (( gb >= 2 )); then
    echo 262144
  else
    echo 131072
  fi
}

apply_conntrack_tuning() {
  local file=/etc/sysctl.d/98-sc-qproject-conntrack.conf
  local max hash timeout=10 rmem=4194304 cur
  max="$(conntrack_target_max)"
  hash=$(( max / 4 ))
  mkdir -p /etc/modules-load.d /etc/modprobe.d /etc/sysctl.d
  # nf_conntrack dimuat sebelum systemd-sysctl saat boot. Tanpa ini kunci
  # net.netfilter.* belum ada dan nilainya diabaikan sampai reboot berikutnya.
  printf '%s\n' '# SC QPROJECT: kunci net.netfilter.* harus ada saat systemd-sysctl jalan.' 'nf_conntrack' \
    > /etc/modules-load.d/sc-qproject-conntrack.conf
  printf 'options nf_conntrack hashsize=%s\n' "${hash}" > /etc/modprobe.d/sc-qproject-conntrack.conf
  modprobe nf_conntrack >/dev/null 2>&1 || true

  cur="$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || echo 0)"
  if [[ "${cur}" =~ ^[0-9]+$ ]] && (( cur > max )); then max="${cur}"; fi
  cur="$(cat /proc/sys/net/netfilter/nf_conntrack_udp_timeout 2>/dev/null || echo 0)"
  if [[ "${cur}" =~ ^[0-9]+$ ]] && (( cur > 0 && cur < timeout )); then timeout="${cur}"; fi
  cur="$(cat /proc/sys/net/core/rmem_max 2>/dev/null || echo 0)"
  if [[ "${cur}" =~ ^[0-9]+$ ]] && (( cur > rmem )); then rmem="${cur}"; fi

  cat > "${file}" <<EOF
# SC QPROJECT (V.QPJ.127): tabel conntrack cukup untuk query SlowDNS, flow UDP
# sekali jalan cepat dibuang, dan dnstt boleh meminta buffer terima 4 MiB.
net.netfilter.nf_conntrack_max=${max}
net.netfilter.nf_conntrack_udp_timeout=${timeout}
net.core.rmem_max=${rmem}
EOF
  sysctl -q -p "${file}" >/dev/null 2>&1 || true

  cur="$(cat /sys/module/nf_conntrack/parameters/hashsize 2>/dev/null || echo 0)"
  if [[ "${cur}" =~ ^[0-9]+$ ]] && (( cur > 0 && cur < hash )) && [[ -w /sys/module/nf_conntrack/parameters/hashsize ]]; then
    echo "${hash}" > /sys/module/nf_conntrack/parameters/hashsize 2>/dev/null || true
  fi
  log "Conntrack: max ${max}, udp_timeout ${timeout}s, hashsize min ${hash}, rmem_max ${rmem}."
  return 0
}

apply_system_optimizations() {
  log "Apply basic optimization (1GB RAM friendly)..."

  if ! swapon --show | grep -q .; then
    if [[ ! -f /swapfile ]]; then
      fallocate -l 1G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=1024 || true
      chmod 600 /swapfile >/dev/null 2>&1 || true
      mkswap /swapfile >/dev/null 2>&1 || true
    fi
    swapon /swapfile || true
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab || true
  fi

  cat > /etc/sysctl.d/99-sc-qproject.conf <<'EOF'
vm.swappiness=10
vm.vfs_cache_pressure=50
net.core.somaxconn=1024
net.ipv4.tcp_keepalive_time=60
net.ipv4.tcp_keepalive_intvl=15
net.ipv4.tcp_keepalive_probes=4
net.ipv4.tcp_fin_timeout=15
net.ipv4.tcp_tw_reuse=1
net.ipv4.tcp_max_syn_backlog=4096
EOF
  sysctl --system >/dev/null 2>&1 || true
  apply_conntrack_tuning || true

  mkdir -p /etc/systemd/journald.conf.d
  cat > /etc/systemd/journald.conf.d/limit.conf <<'EOF'
[Journal]
SystemMaxUse=100M
RuntimeMaxUse=50M
EOF
  systemctl restart systemd-journald || true
  apply_network_compatibility
}

setup_logrotate_optimizations() {
  log "Setup logrotate ringkas..."
  # Log akses Xray mencatat setiap koneksi dan bisa ratusan MB per hari di VPS
  # ramai. maxsize merotasinya lebih awal tanpa menunggu jadwal harian.
  cat > /etc/logrotate.d/sc-qproject <<'EOF'
/var/log/xray/*.log {
  daily
  maxsize 50M
  rotate 7
  compress
  delaycompress
  missingok
  notifempty
  copytruncate
}
EOF
  # Log nginx tidak dicantumkan: paket nginx (Debian maupun nginx.org) sudah
  # membawa /etc/logrotate.d/nginx. File log yang tercantum di dua config
  # membuat logrotate menolak blok tersebut, dan dulu log Xray satu blok
  # dengan nginx sehingga bisa ikut tidak dirotasi.
  # logrotate.timer bawaan hanya harian, padahal maxsize baru berlaku saat
  # logrotate jalan. Tiap jam cukup murah: file yang belum waktunya hanya di-stat.
  if systemctl cat logrotate.timer >/dev/null 2>&1; then
    mkdir -p /etc/systemd/system/logrotate.timer.d
    cat > /etc/systemd/system/logrotate.timer.d/10-sc-qproject-hourly.conf <<'EOF'
[Timer]
OnCalendar=
OnCalendar=hourly
EOF
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl restart logrotate.timer >/dev/null 2>&1 || true
  fi
}

setup_vnstat() {
  if ! command -v vnstat >/dev/null 2>&1; then
    return
  fi
  log "Setup vnStat..."
  systemctl enable vnstat >/dev/null 2>&1 || true
  systemctl restart vnstat >/dev/null 2>&1 || true
  local iface
  iface="$(ip route 2>/dev/null | awk '/default/ {print $5; exit}')"
  if [[ -n "${iface}" ]]; then
    vnstat --add -i "${iface}" >/dev/null 2>&1 || true
  fi
}
