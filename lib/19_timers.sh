# ==============================================================================
# lib/19_timers.sh
# Timer: auto reboot, health guard, auto backup, live tracker, notifikasi online, auto update.
# Langkah install yang memanggil fungsi di bagian ini: 27_auto_reboot, 28_auto_backup, 29_online_notify
# Fungsi: write_auto_reboot_timer_unit, setup_postboot_health_guard, setup_auto_reboot_timer, auto_backup_initial_delay_seconds, ensure_auto_backup_timer_armed, setup_auto_backup_timer, setup_ssh_live_tracker, setup_xray_live_tracker, setup_online_notify_timer
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

write_auto_reboot_timer_unit() {
  local interval_min="${1:-1440}" mode="${2:-${AUTO_REBOOT_SCHEDULE_MODE:-interval}}" wib_hour="${3:-${AUTO_REBOOT_WIB_HOUR:-3}}"
  interval_min="$(echo "${interval_min:-1440}" | tr -cd '0-9')"
  [[ -z "${interval_min}" || "${interval_min}" -lt 30 || "${interval_min}" -gt 10080 ]] && interval_min="1440"
  mode="$(echo "${mode:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${mode}" in
    daily|daily_wib|wib) mode="daily_wib" ;;
    *) mode="interval" ;;
  esac
  wib_hour="$(echo "${wib_hour:-3}" | tr -cd '0-9')"
  [[ -n "${wib_hour}" ]] && wib_hour="$((10#${wib_hour}))"
  [[ -z "${wib_hour}" || "${wib_hour}" -gt 23 ]] && wib_hour="3"

  if [[ "${mode}" == "daily_wib" ]]; then
    cat > /etc/systemd/system/sc-qproject-autoreboot.timer <<EOF
[Unit]
Description=Run SC QPROJECT auto reboot daily at $(printf '%02d' "${wib_hour}"):00 WIB

[Timer]
OnCalendar=hourly
Persistent=true
AccuracySec=1min
RandomizedDelaySec=30s
Unit=sc-qproject-autoreboot.service

[Install]
WantedBy=timers.target
EOF
    return
  fi

  cat > /etc/systemd/system/sc-qproject-autoreboot.timer <<EOF
[Unit]
Description=Run SC QPROJECT auto reboot every ${interval_min} minutes

[Timer]
OnActiveSec=${interval_min}min
OnUnitInactiveSec=${interval_min}min
Persistent=false
AccuracySec=1min
Unit=sc-qproject-autoreboot.service

[Install]
WantedBy=timers.target
EOF
}

setup_postboot_health_guard() {
  cat > /usr/local/sbin/sc-qproject-postboot-health <<'POSTBOOT_HEALTH_EOF'
#!/usr/bin/env bash
set -uo pipefail

LOCK_FILE="/run/sc-qproject-postboot-health.lock"
ACCESS_LOCK_FILE="/etc/sc-qproject-access.lock"
HAPROXY_CONFIG="/etc/haproxy/haproxy.cfg"
REPAIR_STAMP_DIR="/run/sc-qproject-health"
REPAIR_COOLDOWN_SECONDS="$(sed -n 's/^SERVICE_HEALTH_REPAIR_COOLDOWN_MINUTES=//p' /etc/sc-qproject.env 2>/dev/null | tail -n1 | tr -cd '0-9')"
[[ -z "${REPAIR_COOLDOWN_SECONDS}" ]] && REPAIR_COOLDOWN_SECONDS="15"
REPAIR_COOLDOWN_SECONDS="$(( REPAIR_COOLDOWN_SECONDS * 60 ))"
declare -a repaired_units=()
failed=0

mkdir -p /run >/dev/null 2>&1 || true
exec 9>"${LOCK_FILE}"
flock -n 9 || exit 0

log_health() {
  logger -t sc-qproject-postboot -- "$*" 2>/dev/null || true
}

unit_managed() {
  local unit="$1"
  systemctl is-active --quiet "${unit}" 2>/dev/null || \
    systemctl is-enabled --quiet "${unit}" 2>/dev/null
}

# listener_present PORT SNAPSHOT: SNAPSHOT adalah keluaran `ss -H -lnt`.
listener_present() {
  local port="$1"
  [[ "${port}" =~ ^[0-9]+$ ]] || return 1
  awk -v want="${port}" '
    {
      address=$4;
      sub(/^.*:/, "", address);
      if (address == want) found=1;
    }
    END { exit(found ? 0 : 1) }
  ' <<< "${2:-}"
}

unit_healthy() {
  local unit="$1"
  shift
  systemctl is-active --quiet "${unit}" 2>/dev/null || return 1
  # Unit tanpa port cukup dicek statusnya; `ss` tidak dipanggil.
  (( $# > 0 )) || return 0
  # Satu snapshot per percobaan, dipakai semua port unit ini. Snapshot tidak
  # disimpan: percobaan berikutnya (setelah sleep/restart) mengambil yang baru.
  # `ss` gagal = tidak sehat, sama seperti sebelumnya.
  local port listeners
  listeners="$(ss -H -lnt 2>/dev/null)" || return 1
  for port in "$@"; do
    listener_present "${port}" "${listeners}" || return 1
  done
  return 0
}

config_valid_for_unit() {
  local unit="$1"
  case "${unit}" in
    nginx.service)
      nginx -t >/dev/null 2>&1
      ;;
    haproxy.service)
      haproxy -c -f "${HAPROXY_CONFIG}" >/dev/null 2>&1
      ;;
    *)
      return 0
      ;;
  esac
}

# Watchdog jalan berkala, jadi unit yang rusak permanen tidak boleh
# di-restart tiap siklus (boros CPU/RAM di VPS kecil dan bisa menutupi
# crash loop). Simpan stempel waktu restart terakhir di /run (tmpfs).
repair_cooldown_active() {
  local unit="$1" stamp_file last now
  [[ "${REPAIR_COOLDOWN_SECONDS}" -gt 0 ]] || return 1
  stamp_file="${REPAIR_STAMP_DIR}/${unit//\//_}"
  [[ -f "${stamp_file}" ]] || return 1
  last="$(cat "${stamp_file}" 2>/dev/null | tr -cd '0-9')"
  [[ "${last}" =~ ^[0-9]+$ ]] || return 1
  now="$(date +%s)"
  (( now - last < REPAIR_COOLDOWN_SECONDS ))
}

mark_repair_attempt() {
  local unit="$1"
  mkdir -p "${REPAIR_STAMP_DIR}" >/dev/null 2>&1 || return 0
  date +%s > "${REPAIR_STAMP_DIR}/${unit//\//_}" 2>/dev/null || true
}

repair_unit_if_needed() {
  local unit="$1"
  shift
  unit_managed "${unit}" || return 0
  unit_healthy "${unit}" "$@" && return 0

  # Konfirmasi sekali lagi agar listener yang baru start tidak dianggap gagal.
  sleep 3
  unit_healthy "${unit}" "$@" && return 0
  if repair_cooldown_active "${unit}"; then
    log_health "SKIP ${unit}: masih dalam cooldown restart watchdog"
    failed=1
    return 1
  fi
  if ! config_valid_for_unit "${unit}"; then
    log_health "SKIP ${unit}: konfigurasi tidak valid"
    failed=1
    return 1
  fi
  mark_repair_attempt "${unit}"
  if ! systemctl restart "${unit}" >/dev/null 2>&1; then
    log_health "GAGAL restart ${unit}"
    failed=1
    return 1
  fi

  local attempt
  for attempt in {1..10}; do
    sleep 2
    if unit_healthy "${unit}" "$@"; then
      repaired_units+=("${unit}")
      return 0
    fi
  done
  log_health "GAGAL sehat setelah restart: ${unit}"
  failed=1
  return 1
}

if [[ -f "${ACCESS_LOCK_FILE}" ]]; then
  log_health "Pemeriksaan dilewati: akses SC sedang dikunci"
  exit 0
fi

# Self-heal rule ACCEPT service inti agar selalu berada di puncak chain INPUT.
# Tanpa ini, rule lama (connlimit/hashlimit) bisa diam-diam memblokir port SSH/WS.
if command -v iptables >/dev/null 2>&1; then
  iptables -w 10 -C INPUT -i lo -j ACCEPT >/dev/null 2>&1 || \
    iptables -w 10 -I INPUT -i lo -j ACCEPT >/dev/null 2>&1 || true
  iptables -w 10 -C INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT >/dev/null 2>&1 || \
    iptables -w 10 -I INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT >/dev/null 2>&1 || true
  iptables -w 10 -C INPUT -p tcp -m multiport --dports 80,443,109,143 -j ACCEPT >/dev/null 2>&1 || \
    iptables -w 10 -I INPUT -p tcp -m multiport --dports 80,443,109,143 -j ACCEPT >/dev/null 2>&1 || true
fi

# Pembatas trafik tunnel (layanan lokal/privat/metadata dan port penyalahgunaan)
# dan batas brute force sshd: dipasang ulang kalau hilang. Dijalankan sebelum
# gerbang ON/OFF supaya gerbang tetap menjadi aturan pertama.
if [[ -x /usr/local/sbin/sc-qproject-tunnel-guard ]]; then
  /usr/local/sbin/sc-qproject-tunnel-guard apply >/dev/null 2>&1 || \
    log_health "GAGAL menerapkan pembatas trafik tunnel"
fi

# Rapikan ACCEPT berulang dari restart backend UDP, tanpa mengubah urutan gate.
if [[ -x /usr/local/sbin/sc-qproject-udp-firewall ]]; then
  /usr/local/sbin/sc-qproject-udp-firewall cleanup >/dev/null 2>&1 || true
fi

# SlowDNS: aturan UDP 53 -> dnstt dipasang ulang kalau hilang atau tergeser
# DNAT 1:65535 milik UDP Custom. Sebelum gerbang ON/OFF, karena aturan INPUT-nya
# disisipkan di puncak chain. SlowDNS mati (default) = tidak menyentuh iptables.
if [[ -x /usr/local/sbin/sc-qproject-slowdns ]]; then
  /usr/local/sbin/sc-qproject-slowdns apply >/dev/null 2>&1 || \
    log_health "GAGAL menerapkan aturan SlowDNS"
fi

# Layanan yang dimatikan lewat menu ON/OFF LAYANAN: gerbang iptables-nya
# dipasang ulang kalau hilang (reboot tanpa netfilter-persistent) atau
# tergeser dari puncak chain oleh rule ACCEPT di atas. Semua ON = no-op.
if [[ -x /usr/local/sbin/sc-qproject-service-gate ]]; then
  /usr/local/sbin/sc-qproject-service-gate apply >/dev/null 2>&1 || \
    log_health "GAGAL menerapkan status ON/OFF layanan"
fi

# Port TLS/NTLS tambahan: pasang ulang aturan REDIRECT kalau hilang, dan lepas
# port yang belakangan dipakai program lain. Tidak menulis apa pun kalau sama.
if [[ -x /usr/local/sbin/sc-qproject-extra-ports ]]; then
  /usr/local/sbin/sc-qproject-extra-ports apply >/dev/null 2>&1 || \
    log_health "GAGAL menerapkan port TLS/NTLS tambahan"
fi

# Dependensi diperiksa lebih dulu. Unit yang sudah aktif dan listen tidak disentuh.
repair_unit_if_needed ssh.service || true
repair_unit_if_needed dropbear.service || true
repair_unit_if_needed xray.service || true
repair_unit_if_needed sc-qproject-api.service || true
# Hanya kalau SlowDNS diaktifkan (unit enabled); port-nya UDP, jadi cukup status.
repair_unit_if_needed sc-qproject-slowdns.service || true

declare -a nginx_ports=()
declare -a sshws_ports=()
if [[ -r "${HAPROXY_CONFIG}" ]]; then
  mapfile -t nginx_ports < <(awk '
    $1 == "server" && ($2 == "nginx_local" || $2 == "nginx_grpc") {
      n=split($3, address, ":"); port=address[n];
      if (port ~ /^[0-9]+$/ && !seen[port]++) print port;
    }
  ' "${HAPROXY_CONFIG}")
  mapfile -t sshws_ports < <(awk '
    $1 == "server" && $2 == "sshws_local" {
      n=split($3, address, ":"); port=address[n];
      if (port ~ /^[0-9]+$/ && !seen[port]++) print port;
    }
  ' "${HAPROXY_CONFIG}")
fi

repair_unit_if_needed sc-qproject-sshws.service "${sshws_ports[@]}" || true
repair_unit_if_needed sc-qproject-xray-payload-shim.service 10007 || true
repair_unit_if_needed nginx.service "${nginx_ports[@]}" || true
repair_unit_if_needed haproxy.service 443 || true

if [[ "${failed}" == "1" ]]; then
  log_health "Health-check selesai dengan kegagalan; cek systemctl dan journal"
  exit 1
fi
if (( ${#repaired_units[@]} > 0 )); then
  log_health "Pulih otomatis: ${repaired_units[*]}"
else
  log_health "Semua layanan inti sehat; tidak ada restart"
fi
POSTBOOT_HEALTH_EOF
  bash -n /usr/local/sbin/sc-qproject-postboot-health
  chmod 755 /usr/local/sbin/sc-qproject-postboot-health

  cat > /etc/systemd/system/sc-qproject-postboot-health.service <<'POSTBOOT_HEALTH_SERVICE_EOF'
[Unit]
Description=SC QPROJECT conservative post-boot health recovery
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-postboot-health
TimeoutStartSec=120
Nice=5
NoNewPrivileges=true
PrivateTmp=true
POSTBOOT_HEALTH_SERVICE_EOF

  local health_interval_min repeat_line
  health_interval_min="$(echo "${SERVICE_HEALTH_INTERVAL_MINUTES:-5}" | tr -cd '0-9')"
  [[ -z "${health_interval_min}" ]] && health_interval_min="5"
  # 0 = perilaku lama (sekali saat boot). >0 = watchdog berkala.
  if [[ "${health_interval_min}" -gt 0 ]]; then
    (( health_interval_min < 2 )) && health_interval_min="2"
    (( health_interval_min > 60 )) && health_interval_min="60"
    repeat_line="OnUnitInactiveSec=${health_interval_min}min"
  else
    repeat_line=""
  fi

  # PENTING: tanpa OnUnitInactiveSec, timer ini hanya jalan SEKALI (90 detik
  # setelah boot) lalu tidak pernah lagi. Service inti yang macet di tengah
  # jalan jadi tidak pernah dipulihkan otomatis dan user harus restart manual.
  cat > /etc/systemd/system/sc-qproject-postboot-health.timer <<POSTBOOT_HEALTH_TIMER_EOF
[Unit]
Description=Check SC QPROJECT core services after boot and every ${health_interval_min} minutes

[Timer]
OnActiveSec=90s
${repeat_line}
AccuracySec=10s
RandomizedDelaySec=15s
Persistent=false
Unit=sc-qproject-postboot-health.service

[Install]
WantedBy=timers.target
POSTBOOT_HEALTH_TIMER_EOF

  systemctl daemon-reload >/dev/null
  systemctl enable --now sc-qproject-postboot-health.timer >/dev/null
  systemctl restart sc-qproject-postboot-health.timer >/dev/null
}

setup_auto_reboot_timer() {
  local reboot_interval_min reboot_mode reboot_wib_hour
  reboot_interval_min="$(echo "${AUTO_REBOOT_INTERVAL_MINUTES:-1440}" | tr -cd '0-9')"
  if [[ -z "${reboot_interval_min}" || "${reboot_interval_min}" -lt 30 || "${reboot_interval_min}" -gt 10080 ]]; then
    reboot_interval_min="1440"
  fi
  AUTO_REBOOT_INTERVAL_MINUTES="${reboot_interval_min}"
  reboot_mode="$(echo "${AUTO_REBOOT_SCHEDULE_MODE:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${reboot_mode}" in
    daily|daily_wib|wib) reboot_mode="daily_wib" ;;
    *) reboot_mode="interval" ;;
  esac
  AUTO_REBOOT_SCHEDULE_MODE="${reboot_mode}"
  reboot_wib_hour="$(echo "${AUTO_REBOOT_WIB_HOUR:-3}" | tr -cd '0-9')"
  [[ -n "${reboot_wib_hour}" ]] && reboot_wib_hour="$((10#${reboot_wib_hour}))"
  if [[ -z "${reboot_wib_hour}" || "${reboot_wib_hour}" -gt 23 ]]; then
    reboot_wib_hour="3"
  fi
  AUTO_REBOOT_WIB_HOUR="${reboot_wib_hour}"

  if [[ "${AUTO_REBOOT_SCHEDULE_MODE}" == "daily_wib" ]]; then
    log "Setup auto reboot harian jam $(printf '%02d' "${AUTO_REBOOT_WIB_HOUR}"):00 WIB..."
  else
    log "Setup auto reboot berkala tiap ${AUTO_REBOOT_INTERVAL_MINUTES} menit..."
  fi

  cat > /usr/local/sbin/sc-qproject-safe-reboot <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="/etc/sc-qproject.env"
load_env_file() {
  local file="$1" line key value
  [[ -f "${file}" ]] || return 0
  while IFS= read -r line || [[ -n "${line}" ]]; do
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
  done < "${file}"
}
load_env_file "${ENV_FILE}"

AUTO_REBOOT_ENABLE="${AUTO_REBOOT_ENABLE:-0}"
AUTO_REBOOT_SCHEDULE_MODE="$(echo "${AUTO_REBOOT_SCHEDULE_MODE:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
AUTO_REBOOT_WIB_HOUR="$(echo "${AUTO_REBOOT_WIB_HOUR:-3}" | tr -cd '0-9')"
[[ -n "${AUTO_REBOOT_WIB_HOUR}" ]] && AUTO_REBOOT_WIB_HOUR="$((10#${AUTO_REBOOT_WIB_HOUR}))"
[[ "${AUTO_REBOOT_ENABLE}" == "1" ]] || exit 0
case "${AUTO_REBOOT_SCHEDULE_MODE}" in
  daily|daily_wib|wib) AUTO_REBOOT_SCHEDULE_MODE="daily_wib" ;;
  *) AUTO_REBOOT_SCHEDULE_MODE="interval" ;;
esac
[[ -z "${AUTO_REBOOT_WIB_HOUR}" || "${AUTO_REBOOT_WIB_HOUR}" -gt 23 ]] && AUTO_REBOOT_WIB_HOUR="3"

if [[ "${AUTO_REBOOT_SCHEDULE_MODE}" == "daily_wib" ]]; then
  wib_now="$(TZ=Asia/Jakarta date +%H)"
  wib_date="$(TZ=Asia/Jakarta date +%F)"
  target_hour="$(printf "%02d" "${AUTO_REBOOT_WIB_HOUR}")"
  stamp_file="/var/lib/sc-qproject/last-auto-reboot-date"
  mkdir -p /var/lib/sc-qproject >/dev/null 2>&1 || true
  [[ "${wib_now}" == "${target_hour}" ]] || exit 0
  [[ "$(cat "${stamp_file}" 2>/dev/null || true)" == "${wib_date}" ]] && exit 0
  uptime_sec="$(awk '{print int($1)}' /proc/uptime 2>/dev/null || echo 0)"
  # Cegah loop reboot kalau timer ikut terpanggil tepat setelah boot.
  [[ "${uptime_sec}" -lt 600 ]] && exit 0
  printf '%s\n' "${wib_date}" > "${stamp_file}" 2>/dev/null || true
fi

logger -t sc-qproject "Auto reboot timer triggered (${AUTO_REBOOT_SCHEDULE_MODE})."
sync
sleep 2
/usr/bin/systemctl reboot
EOF
  chmod +x /usr/local/sbin/sc-qproject-safe-reboot

  cat > /etc/systemd/system/sc-qproject-autoreboot.service <<'EOF'
[Unit]
Description=SC QPROJECT Safe Auto Reboot
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-safe-reboot
NoNewPrivileges=true
PrivateTmp=true
EOF

  write_auto_reboot_timer_unit "${AUTO_REBOOT_INTERVAL_MINUTES}" "${AUTO_REBOOT_SCHEDULE_MODE}" "${AUTO_REBOOT_WIB_HOUR}"

  systemctl daemon-reload
  if [[ "${AUTO_REBOOT_ENABLE}" == "1" ]]; then
    systemctl enable --now sc-qproject-autoreboot.timer
  else
    systemctl disable --now sc-qproject-autoreboot.timer >/dev/null 2>&1 || true
  fi
  setup_postboot_health_guard
}

auto_backup_initial_delay_seconds() {
  local interval_min="${1:-1440}" interval_sec now_epoch last_epoch delta remaining
  interval_min="$(printf '%s' "${interval_min}" | tr -cd '0-9')"
  [[ -z "${interval_min}" || "${interval_min}" -lt 1 ]] && interval_min="1440"
  interval_sec="$(( interval_min * 60 ))"
  now_epoch="$(date +%s)"
  last_epoch="$(cat /var/lib/sc-qproject/last-auto-backup-epoch 2>/dev/null || true)"
  remaining="300"
  if [[ "${last_epoch}" =~ ^[0-9]+$ ]]; then
    delta="$(( now_epoch - last_epoch ))"
    if (( delta >= 0 && delta < interval_sec )); then
      remaining="$(( interval_sec - delta ))"
    else
      remaining="60"
    fi
  fi
  (( remaining < 60 )) && remaining="60"
  (( remaining > interval_sec )) && remaining="${interval_sec}"
  printf '%s\n' "${remaining}"
}

ensure_auto_backup_timer_armed() {
  local attempt timer_state
  if ! systemctl enable sc-qproject-autobackup.timer >/dev/null 2>&1; then
    log "Gagal enable timer auto-backup."
    return 1
  fi
  if ! systemctl restart sc-qproject-autobackup.timer >/dev/null 2>&1; then
    log "Gagal me-restart timer auto-backup."
    return 1
  fi
  for attempt in 1 2 3 4 5; do
    timer_state="$(systemctl show sc-qproject-autobackup.timer -p SubState --value 2>/dev/null || true)"
    if systemctl is-active --quiet sc-qproject-autobackup.timer && \
       timer_substate_ok "${timer_state}"; then
      return 0
    fi
    sleep 1
  done
  log "Timer auto-backup tidak terjadwal setelah diaktifkan (state=${timer_state:-unknown})."
  return 1
}

setup_auto_backup_timer() {
  local backup_interval_min backup_mode backup_wib_hour backup_initial_delay_sec
  backup_interval_min="$(echo "${AUTO_BACKUP_INTERVAL_MINUTES:-1440}" | tr -cd '0-9')"
  if [[ -z "${backup_interval_min}" || "${backup_interval_min}" -lt 1 || "${backup_interval_min}" -gt 10080 ]]; then
    backup_interval_min="1440"
  fi
  AUTO_BACKUP_INTERVAL_MINUTES="${backup_interval_min}"
  backup_mode="$(echo "${AUTO_BACKUP_SCHEDULE_MODE:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${backup_mode}" in
    daily|daily_wib|wib) backup_mode="daily_wib" ;;
    *) backup_mode="interval" ;;
  esac
  AUTO_BACKUP_SCHEDULE_MODE="${backup_mode}"
  backup_wib_hour="$(echo "${AUTO_BACKUP_WIB_HOUR:-2}" | tr -cd '0-9')"
  if [[ -z "${backup_wib_hour}" || "${backup_wib_hour}" -gt 23 ]]; then
    backup_wib_hour="2"
  fi
  AUTO_BACKUP_WIB_HOUR="${backup_wib_hour}"
  backup_initial_delay_sec="$(auto_backup_initial_delay_seconds "${AUTO_BACKUP_INTERVAL_MINUTES}")"

  if [[ "${AUTO_BACKUP_SCHEDULE_MODE}" == "daily_wib" ]]; then
    log "Setup auto backup harian jam $(printf '%02d' "${AUTO_BACKUP_WIB_HOUR}"):00 WIB..."
  else
    log "Setup auto backup berkala tiap ${AUTO_BACKUP_INTERVAL_MINUTES} menit..."
  fi

  # Bersihkan trigger legacy agar tidak dobel jalan (mis. cron lama tiap 10 menit).
  rm -f /etc/cron.d/sc-qproject-autobackup /etc/cron.d/sc-autobackup /etc/cron.d/autobackup-sc-qproject >/dev/null 2>&1 || true
  if command -v crontab >/dev/null 2>&1; then
    (crontab -l 2>/dev/null | grep -v 'sc-qproject-auto-backup' | crontab -) >/dev/null 2>&1 || true
  fi

  mkdir -p /usr/local/lib/sc-qproject
  cat > /usr/local/lib/sc-qproject/backup-state.py <<'BACKUP_STATE_PY'
"""Portable identity and SSH runtime for native AutoSC account backups."""
import json
import os
import re
import shlex
import stat
import subprocess
import tempfile
from datetime import datetime, timedelta

SC_ENV = "/etc/sc-qproject.env"
APP_ENV = "/opt/sc-qproject/.env"
KEY_DIR = "/etc/sc-qproject/slowdns"
HAPROXY = "/etc/haproxy/haproxy.cfg"
NGINX = "/etc/nginx/sites-available/sc-qproject.conf"
SLOWDNS = "/usr/local/sbin/sc-qproject-slowdns"
SLOWDNS_UNIT = "/etc/systemd/system/sc-qproject-slowdns.service"
SLOWDNS_KEYS = (
    "SLOWDNS_NS_DOMAIN", "SLOWDNS_LISTEN_PORT", "SLOWDNS_MTU",
    "SLOWDNS_MEMORY_MAX", "SLOWDNS_KCP_WINDOW", "SLOWDNS_KCP_INTERVAL",
    "SLOWDNS_KCP_ACK_NODELAY", "SLOWDNS_DIRECT_BIND", "SLOWDNS_UDP_BATCH",
    "SLOWDNS_RECORD_QUEUE",
    "SLOWDNS_GOMAXPROCS", "SLOWDNS_GOGC",
    "SLOWDNS_AUTO_LOCK_ENABLE", "SLOWDNS_SSH_ENABLE", "SLOWDNS_HC_ENABLE",
    "SLOWDNS_HC_USE_PRIMARY", "SLOWDNS_XRAY_ENABLE",
    "SLOWDNS_XRAY_NS_DOMAIN",
)


def read_text(path):
    try:
        with open(path, encoding="utf-8", newline="") as f:
            return f.read()
    except FileNotFoundError:
        return ""


def read_env(path=SC_ENV):
    result = {}
    for line in read_text(path).splitlines():
        if "=" not in line or line.lstrip().startswith("#"):
            continue
        key, value = line.split("=", 1)
        try:
            parts = shlex.split(value, comments=False)
            result[key.strip()] = parts[0] if len(parts) == 1 else value.strip()
        except ValueError:
            result[key.strip()] = value.strip().strip("\"'")
    return result


def atomic_write(path, text, mode=0o600):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".sc-restore-", dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
            os.fchmod(f.fileno(), mode)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def env_text(path, updates):
    lines, seen = [], set()
    for line in read_text(path).splitlines():
        key = line.split("=", 1)[0].strip()
        if "=" in line and not line.lstrip().startswith("#") and key in updates:
            if key not in seen:
                lines.append(key + "=" + shlex.quote(str(updates[key])))
                seen.add(key)
        else:
            lines.append(line)
    lines.extend(key + "=" + shlex.quote(str(value)) for key, value in updates.items() if key not in seen)
    return "\n".join(lines) + "\n"


def command(args, data=None, required=True):
    result = subprocess.run(args, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=600)
    if required and result.returncode:
        # Never include command input/output: it can contain private keys/passwords.
        raise RuntimeError("Restore gagal pada " + os.path.basename(args[0]))
    return result


def domain_name(value, empty=False):
    value = str(value or "").strip().lower().rstrip(".")
    if not value and empty:
        return ""
    if len(value) > 253 or not re.fullmatch(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}", value):
        raise ValueError("Domain backup tidak valid")
    return value


def key_pair(private, public):
    private, public = str(private or "").strip().lower(), str(public or "").strip().lower()
    if not re.fullmatch(r"[0-9a-f]{64}", private) or not re.fullmatch(r"[0-9a-f]{64}", public):
        raise ValueError("Pasangan kunci SlowDNS tidak lengkap/valid")
    der = bytes.fromhex("302e020100300506032b656e04220420" + private)
    derived = command(["openssl", "pkey", "-inform", "DER", "-pubout", "-outform", "DER"], der).stdout
    if len(derived) != 44 or derived[-32:].hex() != public:
        raise ValueError("Private key dan pubkey SlowDNS tidak cocok")
    return private, public


def validate_tls(pem, domain):
    if not isinstance(pem, str) or len(pem) > 65536:
        raise ValueError("Sertifikat backup tidak valid")
    raw = pem.encode()
    host_check = command(["openssl", "x509", "-noout", "-checkhost", domain], raw).stdout
    if b"does match certificate" not in host_check:
        raise ValueError("Sertifikat backup tidak mencakup domain")
    command(["openssl", "x509", "-noout", "-checkend", "0"], raw)
    cert_public = command(["openssl", "x509", "-pubkey", "-noout"], raw).stdout
    key_public = command(["openssl", "pkey", "-pubout"], raw).stdout
    if cert_public != key_public:
        raise ValueError("Sertifikat dan private key domain tidak cocok")


def export_identity():
    env = read_env()
    domain = domain_name(env.get("DOMAIN"), empty=True)
    identity = {"version": 1, "domain": domain}
    private = read_text(KEY_DIR + "/server.key").strip()
    public = read_text(KEY_DIR + "/server.pub").strip()
    enabled = str(env.get("SLOWDNS_ENABLE", "0")).lower() in ("1", "true", "yes", "on")
    # The standard backup carries DNSTT identity. An HC-only install without
    # a DNSTT NS keeps its separately provisioned endpoint on the destination.
    if not enabled or env.get("SLOWDNS_NS_DOMAIN"):
        slowdns = {"enabled": enabled, "settings": {key: env[key] for key in SLOWDNS_KEYS if key in env}}
        if private or public or enabled:
            private, public = key_pair(private, public)
            slowdns.update(private_key=private, public_key=public)
        identity["slowdns"] = slowdns
    match = re.search(r"\bcrt\s+(/etc/haproxy/certs/[^\s]+\.pem)", read_text(HAPROXY))
    if match and domain:
        cert_domain = domain_name(os.path.basename(match[1])[:-4])
        pem = read_text(match[1])
        validate_tls(pem, domain)
        identity["tls"] = {"cert_domain": cert_domain, "pem": pem}
    return identity


class IdentityRestore:
    def __init__(self, identity):
        self.files, self.saved, self.touched = {}, {}, False
        self.updates = {}
        self.slowdns = None
        self.was_active = self.was_enabled = False
        if identity is None:
            return  # v1/v2 account backups never change the destination identity.
        if not isinstance(identity, dict) or identity.get("version") != 1:
            raise ValueError("Identitas backup tidak didukung")
        current = read_env()
        domain = domain_name(identity.get("domain"), empty=True)
        updates = {}
        if domain:
            updates["DOMAIN"] = domain
        tls = identity.get("tls")
        if domain and domain != current.get("DOMAIN", "") and not tls:
            raise ValueError("Backup tanpa sertifikat: pasang AutoSC dengan domain asal sebelum restore")
        if tls is not None:
            if not isinstance(tls, dict) or not domain:
                raise ValueError("Sertifikat backup tidak valid")
            cert_domain = domain_name(tls.get("cert_domain"))
            pem = tls.get("pem")
            validate_tls(pem, domain)
            cert_path = "/etc/haproxy/certs/" + cert_domain + ".pem"
            self.files[cert_path] = (pem, 0o600)
            haproxy = read_text(HAPROXY)
            if not re.search(r"\bcrt\s+\S+", haproxy):
                raise ValueError("Konfigurasi TLS HAProxy tujuan tidak ditemukan")
            self.files[HAPROXY] = (re.sub(r"(\bcrt\s+)\S+", lambda m: m[1] + cert_path, haproxy), 0o644)
        if domain and os.path.isfile(NGINX):
            nginx = re.sub(r"(?m)^(\s*server_name\s+)[^;]*;", lambda m: m[1] + domain + " *." + domain + ";", read_text(NGINX))
            self.files[NGINX] = (nginx, 0o644)
        slowdns = identity.get("slowdns")
        if slowdns is not None:
            if not isinstance(slowdns, dict) or not isinstance(slowdns.get("enabled"), bool):
                raise ValueError("Konfigurasi SlowDNS backup tidak valid")
            private, public = slowdns.get("private_key"), slowdns.get("public_key")
            if private or public or slowdns["enabled"]:
                private, public = key_pair(private, public)
            settings = slowdns.get("settings", {})
            if not isinstance(settings, dict) or any(key not in SLOWDNS_KEYS for key in settings):
                raise ValueError("Pengaturan SlowDNS backup tidak valid")
            for key, value in settings.items():
                if not isinstance(value, str) or len(value) > 100 or re.search(r"[^a-zA-Z0-9_.-]", value):
                    raise ValueError("Nilai pengaturan SlowDNS tidak valid")
                updates[key] = value
            ns = domain_name(settings.get("SLOWDNS_NS_DOMAIN"), empty=not slowdns["enabled"])
            if slowdns["enabled"] and (len(ns.split(".")) < 3 or ns == domain):
                raise ValueError("Domain NS SlowDNS backup tidak valid")
            if not os.path.isfile(SLOWDNS):
                raise ValueError("Update AutoSC tujuan sebelum memulihkan SlowDNS")
            updates["SLOWDNS_ENABLE"] = "1" if slowdns["enabled"] else "0"
            if private:
                self.files[KEY_DIR + "/server.key"] = (private + "\n", 0o600)
                self.files[KEY_DIR + "/server.pub"] = (public + "\n", 0o644)
            self.slowdns = slowdns
        if updates:
            self.updates = updates
            self.files[SC_ENV] = (env_text(SC_ENV, updates), 0o600)
            if os.path.isfile(APP_ENV):
                self.files[APP_ENV] = (env_text(APP_ENV, updates), 0o600)
        self.snapshot(set(self.files) | ({SLOWDNS_UNIT} if self.slowdns else set()))

    def snapshot(self, paths):
        for path in paths:
            if path in self.saved:
                continue
            if os.path.isfile(path):
                info = os.stat(path)
                self.saved[path] = (read_text(path), stat.S_IMODE(info.st_mode), info.st_uid, info.st_gid)
            else:
                self.saved[path] = None

    def stage_runtime(self, settings, data):
        # Native and legacy backups share one file transaction. Only allowlisted
        # settings reach this method; identity-specific values keep precedence.
        current = {**read_env(APP_ENV), **read_env(SC_ENV)}
        changed_notifier = any(key in settings and settings[key] != current.get(key, "")
                               for key in ("TELEGRAM_BOT_TOKEN", "TELEGRAM_CHAT_ID"))
        self.updates = {**settings, **self.updates}
        if self.updates:
            self.files[SC_ENV] = (env_text(SC_ENV, self.updates), 0o600)
            if os.path.isfile(APP_ENV):
                self.files[APP_ENV] = (env_text(APP_ENV, self.updates), 0o600)
        self.files.update(banner_restore_files(data))
        if changed_notifier:
            # Backoff/last-send state belongs to the destination, not the backup.
            self.files["/var/lib/sc-qproject/online-notify.status"] = ("", 0o600)
            self.files["/var/lib/sc-qproject/online-notify.last"] = ("", 0o600)
        self.snapshot(self.files)

    def apply(self):
        if not self.files:
            return
        self.touched = True
        if self.slowdns:
            self.was_active = command(["systemctl", "is-active", "--quiet", "sc-qproject-slowdns.service"], required=False).returncode == 0
            self.was_enabled = command(["systemctl", "is-enabled", "--quiet", "sc-qproject-slowdns.service"], required=False).returncode == 0
            command([SLOWDNS, "disable"])
        for path, (text, mode) in self.files.items():
            # Preserve all unrelated destination settings while applying the plan.
            if path in (SC_ENV, APP_ENV):
                text = env_text(path, self.updates)
            atomic_write(path, text, mode)
        if HAPROXY in self.files:
            command(["haproxy", "-c", "-f", HAPROXY])
        if NGINX in self.files:
            command(["nginx", "-t"])
        if "/etc/ssh/sshd_config" in self.files:
            command(["sshd", "-t"])
        if self.slowdns:
            if os.path.isdir(KEY_DIR):
                os.chmod(KEY_DIR, 0o750)
            command([SLOWDNS, "setup"])
            command(["/usr/local/sbin/sc-qproject-service-gate", "apply"])

    def rollback(self):
        if not self.touched:
            return
        if self.slowdns:
            command([SLOWDNS, "disable"], required=False)
        for path, saved in self.saved.items():
            if saved is None:
                if os.path.exists(path):
                    os.unlink(path)
            else:
                atomic_write(path, saved[0], saved[1])
                os.chown(path, saved[2], saved[3])
        if self.slowdns:
            command(["systemctl", "daemon-reload"], required=False)
            if self.was_enabled:
                command(["systemctl", "enable", "--no-reload", "sc-qproject-slowdns.service"], required=False)
            if self.was_active:
                # Recreate the HC unit and its key from the restored configuration.
                if read_env().get("SLOWDNS_HC_ENABLE", "").lower() in ("1", "true", "yes", "on") or os.path.isfile(KEY_DIR + "-hc/domain"):
                    command([SLOWDNS, "setup"], required=False)
                command(["systemctl", "start", "sc-qproject-slowdns.service"], required=False)
            command([SLOWDNS, "apply"], required=False)
            command(["/usr/local/sbin/sc-qproject-service-gate", "apply"], required=False)


def _banner_text(data, key):
    value = data[key]
    if value is None:
        return ""
    if not isinstance(value, str) or "\x00" in value:
        raise ValueError("Isi banner backup harus teks tanpa NUL")
    return value


def _dropbear_banner_command(command_line, banner_path):
    # Keep the original spelling of every non-banner argument, including
    # executable/version, ports, hardening flags and systemd specifiers.
    pattern = r'''(?:[^\s"'\\]+|\\.|"(?:[^"\\]|\\.)*"|'[^']*')+'''
    tokens = list(re.finditer(pattern, command_line))
    cursor, values = 0, []
    for token in tokens:
        if command_line[cursor:token.start()].strip():
            raise ValueError("ExecStart Dropbear tidak dapat dibaca dengan aman")
        try:
            parsed = shlex.split(token[0], posix=True)
        except ValueError:
            raise ValueError("Kutip ExecStart Dropbear tidak valid") from None
        if len(parsed) != 1:
            raise ValueError("Argumen ExecStart Dropbear tidak valid")
        values.append(parsed[0])
        cursor = token.end()
    if command_line[cursor:].strip() or not values:
        raise ValueError("ExecStart Dropbear tidak dapat dibaca dengan aman")
    executable = os.path.basename(values[0].lstrip("-+!:@"))
    if not re.fullmatch(r"dropbear(?:-[A-Za-z0-9._-]+)?", executable):
        raise ValueError("ExecStart layanan Dropbear bukan binary AutoSC yang dikenali")
    removals, i = [], 1
    while i < len(tokens):
        if values[i] == "-b":
            if i + 1 >= len(tokens) or values[i + 1].startswith("-"):
                raise ValueError("Argumen banner Dropbear lama tidak lengkap")
            removals.append((tokens[i].start(), tokens[i + 1].end()))
            i += 2
        elif values[i].startswith("-b") and len(values[i]) > 2:
            removals.append((tokens[i].start(), tokens[i].end()))
            i += 1
        else:
            i += 1
    for start, end in reversed(removals):
        command_line = command_line[:start].rstrip() + command_line[end:]
    command_line = command_line.rstrip()
    return command_line + (" -b " + banner_path if banner_path else "")


def _dropbear_without_extra_banner(config):
    def update(match):
        value = match[1]
        raw = value.strip()
        if not raw:
            return match[0]
        quote = raw[0] if len(raw) >= 2 and raw[0] == raw[-1] and raw[0] in ("'", '"') else ""
        args = raw[1:-1] if quote else raw
        # Keep the outer shell quoting/expansions and every non-banner flag.
        # DROPBEAR_BANNER below owns the sole safe banner path for defaults.
        cleaned = _dropbear_banner_command("dropbear " + args, "")[len("dropbear "):]
        if cleaned == args:
            return match[0]
        if not quote:
            quote = '"'
        return "DROPBEAR_EXTRA_ARGS=" + quote + cleaned + quote
    return re.sub(r"(?m)^DROPBEAR_EXTRA_ARGS=([^\r\n]*)", update, config)


def banner_restore_files(data):
    """Plan only explicitly supplied banners; no writes, commands or restarts."""
    html_path = "/etc/sc-qproject/banner.html"
    txt_path = "/etc/sc-qproject/banner.txt"
    compact_path = "/etc/sc-qproject/banner-dropbear.html"
    sshd_path = "/etc/ssh/sshd_config"
    defaults_path = "/etc/default/dropbear"
    override_path = "/etc/systemd/system/dropbear.service.d/override.conf"
    files = {}
    if "banner_txt" in data:
        files[txt_path] = (_banner_text(data, "banner_txt"), 0o644)
    if "banner_html" not in data:
        return files
    html = _banner_text(data, "banner_html")
    files[html_path] = (html, 0o644)
    # Never let a stale compact copy reappear after a later heal/restart.
    files[compact_path] = ("", 0o644)
    banner_path = html_path if html and len(html.encode("utf-8")) <= 1990 else ""
    if html and not banner_path:
        compact = html.replace("\r", "").replace("\n", " ").replace("\t", " ")
        compact = re.sub(r"<!--(?:[^-]|-[^-])*-->", "", compact)
        compact = re.sub(r" +", " ", compact).strip(" ")
        if compact and len(compact.encode("utf-8")) <= 1990:
            files[compact_path] = (compact, 0o644)
            banner_path = compact_path
    if os.path.isfile(sshd_path):
        config = read_text(sshd_path)
        prefix = "# SC QPROJECT restored banner\n"
        config = re.sub(r"\A# SC QPROJECT restored banner\r?\nBanner [^\r\n]*\r?\n", "", config, count=1)
        # Global first value, before existing Includes/Match blocks. Do not
        # rewrite any authentication directives or administrator access.
        files[sshd_path] = (prefix + "Banner " + (html_path if html else "none") + "\n" + config, 0o644)
    if os.path.isfile(defaults_path):
        config = _dropbear_without_extra_banner(read_text(defaults_path))
        value = 'DROPBEAR_BANNER="' + banner_path + '"'
        if re.search(r"(?m)^DROPBEAR_BANNER=", config):
            config = re.sub(r"(?m)^DROPBEAR_BANNER=[^\r\n]*", lambda _: value, config)
        else:
            config += ("" if not config or config.endswith("\n") else "\n") + value + "\n"
        files[defaults_path] = (config, 0o644)
    if os.path.isfile(override_path):
        config = read_text(override_path)
        starts = list(re.finditer(r"(?m)^ExecStart=([^\r\n]+)", config))
        if len(starts) > 1:
            raise ValueError("Override Dropbear memiliki lebih dari satu ExecStart")
        if starts:
            start = starts[0]
            updated = _dropbear_banner_command(start[1], banner_path)
            config = config[:start.start(1)] + updated + config[start.end(1):]
            files[override_path] = (config, 0o644)
    return files

def normalize_expiry(value):
    raw = str(value or "").strip()
    if raw.lower() in ("", "none", "null", "unlimited", "never", "0"):
        return ""
    try:
        if re.fullmatch(r"\d{4}-\d{2}-\d{2}", raw):
            return datetime.strptime(raw, "%Y-%m-%d").strftime("%Y-%m-%d")
        parsed = datetime.fromisoformat(raw.replace("Z", "+00:00"))
        if parsed.tzinfo:
            parsed = parsed.astimezone().replace(tzinfo=None)
        return parsed.strftime("%Y-%m-%d %H:%M:%S")
    except ValueError:
        raise ValueError("Tanggal kedaluwarsa backup tidak valid") from None


def expired(value):
    return bool(value) and (value < datetime.now().strftime("%Y-%m-%d") if len(value) == 10 else value <= datetime.now().strftime("%Y-%m-%d %H:%M:%S"))


def sync_ssh(rows, known_users=None):
    if not rows:
        return lambda: None
    import pwd
    env = read_env()
    shell = env.get("SSH_TUNNEL_SHELL") or "/usr/local/sbin/sc-qproject-tunnel-shell"
    group = "sc-qproject-tunnel"
    previous = {}
    for row in rows:
        user = row["username"]
        try:
            existing = pwd.getpwnam(user)
        except KeyError:
            existing = None
        if existing and existing.pw_uid < 1000:
            raise ValueError("Backup tidak boleh menimpa akun sistem")
        if existing and known_users is not None and user.lower() not in known_users:
            raise ValueError("Backup tidak boleh menimpa user Linux di luar database AutoSC")
        shadow = command(["getent", "shadow", user]).stdout.decode().strip().split(":") if existing else None
        if existing and (len(shadow) < 8 or shadow[0] != user):
            raise ValueError("Status akun Linux lama tidak dapat dicadangkan")
        previous[user] = (existing, shadow)
    changed = []

    def undo():
        for user in reversed(changed):
            existing, shadow = previous[user]
            if existing is None:
                command(["userdel", user], required=False)
            else:
                command(["usermod", "-s", existing.pw_shell, "-g", str(existing.pw_gid), "-p", shadow[1], user], required=False)
                command(["chage", "-E", shadow[7] or "-1", user], required=False)
                command(["chage", "-d", shadow[2] or "-1", user], required=False)

    command(["groupadd", "-r", "-f", group])
    shells = read_text("/etc/shells").splitlines()
    if shell not in shells:
        atomic_write("/etc/shells", "\n".join(shells + [shell]) + "\n", 0o644)
    try:
        for row in rows:
            user = row["username"]
            existing, shadow = previous[user]
            active = row["status"] == "AKTIF" and not expired(row["date_exp"])
            if not active:
                if existing:
                    changed.append(user)
                    command(["passwd", "-l", user])
                    command(["usermod", "-s", "/usr/sbin/nologin", user])
                continue
            if not existing:
                command(["useradd", "-m", "-d", "/home/" + user, "-s", shell, "-g", group, user])
            changed.append(user)
            command(["usermod", "-s", shell, "-g", group, user])
            command(["chpasswd"], (user + ":" + row["password"] + "\n").encode())
            # Linux chage is date-only: enforce the exact time in the existing checker.
            expiry = (datetime.strptime(row["date_exp"][:10], "%Y-%m-%d") + timedelta(days=1)).strftime("%Y-%m-%d") if row["date_exp"] else "-1"
            command(["chage", "-E", expiry, user])
    except Exception:
        undo()
        raise
    return undo
BACKUP_STATE_PY
  chmod 600 /usr/local/lib/sc-qproject/backup-state.py

  cat > /usr/local/sbin/sc-qproject-auto-backup <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
umask 077
exec 9>/run/sc-qproject-account-restore.lock
flock -s -w 30 9 || { echo "Backup menunggu restore yang masih berjalan."; exit 1; }

ENV_FILE="/etc/sc-qproject.env"
load_env_file() {
  local file="$1" line key value
  [[ -f "${file}" ]] || return 0
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%$'\r'}"
    [[ -z "${line//[[:space:]]/}" || "${line}" =~ ^[[:space:]]*# ]] && continue
    [[ "${line}" == *"="* ]] || continue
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
  done < "${file}"
}
load_env_file "${ENV_FILE}"

DOMAIN="${DOMAIN:-unknown}"
DB_PATH="${DB_PATH:-/usr/sbin/potatonc/potato.db}"
AUTO_BACKUP_ENABLE="${AUTO_BACKUP_ENABLE:-1}"
AUTO_BACKUP_DIR="${AUTO_BACKUP_DIR:-/root/backup-sc-qproject}"
AUTO_BACKUP_KEEP_DAYS="${AUTO_BACKUP_KEEP_DAYS:-7}"
AUTO_BACKUP_INTERVAL_MINUTES="${AUTO_BACKUP_INTERVAL_MINUTES:-1440}"
AUTO_BACKUP_SCHEDULE_MODE="${AUTO_BACKUP_SCHEDULE_MODE:-interval}"
AUTO_BACKUP_WIB_HOUR="${AUTO_BACKUP_WIB_HOUR:-2}"
TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-}"

mode="${1:-manual}"
mkdir -p "${AUTO_BACKUP_DIR}" /var/lib/sc-qproject

# Gate hanya untuk mode terjadwal; mode manual dari menu tetap boleh jalan.
if [[ "${mode}" == "scheduled" && "${AUTO_BACKUP_ENABLE}" != "1" ]]; then
  exit 0
fi

if [[ "${mode}" == "scheduled" ]]; then
  sched_mode="$(echo "${AUTO_BACKUP_SCHEDULE_MODE:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  if [[ "${sched_mode}" == "daily" || "${sched_mode}" == "daily_wib" || "${sched_mode}" == "wib" ]]; then
    wib_hour_now="$(TZ=Asia/Jakarta date +%H)"
    wib_date="$(TZ=Asia/Jakarta date +%F)"
    target_wib_hour="$(echo "${AUTO_BACKUP_WIB_HOUR:-2}" | tr -cd '0-9')"
    [[ -z "${target_wib_hour}" || "${target_wib_hour}" -gt 23 ]] && target_wib_hour="2"
    target_wib_hour="$(printf "%02d" "${target_wib_hour}")"
    stamp_file="/var/lib/sc-qproject/last-auto-backup-date"
    last_date="$(cat "${stamp_file}" 2>/dev/null || true)"
    [[ "${wib_hour_now}" == "${target_wib_hour}" ]] || exit 0
    [[ "${last_date}" == "${wib_date}" ]] && exit 0
  else
    interval_min="$(echo "${AUTO_BACKUP_INTERVAL_MINUTES:-1440}" | tr -cd '0-9')"
    [[ -z "${interval_min}" || "${interval_min}" -lt 1 ]] && interval_min="1440"
    interval_sec="$(( interval_min * 60 ))"
    now_epoch="$(date +%s)"
    epoch_file="/var/lib/sc-qproject/last-auto-backup-epoch"
    last_epoch="$(cat "${epoch_file}" 2>/dev/null || true)"
    if [[ "${last_epoch}" =~ ^[0-9]+$ ]]; then
      delta="$(( now_epoch - last_epoch ))"
      [[ "${delta}" -lt "${interval_sec}" ]] && exit 0
    fi
  fi
fi


ts_wib="$(TZ=Asia/Jakarta date +%Y%m%d-%H%M%S)"
backup_json="${AUTO_BACKUP_DIR}/scqproject-accounts-${ts_wib}-WIB.json"
if [[ "${mode}" == "export" ]]; then
  backup_json="${2:?file tujuan export wajib diisi}"
fi

if [[ ! -f "${DB_PATH}" ]]; then
  echo "DB tidak ditemukan: ${DB_PATH}"
  exit 1
fi

python3 - "${DB_PATH}" "${DOMAIN}" "${backup_json}" <<'PY'
import json
import sqlite3
import sys
import os
from datetime import datetime, timezone

db_path = sys.argv[1]
domain = sys.argv[2]
out_path = sys.argv[3]
import importlib.util
spec = importlib.util.spec_from_file_location("backup_state", "/usr/local/lib/sc-qproject/backup-state.py")
state = importlib.util.module_from_spec(spec)
spec.loader.exec_module(state)
identity = state.export_identity()

conn = sqlite3.connect(db_path)
conn.row_factory = sqlite3.Row
cur = conn.cursor()
conn.execute("BEGIN")

def fetch(table, cols):
    q = "SELECT " + ",".join(cols) + f" FROM {table} ORDER BY username"
    try:
        rows = cur.execute(q).fetchall()
    except Exception:
        return []
    out = []
    for r in rows:
        item = {}
        for c in cols:
            item[c] = r[c]
        out.append(item)
    return out

SETTINGS_KEYS = [
    "AUTO_BACKUP_ENABLE",
    "AUTO_BACKUP_DIR",
    "AUTO_BACKUP_KEEP_DAYS",
    "AUTO_BACKUP_INTERVAL_MINUTES",
    "AUTO_BACKUP_SCHEDULE_MODE",
    "AUTO_BACKUP_WIB_HOUR",
    "AUTO_REBOOT_ENABLE",
    "AUTO_REBOOT_INTERVAL_MINUTES",
    "AUTO_REBOOT_SCHEDULE_MODE",
    "AUTO_REBOOT_WIB_HOUR",
    "TELEGRAM_BOT_TOKEN",
    "TELEGRAM_CHAT_ID",
    "ONLINE_NOTIFY_ENABLE",
    "ONLINE_NOTIFY_INTERVAL_HOURS",
    "ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS",
    "RESOURCE_AUTOTUNE_ENABLE",
    "RESOURCE_TARGET_USAGE_PERCENT",
    "RESOURCE_AUTOTUNE_INTERVAL_MINUTES",
    "RESOURCE_CAPACITY_STATE_FILE",
    "IPLIMIT_CHECK_INTERVAL_MINUTES",
    "IPLIMIT_LOCK_MINUTES",
    "IPLIMIT_LOCK_HISTORY_RETENTION_DAYS",
    "IPLIMIT_AUTO_LOCK_ENABLE",
    "SLOWDNS_AUTO_LOCK_ENABLE",
    "QUOTA_LOCK_ENABLE",
    "IPLIMIT_AUTO_TUNE",
    "IPLIMIT_DEBUG",
    "DROPBEAR_LOG_MAX_LINES",
    "DROPBEAR_RECENT_LOG_MAX_LINES",
    "DROPBEAR_KEEPALIVE_SECONDS",
    "DROPBEAR_IDLE_TIMEOUT_SECONDS",
    "UDPHC_LOG_LINES_HISTORY",
    "UDPHC_LOG_LINES_REALTIME",
    "UDPHC_LOG_LINES_CHECKER",
    "XRAY_BLOCK_TCP_PORTS",
    "XRAY_RECENT_WINDOW_MINUTES",
    "XRAY_ACTIVE_WINDOW_SECONDS",
    "XRAY_MIN_HITS_PER_IP",
    "XRAY_REAL_IP_ENABLE",
    "XRAY_XHTTP_ENABLE",
    "XRAY_MULTIPATH_ENABLE",
    "EXTRA_TLS_PORTS",
    "EXTRA_NTLS_PORTS",
    "TUNNEL_LOCAL_GUARD_ENABLE",
    "TUNNEL_ADMIN_SSH_ALLOW",
    "SSH_BRUTE_GUARD_ENABLE",
    "SSHD_HARDEN_ENABLE",
    "SERVICE_SSH_ENABLE",
    "SERVICE_VMESS_ENABLE",
    "SERVICE_VLESS_ENABLE",
    "SERVICE_TROJAN_ENABLE",
    "SERVICE_UDP_ENABLE",
    "XRAY_LIVE_IP_TTL_SECONDS",
    "XRAY_PATHS_VMESS",
    "XRAY_PATHS_VLESS",
    "XRAY_PATHS_TROJAN",
    "WILDCARD_ENABLE",
    "WILDCARD_BASE_DOMAIN",
    "WILDCARD_BUG_PREFIX",
    "WILDCARD_BUG_PREFIXES",
    "WILDCARD_XRAY_HOST",
    "WILDCARD_XRAY_HOSTS",
    "XRAY_PUBLIC_HOST",
    "XRAY_FRONT_DOMAIN",
    "XRAY_FRONT_DOMAINS",
    "VMESS_BUG_PROFILE_ADDRESS",
    "VMESS_BUG_PROFILE_SNI",
    "VMESS_BUG_PROFILE_HOST",
    "VMESS_BUG_PROFILE_ALLOW_INSECURE",
    "ZIVPN_ACTIVE_WINDOW_SECONDS",
    "ZIVPN_HANDOFF_GRACE_SECONDS",
    "ZIVPN_LIVE_TTL_SECONDS",
    "ZIVPN_AUTH_APPLY_MODE",
    "ZIVPN_AUTH_MODE",
    "ZIVPN_RELOAD_ON_AUTH_CHANGE",
    "ACTIVE_UDP_BACKEND",
    "SSH_HC_AUTH_LOOKBACK_HOURS",
    "SSHWS_TCP_KEEPALIVE_SECONDS",
    "SSHWS_UDPGW_PORTS",
    "SSHWS_UDPGW_SINGLE_PROCESS",
    "SSHWS_UDPGW_MAX_CLIENTS",
    "SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT",
    "SSHWS_UDPGW_MEMORY_MAX",
    "SSHWS_UDPGW_BIND_ADDR",
    "SSHWS_UDPGW_CLIENT_SNDBUF",
    "SSHWS_ACCOUNT_SESSION_HARD_LIMIT",
    "SSH_TUNNEL_SHELL",
    "SSH_TUNNEL_BLOCK_OUTBOUND_SSH",
    "SSH_TUNNEL_BLOCK_OUTBOUND_PORTS",
    "TUNNEL_ABUSE_GUARD_ENABLE",
    "TUNNEL_ABUSE_BLOCK_TCP_PORTS",
    "SSHWS_LOOP_GUARD_ENABLE",
    "SSHWS_LOOP_GUARD_PORTS",
    "SSHWS_LOOP_GUARD_NEW_ABOVE",
    "SSHWS_LOOP_GUARD_BURST",
    "SSHWS_LOOP_GUARD_CONNLIMIT_ABOVE",
    "SSHWS_NGINX_LIMIT_ENABLE",
    "SSHWS_NGINX_LIMIT_RATE",
    "SSHWS_NGINX_LIMIT_BURST",
    "SSHWS_NGINX_LIMIT_CONN",
    "NGINX_WORKER_CONNECTIONS",
    "NGINX_WORKER_RLIMIT_NOFILE",
    "NGINX_SERVICE_LIMIT_NOFILE",
    "SC_API_MEMORY_MAX",
    "SSHWS_SERVICE_MEMORY_MAX",
]
SETTINGS_KEY_SET = set(SETTINGS_KEYS)

def unquote_env_value(value):
    value = str(value or "").strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
        value = value[1:-1]
    return value

def load_runtime_settings(paths=("/opt/sc-qproject/.env", "/etc/sc-qproject.env")):
    settings = {}
    for path in paths:
        try:
            with open(path, "r", encoding="utf-8") as f:
                for line in f:
                    raw = line.strip()
                    if not raw or raw.startswith("#") or "=" not in raw:
                        continue
                    key, value = raw.split("=", 1)
                    key = key.strip()
                    if key in SETTINGS_KEY_SET:
                        settings[key] = unquote_env_value(value)
        except Exception:
            pass
    return settings

payload = {
    "meta": {
        "format": "scqproject-accounts-backup-v3",
        "created_at": datetime.now(timezone.utc).isoformat(),
        "source_domain": domain or "unknown",
    },
    "data": {
        "ssh": fetch("account_sshs", ["username", "password", "date_exp", "status", "quota", "limitip", "owner_telegram_id", "owner_telegram_chat_id"]),
        "vmess": fetch("account_vmesses", ["username", "uuid", "date_exp", "status", "quota", "limitip", "owner_telegram_id", "owner_telegram_chat_id"]),
        "vless": fetch("account_vlesses", ["username", "uuid", "date_exp", "status", "quota", "limitip", "owner_telegram_id", "owner_telegram_chat_id"]),
        "trojan": fetch("account_trojans", ["username", "password", "date_exp", "status", "quota", "limitip", "owner_telegram_id", "owner_telegram_chat_id"]),
        "quota_usage": fetch("account_quota_usage", ["account_type", "username", "used_bytes", "last_counter_bytes", "updated_at"]),
        "quota_locks": fetch("account_quota_locks", ["account_type", "username", "quota_bytes", "used_bytes", "locked_at"]),
        "zivpn_auth": [],
        "banner_html": "",
        "banner_txt": "",
        "settings": load_runtime_settings(),
        "identity": identity,
    },
}

# ZIVPN disatukan dengan SSH: sumber user auth mengikuti akun SSH di DB.
ssh_users = []
ssh_seen = set()
for item in payload["data"]["ssh"]:
    u = str((item or {}).get("username", "")).strip().lower()
    if not u or u in ssh_seen:
        continue
    ssh_seen.add(u)
    ssh_users.append(u)
payload["data"]["zivpn_auth"] = ssh_users

# Kompatibilitas lintas script:
# - SC QPROJECT menyimpan kredensial trojan di field "password"
# - beberapa script lain memakai field "uuid"
# Saat export backup, kirim keduanya agar restore silang mulus.
for item in payload["data"].get("trojan", []):
    if not isinstance(item, dict):
        continue
    trojan_secret = str(item.get("password", "") or "").strip()
    if trojan_secret and not str(item.get("uuid", "") or "").strip():
        item["uuid"] = trojan_secret

payload["data"]["banner_html"] = state.read_text("/etc/sc-qproject/banner.html")
payload["data"]["banner_txt"] = state.read_text("/etc/sc-qproject/banner.txt")

conn.close()
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False, indent=2)
PY

chmod 600 "${backup_json}" >/dev/null 2>&1 || true
flock -u 9
if [[ "${mode}" == "export" ]]; then
  exit 0  # Internal export: no Telegram duplicate, retention sweep, or schedule stamp.
fi

if [[ "${mode}" == "scheduled" ]]; then
  date +%s > /var/lib/sc-qproject/last-auto-backup-epoch
  sched_mode="$(echo "${AUTO_BACKUP_SCHEDULE_MODE:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  if [[ "${sched_mode}" == "daily" || "${sched_mode}" == "daily_wib" || "${sched_mode}" == "wib" ]]; then
    TZ=Asia/Jakarta date +%F > /var/lib/sc-qproject/last-auto-backup-date
  fi
fi

keep_days="$(echo "${AUTO_BACKUP_KEEP_DAYS}" | tr -cd '0-9')"
[[ -z "${keep_days}" ]] && keep_days="7"
find "${AUTO_BACKUP_DIR}" -maxdepth 1 -type f -name 'scqproject-accounts-*-WIB.json' -mtime +"${keep_days}" -delete >/dev/null 2>&1 || true

if [[ -n "${TELEGRAM_BOT_TOKEN}" && -n "${TELEGRAM_CHAT_ID}" ]]; then
  tg_err_log="/var/log/sc-qproject-autobackup-telegram.err"
  TELEGRAM_BOT_TOKEN="$(echo "${TELEGRAM_BOT_TOKEN}" | tr -d '[:space:]')"
  TELEGRAM_CHAT_ID="$(echo "${TELEGRAM_CHAT_ID}" | tr -d '[:space:]')"
  ssh_count="$(jq -r '.data.ssh | length' "${backup_json}" 2>/dev/null || echo 0)"
  vmess_count="$(jq -r '.data.vmess | length' "${backup_json}" 2>/dev/null || echo 0)"
  vless_count="$(jq -r '.data.vless | length' "${backup_json}" 2>/dev/null || echo 0)"
  trojan_count="$(jq -r '.data.trojan | length' "${backup_json}" 2>/dev/null || echo 0)"
  total_count=0
  for n in "${ssh_count}" "${vmess_count}" "${vless_count}" "${trojan_count}"; do
    [[ "${n}" =~ ^[0-9]+$ ]] && total_count=$(( total_count + n ))
  done
  # Susunan sama dengan notifikasi lain: judul, garis, isi, garis, domain + waktu WIB.
  notify_rule="━━━━━━━━━━━━━━━━━━━━━━"
  caption_body="File     : $(basename "${backup_json}")
Total    : ${total_count} akun
SSH      : ${ssh_count}
VMESS    : ${vmess_count}
VLESS    : ${vless_count}
TROJAN   : ${trojan_count}"
  caption_footer="${notify_rule}
SC QPROJECT • ${DOMAIN:--}
$(TZ=Asia/Jakarta date '+%d-%m-%Y %H:%M WIB')"

  tg_api="https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}"
  tg_resp_file="$(mktemp)"
  tg_curl_err="$(mktemp)"
  # Upload dokumen. Sengaja tanpa curl -f: dengan -f, alasan penolakan dari
  # Telegram (description, misalnya "Too Many Requests: retry after 30") ikut
  # dibuang dan log hanya berisi kode HTTP. Batas waktu per percobaan 180 detik
  # supaya jaringan VPS yang lambat masih sempat menyelesaikan upload.
  tg_send_document() {
    local code
    code="$(curl --http1.1 -sS --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 180 \
      -o "${tg_resp_file}" -w '%{http_code}' -X POST "${tg_api}/sendDocument" \
      -F "chat_id=${TELEGRAM_CHAT_ID}" \
      -F "document=@${backup_json}" 2>"${tg_curl_err}")" || true
    printf '%s' "${code:-000}"
  }
  tg_doc_ok=0
  tg_fail_reason=""
  for tg_attempt in 1 2; do
    : > "${tg_resp_file}"
    tg_http_code="$(tg_send_document)"
    if [[ "${tg_http_code}" == "200" ]] && jq -e '.ok == true' "${tg_resp_file}" >/dev/null 2>&1; then
      tg_doc_ok=1
      break
    fi
    if [[ "${tg_http_code}" == "000" ]]; then
      # Tidak ada jawaban HTTP sama sekali: pakai pesan error curl (koneksi/timeout).
      tg_fail_reason="koneksi gagal: $(grep -v '^[[:space:]]*$' "${tg_curl_err}" 2>/dev/null | tail -n1 || true)"
    else
      tg_fail_reason="Telegram HTTP ${tg_http_code}: $(jq -r '.description // empty' "${tg_resp_file}" 2>/dev/null || true)"
    fi
    # Kena rate limit dengan jeda pendek: tunggu sesuai permintaan Telegram lalu
    # coba sekali lagi. Jeda panjang tidak ditunggu, langsung fallback teks.
    tg_retry_after="$(jq -r '.parameters.retry_after // empty' "${tg_resp_file}" 2>/dev/null | tr -cd '0-9' || true)"
    if [[ "${tg_attempt}" == "1" && "${tg_http_code}" == "429" && -n "${tg_retry_after}" ]] && (( tg_retry_after <= 60 )); then
      sleep "$(( tg_retry_after + 1 ))"
      continue
    fi
    break
  done
  tg_fail_reason="$(printf '%s' "${tg_fail_reason}" | tr -d '\r\n' | sed -e 's/[[:space:]]*$//' | cut -c1-160)"
  if [[ "${tg_fail_reason}" == *":" ]]; then
    tg_fail_reason="${tg_fail_reason%:}"
  fi

  if [[ "${tg_doc_ok}" == "1" ]]; then
    # Kirim ringkasan terpisah agar upload dokumen tetap kompatibel di jaringan yang sensitif multipart.
    curl --http1.1 -fsS --retry 3 --retry-delay 1 --connect-timeout 10 --max-time 30 -X POST "${tg_api}/sendMessage" \
      -d "chat_id=${TELEGRAM_CHAT_ID}" \
      --data-urlencode "text=BACKUP OTOMATIS
${notify_rule}
${caption_body}
${caption_footer}" >/dev/null 2>>"${tg_err_log}" || true
  else
    {
      echo "[$(date '+%F %T')] sendDocument gagal untuk file: ${backup_json} ($(du -h "${backup_json}" 2>/dev/null | cut -f1))"
      echo "  alasan: ${tg_fail_reason:-tidak diketahui}"
    } >> "${tg_err_log}"
    # Fallback: minimal kirim notifikasi teks jika upload dokumen gagal.
    curl --http1.1 -fsS --retry 3 --retry-delay 1 --connect-timeout 10 --max-time 30 -X POST "${tg_api}/sendMessage" \
      -d "chat_id=${TELEGRAM_CHAT_ID}" \
      --data-urlencode "text=BACKUP OTOMATIS (FILE GAGAL DIKIRIM)
${notify_rule}
${caption_body}
Lokasi   : ${backup_json}
Alasan   : ${tg_fail_reason:-tidak diketahui}
${caption_footer}" >/dev/null 2>>"${tg_err_log}" || true
    logger -t sc-qproject "Auto-backup Telegram sendDocument gagal (${tg_fail_reason:-tidak diketahui}), fallback sendMessage dipakai."
  fi
  rm -f "${tg_resp_file}" "${tg_curl_err}" >/dev/null 2>&1 || true
fi

echo "Backup akun selesai: ${backup_json}"
EOF
  chmod +x /usr/local/sbin/sc-qproject-auto-backup

  cat > /usr/local/sbin/sc-qproject-restore-backup <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ "${EUID}" -ne 0 ]]; then
  echo "Jalankan sebagai root."
  exit 1
fi
exec 9>/run/sc-qproject-account-restore.lock
flock -n 9 || { echo "Restore lain masih berjalan."; exit 1; }

backup_file="${1:-}"
# Opsional: API menulis ringkasan hasil restore (JSON) ke file ini supaya web
# dan bot bisa menampilkan apa yang benar-benar dipulihkan.
summary_file="${2:-}"
if [[ -z "${backup_file}" || ! -f "${backup_file}" ]]; then
  echo "Usage: sc-qproject-restore-backup /path/backup.json [ringkasan.json]"
  exit 1
fi

if ! jq -e '.data' "${backup_file}" >/dev/null 2>&1; then
  echo "File backup bukan JSON akun yang valid."
  exit 1
fi

load_env_file() {
  local file="$1" line key value
  [[ -f "${file}" ]] || return 0
  while IFS= read -r line || [[ -n "${line}" ]]; do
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
  done < "${file}"
}
load_env_file /etc/sc-qproject.env
DB_PATH="${DB_PATH:-/usr/sbin/potatonc/potato.db}"
mkdir -p "$(dirname "${DB_PATH}")"

sqlite3 "${DB_PATH}" <<'SQL'
CREATE TABLE IF NOT EXISTS account_sshs (
  username TEXT PRIMARY KEY,
  password TEXT,
  date_exp TEXT,
  status TEXT DEFAULT 'AKTIF',
  quota INTEGER DEFAULT 0,
  limitip INTEGER DEFAULT 0,
  owner_telegram_id INTEGER,
  owner_telegram_chat_id INTEGER
);
CREATE TABLE IF NOT EXISTS account_vmesses (
  username TEXT PRIMARY KEY,
  uuid TEXT,
  date_exp TEXT,
  status TEXT DEFAULT 'AKTIF',
  quota INTEGER DEFAULT 0,
  limitip INTEGER DEFAULT 0,
  owner_telegram_id INTEGER,
  owner_telegram_chat_id INTEGER
);
CREATE TABLE IF NOT EXISTS account_vlesses (
  username TEXT PRIMARY KEY,
  uuid TEXT,
  date_exp TEXT,
  status TEXT DEFAULT 'AKTIF',
  quota INTEGER DEFAULT 0,
  limitip INTEGER DEFAULT 0,
  owner_telegram_id INTEGER,
  owner_telegram_chat_id INTEGER
);
CREATE TABLE IF NOT EXISTS account_trojans (
  username TEXT PRIMARY KEY,
  password TEXT,
  date_exp TEXT,
  status TEXT DEFAULT 'AKTIF',
  quota INTEGER DEFAULT 0,
  limitip INTEGER DEFAULT 0,
  owner_telegram_id INTEGER,
  owner_telegram_chat_id INTEGER
);
CREATE TABLE IF NOT EXISTS account_quota_usage (
  account_type TEXT NOT NULL,
  username TEXT NOT NULL,
  used_bytes INTEGER DEFAULT 0,
  last_counter_bytes INTEGER DEFAULT 0,
  updated_at INTEGER DEFAULT (strftime('%s','now')),
  PRIMARY KEY (account_type, username)
);
CREATE TABLE IF NOT EXISTS account_quota_locks (
  account_type TEXT NOT NULL,
  username TEXT NOT NULL,
  quota_bytes INTEGER DEFAULT 0,
  used_bytes INTEGER DEFAULT 0,
  locked_at INTEGER DEFAULT (strftime('%s','now')),
  PRIMARY KEY (account_type, username)
);
SQL

restore_auto_backup_initial_delay_seconds() {
  local interval_min="${1:-1440}" interval_sec now_epoch last_epoch delta remaining
  interval_min="$(printf '%s' "${interval_min}" | tr -cd '0-9')"
  [[ -z "${interval_min}" || "${interval_min}" -lt 1 ]] && interval_min="1440"
  interval_sec="$(( interval_min * 60 ))"
  now_epoch="$(date +%s)"
  last_epoch="$(cat /var/lib/sc-qproject/last-auto-backup-epoch 2>/dev/null || true)"
  remaining="300"
  if [[ "${last_epoch}" =~ ^[0-9]+$ ]]; then
    delta="$(( now_epoch - last_epoch ))"
    if (( delta >= 0 && delta < interval_sec )); then
      remaining="$(( interval_sec - delta ))"
    else
      remaining="60"
    fi
  fi
  (( remaining < 60 )) && remaining="60"
  (( remaining > interval_sec )) && remaining="${interval_sec}"
  printf '%s\n' "${remaining}"
}

apply_restored_runtime_units() {
  local iplimit_interval backup_enable backup_mode backup_interval backup_wib_hour backup_initial_delay_sec
  local auto_reboot_enable auto_reboot_interval auto_reboot_mode auto_reboot_wib_hour notify_enable notify_interval

  load_env_file /etc/sc-qproject.env

  iplimit_interval="$(echo "${IPLIMIT_CHECK_INTERVAL_MINUTES:-5}" | tr -cd '0-9')"
  [[ -z "${iplimit_interval}" || "${iplimit_interval}" -lt 1 || "${iplimit_interval}" -gt 1440 ]] && iplimit_interval="5"
  cat > /etc/systemd/system/sc-qproject-iplimit.timer <<EOF_TIMER
[Unit]
Description=Run SC QPROJECT IP Limit Checker every ${iplimit_interval} minutes

[Timer]
OnActiveSec=15s
OnUnitInactiveSec=${iplimit_interval}min
AccuracySec=1s
RandomizedDelaySec=0
Persistent=false
Unit=sc-qproject-iplimit.service

[Install]
WantedBy=timers.target
EOF_TIMER

  backup_enable="${AUTO_BACKUP_ENABLE:-1}"
  [[ "${backup_enable}" != "0" ]] && backup_enable="1"
  backup_mode="$(echo "${AUTO_BACKUP_SCHEDULE_MODE:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${backup_mode}" in
    daily|daily_wib|wib) backup_mode="daily_wib" ;;
    *) backup_mode="interval" ;;
  esac
  backup_interval="$(echo "${AUTO_BACKUP_INTERVAL_MINUTES:-1440}" | tr -cd '0-9')"
  [[ -z "${backup_interval}" || "${backup_interval}" -lt 1 || "${backup_interval}" -gt 10080 ]] && backup_interval="1440"
  backup_wib_hour="$(echo "${AUTO_BACKUP_WIB_HOUR:-2}" | tr -cd '0-9')"
  [[ -z "${backup_wib_hour}" || "${backup_wib_hour}" -gt 23 ]] && backup_wib_hour="2"
  backup_initial_delay_sec="$(restore_auto_backup_initial_delay_seconds "${backup_interval}")"
  if [[ -f /etc/systemd/system/sc-qproject-autobackup.service ]]; then
    if [[ "${backup_mode}" == "daily_wib" ]]; then
      cat > /etc/systemd/system/sc-qproject-autobackup.timer <<EOF_TIMER
[Unit]
Description=Run SC QPROJECT auto backup daily at $(printf '%02d' "${backup_wib_hour}"):00 WIB

[Timer]
OnCalendar=hourly
Persistent=true
RandomizedDelaySec=30s
Unit=sc-qproject-autobackup.service

[Install]
WantedBy=timers.target
EOF_TIMER
    else
      cat > /etc/systemd/system/sc-qproject-autobackup.timer <<EOF_TIMER
[Unit]
Description=Run SC QPROJECT auto backup every ${backup_interval} minutes

[Timer]
OnActiveSec=${backup_initial_delay_sec}s
OnUnitInactiveSec=${backup_interval}min
AccuracySec=1s
Persistent=false
RandomizedDelaySec=30s
Unit=sc-qproject-autobackup.service

[Install]
WantedBy=timers.target
EOF_TIMER
    fi
  fi

  auto_reboot_enable="${AUTO_REBOOT_ENABLE:-0}"
  [[ "${auto_reboot_enable}" != "0" ]] && auto_reboot_enable="1"
  auto_reboot_interval="$(echo "${AUTO_REBOOT_INTERVAL_MINUTES:-1440}" | tr -cd '0-9')"
  [[ -z "${auto_reboot_interval}" || "${auto_reboot_interval}" -lt 30 || "${auto_reboot_interval}" -gt 10080 ]] && auto_reboot_interval="1440"
  auto_reboot_mode="$(echo "${AUTO_REBOOT_SCHEDULE_MODE:-interval}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${auto_reboot_mode}" in
    daily|daily_wib|wib) auto_reboot_mode="daily_wib" ;;
    *) auto_reboot_mode="interval" ;;
  esac
  auto_reboot_wib_hour="$(echo "${AUTO_REBOOT_WIB_HOUR:-3}" | tr -cd '0-9')"
  [[ -n "${auto_reboot_wib_hour}" ]] && auto_reboot_wib_hour="$((10#${auto_reboot_wib_hour}))"
  [[ -z "${auto_reboot_wib_hour}" || "${auto_reboot_wib_hour}" -gt 23 ]] && auto_reboot_wib_hour="3"
  if [[ -f /etc/systemd/system/sc-qproject-autoreboot.service ]]; then
    if [[ "${auto_reboot_mode}" == "daily_wib" ]]; then
      cat > /etc/systemd/system/sc-qproject-autoreboot.timer <<EOF_TIMER
[Unit]
Description=Run SC QPROJECT auto reboot daily at $(printf '%02d' "${auto_reboot_wib_hour}"):00 WIB

[Timer]
OnCalendar=hourly
Persistent=true
AccuracySec=1min
RandomizedDelaySec=30s
Unit=sc-qproject-autoreboot.service

[Install]
WantedBy=timers.target
EOF_TIMER
    else
      cat > /etc/systemd/system/sc-qproject-autoreboot.timer <<EOF_TIMER
[Unit]
Description=Run SC QPROJECT auto reboot every ${auto_reboot_interval} minutes

[Timer]
OnActiveSec=${auto_reboot_interval}min
OnUnitInactiveSec=${auto_reboot_interval}min
Persistent=false
AccuracySec=1min
Unit=sc-qproject-autoreboot.service

[Install]
WantedBy=timers.target
EOF_TIMER
    fi
  fi

  notify_enable="${ONLINE_NOTIFY_ENABLE:-1}"
  [[ "${notify_enable}" != "0" ]] && notify_enable="1"
  notify_interval="$(echo "${ONLINE_NOTIFY_INTERVAL_HOURS:-3}" | tr -cd '0-9')"
  [[ -z "${notify_interval}" || "${notify_interval}" -lt 1 || "${notify_interval}" -gt 168 ]] && notify_interval="3"
  if [[ -f /etc/systemd/system/sc-qproject-online-notify.service ]]; then
    cat > /etc/systemd/system/sc-qproject-online-notify.timer <<EOF_TIMER
[Unit]
Description=Check SC QPROJECT online account notifier every 15 minutes (report every ${notify_interval} hours)

[Timer]
# Timer hanya memeriksa; jadwal kirim dijaga script lewat stempel kirim terakhir.
# OnBootSec menjamin cek pertama setelah reboot walau ada daemon-reload.
OnBootSec=10min
OnActiveSec=10min
OnUnitInactiveSec=15min
AccuracySec=1min
RandomizedDelaySec=0
Persistent=false
Unit=sc-qproject-online-notify.service

[Install]
WantedBy=timers.target
EOF_TIMER
  fi

  systemctl daemon-reload >/dev/null 2>&1 || true
  systemctl enable --now sc-qproject-iplimit.timer >/dev/null 2>&1 || true
  systemctl restart sc-qproject-iplimit.timer >/dev/null 2>&1 || true
  systemctl start sc-qproject-iplimit.service >/dev/null 2>&1 || true

  if [[ "${backup_enable}" == "1" ]]; then
    systemctl enable --now sc-qproject-autobackup.timer >/dev/null 2>&1 || true
    systemctl restart sc-qproject-autobackup.timer >/dev/null 2>&1 || true
  else
    systemctl disable --now sc-qproject-autobackup.timer >/dev/null 2>&1 || true
  fi

  if [[ "${auto_reboot_enable}" == "1" ]]; then
    systemctl enable --now sc-qproject-autoreboot.timer >/dev/null 2>&1 || true
    systemctl restart sc-qproject-autoreboot.timer >/dev/null 2>&1 || true
  else
    systemctl disable --now sc-qproject-autoreboot.timer >/dev/null 2>&1 || true
  fi

  if [[ "${notify_enable}" == "1" ]]; then
    systemctl enable --now sc-qproject-online-notify.timer >/dev/null 2>&1 || true
    systemctl restart sc-qproject-online-notify.timer >/dev/null 2>&1 || true
  else
    systemctl disable --now sc-qproject-online-notify.timer >/dev/null 2>&1 || true
  fi
}

python3 - "${backup_file}" "${DB_PATH}" "${summary_file}" <<'PY'
import json
import sqlite3
import sys
import os
import shlex

backup_path = sys.argv[1]
db_path = sys.argv[2]
summary_path = sys.argv[3] if len(sys.argv) > 3 else ""

with open(backup_path, "r", encoding="utf-8") as f:
    root = json.load(f)
data = root.get("data") or {}
if not isinstance(data, dict):
    raise ValueError("Data backup tidak valid")
import importlib.util
spec = importlib.util.spec_from_file_location("backup_state", "/usr/local/lib/sc-qproject/backup-state.py")
state = importlib.util.module_from_spec(spec)
spec.loader.exec_module(state)
# Validate every identity/date before modifying accounts, files, or services.
identity = state.IdentityRestore(data.get("identity"))
reserved = {"root", "daemon", "bin", "sys", "sync", "games", "man", "lp", "mail", "news", "uucp", "proxy", "www-data", "backup", "list", "irc", "gnats", "nobody", "sshd", "postgres", "mysql", "redis"}
for kind in ("ssh", "vmess", "vless", "trojan"):
    rows = data.get(kind) or []
    if not isinstance(rows, list):
        raise ValueError("Daftar akun backup tidak valid")
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("Baris akun backup tidak valid")
        row["username"] = str(row.get("username") or "").strip()
        if kind == "ssh":
            row["username"] = row["username"].lower()
            if not state.re.fullmatch(r"[a-z][a-z0-9_-]{0,31}", row["username"]) or row["username"] in reserved:
                raise ValueError("Username SSH backup tidak valid atau merupakan akun sistem")
            row["password"] = str(row.get("password") or "")
            if not row["password"] or any(c in row["password"] for c in "\r\n:"):
                raise ValueError("Password SSH backup tidak valid")
        row["date_exp"] = state.normalize_expiry(row.get("date_exp") or row.get("exp") or row.get("to"))

conn = sqlite3.connect(db_path)
cur = conn.cursor()
previous_ssh_users = {r[0] for r in cur.execute("SELECT LOWER(username) FROM account_sshs")}

def to_int(v, d=0):
    try:
        return int(v)
    except Exception:
        return d

def pick_limitip(r):
    return to_int((r or {}).get("limitip", (r or {}).get("limit_ip", 0)), 0)

def pick_quota(r):
    raw = (r or {})
    q = to_int(raw.get("quota", 0), 0)
    if q > 0:
        return q
    max_bw = to_int(raw.get("max_bw", 0), 0)
    if max_bw > 0:
        return max(1, (max_bw + (1024 * 1024 * 1024) - 1) // (1024 * 1024 * 1024))
    return 0

def restored_status(raw):
    s = str(raw or "").strip().upper()
    if not s:
        return "AKTIF"
    if s in ("AKTIF", "ACTIVE", "NORMAL", "UNLOCKED", "ENABLE", "ENABLED", "OK"):
        return "AKTIF"
    if s in ("EXPIRED", "KADALUARSA", "RECOVERY"):
        return "EXPIRED"
    if s == "LOCK_QUOTA":
        return "LOCK_QUOTA"
    if s in ("LOCK", "LOCKED", "LOCK_TMP", "BANNED", "BAN"):
        return "LOCK"
    return "AKTIF"

def upsert_account_usage(account_type, username, r):
    used = to_int((r or {}).get("used_bytes", (r or {}).get("use_bw", 0)), 0)
    if used <= 0:
        return
    cur.execute(
        """
        INSERT INTO account_quota_usage(account_type,username,used_bytes,last_counter_bytes,updated_at)
        VALUES(?,?,?,?,strftime('%s','now'))
        ON CONFLICT(account_type,username) DO UPDATE SET
          used_bytes=MAX(account_quota_usage.used_bytes, excluded.used_bytes),
          updated_at=excluded.updated_at
        """,
        (account_type, username, used, 0),
    )

def upsert_ssh(rows):
    for r in rows:
        u = str((r or {}).get("username", "")).strip()
        if not u:
            continue
        cur.execute(
            """
            INSERT INTO account_sshs(username,password,date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id)
            VALUES(?,?,?,?,?,?,?,?)
            ON CONFLICT(username) DO UPDATE SET
              password=excluded.password,
              date_exp=excluded.date_exp,
              status=excluded.status,
              quota=excluded.quota,
              limitip=excluded.limitip,
              owner_telegram_id=excluded.owner_telegram_id,
              owner_telegram_chat_id=excluded.owner_telegram_chat_id
            """,
            (
                u,
                str((r or {}).get("password", "")),
                str((r or {}).get("date_exp", "")),
                restored_status((r or {}).get("status")),
                pick_quota(r),
                pick_limitip(r),
                to_int((r or {}).get("owner_telegram_id", 0), 0) or None,
                to_int((r or {}).get("owner_telegram_chat_id", 0), 0) or None,
            ),
        )
        upsert_account_usage("ssh", u, r)

def upsert_uuid(table, rows):
    for r in rows:
        u = str((r or {}).get("username", "")).strip()
        if not u:
            continue
        cur.execute(
            f"""
            INSERT INTO {table}(username,uuid,date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id)
            VALUES(?,?,?,?,?,?,?,?)
            ON CONFLICT(username) DO UPDATE SET
              uuid=excluded.uuid,
              date_exp=excluded.date_exp,
              status=excluded.status,
              quota=excluded.quota,
              limitip=excluded.limitip,
              owner_telegram_id=excluded.owner_telegram_id,
              owner_telegram_chat_id=excluded.owner_telegram_chat_id
            """,
            (
                u,
                str((r or {}).get("uuid", "")),
                str((r or {}).get("date_exp", "")),
                restored_status((r or {}).get("status")),
                pick_quota(r),
                pick_limitip(r),
                to_int((r or {}).get("owner_telegram_id", 0), 0) or None,
                to_int((r or {}).get("owner_telegram_chat_id", 0), 0) or None,
            ),
        )
        usage_type = "vmess" if table == "account_vmesses" else "vless"
        upsert_account_usage(usage_type, u, r)

def upsert_trojan(rows):
    for r in rows:
        u = str((r or {}).get("username", "")).strip()
        if not u:
            continue
        # Kompatibilitas:
        # - backup native: pakai "password"
        # - backup script lain: pakai "uuid"
        trojan_secret = str((r or {}).get("password", "")).strip()
        if not trojan_secret:
            trojan_secret = str((r or {}).get("uuid", "")).strip()
        if not trojan_secret:
            trojan_secret = str((r or {}).get("id", "")).strip()
        if not trojan_secret:
            trojan_secret = str((r or {}).get("secret", "")).strip()
        cur.execute(
            """
            INSERT INTO account_trojans(username,password,date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id)
            VALUES(?,?,?,?,?,?,?,?)
            ON CONFLICT(username) DO UPDATE SET
              password=excluded.password,
              date_exp=excluded.date_exp,
              status=excluded.status,
              quota=excluded.quota,
              limitip=excluded.limitip,
              owner_telegram_id=excluded.owner_telegram_id,
              owner_telegram_chat_id=excluded.owner_telegram_chat_id
            """,
            (
                u,
                trojan_secret,
                str((r or {}).get("date_exp", "")),
                restored_status((r or 
                {}).get("status")),
                pick_quota(r),
                pick_limitip(r),
                to_int((r or {}).get("owner_telegram_id", 0), 0) or None,
                to_int((r or {}).get("owner_telegram_chat_id", 0), 0) or None,
            ),
        )
        upsert_account_usage("trojan", u, r)

def upsert_quota_usage(rows):
    for r in rows:
        t = str((r or {}).get("account_type", "")).strip().lower()
        u = str((r or {}).get("username", "")).strip()
        if not t or not u:
            continue
        cur.execute(
            """
            INSERT INTO account_quota_usage(account_type,username,used_bytes,last_counter_bytes,updated_at)
            VALUES(?,?,?,?,?)
            ON CONFLICT(account_type,username) DO UPDATE SET
              used_bytes=excluded.used_bytes,
              last_counter_bytes=excluded.last_counter_bytes,
              updated_at=excluded.updated_at
            """,
            (
                t,
                u,
                to_int((r or {}).get("used_bytes", 0)),
                to_int((r or {}).get("last_counter_bytes", 0)),
                to_int((r or {}).get("updated_at", 0)),
            ),
        )

def upsert_quota_locks(rows):
    lock_tables = {
        "ssh": "account_sshs",
        "vmess": "account_vmesses",
        "vless": "account_vlesses",
        "trojan": "account_trojans",
    }
    for r in rows:
        t = str((r or {}).get("account_type", "")).strip().lower()
        u = str((r or {}).get("username", "")).strip()
        if not t or not u:
            continue
        cur.execute(
            """
            INSERT INTO account_quota_locks(account_type,username,quota_bytes,used_bytes,locked_at)
            VALUES(?,?,?,?,?)
            ON CONFLICT(account_type,username) DO UPDATE SET
              quota_bytes=excluded.quota_bytes,
              used_bytes=excluded.used_bytes,
              locked_at=excluded.locked_at
            """,
            (
                t,
                u,
                to_int((r or {}).get("quota_bytes", 0)),
                to_int((r or {}).get("used_bytes", 0)),
                to_int((r or {}).get("locked_at", 0)),
            ),
        )
        table = lock_tables.get(t)
        if table:
            cur.execute(f"UPDATE {table} SET status='LOCK_QUOTA' WHERE LOWER(username)=LOWER(?)", (u.lower(),))

SETTINGS_KEYS = [
    "AUTO_BACKUP_ENABLE",
    "AUTO_BACKUP_DIR",
    "AUTO_BACKUP_KEEP_DAYS",
    "AUTO_BACKUP_INTERVAL_MINUTES",
    "AUTO_BACKUP_SCHEDULE_MODE",
    "AUTO_BACKUP_WIB_HOUR",
    "AUTO_REBOOT_ENABLE",
    "AUTO_REBOOT_INTERVAL_MINUTES",
    "AUTO_REBOOT_SCHEDULE_MODE",
    "AUTO_REBOOT_WIB_HOUR",
    "TELEGRAM_BOT_TOKEN",
    "TELEGRAM_CHAT_ID",
    "ONLINE_NOTIFY_ENABLE",
    "ONLINE_NOTIFY_INTERVAL_HOURS",
    "ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS",
    "RESOURCE_AUTOTUNE_ENABLE",
    "RESOURCE_TARGET_USAGE_PERCENT",
    "RESOURCE_AUTOTUNE_INTERVAL_MINUTES",
    "RESOURCE_CAPACITY_STATE_FILE",
    "IPLIMIT_CHECK_INTERVAL_MINUTES",
    "IPLIMIT_LOCK_MINUTES",
    "IPLIMIT_LOCK_HISTORY_RETENTION_DAYS",
    "IPLIMIT_AUTO_LOCK_ENABLE",
    "SLOWDNS_AUTO_LOCK_ENABLE",
    "QUOTA_LOCK_ENABLE",
    "IPLIMIT_AUTO_TUNE",
    "IPLIMIT_DEBUG",
    "DROPBEAR_LOG_MAX_LINES",
    "DROPBEAR_RECENT_LOG_MAX_LINES",
    "DROPBEAR_KEEPALIVE_SECONDS",
    "DROPBEAR_IDLE_TIMEOUT_SECONDS",
    "UDPHC_LOG_LINES_HISTORY",
    "UDPHC_LOG_LINES_REALTIME",
    "UDPHC_LOG_LINES_CHECKER",
    "XRAY_BLOCK_TCP_PORTS",
    "XRAY_RECENT_WINDOW_MINUTES",
    "XRAY_ACTIVE_WINDOW_SECONDS",
    "XRAY_MIN_HITS_PER_IP",
    "XRAY_REAL_IP_ENABLE",
    "XRAY_XHTTP_ENABLE",
    "XRAY_MULTIPATH_ENABLE",
    "EXTRA_TLS_PORTS",
    "EXTRA_NTLS_PORTS",
    "TUNNEL_LOCAL_GUARD_ENABLE",
    "TUNNEL_ADMIN_SSH_ALLOW",
    "SSH_BRUTE_GUARD_ENABLE",
    "SSHD_HARDEN_ENABLE",
    "SERVICE_SSH_ENABLE",
    "SERVICE_VMESS_ENABLE",
    "SERVICE_VLESS_ENABLE",
    "SERVICE_TROJAN_ENABLE",
    "SERVICE_UDP_ENABLE",
    "XRAY_LIVE_IP_TTL_SECONDS",
    "XRAY_PATHS_VMESS",
    "XRAY_PATHS_VLESS",
    "XRAY_PATHS_TROJAN",
    "WILDCARD_ENABLE",
    "WILDCARD_BASE_DOMAIN",
    "WILDCARD_BUG_PREFIX",
    "WILDCARD_BUG_PREFIXES",
    "WILDCARD_XRAY_HOST",
    "WILDCARD_XRAY_HOSTS",
    "XRAY_PUBLIC_HOST",
    "XRAY_FRONT_DOMAIN",
    "XRAY_FRONT_DOMAINS",
    "VMESS_BUG_PROFILE_ADDRESS",
    "VMESS_BUG_PROFILE_SNI",
    "VMESS_BUG_PROFILE_HOST",
    "VMESS_BUG_PROFILE_ALLOW_INSECURE",
    "ZIVPN_ACTIVE_WINDOW_SECONDS",
    "ZIVPN_HANDOFF_GRACE_SECONDS",
    "ZIVPN_LIVE_TTL_SECONDS",
    "ZIVPN_AUTH_APPLY_MODE",
    "ZIVPN_AUTH_MODE",
    "ZIVPN_RELOAD_ON_AUTH_CHANGE",
    "ACTIVE_UDP_BACKEND",
    "SSH_HC_AUTH_LOOKBACK_HOURS",
    "SSHWS_TCP_KEEPALIVE_SECONDS",
    "SSHWS_UDPGW_PORTS",
    "SSHWS_UDPGW_SINGLE_PROCESS",
    "SSHWS_UDPGW_MAX_CLIENTS",
    "SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT",
    "SSHWS_UDPGW_MEMORY_MAX",
    "SSHWS_UDPGW_BIND_ADDR",
    "SSHWS_UDPGW_CLIENT_SNDBUF",
    "SSHWS_ACCOUNT_SESSION_HARD_LIMIT",
    "SSH_TUNNEL_SHELL",
    "SSH_TUNNEL_BLOCK_OUTBOUND_SSH",
    "SSH_TUNNEL_BLOCK_OUTBOUND_PORTS",
    "TUNNEL_ABUSE_GUARD_ENABLE",
    "TUNNEL_ABUSE_BLOCK_TCP_PORTS",
    "SSHWS_LOOP_GUARD_ENABLE",
    "SSHWS_LOOP_GUARD_PORTS",
    "SSHWS_LOOP_GUARD_NEW_ABOVE",
    "SSHWS_LOOP_GUARD_BURST",
    "SSHWS_LOOP_GUARD_CONNLIMIT_ABOVE",
    "SSHWS_NGINX_LIMIT_ENABLE",
    "SSHWS_NGINX_LIMIT_RATE",
    "SSHWS_NGINX_LIMIT_BURST",
    "SSHWS_NGINX_LIMIT_CONN",
    "NGINX_WORKER_CONNECTIONS",
    "NGINX_WORKER_RLIMIT_NOFILE",
    "NGINX_SERVICE_LIMIT_NOFILE",
    "SC_API_MEMORY_MAX",
    "SSHWS_SERVICE_MEMORY_MAX",
]
SETTINGS_KEY_SET = set(SETTINGS_KEYS)
APP_ENV_FILE = "/opt/sc-qproject/.env"
SC_ENV_FILE = "/etc/sc-qproject.env"

def clean_setting_value(value):
    text = str(value if value is not None else "").strip()
    text = text.replace("\r", "").replace("\n", "")
    return text[:512]

def restore_runtime_settings(settings_input):
    settings = {}
    if isinstance(settings_input, dict):
        for key in SETTINGS_KEYS:
            if key in settings_input:
                settings[key] = clean_setting_value(settings_input.get(key))
    # Plan files first, then atomically apply/rollback with the server identity.
    identity.stage_runtime(settings, data)
    return len(settings)

try:
    restored_settings = restore_runtime_settings(data.get("settings") or data.get("runtime_settings") or {})
except Exception:
    conn.close()
    raise

for kind in ("ssh", "vmess", "vless", "trojan"):
    for row in data.get(kind) or []:
        status = restored_status(row.get("status") or row.get("status_lock"))
        row["status"] = "EXPIRED" if status == "AKTIF" and state.expired(row["date_exp"]) else status

upsert_ssh(data.get("ssh") or [])
upsert_uuid("account_vmesses", data.get("vmess") or [])
upsert_uuid("account_vlesses", data.get("vless") or [])
upsert_trojan(data.get("trojan") or [])
upsert_quota_usage(data.get("quota_usage") or [])
upsert_quota_locks(data.get("quota_locks") or [])

zivpn_auth = data.get("zivpn_auth") or []
if not isinstance(zivpn_auth, list) or len(zivpn_auth) == 0:
    zivpn_auth = [str((r or {}).get("username", "")).strip().lower() for r in (data.get("ssh") or [])]
if isinstance(zivpn_auth, list):
    clean = []
    seen = set()
    for item in zivpn_auth:
        v = str(item).strip().lower()
        if not v or v in seen:
            continue
        seen.add(v)
        clean.append(v)
    # Jika mode auth ZIVPN pakai HTTP/DB, jangan paksakan menulis config passwords.
    # Hanya tulis config auth.passwords saat explicit mode passwords.
    if str(os.environ.get("ZIVPN_AUTH_MODE", "http")).strip().lower() == "passwords":
        try:
            with open("/etc/zivpn/config.json", "r", encoding="utf-8") as f:
                zcfg = json.load(f)
        except Exception:
            zcfg = {}
        if not isinstance(zcfg, dict):
            zcfg = {}
        auth = zcfg.get("auth")
        if not isinstance(auth, dict):
            auth = {}
        auth["mode"] = "passwords"
        auth["config"] = clean
        zcfg["auth"] = auth
        try:
            with open("/etc/zivpn/config.json", "w", encoding="utf-8") as f:
                json.dump(zcfg, f, ensure_ascii=False, indent=2)
        except Exception:
            pass


undo_ssh = None
try:
    identity.apply()
    # Respect quota locks applied above, even if the account row said AKTIF.
    ssh_runtime = []
    for row in data.get("ssh") or []:
        values = cur.execute("SELECT username,password,date_exp,status FROM account_sshs WHERE username=?", (row["username"],)).fetchone()
        ssh_runtime.append(dict(zip(("username", "password", "date_exp", "status"), values)))
    # DB rows alone do not create SSH/Dropbear login users on a fresh VPS.
    undo_ssh = state.sync_ssh(ssh_runtime, previous_ssh_users)
    # Status akhir per akun (setelah expired dan kunci kuota diterapkan).
    account_counts = {}
    for kind, table in (("ssh", "account_sshs"), ("vmess", "account_vmesses"),
                        ("vless", "account_vlesses"), ("trojan", "account_trojans")):
        names = [row["username"] for row in data.get(kind) or [] if row.get("username")]
        active = 0
        for name in names:
            got = cur.execute(f"SELECT status FROM {table} WHERE username=?", (name,)).fetchone()
            if got and str(got[0] or "").strip().upper() == "AKTIF":
                active += 1
        account_counts[kind] = (len(names), active)
    conn.commit()
except Exception:
    conn.rollback()
    try:
        if undo_ssh:
            undo_ssh()
    finally:
        identity.rollback()
    raise
finally:
    conn.close()
if restored_settings:
    print(f"Runtime settings restored: {restored_settings}", file=sys.stderr)

# Ringkasan untuk menu, web, dan bot. Pubkey SlowDNS memang publik (dibagikan
# ke pengguna); private key tidak pernah ditulis di sini.
labels = {"ssh": "SSH/UDP", "vmess": "VMESS", "vless": "VLESS", "trojan": "TROJAN"}
summary_lines = []
for kind in ("ssh", "vmess", "vless", "trojan"):
    total, active = account_counts.get(kind, (0, 0))
    if total:
        summary_lines.append(f"{labels[kind]}: {total} akun (aktif {active})")
restored_pubkey = ""
if not isinstance(data.get("identity"), dict):
    summary_lines.append("Domain & kunci SlowDNS: TIDAK ada di file backup ini (backup format lama), jadi milik VPS ini tidak diubah.")
else:
    restored_domain = identity.updates.get("DOMAIN", "")
    summary_lines.append("Domain: " + (restored_domain or "tidak ada di backup, tidak diubah"))
    if identity.slowdns is None:
        summary_lines.append("Kunci SlowDNS: tidak ada di backup, kunci VPS ini tidak diubah.")
    else:
        restored_pubkey = (identity.files.get(state.KEY_DIR + "/server.pub") or ("",))[0].strip()
        if restored_pubkey:
            summary_lines.append("Kunci SlowDNS: dipulihkan dari backup. Pubkey: " + restored_pubkey)
        else:
            summary_lines.append("Kunci SlowDNS: backup tidak berisi kunci, kunci VPS ini tidak diubah.")
        summary_lines.append("SlowDNS: " + ("aktif" if identity.slowdns.get("enabled") else "nonaktif") + " (mengikuti backup)")
summary = {
    "lines": summary_lines,
    "identity": isinstance(data.get("identity"), dict),
    "slowdns_pubkey": restored_pubkey,
}
for line in summary_lines:
    print(line)
if summary_path:
    try:
        with open(summary_path, "w", encoding="utf-8") as f:
            json.dump(summary, f, ensure_ascii=False)
    except Exception:
        pass
PY

chown root:root "${DB_PATH}" >/dev/null 2>&1 || true
chmod 600 "${DB_PATH}" >/dev/null 2>&1 || true
chmod 644 /etc/sc-qproject/banner.html >/dev/null 2>&1 || true
chmod 644 /etc/sc-qproject/banner.txt >/dev/null 2>&1 || true
apply_restored_runtime_units

# Restart layanan inti dijalankan sebagai unit transient systemd yang tertunda,
# BUKAN langsung di sini. Restore lewat web dilayani OLEH sc-qproject-api melalui
# nginx/haproxy; kalau direstart di tengah request, koneksi putus dan browser
# menerima halaman error HTML (bukan JSON) -- persis gejala "Unexpected token '<'".
# systemd-run menaruh restart di cgroup terpisah, jadi TIDAK ikut mati saat
# sc-qproject-api direstart (setsid saja tidak cukup: prosesnya masih di cgroup
# API dan ikut dibunuh systemd). --on-active=2 memberi API waktu membalas 200
# lebih dulu. Restore lewat menu CLI tetap benar (layanan tetap direstart).
# ZIVPN/UDP Custom berbagi port; try-restart supaya backend yang sengaja mati
# tidak dipaksa bind lalu crash-loop.
_restore_zivpn_svc="${ZIVPN_SERVICE:-zivpn}"
_restore_udp_svc="${UDPCUSTOM_SERVICE:-sc-qproject-udpcustom}"
_restore_restart_cmd="systemctl restart sc-qproject-api xray sc-qproject-sshws nginx haproxy ssh dropbear >/dev/null 2>&1; systemctl try-restart ${_restore_zivpn_svc} ${_restore_udp_svc} >/dev/null 2>&1"
if command -v systemd-run >/dev/null 2>&1; then
  systemd-run --quiet --collect --on-active=2 \
    --unit="sc-qproject-restore-restart-$(date +%s)" \
    /bin/bash -c "${_restore_restart_cmd}" >/dev/null 2>&1 || true
else
  # Fallback tanpa systemd-run: minimal API tetap direstart (systemctl hanya
  # mengirim permintaan ke systemd/PID1, jadi selesai walau proses ini dibunuh).
  setsid bash -c "sleep 2; ${_restore_restart_cmd}" >/dev/null 2>&1 </dev/null &
  disown 2>/dev/null || true
fi
echo "Restore akun selesai dari: ${backup_file}"
EOF
  chmod +x /usr/local/sbin/sc-qproject-restore-backup

  cat > /etc/systemd/system/sc-qproject-autobackup.service <<'EOF'
[Unit]
Description=SC QPROJECT Auto Backup and Send Telegram
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-auto-backup scheduled
NoNewPrivileges=true
PrivateTmp=true
EOF

  if [[ "${AUTO_BACKUP_SCHEDULE_MODE}" == "daily_wib" ]]; then
    cat > /etc/systemd/system/sc-qproject-autobackup.timer <<EOF
[Unit]
Description=Run SC QPROJECT auto backup daily at $(printf '%02d' "${AUTO_BACKUP_WIB_HOUR}"):00 WIB

[Timer]
OnCalendar=hourly
Persistent=true
RandomizedDelaySec=30s
Unit=sc-qproject-autobackup.service

[Install]
WantedBy=timers.target
EOF
  else
    cat > /etc/systemd/system/sc-qproject-autobackup.timer <<EOF
[Unit]
Description=Run SC QPROJECT auto backup every ${AUTO_BACKUP_INTERVAL_MINUTES} minutes

[Timer]
OnActiveSec=${backup_initial_delay_sec}s
OnUnitInactiveSec=${AUTO_BACKUP_INTERVAL_MINUTES}min
AccuracySec=1s
Persistent=false
RandomizedDelaySec=30s
Unit=sc-qproject-autobackup.service

[Install]
WantedBy=timers.target
EOF
  fi

  systemctl daemon-reload
  if [[ "${AUTO_BACKUP_ENABLE}" == "1" ]]; then
    ensure_auto_backup_timer_armed
  else
    systemctl disable --now sc-qproject-autobackup.timer >/dev/null 2>&1 || true
  fi
}

setup_ssh_live_tracker() {
  cat > /usr/local/sbin/sc-qproject-ssh-live <<'EOF'
#!/usr/bin/env bash
set -uo pipefail

for env_file in /etc/sc-qproject.env /opt/sc-qproject/.env; do
  if [[ -f "${env_file}" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "${env_file}" >/dev/null 2>&1 || true
    set +a
  fi
done

mode="${1:-list}"
db_path="${DB_PATH:-/usr/sbin/potatonc/potato.db}"
dropbear_port="$(echo "${DROPBEAR_PORT:-109}" | tr -cd '0-9')"
dropbear_alt_port="$(echo "${DROPBEAR_ALT_PORT:-143}" | tr -cd '0-9')"
lookback_h="$(echo "${SSH_HC_AUTH_LOOKBACK_HOURS:-24}" | tr -cd '0-9')"
log_max="$(echo "${DROPBEAR_LOG_MAX_LINES:-12000}" | tr -cd '0-9')"
state_dir="${SSH_LIVE_STATE_DIR:-/run/sc-qproject}"
state_file="${SSH_LIVE_STATE_FILE:-${state_dir}/ssh-live.map}"
schema_file="${SSH_LIVE_SCHEMA_FILE:-${state_dir}/ssh-live.schema}"
lock_file="${state_dir}/ssh-live.lock"
tracker_schema="2"

[[ -z "${dropbear_port}" ]] && dropbear_port="109"
[[ -z "${dropbear_alt_port}" ]] && dropbear_alt_port="143"
[[ -z "${lookback_h}" || "${lookback_h}" -lt 1 || "${lookback_h}" -gt 168 ]] && lookback_h="24"
[[ -z "${log_max}" || "${log_max}" -lt 2000 || "${log_max}" -gt 80000 ]] && log_max="12000"

mkdir -p "${state_dir}" >/dev/null 2>&1 || exit 0
chmod 700 "${state_dir}" >/dev/null 2>&1 || true
exec 9>"${lock_file}"
if command -v flock >/dev/null 2>&1; then
  flock -w 5 9 >/dev/null 2>&1 || exit 0
fi

stored_schema="$(tr -d '[:space:]' 2>/dev/null < "${schema_file}" || true)"
if [[ "${stored_schema}" != "${tracker_schema}" ]]; then
  # Versi lama dapat meninggalkan state kosong karena regex AWK tidak cocok.
  # Paksa recovery journal penuh satu kali setelah tracker diperbarui.
  rm -f -- "${state_file}" >/dev/null 2>&1 || true
  schema_tmp="${schema_file}.$$"
  printf '%s\n' "${tracker_schema}" > "${schema_tmp}"
  chmod 600 "${schema_tmp}" >/dev/null 2>&1 || true
  mv -f "${schema_tmp}" "${schema_file}" >/dev/null 2>&1 || true
fi

tmp_dir="$(mktemp -d "${state_dir}/ssh-live.XXXXXX")" || exit 0
trap 'rm -rf -- "${tmp_dir}"' EXIT
active_raw="${tmp_dir}/active.raw"
active_ports="${tmp_dir}/active.ports"
direct_pids="${tmp_dir}/direct.pids"
events_raw="${tmp_dir}/events.raw"
events="${tmp_dir}/events"
old_map="${tmp_dir}/old.map"
new_map="${tmp_dir}/new.map"
session_rows="${tmp_dir}/sessions"
db_users="${tmp_dir}/db-users"
: > "${active_raw}"
: > "${direct_pids}"
: > "${events}"
: > "${session_rows}"

# Snapshot socket adalah sumber kebenaran. State hanya menyimpan hubungan
# port lokal Dropbear -> PID -> username agar sesi lama tidak bergantung pada
# umur baris journal lagi.
{
  if [[ "${mode}" == "refresh-snapshot" ]]; then
    # Snapshot baru dari pemanggil, hanya untuk siklus ini; tidak memakai cache.
    cat
  else
    ss -Htnp state established 2>/dev/null
  fi
} | awk -v p1="${dropbear_port}" -v p2="${dropbear_alt_port}" '
  function port_of(v,   s,n,a,p) {
    s=v; gsub(/^\[/, "", s); gsub(/\]$/, "", s);
    n=split(s, a, ":"); p=a[n];
    return (p ~ /^[0-9]+$/ && p+0>=1 && p+0<=65535 ? p : "");
  }
  function first_pid(line,   m) {
    if (match(line, /pid=[0-9]+/)) {
      m=substr(line, RSTART+4, RLENGTH-4);
      if (m ~ /^[0-9]+$/) return m;
    }
    return "";
  }
  {
    l=$3; r=$4;
    if (port_of(l)=="" || port_of(r)=="") { l=$4; r=$5; }
    lp=port_of(l); rp=port_of(r); pid=first_pid($0);
    if (lp==p1 || lp==p2) {
      if (rp!="") print "D|" rp "|" pid;
    } else if (rp==p1 || rp==p2) {
      if (lp!="") print "D|" lp "|";
    }
    if (lp=="22" && pid!="") print "S|" pid;
  }
' > "${active_raw}" || true

# Untuk satu koneksi loopback, ss biasanya menampilkan kedua endpoint. Pilih
# baris yang membawa PID Dropbear dan gunakan baris tanpa PID hanya sebagai fallback.
awk -F'|' '
  $1=="D" && $2 ~ /^[0-9]+$/ {
    if (!($2 in pid) || (pid[$2]=="" && $3!="")) pid[$2]=$3;
  }
  END { for (p in pid) print p "|" pid[p]; }
' "${active_raw}" > "${active_ports}" || true
awk -F'|' '$1=="S" && $2 ~ /^[0-9]+$/ { direct[$2]=1 } END { for (p in direct) print p }' \
  "${active_raw}" > "${direct_pids}" || true

if [[ -f "${state_file}" ]]; then
  cp -f "${state_file}" "${old_map}" 2>/dev/null || : > "${old_map}"
else
  : > "${old_map}"
fi

now_ts="$(date +%s 2>/dev/null || echo 0)"
last_scan="$(stat -c %Y "${state_file}" 2>/dev/null || echo 0)"
[[ "${now_ts}" =~ ^[0-9]+$ ]] || now_ts=0
[[ "${last_scan}" =~ ^[0-9]+$ ]] || last_scan=0
if [[ "${last_scan}" -gt 0 && "${now_ts}" -ge "${last_scan}" ]]; then
  scan_minutes=$(( (now_ts - last_scan + 119) / 60 ))
  (( scan_minutes < 2 )) && scan_minutes=2
  (( scan_minutes > lookback_h * 60 )) && scan_minutes=$(( lookback_h * 60 ))
else
  scan_minutes=$(( lookback_h * 60 ))
fi

# --grep mengurangi I/O saat VPS ramai percobaan login. Fallback disediakan
# untuk systemd lama yang belum mendukung opsi tersebut.
if ! journalctl -u dropbear --since "-${scan_minutes} min" -n "${log_max}" \
  --grep='auth succeeded for|Exit \(|Exit before auth:' -o short-unix --no-pager \
  > "${events_raw}" 2>/dev/null; then
  journalctl -u dropbear --since "-${scan_minutes} min" -n "${log_max}" \
    -o short-unix --no-pager > "${events_raw}" 2>/dev/null || true
fi

awk '
  function get_pid(line,   p) {
    if (match(line, /\[[0-9]+\]/)) {
      p=substr(line, RSTART+1, RLENGTH-2);
      if (p ~ /^[0-9]+$/) return p;
    }
    return "";
  }
  /auth succeeded for / {
    u=$0;
    sub(/^.*auth succeeded for /, "", u);
    sub(/^'"'"'/, "", u); sub(/^"/, "", u);
    sub(/'"'"'.*/, "", u); sub(/".*/, "", u);
    sub(/[[:space:]].*$/, "", u);
    u=tolower(u);
    if (u !~ /^[a-z0-9._-]+$/ || u=="root" || u=="priv" || u=="net" || u=="unknown") next;
    src=$0; sub(/^.* from /, "", src); gsub(/[[:space:]]+$/, "", src);
    port=src; sub(/^.*:/, "", port); sub(/[^0-9].*$/, "", port);
    if (port ~ /^[0-9]+$/ && port+0>=1 && port+0<=65535) print "A|" port "|" get_pid($0) "|" u;
    next;
  }
  /Exit \(|Exit before auth:/ {
    pid=get_pid($0);
    if (pid!="") print "X||" pid "|";
  }
' "${events_raw}" > "${events}" || true

awk -F'|' '
  FILENAME==ARGV[1] {
    if ($1 ~ /^[0-9]+$/) active_pid[$1]=$2;
    next;
  }
  FILENAME==ARGV[2] {
    port=$1; pid=$2; user=tolower($3);
    if (!(port in active_pid) || user !~ /^[a-z0-9._-]+$/) next;
    ap=active_pid[port];
    if (ap!="" && (pid=="" || pid!=ap)) next;
    state_pid[port]=pid; state_user[port]=user;
    next;
  }
  FILENAME==ARGV[3] {
    action=$1; port=$2; pid=$3; user=tolower($4);
    if (action=="X" && pid!="") {
      for (p in state_pid) if (state_pid[p]==pid) {
        delete state_pid[p]; delete state_user[p];
      }
      next;
    }
    if (action!="A" || !(port in active_pid) || user !~ /^[a-z0-9._-]+$/) next;
    ap=active_pid[port];
    if (ap!="" && pid!="" && ap!=pid) next;
    state_pid[port]=(pid!="" ? pid : ap); state_user[port]=user;
  }
  END {
    for (port in state_user) {
      if (!(port in active_pid)) continue;
      ap=active_pid[port]; sp=state_pid[port];
      if (ap!="" && sp!="" && ap!=sp) continue;
      print port "|" sp "|" state_user[port];
    }
  }
' "${active_ports}" "${old_map}" "${events}" | sort -t'|' -k1,1n > "${new_map}" || true

chmod 600 "${new_map}" >/dev/null 2>&1 || true
mv -f "${new_map}" "${state_file}" >/dev/null 2>&1 || true

# Dropbear/HTTP-Custom: satu port loopback aktif adalah satu sesi nyata.
awk -F'|' '$1 ~ /^[0-9]+$/ && $3 ~ /^[a-z0-9._-]+$/ { print $3 "|dropbear:" $1 }' \
  "${state_file}" >> "${session_rows}" 2>/dev/null || true

# OpenSSH langsung bisa dipetakan tanpa journal melalui process title sshd.
if [[ -s "${direct_pids}" ]]; then
  pid_csv="$(sort -u "${direct_pids}" | paste -sd, -)"
  if [[ -n "${pid_csv}" ]]; then
    ps -o pid=,args= -p "${pid_csv}" 2>/dev/null | awk '
      {
        pid=$1; $1=""; sub(/^[[:space:]]+/, "", $0);
        if ($0 !~ /^sshd:/ || $0 ~ /\[(priv|preauth|listener)\]/) next;
        u=$0; sub(/^sshd:[[:space:]]*/, "", u); sub(/[[:space:]].*$/, "", u);
        sub(/@.*$/, "", u); sub(/\[.*$/, "", u); u=tolower(u);
        if (u ~ /^[a-z0-9._-]+$/ && u!="root" && u!="priv" && u!="net" && u!="unknown")
          print u "|sshd:" pid;
      }
    ' >> "${session_rows}" || true
  fi
fi

# Jika DB tersedia, jangan laporkan user sistem yang bukan akun autoscript.
if command -v sqlite3 >/dev/null 2>&1 && [[ -f "${db_path}" ]]; then
  sqlite3 "${db_path}" "SELECT DISTINCT LOWER(username) FROM account_sshs WHERE TRIM(COALESCE(username,''))<>'';" \
    > "${db_users}" 2>/dev/null || true
fi
if [[ -s "${db_users}" ]]; then
  awk -F'|' 'NR==FNR { allow[tolower($1)]=1; next } (tolower($1) in allow) { print }' \
    "${db_users}" "${session_rows}" | sort -u > "${session_rows}.filtered" || true
  mv -f "${session_rows}.filtered" "${session_rows}" >/dev/null 2>&1 || true
fi

case "${mode}" in
  raw)
    cat "${state_file}" 2>/dev/null || true
    ;;
  refresh|refresh-snapshot)
    ;;
  *)
    sort -u "${session_rows}" 2>/dev/null | awk -F'|' '
      $1 ~ /^[a-z0-9._-]+$/ { sessions[$2]=1; user_of[$2]=$1 }
      END {
        for (key in sessions) count[user_of[key]]++;
        for (u in count) printf "%s(%d)\n", u, count[u];
      }
    ' | sort
    ;;
esac
EOF
  if ! bash -n /usr/local/sbin/sc-qproject-ssh-live; then
    log "Gagal menulis tracker sesi SSH realtime."
    return 1
  fi
  chmod 755 /usr/local/sbin/sc-qproject-ssh-live
}

setup_xray_live_tracker() {
  cat > /usr/local/sbin/sc-qproject-xray-live <<'EOF'
#!/usr/bin/env bash
set -uo pipefail

for env_file in /etc/sc-qproject.env /opt/sc-qproject/.env; do
  if [[ -f "${env_file}" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "${env_file}" >/dev/null 2>&1 || true
    set +a
  fi
done

mode="${1:-list}"
db_path="${DB_PATH:-/usr/sbin/potatonc/potato.db}"
access_log="${XRAY_ACCESS_LOG:-/var/log/xray/access.log}"
if [[ "${mode}" == "capabilities" ]]; then
  printf '%s\n' 'rows-v3'
  exit 0
fi
recovery_h="$(echo "${XRAY_LIVE_RECOVERY_HOURS:-72}" | tr -cd '0-9')"
log_max="$(echo "${XRAY_LIVE_LOG_MAX_LINES:-30000}" | tr -cd '0-9')"
native_poll="$(echo "${XRAY_LIVE_NATIVE_POLL_SECONDS:-15}" | tr -cd '0-9')"
state_dir="${XRAY_LIVE_STATE_DIR:-/run/sc-qproject}"
state_file="${XRAY_LIVE_STATE_FILE:-${state_dir}/xray-live.map}"
cursor_file="${XRAY_LIVE_CURSOR_FILE:-${state_dir}/xray-live.cursor}"
native_cache_file="${XRAY_LIVE_NATIVE_CACHE_FILE:-${state_dir}/xray-live.native}"
native_support_file="${XRAY_LIVE_NATIVE_SUPPORT_FILE:-${state_dir}/xray-live.native-support}"
ip_state_file="${XRAY_LIVE_IP_STATE_FILE:-${state_dir}/xray-live.ips}"
schema_file="${XRAY_LIVE_SCHEMA_FILE:-${state_dir}/xray-live.schema}"
lock_file="${state_dir}/xray-live.lock"
ip_ttl="$(echo "${XRAY_LIVE_IP_TTL_SECONDS:-90}" | tr -cd '0-9')"
tracker_schema="6"

[[ -z "${recovery_h}" || "${recovery_h}" -lt 1 || "${recovery_h}" -gt 168 ]] && recovery_h="72"
[[ -z "${log_max}" || "${log_max}" -lt 2000 || "${log_max}" -gt 100000 ]] && log_max="30000"
[[ -z "${native_poll}" || "${native_poll}" -lt 5 || "${native_poll}" -gt 300 ]] && native_poll="15"
[[ -z "${ip_ttl}" || "${ip_ttl}" -lt 60 || "${ip_ttl}" -gt 86400 ]] && ip_ttl="90"

mkdir -p "${state_dir}" >/dev/null 2>&1 || exit 0
chmod 700 "${state_dir}" >/dev/null 2>&1 || true
exec 9>"${lock_file}"
if command -v flock >/dev/null 2>&1; then
  flock -w 2 9 >/dev/null 2>&1 || exit 0
fi

stored_schema="$(tr -d '[:space:]' 2>/dev/null < "${schema_file}" || true)"
if [[ "${stored_schema}" != "${tracker_schema}" ]]; then
  # Cursor V.QPJ.19 mungkin sudah maju saat mapping port gagal. Hapus hanya
  # state runtime agar helper melakukan recovery access.log penuh satu kali.
  rm -f -- "${state_file}" "${cursor_file}" "${native_cache_file}" "${ip_state_file}" >/dev/null 2>&1 || true
  schema_tmp="${schema_file}.$$"
  printf '%s\n' "${tracker_schema}" > "${schema_tmp}"
  chmod 600 "${schema_tmp}" >/dev/null 2>&1 || true
  mv -f "${schema_tmp}" "${schema_file}" >/dev/null 2>&1 || true
fi

tmp_dir="$(mktemp -d "${state_dir}/xray-live.XXXXXX")" || exit 0
trap 'rm -rf -- "${tmp_dir}"' EXIT
active_map="${tmp_dir}/active.map"
events_raw="${tmp_dir}/events.raw"
events="${tmp_dir}/events"
old_map="${tmp_dir}/old.map"
new_map="${tmp_dir}/new.map"
db_users="${tmp_dir}/db-users"
session_rows="${tmp_dir}/sessions"
native_users="${tmp_dir}/native-users"
all_sessions="${tmp_dir}/all-sessions"
ip_events="${tmp_dir}/ip-events"
old_ip_state="${tmp_dir}/old-ip-state"
new_ip_state="${tmp_dir}/new-ip-state"
: > "${active_map}"
: > "${events_raw}"
: > "${events}"
: > "${ip_events}"
: > "${db_users}"
: > "${session_rows}"
: > "${native_users}"

# Baca hanya byte access.log yang baru. Saat boot/rotasi, lakukan recovery
# terbatas agar sesi yang sudah berjalan sebelum update tetap dapat dipetakan.
recovery_scan="1"
log_inode="0"
log_size="0"
cursor_inode="0"
cursor_size="0"
if [[ -f "${access_log}" ]]; then
  log_inode="$(stat -c %i "${access_log}" 2>/dev/null || echo 0)"
  log_size="$(stat -c %s "${access_log}" 2>/dev/null || echo 0)"
  if [[ -f "${cursor_file}" ]]; then
    IFS='|' read -r cursor_inode cursor_size < "${cursor_file}" || true
  fi
  [[ "${log_inode}" =~ ^[0-9]+$ ]] || log_inode="0"
  [[ "${log_size}" =~ ^[0-9]+$ ]] || log_size="0"
  [[ "${cursor_inode}" =~ ^[0-9]+$ ]] || cursor_inode="0"
  [[ "${cursor_size}" =~ ^[0-9]+$ ]] || cursor_size="0"

  if [[ "${log_inode}" != "0" && "${log_inode}" == "${cursor_inode}" && "${log_size}" -ge "${cursor_size}" ]]; then
    recovery_scan="0"
    if [[ "${log_size}" -gt "${cursor_size}" ]]; then
      tail -c "+$((cursor_size + 1))" "${access_log}" > "${events_raw}" 2>/dev/null || true
    fi
  else
    tail -n "${log_max}" "${access_log}" > "${events_raw}" 2>/dev/null || true
  fi

  cursor_tmp="${tmp_dir}/cursor"
  printf '%s|%s\n' "${log_inode}" "${log_size}" > "${cursor_tmp}"
  chmod 600 "${cursor_tmp}" >/dev/null 2>&1 || true
  mv -f "${cursor_tmp}" "${cursor_file}" >/dev/null 2>&1 || true
fi

now_ts="$(date +%s 2>/dev/null || echo 0)"
[[ "${now_ts}" =~ ^[0-9]+$ ]] || now_ts="0"
recovery_cutoff=$(( now_ts - (recovery_h * 3600) ))
(( recovery_cutoff < 0 )) && recovery_cutoff=0

awk -v recovery="${recovery_scan}" -v cutoff="${recovery_cutoff}" -v now="${now_ts}" -v ipout="${ip_events}" '
  function trim(v) {
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", v);
    return v;
  }
  function line_ts(line, stamp) {
    if (line ~ /^[0-9][0-9][0-9][0-9]\/[0-9][0-9]\/[0-9][0-9][[:space:]]+[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) {
      stamp=substr(line, 1, 19);
      gsub(/[\/:]/, " ", stamp);
      gsub(/[[:space:]]+/, " ", stamp);
      return mktime(stamp);
    }
    return 0;
  }
  function source_port(v, p) {
    v=trim(v);
    if (v ~ /^\[/) sub(/^.*\]:/, "", v);
    else sub(/^.*:/, "", v);
    p=v; sub(/[^0-9].*$/, "", p);
    return (p ~ /^[0-9]+$/ && p+0>=1 && p+0<=65535 ? p : "");
  }
  function source_host(v, h) {
    v=trim(v);
    sub(/^(tcp|udp):/, "", v);
    if (v ~ /^\[/) {
      h=v; sub(/^\[/, "", h); sub(/\](:[0-9]+)?$/, "", h);
    } else {
      h=v; sub(/:[0-9]+$/, "", h);
    }
    h=tolower(h);
    if (h=="" || h=="::" || h=="::1" || h=="localhost") return "-";
    if (h ~ /^127(\.|$)/ || h ~ /^::ffff:127(\.|$)/) return "-";
    return h;
  }
  {
    ts=line_ts($0);
    if (recovery=="1" && ts>0 && ts<cutoff) next;
    user=""; src="";
    if (match($0, /"email":"[^"]+"/)) {
      user=substr($0, RSTART+9, RLENGTH-10);
    } else if (match($0, /email:[[:space:]]*[^[:space:]]+/)) {
      user=substr($0, RSTART, RLENGTH); sub(/^email:[[:space:]]*/, "", user);
    } else if (match($0, /"user":"[^"]+"/)) {
      user=substr($0, RSTART+8, RLENGTH-9);
    } else if (match($0, /user:[[:space:]]*[^[:space:]]+/)) {
      user=substr($0, RSTART, RLENGTH); sub(/^user:[[:space:]]*/, "", user);
    }
    if (match($0, /"source":"[^"]+"/)) {
      src=substr($0, RSTART+10, RLENGTH-11);
    } else if (match($0, /from[[:space:]]+[^[:space:]]+/)) {
      src=substr($0, RSTART, RLENGTH); sub(/^from[[:space:]]+/, "", src);
    }
    user=tolower(trim(user)); ip=source_host(src);
    if (user !~ /^[a-z0-9._-]+$/) next;
    if (ip!="-") print user "|" ip "|" (ts>0 ? ts : now) >> ipout;
    port=source_port(src);
    if (port=="") next;
    # Baris access log berurutan; assignment terakhir adalah pemetaan terbaru
    # jika kernel memakai ulang ephemeral port yang sama.
    latest_user[port]=user;
    latest_ip[port]=source_host(src);
    latest_ts[port]=ts;
  }
  END {
    for (port in latest_user)
      print port "|" latest_user[port] "|" latest_ip[port] "|" latest_ts[port];
  }
' "${events_raw}" > "${events}" || true

if [[ -f "${ip_state_file}" ]]; then
  cp -f "${ip_state_file}" "${old_ip_state}" 2>/dev/null || : > "${old_ip_state}"
else
  : > "${old_ip_state}"
fi
awk -F'|' -v now="${now_ts}" -v ttl="${ip_ttl}" '
  $1 ~ /^[a-z0-9._-]+$/ && $2!="" && $2!="-" && $3 ~ /^[0-9]+$/ {
    key=tolower($1) SUBSEP tolower($2); ts=$3+0;
    if (!(key in latest) || ts>latest[key]) latest[key]=ts;
  }
  END {
    cutoff=now-ttl;
    for (key in latest) {
      if (latest[key] < cutoff) continue;
      split(key, a, SUBSEP);
      print a[1] "|" a[2] "|" latest[key];
    }
  }
' "${old_ip_state}" "${ip_events}" | sort -t'|' -k1,1 -k2,2 > "${new_ip_state}" || true
chmod 600 "${new_ip_state}" >/dev/null 2>&1 || true
mv -f "${new_ip_state}" "${ip_state_file}" >/dev/null 2>&1 || true

# Snapshot socket diambil setelah access.log supaya koneksi yang baru muncul
# di antara dua langkah tidak kehilangan event akibat cursor sudah maju.
ss -Htnp state established 2>/dev/null | awk '
  function port_of(v, s,n,a,p) {
    s=v; gsub(/^\[/, "", s); gsub(/\]$/, "", s);
    n=split(s, a, ":"); p=a[n];
    return (p ~ /^[0-9]+$/ && p+0>=1 && p+0<=65535 ? p : "");
  }
  function first_pid(line, p) {
    if (match(line, /pid=[0-9]+/)) {
      p=substr(line, RSTART+4, RLENGTH-4);
      if (p ~ /^[0-9]+$/) return p;
    }
    return "";
  }
  BEGIN {
    proto[10001]="vmess"; proto[11001]="vmess"; proto[10004]="vmess";
    proto[10002]="vless"; proto[11002]="vless"; proto[10005]="vless"; proto[12002]="vless";
    proto[10003]="trojan"; proto[11003]="trojan"; proto[10006]="trojan";
  }
  {
    # Hindari mengambil endpoint nginx/HAProxy pada sisi seberang socket.
    if ($0 !~ /\(\("xray"/ && $0 !~ /users:\(\("xray"/) next;
    l=$3; r=$4;
    if (port_of(l)=="" || port_of(r)=="") { l=$4; r=$5; }
    lp=port_of(l); rp=port_of(r); pid=first_pid($0);
    if (lp in proto) client=rp;
    else if (rp in proto) { client=lp; lp=rp; }
    else next;
    if (client ~ /^[0-9]+$/ && client+0>=1 && client+0<=65535)
      print client "|" pid "|" proto[lp];
  }
' | sort -t'|' -k1,1n -k3,3 -u > "${active_map}" || true

if [[ -f "${state_file}" ]]; then
  cp -f "${state_file}" "${old_map}" 2>/dev/null || : > "${old_map}"
else
  : > "${old_map}"
fi

awk -F'|' '
  FILENAME==ARGV[1] {
    if ($1 ~ /^[0-9]+$/ && $3 ~ /^(vmess|vless|trojan)$/) {
      active_pid[$1]=$2; active_proto[$1]=$3;
    }
    next;
  }
  FILENAME==ARGV[2] {
    port=$1; pid=$2; proto=$3; user=tolower($4); ip=$5;
    if (!(port in active_proto) || active_proto[port]!=proto || user !~ /^[a-z0-9._-]+$/) next;
    ap=active_pid[port];
    if (ap!="" && pid!="" && ap!=pid) next;
    state_pid[port]=(ap!="" ? ap : pid);
    state_proto[port]=proto; state_user[port]=user; state_ip[port]=(ip!="" ? ip : "-");
    next;
  }
  FILENAME==ARGV[3] {
    port=$1; user=tolower($2); ip=$3;
    if (!(port in active_proto) || user !~ /^[a-z0-9._-]+$/) next;
    state_pid[port]=active_pid[port]; state_proto[port]=active_proto[port];
    state_user[port]=user; state_ip[port]=(ip!="" ? ip : "-");
  }
  END {
    for (port in state_user) {
      if (!(port in active_proto) || state_proto[port]!=active_proto[port]) continue;
      print port "|" state_pid[port] "|" state_proto[port] "|" state_user[port] "|" state_ip[port];
    }
  }
' "${active_map}" "${old_map}" "${events}" | sort -t'|' -k1,1n > "${new_map}" || true

# Validasi protocol+username terhadap DB agar email liar dari log tidak ikut
# ke dashboard/notifikasi.
if command -v sqlite3 >/dev/null 2>&1 && [[ -f "${db_path}" ]]; then
  sqlite3 -separator '|' "${db_path}" "
    SELECT 'vmess', LOWER(username) FROM account_vmesses WHERE TRIM(COALESCE(username,''))<>''
    UNION ALL SELECT 'vless', LOWER(username) FROM account_vlesses WHERE TRIM(COALESCE(username,''))<>''
    UNION ALL SELECT 'trojan', LOWER(username) FROM account_trojans WHERE TRIM(COALESCE(username,''))<>'';
  " > "${db_users}" 2>/dev/null || true
fi
if [[ -s "${db_users}" ]]; then
  awk -F'|' '
    NR==FNR { allow[$1 SUBSEP tolower($2)]=1; next }
    (($3 SUBSEP tolower($4)) in allow) { print }
  ' "${db_users}" "${new_map}" > "${new_map}.filtered" || true
  mv -f "${new_map}.filtered" "${new_map}" >/dev/null 2>&1 || true
fi

chmod 600 "${new_map}" >/dev/null 2>&1 || true
mv -f "${new_map}" "${state_file}" >/dev/null 2>&1 || true
awk -F'|' '$1 ~ /^[0-9]+$/ && $3 ~ /^(vmess|vless|trojan)$/ && $4 ~ /^[a-z0-9._-]+$/ {
  print $3 "|" $4 "|socket:" $1 "|" ($5!="" ? $5 : "-");
}' "${state_file}" > "${session_rows}" 2>/dev/null || true

# Native stats hanya dipakai jika core memang mendukung. Pada topologi
# nginx/HAProxy -> Xray via loopback, native map memang kosong sehingga
# stateful socket tracker di atas tetap menjadi sumber utama.
xray_bin=""
for candidate in /usr/local/bin/xray /usr/bin/xray "$(command -v xray 2>/dev/null || true)"; do
  if [[ -n "${candidate}" && -x "${candidate}" ]]; then xray_bin="${candidate}"; break; fi
done
xray_supports_online="0"
if [[ -n "${xray_bin}" ]]; then
  xray_bin_mtime="$(stat -c %Y "${xray_bin}" 2>/dev/null || echo 0)"
  cached_bin_mtime="0"; cached_support=""
  if [[ -f "${native_support_file}" ]]; then
    IFS='|' read -r cached_bin_mtime cached_support < "${native_support_file}" || true
  fi
  if [[ "${cached_bin_mtime}" == "${xray_bin_mtime}" && "${cached_support}" =~ ^[01]$ ]]; then
    xray_supports_online="${cached_support}"
  else
    xray_ver="$("${xray_bin}" version 2>/dev/null | head -n1 || true)"
    xray_ver="$(printf '%s\n' "${xray_ver}" | sed -nE 's/^.*Xray[[:space:]]+v?([0-9]+\.[0-9]+(\.[0-9]+)?).*$/\1/p' | head -n1)"
    IFS='.' read -r ver_major ver_minor ver_patch <<< "${xray_ver:-0.0.0}"
    ver_major="${ver_major:-0}"; ver_minor="${ver_minor:-0}"; ver_patch="${ver_patch:-0}"
    if [[ "${ver_major}" =~ ^[0-9]+$ && "${ver_minor}" =~ ^[0-9]+$ && "${ver_patch}" =~ ^[0-9]+$ ]]; then
      if (( ver_major > 24 || (ver_major == 24 && (ver_minor > 11 || (ver_minor == 11 && ver_patch >= 5))) )); then
        xray_supports_online="1"
      fi
    fi
    support_tmp="${tmp_dir}/native-support"
    printf '%s|%s\n' "${xray_bin_mtime}" "${xray_supports_online}" > "${support_tmp}"
    chmod 600 "${support_tmp}" >/dev/null 2>&1 || true
    mv -f "${support_tmp}" "${native_support_file}" >/dev/null 2>&1 || true
  fi
fi
if [[ "${xray_supports_online}" == "1" && -x "${xray_bin}" ]] && command -v jq >/dev/null 2>&1; then
  native_cache_mtime="$(stat -c %Y "${native_cache_file}" 2>/dev/null || echo 0)"
  [[ "${native_cache_mtime}" =~ ^[0-9]+$ ]] || native_cache_mtime="0"
  if (( now_ts <= 0 || native_cache_mtime <= 0 || (now_ts - native_cache_mtime) >= native_poll )); then
    native_tmp="${tmp_dir}/native.new"
    if "${xray_bin}" api statsgetallonlineusers --server=127.0.0.1:10085 --timeout=2 2>/dev/null \
      | jq -r '.users[]? // empty' 2>/dev/null \
      | tr '[:upper:]' '[:lower:]' \
      | awk '/^[a-z0-9._-]+$/' | sort -u > "${native_tmp}"; then
      chmod 600 "${native_tmp}" >/dev/null 2>&1 || true
      mv -f "${native_tmp}" "${native_cache_file}" >/dev/null 2>&1 || true
    fi
  fi
  cp -f "${native_cache_file}" "${native_users}" 2>/dev/null || true
fi

awk -F'|' '
  FILENAME==ARGV[1] {
    print; have[$1 SUBSEP $2]=1; next;
  }
  FILENAME==ARGV[2] {
    proto=tolower($1); user=tolower($2);
    if (proto ~ /^(vmess|vless|trojan)$/ && user ~ /^[a-z0-9._-]+$/) {
      db_count[user]++; db_proto[user]=proto;
    }
    next;
  }
  FILENAME==ARGV[3] {
    user=tolower($1);
    if (user !~ /^[a-z0-9._-]+$/ || db_count[user]!=1) next;
    proto=db_proto[user]; key=proto SUBSEP user;
    if (!(key in have)) print proto "|" user "|native:" user "|-";
  }
' "${session_rows}" "${db_users}" "${native_users}" > "${all_sessions}" || true

# X-Forwarded-For membuat Xray mencatat IP asli dengan port 0 sehingga tidak
# bisa dipasangkan ke ephemeral port. Kaitkan hanya IP terbaru dan hanya bila
# akun masih mempunyai sesi hidup; daftar lainnya tetap histori di mode ips.
awk -F'|' '
  FILENAME==ARGV[1] {
    proto=tolower($1); user=tolower($2);
    if (proto !~ /^(vmess|vless|trojan)$/ || user !~ /^[a-z0-9._-]+$/) next;
    key=user SUBSEP proto;
    if (!(key in active_seen)) { active_seen[key]=1; active_count[user]++; active_proto[user]=proto; }
    next;
  }
  FILENAME==ARGV[2] {
    user=tolower($1); ip=tolower($2); ts=$3+0;
    if (user !~ /^[a-z0-9._-]+$/ || ip=="" || ip=="-" || ts<=0) next;
    if (!(user in latest_ts) || ts>=latest_ts[user]) {
      latest_ts[user]=ts; latest_ip[user]=ip;
    }
  }
  END {
    for (user in latest_ip) {
      if (active_count[user]!=1) continue;
      proto=active_proto[user]; ip=latest_ip[user];
      print proto "|" user "|ip:" ip "|" ip;
    }
  }
' "${all_sessions}" "${ip_state_file}" >> "${all_sessions}" || true

case "${mode}" in
  raw)
    cat "${state_file}" 2>/dev/null || true
    ;;
  raw-ip|ips)
    cat "${ip_state_file}" 2>/dev/null || true
    ;;
  rows)
    awk -F'|' '
      function usable_ip(v) {
        v=tolower(v);
        if (v=="" || v=="-" || v=="::" || v=="::1" || v=="localhost") return 0;
        if (v ~ /^(tcp|udp):/) return 0;
        if (v ~ /^127(\.|$)/ || v ~ /^::ffff:127(\.|$)/) return 0;
        return (v ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ || v ~ /^[0-9a-f:]+$/);
      }
      $1 ~ /^(vmess|vless|trojan)$/ && $2 ~ /^[a-z0-9._-]+$/ && $3!="" {
        key=$1 SUBSEP $2; seen[key]=1;
        sk=$1 SUBSEP $2 SUBSEP $3;
        if (sk in session_seen) next;
        session_seen[sk]=1;
        if ($3 !~ /^ip:/) count[key]++;
        if (usable_ip($4)) lastip[key]=$4;
      }
      END {
        for (key in seen) {
          split(key, a, SUBSEP);
          printf "%s|%s|%d|%s\n", a[1], a[2], (key in count ? count[key] : 0), (key in lastip ? lastip[key] : "TIDAK_TERDETEKSI");
        }
      }
    ' "${all_sessions}" | sort -t'|' -k1,1 -k2,2
    ;;
  rows-v2)
    # proto|username|socket_aktif|ip_terverifikasi|last_ip|visibility
    # Socket hanya indikator aktivitas. Multi-login harus memakai IP sumber
    # non-loopback atau credential slot, bukan jumlah socket.
    awk -F'|' '
      function usable_ip(v) {
        v=tolower(v);
        if (v=="" || v=="-" || v=="::" || v=="::1" || v=="localhost") return 0;
        if (v ~ /^(tcp|udp):/) return 0;
        if (v ~ /^127(\.|$)/ || v ~ /^::ffff:127(\.|$)/) return 0;
        return (v ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ || v ~ /^[0-9a-f:]+$/);
      }
      $1 ~ /^(vmess|vless|trojan)$/ && $2 ~ /^[a-z0-9._-]+$/ && $3!="" {
        key=$1 SUBSEP $2; seen[key]=1; sk=key SUBSEP $3;
        if (!(sk in session_seen)) {
          session_seen[sk]=1;
          if ($3 !~ /^ip:/) sockets[key]++;
        }
        if (usable_ip($4)) {
          ik=key SUBSEP tolower($4);
          if (!(ik in ip_seen)) { ip_seen[ik]=1; ips[key]++; }
          lastip[key]=$4;
        }
      }
      END {
        for (key in seen) {
          split(key, a, SUBSEP);
          socketc=(key in sockets ? sockets[key] : 0);
          ipc=(key in ips ? ips[key] : 0);
          lip=(key in lastip ? lastip[key] : "TIDAK_TERDETEKSI");
          visibility=(ipc > 0 ? "SOURCE_IP_ACTIVE" : "PROXY_LOCAL");
          printf "%s|%s|%d|%d|%s|%s\n", a[1], a[2], socketc, ipc, lip, visibility;
        }
      }
    ' "${all_sessions}" | sort -t'|' -k1,1 -k2,2
    ;;
  rows-v3)
    # proto|username|socket_aktif|ip_aktif|ip_recent|last_ip|visibility
    awk -F'|' '
      function usable_ip(v) {
        v=tolower(v);
        if (v=="" || v=="-" || v=="::" || v=="::1" || v=="localhost") return 0;
        if (v ~ /^(tcp|udp):/) return 0;
        if (v ~ /^127(\.|$)/ || v ~ /^::ffff:127(\.|$)/) return 0;
        return (v ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ || v ~ /^[0-9a-f:]+$/);
      }
      FILENAME==ARGV[1] {
        proto=tolower($1); user=tolower($2);
        if (proto !~ /^(vmess|vless|trojan)$/ || user !~ /^[a-z0-9._-]+$/ || $3=="") next;
        key=proto SUBSEP user; seen[key]=1;
        if (!(key in user_active_seen)) { user_active_seen[key]=1; active_proto_count[user]++; active_proto[user]=proto; }
        sk=key SUBSEP $3;
        if (!(sk in session_seen)) {
          session_seen[sk]=1;
          if ($3 !~ /^ip:/) sockets[key]++;
        }
        if (usable_ip($4)) {
          ik=key SUBSEP tolower($4);
          if (!(ik in active_ip_seen)) { active_ip_seen[ik]=1; active_ips[key]++; }
          active_lastip[key]=$4;
        }
        next;
      }
      FILENAME==ARGV[2] {
        proto=tolower($1); user=tolower($2);
        if (proto ~ /^(vmess|vless|trojan)$/ && user ~ /^[a-z0-9._-]+$/) {
          db_proto_count[user]++; db_proto[user]=proto;
        }
        next;
      }
      FILENAME==ARGV[3] {
        user=tolower($1); ip=tolower($2); ts=$3+0;
        if (user !~ /^[a-z0-9._-]+$/ || !usable_ip(ip)) next;
        proto="";
        if (active_proto_count[user]==1) proto=active_proto[user];
        else if (db_proto_count[user]==1) proto=db_proto[user];
        if (proto=="") next;
        key=proto SUBSEP user; seen[key]=1; ik=key SUBSEP ip;
        if (!(ik in recent_ip_seen)) { recent_ip_seen[ik]=1; recent_ips[key]++; }
        if (!(key in recent_last_ts) || ts>=recent_last_ts[key]) {
          recent_last_ts[key]=ts; recent_lastip[key]=ip;
        }
      }
      END {
        for (key in seen) {
          split(key, a, SUBSEP);
          socketc=(key in sockets ? sockets[key] : 0);
          activec=(key in active_ips ? active_ips[key] : 0);
          recentc=(key in recent_ips ? recent_ips[key] : activec);
          lip=(key in recent_lastip ? recent_lastip[key] : (key in active_lastip ? active_lastip[key] : "TIDAK_TERDETEKSI"));
          visibility=(activec > 0 ? "SOURCE_IP_ACTIVE" : (recentc > 0 ? "SOURCE_IP_RECENT" : "PROXY_LOCAL"));
          printf "%s|%s|%d|%d|%d|%s|%s\n", a[1], a[2], socketc, activec, recentc, lip, visibility;
        }
      }
    ' "${all_sessions}" "${db_users}" "${ip_state_file}" | sort -t'|' -k1,1 -k2,2
    ;;
  refresh)
    ;;
  *)
    awk -F'|' '
      $2 ~ /^[a-z0-9._-]+$/ && $3!="" {
        seen[$2]=1;
        sk=$2 SUBSEP $1 SUBSEP $3;
        if (!(sk in session_seen)) {
          session_seen[sk]=1;
          if ($3 !~ /^ip:/) count[$2]++;
        }
      }
      END { for (u in seen) printf "%s(%d)\n", u, (u in count && count[u]>0 ? count[u] : 1); }
    ' "${all_sessions}" | sort
    ;;
esac
EOF
  if ! bash -n /usr/local/sbin/sc-qproject-xray-live; then
    log "Gagal menulis tracker sesi Xray realtime."
    return 1
  fi
  chmod 755 /usr/local/sbin/sc-qproject-xray-live
}

setup_online_notify_timer() {
  local notify_interval_h
  notify_interval_h="$(echo "${ONLINE_NOTIFY_INTERVAL_HOURS:-3}" | tr -cd '0-9')"
  if [[ -z "${notify_interval_h}" || "${notify_interval_h}" -lt 1 || "${notify_interval_h}" -gt 168 ]]; then
    notify_interval_h="3"
  fi

  log "Setup notifikasi akun online berkala (${notify_interval_h} jam)..."

  setup_ssh_live_tracker
  setup_xray_live_tracker

  cat > /usr/local/sbin/sc-qproject-online-notify <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="/etc/sc-qproject.env"
load_env_file() {
  local file="$1" line key value
  [[ -f "${file}" ]] || return 0
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%$'\r'}"
    [[ -z "${line//[[:space:]]/}" || "${line}" =~ ^[[:space:]]*# || "${line}" != *"="* ]] && continue
    key="${line%%=*}"
    value="${line#*=}"
    # Trim tanpa subshell: timer memanggil script ini tiap 15 menit, jadi
    # ratusan fork printf|tr per siklus idle tidak sepadan.
    key="${key//[[:space:]]/}"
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
  done < "${file}"
}
load_env_file "${ENV_FILE}"

DOMAIN="${DOMAIN:-unknown}"
DB_PATH="${DB_PATH:-/usr/sbin/potatonc/potato.db}"
TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-}"
ONLINE_NOTIFY_ENABLE="${ONLINE_NOTIFY_ENABLE:-1}"
ONLINE_NOTIFY_INTERVAL_HOURS="$(echo "${ONLINE_NOTIFY_INTERVAL_HOURS:-3}" | tr -cd '0-9')"
ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS="$(echo "${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS:-300}" | tr -cd '0-9')"
SSH_HC_AUTH_LOOKBACK_HOURS="$(echo "${SSH_HC_AUTH_LOOKBACK_HOURS:-24}" | tr -cd '0-9')"
ZIVPN_HANDOFF_GRACE_SECONDS="$(echo "${ZIVPN_HANDOFF_GRACE_SECONDS:-90}" | tr -cd '0-9')"
ONLINE_NOTIFY_STATE_FILE="/var/lib/sc-qproject/online-notify.last"
ONLINE_NOTIFY_STATUS_FILE="/var/lib/sc-qproject/online-notify.status"
ONLINE_NOTIFY_LIVE_STATE_FILE="${ONLINE_NOTIFY_LIVE_STATE_FILE:-/var/lib/sc-qproject/online-live.env}"
ONLINE_NOTIFY_STATE_ONLY="${ONLINE_NOTIFY_STATE_ONLY:-0}"
[[ -z "${ONLINE_NOTIFY_INTERVAL_HOURS}" || "${ONLINE_NOTIFY_INTERVAL_HOURS}" -lt 1 || "${ONLINE_NOTIFY_INTERVAL_HOURS}" -gt 168 ]] && ONLINE_NOTIFY_INTERVAL_HOURS="3"
[[ -z "${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS}" || "${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS}" -lt 60 || "${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS}" -gt 86400 ]] && ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS="300"
[[ -z "${SSH_HC_AUTH_LOOKBACK_HOURS}" || "${SSH_HC_AUTH_LOOKBACK_HOURS}" -lt 1 || "${SSH_HC_AUTH_LOOKBACK_HOURS}" -gt 168 ]] && SSH_HC_AUTH_LOOKBACK_HOURS="24"
[[ -z "${ZIVPN_HANDOFF_GRACE_SECONDS}" || "${ZIVPN_HANDOFF_GRACE_SECONDS}" -lt 3 || "${ZIVPN_HANDOFF_GRACE_SECONDS}" -gt 120 ]] && ZIVPN_HANDOFF_GRACE_SECONDS="90"

if [[ "${ONLINE_NOTIFY_ENABLE}" != "1" && "${ONLINE_NOTIFY_STATE_ONLY}" != "1" ]]; then
  exit 0
fi
if [[ "${ONLINE_NOTIFY_STATE_ONLY}" != "1" ]] && { [[ -z "${TELEGRAM_BOT_TOKEN}" ]] || [[ -z "${TELEGRAM_CHAT_ID}" ]]; }; then
  echo "[online-notify] TELEGRAM_BOT_TOKEN/TELEGRAM_CHAT_ID belum diisi di /etc/sc-qproject.env; notif online dilewati." >&2
  exit 0
fi

SEND_TG_ERROR=""
SEND_TG_TRANSIENT="0"
SEND_TG_PARTS="0"
# Tanpa parse_mode: isi pesan plain text, dan HTML mode membuat Telegram menolak
# pesan (400) kalau ada karakter < > & dari domain atau username.
send_tg() {
  local text="$1" resp attempt code wait_sec
  SEND_TG_ERROR=""
  SEND_TG_TRANSIENT="0"
  [[ -z "${text}" ]] && return 0
  for attempt in 1 2; do
    resp="$(curl -sS --connect-timeout 10 --max-time 20 -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
      -d "chat_id=${TELEGRAM_CHAT_ID}" \
      -d "disable_web_page_preview=true" \
      --data-urlencode "text=${text}" 2>&1 || true)"
    [[ "${resp}" == *'"ok":true'* ]] && return 0
    SEND_TG_ERROR="$(printf '%s' "${resp}" | tr -d '\n' | cut -c1-300)"
    [[ -z "${SEND_TG_ERROR}" ]] && SEND_TG_ERROR="tidak ada respons dari api.telegram.org"
    code="$(printf '%s' "${resp}" | sed -n 's/.*"error_code":\([0-9][0-9]*\).*/\1/p' | head -n 1)"
    # 4xx selain 429 (token salah, chat tidak ada, bot diblokir) tidak sembuh
    # dengan diulang. Gangguan jaringan, 429, dan 5xx layak dicoba sekali lagi.
    if [[ -n "${code}" && "${code}" != "429" && "${code}" -lt 500 ]]; then
      return 1
    fi
    SEND_TG_TRANSIENT="1"
    if [[ "${attempt}" -ge 2 ]]; then
      break
    fi
    wait_sec="$(printf '%s' "${resp}" | sed -n 's/.*"retry_after":\([0-9][0-9]*\).*/\1/p' | head -n 1)"
    [[ "${wait_sec}" =~ ^[0-9]+$ && "${wait_sec}" -ge 1 ]] || wait_sec=5
    [[ "${wait_sec}" -gt 20 ]] && wait_sec=20
    echo "[online-notify] kirim gagal (${SEND_TG_ERROR:0:120}); ulang dalam ${wait_sec} detik."
    sleep "${wait_sec}"
  done
  return 1
}

# Telegram menolak pesan di atas 4096 karakter (400 message is too long). VPS
# ramai dengan ratusan akun online mudah melewatinya, jadi laporan dipecah di
# batas baris dan dianggap terkirim hanya bila semua bagian diterima.
send_tg_report() {
  local text="$1" limit=3800 chunk="" line total idx part
  local -a chunks=()
  while IFS= read -r line || [[ -n "${line}" ]]; do
    if [[ "${#line}" -gt "${limit}" ]]; then
      line="${line:0:${limit}}"
    fi
    if [[ -n "${chunk}" && $(( ${#chunk} + ${#line} + 1 )) -gt "${limit}" ]]; then
      chunks+=("${chunk}")
      chunk=""
    fi
    if [[ -n "${chunk}" ]]; then
      chunk+=$'\n'"${line}"
    else
      chunk="${line}"
    fi
  done <<< "${text}"
  if [[ -n "${chunk}" ]]; then
    chunks+=("${chunk}")
  fi
  total="${#chunks[@]}"
  SEND_TG_PARTS="${total}"
  for (( idx = 0; idx < total; idx++ )); do
    part="${chunks[idx]}"
    if [[ "${idx}" -gt 0 ]]; then
      part="LAPORAN AKUN ONLINE (lanjutan $(( idx + 1 ))/${total})"$'\n'"━━━━━━━━━━━━━━━━━━━━━━"$'\n'"${part}"
      sleep 1
    fi
    send_tg "${part}" || return 1
  done
  return 0
}

write_online_notify_status() {
  local result="$1" retry_at="${2:-}" error="${3:-}" tmp
  mkdir -p "$(dirname "${ONLINE_NOTIFY_STATUS_FILE}")" >/dev/null 2>&1 || true
  tmp="${ONLINE_NOTIFY_STATUS_FILE}.$$"
  {
    printf 'ONLINE_NOTIFY_LAST_RESULT=%s\n' "${result}"
    printf 'ONLINE_NOTIFY_LAST_ATTEMPT_AT=%s\n' "$(date +%s 2>/dev/null || echo 0)"
    if [[ -n "${retry_at}" ]]; then
      printf 'ONLINE_NOTIFY_RETRY_AFTER=%s\n' "${retry_at}"
    fi
    if [[ -n "${error}" ]]; then
      printf 'ONLINE_NOTIFY_LAST_ERROR=%s\n' "${error}"
    fi
  } > "${tmp}" 2>/dev/null || true
  mv -f "${tmp}" "${ONLINE_NOTIFY_STATUS_FILE}" >/dev/null 2>&1 || true
}

should_send_online_report() {
  if [[ "${FORCE_ONLINE_NOTIFY:-0}" == "1" ]]; then
    return 0
  fi
  local now_ts last_ts interval_sec retry_at
  now_ts="$(date +%s 2>/dev/null || echo 0)"
  [[ -z "${now_ts}" || ! "${now_ts}" =~ ^[0-9]+$ ]] && now_ts=0
  # Jeda setelah gagal kirim, supaya pemicu beruntun saat update tidak
  # masing-masing menunggu timeout Telegram dan VPS kecil tidak dibebani.
  retry_at="$(awk -F= '$1 == "ONLINE_NOTIFY_RETRY_AFTER" { print $2; exit }' "${ONLINE_NOTIFY_STATUS_FILE}" 2>/dev/null | tr -cd '0-9' || true)"
  # Jeda terpanjang 1 jam; nilai lebih jauh berarti jam VPS sempat meloncat
  # atau file rusak, abaikan supaya notif tidak terkunci lama.
  if [[ "${retry_at}" =~ ^[0-9]{1,12}$ && "${now_ts}" -gt 0 && "${now_ts}" -lt "${retry_at}" && \
        "${retry_at}" -le $(( now_ts + 3600 )) ]]; then
    return 1
  fi
  interval_sec=$(( ONLINE_NOTIFY_INTERVAL_HOURS * 3600 ))
  [[ "${interval_sec}" -lt 3600 ]] && interval_sec=3600
  last_ts=0
  if [[ -f "${ONLINE_NOTIFY_STATE_FILE}" ]]; then
    last_ts="$(tr -cd '0-9' < "${ONLINE_NOTIFY_STATE_FILE}" 2>/dev/null || echo 0)"
    [[ -z "${last_ts}" || ! "${last_ts}" =~ ^[0-9]{1,12}$ ]] && last_ts=0
  fi
  # Stempel di masa depan (jam VPS sempat maju lalu dikoreksi NTP) dulu bisa
  # memblokir notif sampai waktu itu tiba. Anggap tidak valid.
  if [[ "${now_ts}" -gt 0 && "${last_ts}" -gt "${now_ts}" ]]; then
    last_ts=0
  fi
  if [[ "${last_ts}" -gt 0 && "${now_ts}" -gt 0 && $(( now_ts - last_ts )) -lt "${interval_sec}" ]]; then
    return 1
  fi
  return 0
}

mark_online_report_sent() {
  local now_ts
  now_ts="$(date +%s 2>/dev/null || echo 0)"
  [[ -z "${now_ts}" || ! "${now_ts}" =~ ^[0-9]+$ ]] && return 0
  mkdir -p "$(dirname "${ONLINE_NOTIFY_STATE_FILE}")" >/dev/null 2>&1 || true
  printf '%s\n' "${now_ts}" > "${ONLINE_NOTIFY_STATE_FILE}" 2>/dev/null || true
  write_online_notify_status "ok"
}

mark_online_report_failed() {
  local now_ts backoff
  now_ts="$(date +%s 2>/dev/null || echo 0)"
  [[ "${now_ts}" =~ ^[0-9]+$ ]] || now_ts=0
  # Gangguan sementara (jaringan, 429, 5xx) dicoba lagi di cek 15 menit
  # berikutnya. Penolakan tetap (token salah, chat tidak ada, bot diblokir)
  # baru diulang 1 jam lagi, atau segera setelah setting diubah dari menu.
  if [[ "${SEND_TG_TRANSIENT}" == "1" ]]; then
    backoff=600
  else
    backoff=3600
  fi
  write_online_notify_status "gagal" "$(( now_ts + backoff ))" "${SEND_TG_ERROR:-unknown}"
}

# Cek jadwal SEBELUM mengumpulkan data. Timer memeriksa tiap 15 menit, jadi
# siklus yang belum waktunya harus selesai murah tanpa journalctl/ss/sqlite.
# Mode STATE_ONLY (capacity analyzer) selalu mengumpulkan data dan tidak kirim.
if [[ "${ONLINE_NOTIFY_STATE_ONLY}" != "1" ]] && ! should_send_online_report; then
  exit 0
fi

detect_udphc_service() {
  if systemctl is-active --quiet sc-qproject-udpcustom 2>/dev/null; then
    echo "sc-qproject-udpcustom"
    return
  fi
  if systemctl is-active --quiet udp-custom 2>/dev/null; then
    echo "udp-custom"
    return
  fi
  # systemctl cat mengecek satu unit saja. list-unit-files memuat semua unit,
  # dan dengan pipefail grep -q bisa membuat systemctl kena SIGPIPE sehingga
  # unit yang ada dianggap tidak ada.
  if systemctl cat sc-qproject-udpcustom.service >/dev/null 2>&1; then
    echo "sc-qproject-udpcustom"
    return
  fi
  if systemctl cat udp-custom.service >/dev/null 2>&1; then
    echo "udp-custom"
    return
  fi
  echo "${UDPCUSTOM_SERVICE:-sc-qproject-udpcustom}"
}

refresh_zivpn_live_from_api_log() {
  [[ -f "${DB_PATH}" ]] || return 0
  local has_live_table lookback
  has_live_table="$(sqlite3 "${DB_PATH}" "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='zivpn_live_sessions';" 2>/dev/null || echo 0)"
  [[ "${has_live_table}" == "1" ]] || return 0

  lookback="${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS:-300}"
  [[ -z "${lookback}" || ! "${lookback}" =~ ^[0-9]+$ ]] && lookback="300"
  if [[ "${lookback}" -lt 300 ]]; then lookback="300"; fi
  if [[ "${lookback}" -gt 3600 ]]; then lookback="3600"; fi

  journalctl -u sc-qproject-api --since "-${lookback} seconds" -n 1000 -o short-unix --no-pager 2>/dev/null \
    | awk '
      /\[zivpn-auth\]/ && /result=allow/ {
        ts=0; u=""; ip="";
        if (match($0, /^[0-9]+(\.[0-9]+)?/)) {
          ts_raw=substr($0, RSTART, RLENGTH);
          sub(/\..*$/, "", ts_raw);
          ts=ts_raw+0;
        }
        if (match($0, /user=[^ ]+/)) { u=substr($0, RSTART+5, RLENGTH-5) }
        if (match($0, /ip=[^ ]+/)) { ip=substr($0, RSTART+3, RLENGTH-3) }
        if (u ~ /^[a-zA-Z0-9._-]+$/ && ip ~ /^[0-9a-fA-F:.]+$/ && ip != "127.0.0.1" && ip != "::1" && ts > 0) {
          print tolower(u) "|" ip "|" ts
        }
      }
    ' | awk -F'|' '
      {
        key=$1 "|" $2;
        ts=$3+0;
        if (ts > max[key]) max[key]=ts;
      }
      END {
        for (k in max) print k "|" max[k];
      }
    ' | while IFS='|' read -r u ip ev_ts; do
      [[ -z "${u}" || -z "${ip}" || -z "${ev_ts}" ]] && continue
      is_active="$(sqlite3 "${DB_PATH}" "SELECT COUNT(1) FROM account_sshs WHERE LOWER(username)=LOWER('${u}') AND UPPER(TRIM(COALESCE(status,'')))='AKTIF';" 2>/dev/null || echo 0)"
      [[ "${is_active}" == "1" ]] || continue
      sqlite3 "${DB_PATH}" "
        INSERT INTO zivpn_live_sessions(username, ip, first_seen, last_seen, hits)
        VALUES('${u}', '${ip}', ${ev_ts}, ${ev_ts}, 1)
        ON CONFLICT(username, ip)
        DO UPDATE SET
          first_seen = CASE
            WHEN excluded.first_seen < zivpn_live_sessions.first_seen THEN excluded.first_seen
            ELSE zivpn_live_sessions.first_seen
          END,
          last_seen = CASE
            WHEN excluded.last_seen > zivpn_live_sessions.last_seen THEN excluded.last_seen
            ELSE zivpn_live_sessions.last_seen
          END,
          hits = zivpn_live_sessions.hits + 1;
      " >/dev/null 2>&1 || true
    done
}

ssh_users=""
ssh_tracker_ready="0"
if [[ -x /usr/local/sbin/sc-qproject-ssh-live ]]; then
  if ssh_users="$(/usr/local/sbin/sc-qproject-ssh-live list 2>/dev/null)"; then
    ssh_tracker_ready="1"
  fi
fi
if [[ "${ssh_tracker_ready}" != "1" ]]; then
ssh_users="$(
  dropbear_main_port="$(echo "${DROPBEAR_PORT:-109}" | tr -cd '0-9')"
  dropbear_alt_port="$(echo "${DROPBEAR_ALT_PORT:-143}" | tr -cd '0-9')"
  [[ -z "${dropbear_main_port}" ]] && dropbear_main_port="109"
  [[ -z "${dropbear_alt_port}" ]] && dropbear_alt_port="143"
  tmp_ss_pid_ip="$(mktemp)"
  tmp_pid_user="$(mktemp)"
  tmp_pair="$(mktemp)"
  tmp_db_ports="$(mktemp)"
  tmp_db_pids="$(mktemp)"
  tmp_recent="$(mktemp)"
  trap 'rm -f "${tmp_ss_pid_ip:-}" "${tmp_pid_user:-}" "${tmp_pair:-}" "${tmp_db_ports:-}" "${tmp_db_pids:-}" "${tmp_recent:-}"' RETURN

  ss -Htnp state established 2>/dev/null | awk -v p1="${dropbear_main_port}" -v p2="${dropbear_alt_port}" '
    {
      l=$3
      r=$4
      if (l !~ /:[0-9]+$/ || r !~ /:[0-9]+$/) { l=$4; r=$5 }
      if (l ~ /:22$/ || l ~ (":" p1 "$") || l ~ (":" p2 "$")) {
        ip=r
        gsub(/^\[/, "", ip)
        gsub(/\]$/, "", ip)
        sub(/:[0-9]+$/, "", ip)
        if (ip == "") next
        s=$0
        while (match(s, /pid=[0-9]+/)) {
          pid=substr(s, RSTART + 4, RLENGTH - 4)
          if (pid ~ /^[0-9]+$/) print pid, ip
          s=substr(s, RSTART + RLENGTH)
        }
      }
    }' | sort -u > "${tmp_ss_pid_ip}" || true

  if [[ -s "${tmp_ss_pid_ip}" ]]; then
    pid_csv="$(awk '{print $1}' "${tmp_ss_pid_ip}" | sort -u | paste -sd, -)"
    if [[ -n "${pid_csv}" ]]; then
      ps -o pid=,args= -p "${pid_csv}" 2>/dev/null | awk '
        {
          pid=$1
          $1=""
          sub(/^[[:space:]]+/, "", $0)
          u=""
          if ($0 ~ /^sshd:/) {
            u=$0
            sub(/^sshd:[[:space:]]*/, "", u)
            sub(/[[:space:]].*$/, "", u)
            sub(/@.*$/, "", u)
            sub(/\[.*$/, "", u)
          } else if ($0 ~ /^dropbear[^[:space:]]*[[:space:]]+\[[^]]+\]/ || $0 ~ /\/dropbear-[^[:space:]]+[[:space:]]+\[[^]]+\]/) {
            u=$0
            sub(/^.*\[/, "", u)
            sub(/\].*$/, "", u)
          } else next
          u=tolower(u)
          if (u ~ /^[a-z0-9._-]+$/ && u != "root" && u != "priv" && u != "net" && u != "unknown") print pid, u
        }' > "${tmp_pid_user}" || true

      awk '
        NR==FNR { u[$1]=$2; next }
        {
          pid=$1; ip=$2
          if ((pid in u) && ip != "") print u[pid], ip
        }' "${tmp_pid_user}" "${tmp_ss_pid_ip}" | sort -u > "${tmp_pair}" || true
    fi
  fi

  # Fallback 1: active port -> map dari auth dropbear.
  if [[ ! -s "${tmp_pair}" ]]; then
    ss -Htnp state established 2>/dev/null | awk -v p1="${dropbear_main_port}" -v p2="${dropbear_alt_port}" '
      function p(v,   s,n,a,port) {
        s=v; gsub(/^\[/, "", s); gsub(/\]$/, "", s);
        n=split(s, a, ":"); port=a[n];
        if (port ~ /^[0-9]+$/ && port+0>=1 && port+0<=65535) return port;
        return "";
      }
      {
        l=$3; r=$4;
        if (p(l)=="" || p(r)=="") { l=$4; r=$5; }
        lp=p(l); rp=p(r);
        if (lp==p1 || lp==p2) { if (rp ~ /^[0-9]+$/ && rp+0>=1 && rp+0<=65535) act[rp]=1; }
        else if (rp==p1 || rp==p2) { if (lp ~ /^[0-9]+$/ && lp+0>=1 && lp+0<=65535) act[lp]=1; }
      }
      END { for (k in act) print k; }' > "${tmp_db_ports}" || true
    if [[ -s "${tmp_db_ports}" ]]; then
      journalctl -u dropbear --since "-${SSH_HC_AUTH_LOOKBACK_HOURS} hours" -n "${DROPBEAR_LOG_MAX_LINES:-12000}" --no-pager 2>/dev/null | awk '
        NR==FNR { ap[$1]=1; next }
        /auth succeeded for /{
          u=$0;
          sub(/^.*auth succeeded for /,"",u);
          sub(/^'\''/,"",u); sub(/^"/,"",u);
          sub(/'\''.*/,"",u); sub(/".*/,"",u);
          sub(/[[:space:]].*$/,"",u);
          u=tolower(u);
          if (u !~ /^[a-z0-9._-]+$/ || u=="root" || u=="priv" || u=="net" || u=="unknown") next;
          src=$0; sub(/^.* from /, "", src); gsub(/[[:space:]]+$/, "", src);
          port=src; sub(/^.*:/, "", port);
          if (!(port in ap)) next;
          last_user[port]=u;
        }
        END {
          for (port in last_user) c[last_user[port]]++;
          for (u in c) print u, c[u];
        }' "${tmp_db_ports}" - > "${tmp_recent}" || true
      if [[ -s "${tmp_recent}" ]]; then
        awk '{ printf "%s(%d)\n", $1, ($2+0) }' "${tmp_recent}" | sort
        exit 0
      fi
    fi
  fi

  # Fallback 2: process list.
  if [[ ! -s "${tmp_pair}" ]]; then
    ps -eo args= 2>/dev/null | awk '
      {
        u="";
        if ($0 ~ /^sshd:[[:space:]]+/) {
          if ($0 ~ /\[priv\]/ || $0 ~ /\[preauth\]/ || $0 ~ /\[listener\]/) next;
          u=$0; sub(/^sshd:[[:space:]]*/, "", u); sub(/[[:space:]].*$/, "", u); sub(/@.*$/, "", u); sub(/\[.*$/, "", u);
        } else if ($0 ~ /^dropbear[^[:space:]]*[[:space:]]+\[[^]]+\]/ || $0 ~ /\/dropbear-[^[:space:]]+[[:space:]]+\[[^]]+\]/) {
          u=$0; sub(/^.*\[/, "", u); sub(/\].*$/, "", u);
        } else next;
        u=tolower(u);
        if (u ~ /^[a-z0-9._-]+$/ && u!="root" && u!="priv" && u!="net" && u!="unknown") c[u]++;
      }
      END { for (u in c) printf "%s(%d)\n", u, c[u]; }' | sort
    exit 0
  fi

  # Primary
  awk '{ if ($1 ~ /^[a-z0-9._-]+$/) c[$1]++ } END { for (u in c) printf "%s(%d)\n", u, c[u] }' "${tmp_pair}" | sort || true
)"
fi
ssh_cnt="$(echo "${ssh_users}" | awk 'NF{n++} END{print n+0}')"
if [[ "${ssh_cnt}" -eq 0 && "${ssh_tracker_ready}" != "1" ]]; then
  ssh_users="$(
    journalctl -u dropbear --since "-3 min" -n "${DROPBEAR_RECENT_LOG_MAX_LINES:-5000}" --no-pager 2>/dev/null | awk '
      function parse_pid(line,   p) {
        if (match(line, /\[[0-9]+\]/)) {
          p=substr(line, RSTART+1, RLENGTH-2);
          if (p ~ /^[0-9]+$/) return p;
        }
        return "";
      }
      /auth succeeded for /{
        pid=parse_pid($0);
        u=$0;
        sub(/^.*auth succeeded for /,"",u);
        sub(/^'\''/,"",u); sub(/^"/,"",u);
        sub(/'\''.*/,"",u); sub(/".*/,"",u);
        sub(/[[:space:]].*$/,"",u);
        u=tolower(u);
        if (u !~ /^[a-z0-9._-]+$/ || u=="root" || u=="priv" || u=="net" || u=="unknown") next;
        if (pid != "") auth_by_pid[pid]=u; else auth_no_pid[u]=1;
        next;
      }
      /Exit \(|Exit before auth:/{
        pid=parse_pid($0);
        if (pid != "") delete auth_by_pid[pid];
      }
      END{
        for (pid in auth_by_pid) seen[auth_by_pid[pid]]++;
        for (u in auth_no_pid) seen[u]++;
        for (u in seen) printf "%s(%d)\n", u, seen[u];
      }' | sort
  )"
  ssh_cnt="$(echo "${ssh_users}" | awk 'NF{n++} END{print n+0}')"
fi

xray_users=""
xray_tracker_users=""
xray_log_users=""
xray_cnt=0
xray_tracker_ready="0"
if [[ -x /usr/local/sbin/sc-qproject-xray-live ]]; then
  if /usr/local/sbin/sc-qproject-xray-live capabilities 2>/dev/null | grep -qx 'rows-v3'; then
    if xray_tracker_users="$(/usr/local/sbin/sc-qproject-xray-live rows-v3 2>/dev/null | awk -F'|' '
      $1 ~ /^(vmess|vless|trojan)$/ && $2 ~ /^[a-z0-9._-]+$/ {
        socketc=($3 ~ /^[0-9]+$/ ? $3+0 : 0);
        activec=($4 ~ /^[0-9]+$/ ? $4+0 : 0);
        if (socketc<=0 && activec<=0) next;
        n=(activec>0 ? activec : 1);
        if (!(tolower($2) in count) || n>count[tolower($2)]) count[tolower($2)]=n;
      }
      END { for (u in count) printf "%s(%d)\n", u, count[u]; }
    ' | sort)"; then
      xray_tracker_ready="1"
    fi
  elif xray_tracker_users="$(/usr/local/sbin/sc-qproject-xray-live list 2>/dev/null)"; then
    xray_tracker_ready="1"
  fi
fi
if [[ -f /var/log/xray/access.log ]]; then
  xray_now="$(date +%s 2>/dev/null || echo 0)"
  [[ "${xray_now}" =~ ^[0-9]+$ ]] || xray_now="0"
  xray_log_users="$(tail -n 8000 /var/log/xray/access.log 2>/dev/null \
    | awk -v now="${xray_now}" -v win="${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS}" -v min_hits="${XRAY_MIN_HITS_PER_IP:-2}" '
      function clean(v) {
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", v);
        return v;
      }
      function line_ts(line, stamp) {
        if (line !~ /^[0-9][0-9][0-9][0-9]\/[0-9][0-9]\/[0-9][0-9][[:space:]]+[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) return now;
        stamp=substr(line, 1, 19);
        gsub(/[\/:]/, " ", stamp); gsub(/[[:space:]]+/, " ", stamp);
        return mktime(stamp);
      }
      function norm_ip(v, colon_count) {
        v=tolower(clean(v)); sub(/^(tcp|udp):/, "", v);
        if (v ~ /^\[/) { sub(/^\[/, "", v); sub(/\](:[0-9]+)?$/, "", v); return v; }
        colon_count=gsub(/:/, ":", v);
        if (colon_count==1) sub(/:[0-9]+$/, "", v);
        return v;
      }
      function usable_ip(v) {
        if (v=="" || v=="::" || v=="::1" || v=="localhost") return 0;
        if (v ~ /^127(\.|$)/ || v ~ /^::ffff:127(\.|$)/) return 0;
        return (v ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ || v ~ /^[0-9a-f:]+$/);
      }
      function network_group(v, parts) {
        if (v ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) {
          split(v, parts, /\./); return "4:" parts[1] "." parts[2] ".0.0/16";
        }
        if (v ~ /^[0-9a-f:]+$/) {
          split(v, parts, /:/); return "6:" parts[1] ":" parts[2] ":" parts[3] ":" parts[4] "::/64";
        }
        return "";
      }
      {
        ts=line_ts($0); if (ts>0 && now>0 && ts < (now-win)) next;
        u=""; src="";
        if (match($0, /"email":"[^"]+"/)) {
          u=substr($0, RSTART+9, RLENGTH-10);
        } else if (match($0, /email:[[:space:]]*[^[:space:]]+/)) {
          u=substr($0, RSTART, RLENGTH); sub(/^email:[[:space:]]*/, "", u);
        } else if (match($0, /"user":"[^"]+"/)) {
          u=substr($0, RSTART+8, RLENGTH-9);
        } else if (match($0, /user:[[:space:]]*[^[:space:]]+/)) {
          u=substr($0, RSTART, RLENGTH); sub(/^user:[[:space:]]*/, "", u);
        }
        if (match($0, /"source":"[^"]+"/)) {
          src=substr($0, RSTART+10, RLENGTH-11);
        } else if (match($0, /from[[:space:]]+[^[:space:]]+/)) {
          src=substr($0, RSTART, RLENGTH); sub(/^from[[:space:]]+/, "", src);
        }
        u=clean(tolower(u)); if (u !~ /^[a-z0-9._-]+$/) next;
        auth[u]=1; ip=norm_ip(src); if (!usable_ip(ip)) next;
        key=u SUBSEP ip; hits[key]++;
        if (!(key in first_ts) || ts<first_ts[key]) first_ts[key]=ts;
        if (!(key in last_ts) || ts>last_ts[key]) last_ts[key]=ts;
      }
      END {
        for (key in hits) {
          split(key, a, SUBSEP); u=a[1]; ip=a[2];
          if (!(u in newest_ts) || last_ts[key]>=newest_ts[u]) {
            newest_ts[u]=last_ts[key]; newest_ip[u]=ip;
          }
        }
        for (key in hits) {
          split(key, a, SUBSEP); u=a[1]; ip=a[2]; newest_key=u SUBSEP newest_ip[u];
          if (ip!=newest_ip[u] && (hits[key]<min_hits || last_ts[key]<first_ts[newest_key])) continue;
          group=network_group(ip); if (group=="") continue;
          group_key=u SUBSEP group; if (group_key in group_seen) continue;
          group_seen[group_key]=1;
          if (group ~ /^4:/) v4[u]++; else v6[u]++;
        }
        for (u in auth) {
          c4=(u in v4 ? v4[u] : 0); c6=(u in v6 ? v6[u] : 0);
          estimated=(c4>0 && c6>0 ? (c4>c6 ? c4 : c6) : c4+c6);
          if (estimated<1) estimated=1;
          printf "%s(%d)\n", u, estimated;
        }
      }
    ' | sort || true)"
fi
xray_users="$(printf '%s\n%s\n' "${xray_tracker_users}" "${xray_log_users}" | awk '
  NF {
    row=$0; user=row; count=1;
    if (row ~ /\([0-9]+\)$/) {
      raw=row; sub(/^.*\(/, "", raw); sub(/\)$/, "", raw); count=raw+0;
      sub(/\([0-9]+\)$/, "", user);
    }
    user=tolower(user);
    if (user !~ /^[a-z0-9._-]+$/) next;
    if (!(user in max_count) || count>max_count[user]) max_count[user]=count;
  }
  END { for (user in max_count) printf "%s(%d)\n", user, max_count[user]; }
' | sort)"
xray_cnt="$(echo "${xray_users}" | awk 'NF{n++} END{print n+0}')"
xray_monitor_mode="NO_ACTIVITY"
if [[ -n "${xray_tracker_users}" && -n "${xray_log_users}" ]]; then
  xray_monitor_mode="SOCKET+AUTH_LOG"
elif [[ -n "${xray_tracker_users}" ]]; then
  xray_monitor_mode="REALTIME_SOCKET"
elif [[ -n "${xray_log_users}" ]]; then
  xray_monitor_mode="AUTH_LOG_FALLBACK"
elif [[ "${xray_tracker_ready}" == "1" ]]; then
  xray_monitor_mode="REALTIME_SOCKET"
fi

udphc_service="$(detect_udphc_service)"
udphc_now="$(date +%s 2>/dev/null || echo 0)"
[[ -z "${udphc_now}" || ! "${udphc_now}" =~ ^[0-9]+$ ]] && udphc_now="0"
udphc_users="$(journalctl -u "${udphc_service}" -n 4000 -o short-unix --no-pager 2>/dev/null \
  | awk -v now="${udphc_now}" -v win="${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS}" '
    {
      ts=0
      if (match($0, /^[0-9]+(\.[0-9]+)?/)) {
        raw=substr($0, RSTART, RLENGTH)
        sub(/\..*$/, "", raw)
        ts=raw+0
      }
      if (ts <= 0) ts=now

      u=""; src=""
      low=tolower($0)
      if (match($0, /\[user:[^]]+\]/)) {
        u=substr($0, RSTART+6, RLENGTH-7)
      } else if (match($0, /user[=: ][^ ,\]]+/)) {
        u=substr($0, RSTART, RLENGTH)
        sub(/^user[=: ]/, "", u)
      }
      if (match($0, /src[=: ][^ ,\]]+/)) {
        src=substr($0, RSTART, RLENGTH)
        sub(/^src[=: ]/, "", src)
      }
      u=tolower(u)
      key=u "|" src
      if (u ~ /^[a-z0-9._-]+$/) {
        if (low ~ /disconnected|logout|closed/) {
          delete ses[key]
          delete seen[key]
        } else {
          ses[key]=1
          seen[key]=ts
        }
      }
    }
    END {
      for (k in ses) {
        if ((now - seen[k]) > win) continue
        split(k, a, /\|/)
        if (a[1] != "") c[a[1]]++
      }
      for (u in c) printf "%s(%d)\n", u, c[u]
    }
  ' | sort || true)"
udphc_cnt="$(echo "${udphc_users}" | awk 'NF{n++} END{print n+0}')"

zivpn_users=""
zivpn_cnt=0
if [[ -f "${DB_PATH}" ]]; then
  has_zivpn_live_table="$(sqlite3 "${DB_PATH}" "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='zivpn_live_sessions';" 2>/dev/null || echo 0)"
  if [[ "${has_zivpn_live_table}" == "1" ]]; then
    # Pipeline journalctl di dalamnya jalan dengan pipefail; kalau journal
    # rusak, jangan sampai seluruh laporan batal terkirim.
    refresh_zivpn_live_from_api_log || true
    zivpn_users="$(sqlite3 -separator '|' "${DB_PATH}" "
      WITH active AS (
        SELECT LOWER(z.username) AS username, z.ip, z.last_seen
        FROM zivpn_live_sessions z
        JOIN account_sshs s ON LOWER(s.username)=LOWER(z.username)
        WHERE z.last_seen >= (strftime('%s','now') - ${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS})
          AND UPPER(TRIM(COALESCE(s.status,'')))='AKTIF'
      ),
      active_filtered AS (
        SELECT a.username, a.ip
        FROM active a
        JOIN (
          SELECT username, MAX(last_seen) AS max_last_seen
          FROM active
          GROUP BY username
        ) m ON m.username = a.username
        WHERE (m.max_last_seen - a.last_seen) <= ${ZIVPN_HANDOFF_GRACE_SECONDS}
      ),
      agg AS (
        SELECT username, COUNT(DISTINCT ip) AS ip_count
        FROM active_filtered
        GROUP BY username
      )
      SELECT username || '(' || ip_count || 'ip)'
      FROM agg
      ORDER BY username;
    " 2>/dev/null || true)"
    zivpn_cnt="$(echo "${zivpn_users}" | awk 'NF{n++} END{print n+0}')"
  fi
fi

acct_ssh="-"; acct_vmess="-"; acct_vless="-"; acct_trojan="-"
if [[ -f "${DB_PATH}" ]]; then
  acct_ssh="$(sqlite3 "${DB_PATH}" "SELECT COUNT(1) FROM account_sshs WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF';" 2>/dev/null || echo "-")"
  acct_vmess="$(sqlite3 "${DB_PATH}" "SELECT COUNT(1) FROM account_vmesses WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF';" 2>/dev/null || echo "-")"
  acct_vless="$(sqlite3 "${DB_PATH}" "SELECT COUNT(1) FROM account_vlesses WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF';" 2>/dev/null || echo "-")"
  acct_trojan="$(sqlite3 "${DB_PATH}" "SELECT COUNT(1) FROM account_trojans WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF';" 2>/dev/null || echo "-")"
fi

count_lines() {
  local data="$1"
  echo "${data}" | awk 'NF{n++} END{print n+0}'
}

format_user_rows() {
  local data="$1" unit="${2:-SESI}"
  echo "${data}" | awk -v unit="${unit}" '
    function parse_row(raw, name, val, tmp) {
      name = raw
      val = "-"
      if (raw ~ /\([0-9]+ip\)$/) {
        tmp = raw
        sub(/^.*\(/, "", tmp)
        sub(/ip\)$/, "", tmp)
        val = tmp
        sub(/\([0-9]+ip\)$/, "", name)
      } else if (raw ~ /\([0-9]+\)$/) {
        tmp = raw
        sub(/^.*\(/, "", tmp)
        sub(/\)$/, "", tmp)
        val = tmp
        sub(/\([0-9]+\)$/, "", name)
      }
      gsub(/[[:space:]]+$/, "", name)
      if (name == "") name = "-"
      users[++n] = name
      vals[n] = val
    }
    BEGIN {
      n = 0
    }
    NF {
      parse_row($0)
    }
    END {
      if (n == 0) {
        printf "-\n"
        exit
      }
      for (i = 1; i <= n; i++) {
        printf "%d. %s (%s %s)\n", i, users[i], vals[i], tolower(unit)
      }
    }
  '
}

# Protokol tanpa akun online tidak ditampilkan, supaya laporan tetap ringkas.
format_protocol_block() {
  local proto="$1" cnt="$2" users="$3" unit="${4:-SESI}"
  if [[ -z "${cnt}" || ! "${cnt}" =~ ^[0-9]+$ || "${cnt}" -le 0 ]]; then
    return 0
  fi
  printf 'ONLINE %s (%s)\n' "${proto}" "${cnt}"
  format_user_rows "${users}" "${unit}"
}

online_blocks=""
append_protocol_block() {
  local block
  block="$(format_protocol_block "$@")"
  if [[ -z "${block}" ]]; then
    return 0
  fi
  if [[ -n "${online_blocks}" ]]; then
    online_blocks+=$'\n\n'
  fi
  online_blocks+="${block}"
}

online_total_detected="$((ssh_cnt + xray_cnt + udphc_cnt + zivpn_cnt))"
tmp_online_state="$(mktemp)"
mkdir -p "$(dirname "${ONLINE_NOTIFY_LIVE_STATE_FILE}")" >/dev/null 2>&1 || true
{
  printf 'ONLINE_UPDATED_AT=%s\n' "$(date -Iseconds 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S%z')"
  printf 'ONLINE_WINDOW_SECONDS=%s\n' "${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS}"
  printf 'ONLINE_TOTAL_DETECTED=%s\n' "${online_total_detected}"
  printf 'ONLINE_SSH_COUNT=%s\n' "${ssh_cnt}"
  printf 'ONLINE_XRAY_COUNT=%s\n' "${xray_cnt}"
  printf 'ONLINE_UDPHC_COUNT=%s\n' "${udphc_cnt}"
  printf 'ONLINE_ZIVPN_COUNT=%s\n' "${zivpn_cnt}"
} > "${tmp_online_state}"
chmod 600 "${tmp_online_state}" >/dev/null 2>&1 || true
mv -f "${tmp_online_state}" "${ONLINE_NOTIFY_LIVE_STATE_FILE}" >/dev/null 2>&1 || true

if [[ "${ONLINE_NOTIFY_STATE_ONLY}" == "1" ]]; then
  echo "online_total=${online_total_detected} ssh=${ssh_cnt} xray=${xray_cnt} udphc=${udphc_cnt} zivpn=${zivpn_cnt}"
  exit 0
fi

append_protocol_block "SSH" "${ssh_cnt}" "${ssh_users}" "SESI"
append_protocol_block "XRAY" "${xray_cnt}" "${xray_users}" "JARINGAN"
append_protocol_block "UDPHC" "${udphc_cnt}" "${udphc_users}" "SESI"
append_protocol_block "ZIVPN" "${zivpn_cnt}" "${zivpn_users}" "IP"
if [[ -z "${online_blocks}" ]]; then
  online_blocks="Tidak ada akun yang online saat ini."
fi

NOTIFY_RULE="━━━━━━━━━━━━━━━━━━━━━━"
NOTIFY_SUBRULE="──────────────────────"
msg="LAPORAN AKUN ONLINE
${NOTIFY_RULE}
Online   : ${online_total_detected} akun
Interval : tiap ${ONLINE_NOTIFY_INTERVAL_HOURS} jam
${NOTIFY_SUBRULE}
AKUN AKTIF
SSH      : ${acct_ssh}
VMESS    : ${acct_vmess}
VLESS    : ${acct_vless}
TROJAN   : ${acct_trojan}
${NOTIFY_SUBRULE}
${online_blocks}
${NOTIFY_RULE}
SC QPROJECT • ${DOMAIN:--}
$(TZ=Asia/Jakarta date '+%d-%m-%Y %H:%M WIB')"

if send_tg_report "${msg}"; then
  mark_online_report_sent
  echo "[online-notify] laporan online terkirim ke Telegram (${SEND_TG_PARTS} pesan, ${online_total_detected} akun online)."
else
  # Jangan tandai terkirim kalau Telegram menolak, supaya cek berikutnya
  # mencoba lagi dan tidak terkunci diam selama satu interval penuh.
  mark_online_report_failed
  echo "[online-notify] gagal kirim notif online ke Telegram: ${SEND_TG_ERROR:-unknown}" >&2
  exit 1
fi
EOF
  chmod +x /usr/local/sbin/sc-qproject-online-notify

  cat > /etc/systemd/system/sc-qproject-online-notify.service <<'EOF'
[Unit]
Description=SC QPROJECT Online Account Notify
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-online-notify
# Oneshot yang menggantung tidak pernah "inactive", sehingga OnUnitInactiveSec
# tidak pernah terpicu lagi dan notif diam selamanya. Batasi durasinya.
TimeoutStartSec=10min
Nice=10
CPUQuota=50%
MemoryMax=256M
NoNewPrivileges=true
PrivateTmp=true
EOF

  cat > /etc/systemd/system/sc-qproject-online-notify.timer <<EOF
[Unit]
Description=Check SC QPROJECT online account notifier every 15 minutes (report every ${notify_interval_h} hours)

[Timer]
# Timer hanya memeriksa. Jadwal kirim ${notify_interval_h} jam dijaga script lewat stempel
# /var/lib/sc-qproject/online-notify.last, jadi kiriman gagal dicoba lagi di cek
# berikutnya dan restart timer saat update tidak menggeser jadwal kirim.
# OnBootSec wajib ada: setelah reboot service belum pernah jalan, jadi
# OnUnitInactiveSec belum punya acuan, dan OnActiveSec direset tiap daemon-reload.
OnBootSec=10min
OnActiveSec=10min
OnUnitInactiveSec=15min
AccuracySec=1min
RandomizedDelaySec=0
Persistent=false
Unit=sc-qproject-online-notify.service

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload
  if [[ "${ONLINE_NOTIFY_ENABLE}" == "1" ]]; then
    systemctl enable --now sc-qproject-online-notify.timer >/dev/null 2>&1 || true
    systemctl start sc-qproject-online-notify.service >/dev/null 2>&1 || true
  else
    systemctl disable --now sc-qproject-online-notify.timer >/dev/null 2>&1 || true
  fi
}
