# ==============================================================================
# lib/18_services_core.sh
# Service systemd inti dan timer resource auto-tune.
# Langkah install yang memanggil fungsi di bagian ini: 25_services, 30b_resource_autotune, 19_udpgw, 26_udp_bootfix
# Fungsi: setup_services, setup_resource_autotune_timer, write_udpgw_refactor_helpers, setup_udpgw_service_if_possible, setup_udp_bootfix_service
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

setup_services() {
  local iplimit_interval_min
  iplimit_interval_min="$(echo "${IPLIMIT_CHECK_INTERVAL_MINUTES}" | tr -cd '0-9')"
  if [[ -z "${iplimit_interval_min}" || "${iplimit_interval_min}" -lt 1 || "${iplimit_interval_min}" -gt 1440 ]]; then
    iplimit_interval_min="10"
  fi

  log "Setup service sc-qproject-api..."
  cat > /etc/systemd/system/sc-qproject-api.service <<EOF
[Unit]
Description=SC QPROJECT API
After=network.target xray.service nginx.service
StartLimitIntervalSec=0

[Service]
Type=simple
WorkingDirectory=${APP_DIR}
EnvironmentFile=${APP_DIR}/.env
Environment=NODE_ENV=production
Environment=UV_THREADPOOL_SIZE=2
ExecStart=/usr/bin/node ${APP_DIR}/api.js
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
TasksMax=256
MemoryMax=${SC_API_MEMORY_MAX}

[Install]
WantedBy=multi-user.target
EOF
  cat > /etc/systemd/system/sc-qproject-sshws.service <<EOF
[Unit]
Description=SC QPROJECT SSH WebSocket Bridge
After=network.target ssh.service dropbear.service
StartLimitIntervalSec=0

[Service]
Type=simple
WorkingDirectory=${APP_DIR}
EnvironmentFile=${APP_DIR}/.env
ExecStart=${APP_DIR}/bin/ssh-mux
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
TasksMax=4096
LimitNOFILE=${NGINX_SERVICE_LIMIT_NOFILE}
MemoryMax=${SSHWS_SERVICE_MEMORY_MAX}

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable sc-qproject-api
  if [[ "${UPDATE_SAFE_MODE:-0}" == "1" ]]; then
    systemctl start sc-qproject-api || true
  else
    systemctl restart sc-qproject-api
  fi
  systemctl enable sc-qproject-sshws
  if [[ "${UPDATE_SAFE_MODE:-0}" == "1" ]]; then
    systemctl start sc-qproject-sshws || true
  else
    systemctl restart sc-qproject-sshws
  fi

  cat > /etc/systemd/system/sc-qproject-iplimit.service <<EOF
[Unit]
Description=SC QPROJECT IP Limit Checker
After=network.target sc-qproject-api.service

[Service]
Type=oneshot
WorkingDirectory=${APP_DIR}
EnvironmentFile=${APP_DIR}/.env
Environment=NODE_ENV=production
Environment=UV_THREADPOOL_SIZE=2
ExecStart=/usr/bin/node ${APP_DIR}/iplimit-checker.js
Nice=10
CPUQuota=50%
MemoryMax=256M
NoNewPrivileges=true
PrivateTmp=true
EOF

  cat > /etc/systemd/system/sc-qproject-iplimit.timer <<EOF
[Unit]
Description=Run SC QPROJECT IP Limit Checker every ${iplimit_interval_min} minutes

[Timer]
OnActiveSec=15s
OnUnitInactiveSec=${iplimit_interval_min}min
AccuracySec=1s
RandomizedDelaySec=0
Persistent=false
Unit=sc-qproject-iplimit.service

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload
  systemctl enable --now sc-qproject-iplimit.timer

  systemctl enable ssh || true
  systemctl enable dropbear || true
  if [[ "${UPDATE_SAFE_MODE:-0}" != "1" ]]; then
    systemctl restart ssh || true
    systemctl restart dropbear || true
  fi
}

setup_resource_autotune_timer() {
  local interval
  interval="$(echo "${RESOURCE_AUTOTUNE_INTERVAL_MINUTES:-15}" | tr -cd '0-9')"
  [[ -z "${interval}" || "${interval}" -lt 1 || "${interval}" -gt 60 ]] && interval="15"

  log "Setup resource auto-tune analyzer tiap ${interval} menit..."
  cat > /usr/local/sbin/sc-qproject-capacity-tune <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

for env_file in /etc/sc-qproject.env /opt/sc-qproject/.env; do
  if [[ -f "${env_file}" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "${env_file}" >/dev/null 2>&1 || true
    set +a
  fi
done

state_file="${RESOURCE_CAPACITY_STATE_FILE:-/var/lib/sc-qproject/capacity.env}"
online_state_file="${ONLINE_NOTIFY_LIVE_STATE_FILE:-/var/lib/sc-qproject/online-live.env}"
target="$(echo "${RESOURCE_TARGET_USAGE_PERCENT:-85}" | tr -cd '0-9')"
[[ -z "${target}" || "${target}" -lt 50 || "${target}" -gt 95 ]] && target="85"
db_path="${DB_PATH:-/usr/sbin/potatonc/potato.db}"
dropbear_port="$(echo "${DROPBEAR_PORT:-109}" | tr -cd '0-9')"
dropbear_alt_port="$(echo "${DROPBEAR_ALT_PORT:-143}" | tr -cd '0-9')"
[[ -z "${dropbear_port}" ]] && dropbear_port="109"
[[ -z "${dropbear_alt_port}" ]] && dropbear_alt_port="143"

cpu_cores="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)"
[[ -z "${cpu_cores}" || ! "${cpu_cores}" =~ ^[0-9]+$ || "${cpu_cores}" -lt 1 ]] && cpu_cores="1"

mem_total_mib="$(awk '/^MemTotal:/ {print int($2/1024); exit}' /proc/meminfo 2>/dev/null || echo 1024)"
mem_avail_mib="$(awk '/^MemAvailable:/ {print int($2/1024); exit}' /proc/meminfo 2>/dev/null || echo 0)"
[[ -z "${mem_total_mib}" || "${mem_total_mib}" -lt 256 ]] && mem_total_mib="1024"
[[ -z "${mem_avail_mib}" || "${mem_avail_mib}" -lt 0 ]] && mem_avail_mib="0"
mem_used_mib="$((mem_total_mib - mem_avail_mib))"
(( mem_used_mib < 0 )) && mem_used_mib="0"
mem_used_pct="$(awk -v u="${mem_used_mib}" -v t="${mem_total_mib}" 'BEGIN{if(t<=0) printf "0.0"; else printf "%.1f", (u/t)*100}')"

# Baca CPU usage: dua sample /proc/stat dalam 1 detik via temp file
# Hindari presisi hilang saat passing bilangan besar antar bash variable.
# Kolom /proc/stat: cpu user nice system idle iowait irq softirq steal guest guest_nice
# guest/guest_nice sudah termasuk di user/nice — kolom 10-11 diabaikan.
tmp_cpu_s1="$(mktemp)"
awk '/^cpu /{u=$2+$3+$4; t=u+$5+$6+$7+$8+$9; i=$5+$6; printf "%.0f %.0f\n",t,i; exit}' /proc/stat > "${tmp_cpu_s1}"
sleep 1
cpu_used_pct="$(awk 'NR==FNR{t1=$1;i1=$2;next} /^cpu /{
  u=$2+$3+$4; t=u+$5+$6+$7+$8+$9; i=$5+$6;
  dt=t-t1; di=i-i1;
  printf "%.1f",(dt>0?(dt-di)/dt*100:0.0); exit
}' "${tmp_cpu_s1}" /proc/stat)"
rm -f "${tmp_cpu_s1}"

tmp_conn="$(mktemp)"
trap 'rm -f "${tmp_conn:-}"' EXIT
port_re="^(22|80|443|2082|${dropbear_port}|${dropbear_alt_port})$"
ss -Htn state established 2>/dev/null | awk -v port_re="${port_re}" '
  function port_of(v, x) {
    x=v;
    gsub(/^\[/, "", x);
    gsub(/\]$/, "", x);
    if (match(x, /:([0-9]+)$/)) return substr(x, RSTART + 1);
    return "";
  }
  function ip_of(v, x) {
    x=v;
    gsub(/^\[/, "", x);
    gsub(/\]$/, "", x);
    sub(/:[0-9]+$/, "", x);
    return x;
  }
  {
    local_ep=$3; remote_ep=$4;
    if (port_of(local_ep) == "" || port_of(remote_ep) == "") { local_ep=$4; remote_ep=$5; }
    lp=port_of(local_ep);
    if (lp !~ port_re) next;
    ip=ip_of(remote_ep);
    if (ip == "" || ip ~ /^(127\.|::1$|0\.0\.0\.0$)/) next;
    print ip;
  }' > "${tmp_conn}" || true

conn_count="$(wc -l < "${tmp_conn}" 2>/dev/null | tr -cd '0-9')"
uniq_ip_count="$(sort -u "${tmp_conn}" 2>/dev/null | wc -l | tr -cd '0-9')"
[[ -z "${conn_count}" ]] && conn_count="0"
[[ -z "${uniq_ip_count}" ]] && uniq_ip_count="0"
conn_user_guess="$(( (conn_count + 2) / 3 ))"
active_user_estimate="${uniq_ip_count}"
(( conn_user_guess > active_user_estimate )) && active_user_estimate="${conn_user_guess}"

udphc_user_count="0"
zivpn_user_count="0"
online_source="capacity_fallback"
read_online_state_value() {
  local key="$1"
  [[ -n "${key}" && -f "${online_state_file}" ]] || return 0
  awk -F= -v k="${key}" '$1==k {print substr($0, index($0,"=")+1); exit}' "${online_state_file}" 2>/dev/null || true
}
if [[ -x /usr/local/sbin/sc-qproject-online-notify ]]; then
  ONLINE_NOTIFY_STATE_ONLY=1 \
    ONLINE_NOTIFY_ENABLE=1 \
    ONLINE_NOTIFY_LIVE_STATE_FILE="${online_state_file}" \
    /usr/local/sbin/sc-qproject-online-notify >/dev/null 2>&1 || true
fi
online_total_detected="$(read_online_state_value ONLINE_TOTAL_DETECTED)"
if [[ "${online_total_detected}" =~ ^[0-9]+$ ]]; then
  active_user_estimate="${online_total_detected}"
  ssh_user_count="$(read_online_state_value ONLINE_SSH_COUNT)"
  xray_user_count="$(read_online_state_value ONLINE_XRAY_COUNT)"
  udphc_user_count="$(read_online_state_value ONLINE_UDPHC_COUNT)"
  zivpn_user_count="$(read_online_state_value ONLINE_ZIVPN_COUNT)"
  [[ -z "${ssh_user_count}" || ! "${ssh_user_count}" =~ ^[0-9]+$ ]] && ssh_user_count="0"
  [[ -z "${xray_user_count}" || ! "${xray_user_count}" =~ ^[0-9]+$ ]] && xray_user_count="0"
  [[ -z "${udphc_user_count}" || ! "${udphc_user_count}" =~ ^[0-9]+$ ]] && udphc_user_count="0"
  [[ -z "${zivpn_user_count}" || ! "${zivpn_user_count}" =~ ^[0-9]+$ ]] && zivpn_user_count="0"
  online_source="online_notify"
fi

# Hitung manual hanya kalau data notif online tidak tersedia; kalau tersedia,
# hasil ini selalu ditimpa, padahal tail 10 ribu baris log Xray tidak murah.
if [[ "${online_source}" != "online_notify" ]]; then
  ssh_user_count="$(ps -eo args= 2>/dev/null | awk '
    {
      u="";
      if ($0 ~ /^sshd:/) {
        u=$0;
        sub(/^sshd:[[:space:]]*/, "", u);
        sub(/[[:space:]].*$/, "", u);
        sub(/@.*$/, "", u);
        sub(/\[.*$/, "", u);
      } else if ($0 ~ /^dropbear[^[:space:]]*[[:space:]]+\[[^]]+\]/ || $0 ~ /\/dropbear-[^[:space:]]+[[:space:]]+\[[^]]+\]/) {
        u=$0;
        sub(/^.*\[/, "", u);
        sub(/\].*$/, "", u);
      }
      u=tolower(u);
      if (u ~ /^[a-z0-9._-]+$/ && u!="root" && u!="priv" && u!="net" && u!="unknown") seen[u]=1;
    }
    END { for (u in seen) n++; print n+0; }' | tr -cd '0-9')"
  [[ -z "${ssh_user_count}" ]] && ssh_user_count="0"
  (( ssh_user_count > active_user_estimate )) && active_user_estimate="${ssh_user_count}"

  xray_user_count="0"
  if [[ -f /var/log/xray/access.log ]]; then
    xray_active_window="$(echo "${XRAY_ACTIVE_WINDOW_SECONDS:-60}" | tr -cd '0-9')"
    [[ -z "${xray_active_window}" || "${xray_active_window}" -lt 30 ]] && xray_active_window="60"
    xray_cutoff="$(( $(date +%s) - xray_active_window ))"
    xray_user_count="$(tail -n 10000 /var/log/xray/access.log 2>/dev/null | awk -v cutoff="${xray_cutoff}" '
      function ts_from_line(line, stamp, ts) {
        if (line !~ /^[0-9][0-9][0-9][0-9]\/[0-9][0-9]\/[0-9][0-9][[:space:]]+[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) return systime();
        stamp=substr(line,1,19);
        gsub(/\//," ",stamp); gsub(/:/," ",stamp); gsub(/[[:space:]]+/," ",stamp);
        ts=mktime(stamp);
        return ts > 0 ? ts : systime();
      }
      {
        ts=ts_from_line($0);
        if (ts < cutoff) next;
        email="";
        if (match($0, /"email":"[^"]+"/)) {
          email=substr($0, RSTART+9, RLENGTH-10);
        } else if (match($0, /email:[[:space:]]*[^[:space:]]+/)) {
          email=substr($0, RSTART, RLENGTH);
          sub(/email:[[:space:]]*/, "", email);
        }
        gsub(/[[:space:]]/, "", email);
        email=tolower(email);
        if (email ~ /^[a-z0-9._-]+$/) seen[email]=1;
      }
      END { for (u in seen) n++; print n+0; }' | tr -cd '0-9')"
  fi
  [[ -z "${xray_user_count}" ]] && xray_user_count="0"
  (( xray_user_count > active_user_estimate )) && active_user_estimate="${xray_user_count}"
fi

active_account_total="0"
if command -v sqlite3 >/dev/null 2>&1 && [[ -f "${db_path}" ]]; then
  active_account_total="$(sqlite3 "${db_path}" "
    SELECT
      (SELECT COUNT(1) FROM account_sshs WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF') +
      (SELECT COUNT(1) FROM account_vmesses WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF') +
      (SELECT COUNT(1) FROM account_vlesses WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF') +
      (SELECT COUNT(1) FROM account_trojans WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF');
  " 2>/dev/null | tr -cd '0-9' || echo 0)"
fi
[[ -z "${active_account_total}" ]] && active_account_total="0"

base_ram_mib="$(awk -v t="${mem_total_mib}" -v c="${cpu_cores}" 'BEGIN{
  b=360+(c*60);
  max=t*0.70;
  if (b>max) b=max;
  if (b<220) b=220;
  printf "%.0f", b;
}')"
target_ram_mib="$(awk -v t="${mem_total_mib}" -v p="${target}" 'BEGIN{printf "%.0f", t*(p/100)}')"
ram_budget_mib="$((target_ram_mib - base_ram_mib))"
(( ram_budget_mib < 128 )) && ram_budget_mib="128"
ram_capacity="$((ram_budget_mib / 10))"
cpu_capacity="$((cpu_cores * 40))"
capacity_target="${ram_capacity}"
(( cpu_capacity < capacity_target )) && capacity_target="${cpu_capacity}"
(( capacity_target < 10 )) && capacity_target="10"

user_ram_mib="$(awk -v b="${ram_budget_mib}" -v c="${capacity_target}" 'BEGIN{if(c<=0) printf "10.0"; else printf "%.1f", b/c}')"
user_cpu_pct="$(awk -v p="${target}" -v c="${cpu_capacity}" 'BEGIN{if(c<=0) printf "2.0"; else printf "%.2f", p/c}')"

prev_avg_cpu=""
prev_avg_ram=""
prev_avg_active=""
if [[ -f "${state_file}" ]]; then
  # shellcheck disable=SC1090
  source "${state_file}" >/dev/null 2>&1 || true
  prev_avg_cpu="${AVG_CPU_USED_PERCENT:-}"
  prev_avg_ram="${AVG_RAM_USED_PERCENT:-}"
  prev_avg_active="${AVG_ACTIVE_USER_ESTIMATE:-}"
fi
avg_cpu="$(awk -v p="${prev_avg_cpu}" -v n="${cpu_used_pct}" 'BEGIN{if(p=="" || p !~ /^[0-9.]+$/) printf "%.1f", n; else printf "%.1f", (p*0.70)+(n*0.30)}')"
avg_ram="$(awk -v p="${prev_avg_ram}" -v n="${mem_used_pct}" 'BEGIN{if(p=="" || p !~ /^[0-9.]+$/) printf "%.1f", n; else printf "%.1f", (p*0.70)+(n*0.30)}')"
avg_active="$(awk -v p="${prev_avg_active}" -v n="${active_user_estimate}" 'BEGIN{if(p=="" || p !~ /^[0-9.]+$/) printf "%.1f", n; else printf "%.1f", (p*0.70)+(n*0.30)}')"

cpu_more="$(awk -v target="${target}" -v avg="${avg_cpu}" -v per="${user_cpu_pct}" 'BEGIN{m=(target-avg)/per; if(m<0) m=0; printf "%d", m}')"
ram_more="$(awk -v target_mib="${target_ram_mib}" -v used="${mem_used_mib}" -v per="${user_ram_mib}" 'BEGIN{m=(target_mib-used)/per; if(m<0) m=0; printf "%d", m}')"
cap_more="$(awk -v cap="${capacity_target}" -v active="${avg_active}" 'BEGIN{m=cap-active; if(m<0) m=0; printf "%d", m}')"
can_add_users="${cpu_more}"
(( ram_more < can_add_users )) && can_add_users="${ram_more}"
(( cap_more < can_add_users )) && can_add_users="${cap_more}"

recommended_add_batch="0"
if (( can_add_users >= 5 )); then
  recommended_add_batch="5"
elif (( can_add_users >= 2 )); then
  recommended_add_batch="2"
elif (( can_add_users >= 1 )); then
  recommended_add_batch="1"
fi

max_avg="$(awk -v c="${avg_cpu}" -v r="${avg_ram}" 'BEGIN{print (c>r?c:r)}')"
status="OK"
reason="under_target"
awk -v m="${max_avg}" 'BEGIN{exit !(m>=92)}' && { status="CRITICAL"; reason="above_92_percent"; }
if [[ "${status}" == "OK" ]]; then
  awk -v m="${max_avg}" -v t="${target}" 'BEGIN{exit !(m>=t)}' && { status="FULL"; reason="above_target"; }
fi
if [[ "${status}" == "OK" ]]; then
  warn_at="$((target - 10))"
  (( warn_at < 60 )) && warn_at="60"
  awk -v m="${max_avg}" -v w="${warn_at}" 'BEGIN{exit !(m>=w)}' && { status="WATCH"; reason="near_target"; }
fi

mkdir -p "$(dirname "${state_file}")"
tmp_state="$(mktemp)"
{
  printf 'CAPACITY_UPDATED_AT=%s\n' "$(date -Iseconds 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S%z')"
  # Dipakai dashboard menu untuk menampilkan umur data ("7m lalu").
  printf 'CAPACITY_UPDATED_EPOCH=%s\n' "$(date +%s)"
  printf 'RESOURCE_TARGET_PERCENT=%s\n' "${target}"
  printf 'RAM_TOTAL_MIB=%s\n' "${mem_total_mib}"
  printf 'RAM_USED_MIB=%s\n' "${mem_used_mib}"
  printf 'RAM_USED_PERCENT=%s\n' "${mem_used_pct}"
  printf 'AVG_RAM_USED_PERCENT=%s\n' "${avg_ram}"
  printf 'CPU_USED_PERCENT=%s\n' "${cpu_used_pct}"
  printf 'AVG_CPU_USED_PERCENT=%s\n' "${avg_cpu}"
  printf 'CPU_CORES=%s\n' "${cpu_cores}"
  printf 'ACTIVE_CONNECTION_COUNT=%s\n' "${conn_count}"
  printf 'ACTIVE_UNIQUE_IP_COUNT=%s\n' "${uniq_ip_count}"
  printf 'ACTIVE_SSH_USER_COUNT=%s\n' "${ssh_user_count}"
  printf 'ACTIVE_XRAY_USER_COUNT=%s\n' "${xray_user_count}"
  printf 'ACTIVE_UDPHC_USER_COUNT=%s\n' "${udphc_user_count}"
  printf 'ACTIVE_ZIVPN_USER_COUNT=%s\n' "${zivpn_user_count}"
  printf 'ACTIVE_USER_ESTIMATE=%s\n' "${active_user_estimate}"
  printf 'ACTIVE_ONLINE_SOURCE=%s\n' "${online_source}"
  printf 'AVG_ACTIVE_USER_ESTIMATE=%s\n' "${avg_active}"
  printf 'ACTIVE_ACCOUNT_TOTAL=%s\n' "${active_account_total}"
  printf 'CAPACITY_ACTIVE_USER_TARGET=%s\n' "${capacity_target}"
  printf 'USER_RAM_ESTIMATE_MIB=%s\n' "${user_ram_mib}"
  printf 'USER_CPU_ESTIMATE_PERCENT=%s\n' "${user_cpu_pct}"
  printf 'CAN_ADD_USERS=%s\n' "${can_add_users}"
  printf 'RECOMMENDED_ADD_BATCH=%s\n' "${recommended_add_batch}"
  printf 'CAPACITY_STATUS=%s\n' "${status}"
  printf 'CAPACITY_REASON=%s\n' "${reason}"
} > "${tmp_state}"
chmod 600 "${tmp_state}" >/dev/null 2>&1 || true
mv -f "${tmp_state}" "${state_file}"
echo "capacity=${status} online=${active_user_estimate} ram=${mem_used_pct}% cpu=${cpu_used_pct}% add=${recommended_add_batch}"
EOF
  chmod +x /usr/local/sbin/sc-qproject-capacity-tune

  cat > /etc/systemd/system/sc-qproject-capacity-tune.service <<'EOF'
[Unit]
Description=SC QPROJECT Resource Capacity Analyzer
After=network.target

[Service]
Type=oneshot
EnvironmentFile=-/etc/sc-qproject.env
EnvironmentFile=-/opt/sc-qproject/.env
ExecStart=/usr/local/sbin/sc-qproject-capacity-tune
# Pengumpul data notif online jalan di dalam unit ini, jadi batas milik
# service notif online tidak berlaku di sini; batasi di unit ini juga.
TimeoutStartSec=5min
Nice=10
CPUQuota=50%
MemoryMax=256M
NoNewPrivileges=true
PrivateTmp=true
EOF

  cat > /etc/systemd/system/sc-qproject-capacity-tune.timer <<EOF
[Unit]
Description=Run SC QPROJECT Resource Capacity Analyzer every ${interval} minutes

[Timer]
OnActiveSec=2m
OnUnitInactiveSec=${interval}min
AccuracySec=30s
RandomizedDelaySec=15s
Persistent=false
Unit=sc-qproject-capacity-tune.service

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload >/dev/null 2>&1 || true
  if [[ "${RESOURCE_AUTOTUNE_ENABLE:-1}" == "1" ]]; then
    systemctl enable --now sc-qproject-capacity-tune.timer >/dev/null 2>&1 || true
    systemctl start sc-qproject-capacity-tune.service >/dev/null 2>&1 || true
  else
    systemctl disable --now sc-qproject-capacity-tune.timer >/dev/null 2>&1 || true
  fi
}

write_udpgw_refactor_helpers() {
  install -d -m 755 /usr/local/sbin

  cat > /usr/local/sbin/sc-qproject-udpgw-alias <<'EOF'
#!/usr/bin/env bash
set -uo pipefail

CHAIN="SCQPROJECT_UDPGW"

runtime_value() {
  local key="${1}" fallback="${2:-}" env_file parsed value=""
  for env_file in /etc/sc-qproject.env /opt/sc-qproject/.env; do
    [[ -r "${env_file}" ]] || continue
    parsed="$(awk -v key="${key}" 'index($0, key "=")==1 {value=substr($0, length(key)+2)} END {print value}' "${env_file}" 2>/dev/null || true)"
    [[ -n "${parsed}" ]] && value="${parsed}"
  done
  printf '%s' "${value:-${fallback}}"
}

flag_enabled_local() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    1|true|yes|on|enable|enabled) return 0 ;;
    *) return 1 ;;
  esac
}

read_ports() {
  local raw
  raw="$(printf '%s' "${SSHWS_UDPGW_PORTS:-7300,7200}" | tr -cd '0-9,')"
  mapfile -t PORTS < <(printf '%s' "${raw}" | tr ',' '\n' | awk '$1>=1 && $1<=65535 && !seen[$1]++ {print $1}')
  if (( ${#PORTS[@]} == 0 )); then
    PORTS=(7300 7200)
  fi
  PRIMARY="${PORTS[0]}"
  ALIASES=("${PORTS[@]:1}")
}

clear_rules() {
  command -v iptables >/dev/null 2>&1 || return 0
  while iptables -w 10 -t nat -C OUTPUT -p tcp -d 127.0.0.1/32 -j "${CHAIN}" >/dev/null 2>&1; do
    iptables -w 10 -t nat -D OUTPUT -p tcp -d 127.0.0.1/32 -j "${CHAIN}" >/dev/null 2>&1 || break
  done
  iptables -w 10 -t nat -F "${CHAIN}" >/dev/null 2>&1 || true
  iptables -w 10 -t nat -X "${CHAIN}" >/dev/null 2>&1 || true
}

tcp_connect_ok() {
  local port="${1:-}"
  timeout 3 bash -c 'exec 3<>"/dev/tcp/127.0.0.1/${1}"' _ "${port}" >/dev/null 2>&1
}

apply_rules() {
  local alias_port port
  flag_enabled_local "${SSHWS_UDPGW_SINGLE_PROCESS:-1}" || return 2
  [[ "${SSHWS_UDPGW_BIND_ADDR:-127.0.0.1}" == "127.0.0.1" ]] || return 2
  (( ${#ALIASES[@]} > 0 )) || return 2
  command -v iptables >/dev/null 2>&1 || return 2

  systemctl start "sc-qproject-udpgw@${PRIMARY}.service" >/dev/null 2>&1 || return 1
  clear_rules
  iptables -w 10 -t nat -N "${CHAIN}" >/dev/null 2>&1 || return 1
  for alias_port in "${ALIASES[@]}"; do
    if ! iptables -w 10 -t nat -A "${CHAIN}" -p tcp --dport "${alias_port}" -j REDIRECT --to-ports "${PRIMARY}" >/dev/null 2>&1; then
      clear_rules
      return 1
    fi
  done
  if ! iptables -w 10 -t nat -I OUTPUT 1 -p tcp -d 127.0.0.1/32 -j "${CHAIN}" >/dev/null 2>&1; then
    clear_rules
    return 1
  fi

  for port in "${PORTS[@]}"; do
    if ! tcp_connect_ok "${port}"; then
      clear_rules
      return 1
    fi
  done
  return 0
}

fallback_multi() {
  local port
  clear_rules
  for port in "${PORTS[@]}"; do
    systemctl enable "sc-qproject-udpgw@${port}.service" >/dev/null 2>&1 || true
    systemctl start "sc-qproject-udpgw@${port}.service" >/dev/null 2>&1 || true
  done
  logger -t sc-qproject-udpgw "Alias port gagal/tidak didukung; fallback ke proses UDPGW per port." || true
}

SSHWS_UDPGW_PORTS="$(runtime_value SSHWS_UDPGW_PORTS "${SSHWS_UDPGW_PORTS:-7300,7200}")"
SSHWS_UDPGW_SINGLE_PROCESS="$(runtime_value SSHWS_UDPGW_SINGLE_PROCESS "${SSHWS_UDPGW_SINGLE_PROCESS:-1}")"
SSHWS_UDPGW_BIND_ADDR="$(runtime_value SSHWS_UDPGW_BIND_ADDR "${SSHWS_UDPGW_BIND_ADDR:-127.0.0.1}")"
declare -a PORTS=() ALIASES=()
PRIMARY=""
read_ports

case "${1:-apply}" in
  apply)
    apply_rules
    ;;
  apply-or-fallback)
    if ! apply_rules; then
      fallback_multi
    fi
    ;;
  clear)
    clear_rules
    ;;
  fallback)
    fallback_multi
    ;;
  *)
    echo "Usage: $0 {apply|apply-or-fallback|clear|fallback}" >&2
    exit 2
    ;;
esac
EOF
  chmod 755 /usr/local/sbin/sc-qproject-udpgw-alias

  cat > /usr/local/sbin/sc-qproject-udpgw-drain <<'EOF'
#!/usr/bin/env bash
set -uo pipefail

runtime_value() {
  local key="${1}" fallback="${2:-}" env_file parsed value=""
  for env_file in /etc/sc-qproject.env /opt/sc-qproject/.env; do
    [[ -r "${env_file}" ]] || continue
    parsed="$(awk -v key="${key}" 'index($0, key "=")==1 {value=substr($0, length(key)+2)} END {print value}' "${env_file}" 2>/dev/null || true)"
    [[ -n "${parsed}" ]] && value="${parsed}"
  done
  printf '%s' "${value:-${fallback}}"
}

SSHWS_UDPGW_PORTS="$(runtime_value SSHWS_UDPGW_PORTS "${SSHWS_UDPGW_PORTS:-7300,7200}")"
SSHWS_UDPGW_SINGLE_PROCESS="$(runtime_value SSHWS_UDPGW_SINGLE_PROCESS "${SSHWS_UDPGW_SINGLE_PROCESS:-1}")"

case "$(printf '%s' "${SSHWS_UDPGW_SINGLE_PROCESS:-1}" | tr '[:upper:]' '[:lower:]')" in
  1|true|yes|on|enable|enabled) ;;
  *) exit 0 ;;
esac

raw="$(printf '%s' "${SSHWS_UDPGW_PORTS:-7300,7200}" | tr -cd '0-9,')"
mapfile -t ports < <(printf '%s' "${raw}" | tr ',' '\n' | awk '$1>=1 && $1<=65535 && !seen[$1]++ {print $1}')
(( ${#ports[@]} > 1 )) || exit 0

unit_active_state() {
  systemctl show -p ActiveState --value "$1" 2>/dev/null || true
}

# Satu snapshot `ss` per siklus, diambil hanya kalau ada alias yang aktif, lalu
# dipakai untuk semua alias. Dulu `ss` dipanggil per alias dan kegagalannya
# terbaca sebagai 0 koneksi, sehingga alias yang masih dipakai ikut di-stop.
declare -A established_by_port=()
snapshot_ready=0
take_snapshot() {
  local sockets port count
  if ! sockets="$(ss -Htn state established 2>/dev/null)"; then
    return 1
  fi
  # Port lokal ada di kolom 3, atau kolom 4 kalau ss ikut mencetak kolom State.
  # Endpoint IPv6 berbentuk [::1]:7300, jadi port diambil dari bagian terakhir.
  while read -r port count; do
    [[ "${port}" =~ ^[0-9]+$ && "${count}" =~ ^[0-9]+$ ]] || continue
    established_by_port["${port}"]="${count}"
  done < <(awk '
    function p(v,   s,n,a,port) { s=v; gsub(/^\[/,"",s); gsub(/\]$/,"",s); n=split(s,a,":"); port=a[n]; return (port ~ /^[0-9]+$/ && port+0>=1 && port+0<=65535 ? port+0 : ""); }
    { port=p($3); if (port=="") port=p($4); if (port!="") count[port]++; }
    END { for (port in count) print port, count[port] }
  ' <<< "${sockets}")
  snapshot_ready=1
}

for alias_port in "${ports[@]:1}"; do
  unit="sc-qproject-udpgw@${alias_port}.service"
  # `systemctl disable` tanpa --no-reload ikut menjalankan daemon-reload penuh.
  # Drain jalan tiap 2 menit, dan reload beruntun itu mereset OnActiveSec timer
  # lain, sehingga notif online dan auto-backup tidak pernah jalan
  # setelah reboot. Disable hanya bila masih enabled, dan tanpa reload.
  if [[ "$(systemctl is-enabled "${unit}" 2>/dev/null || true)" == enabled* ]]; then
    systemctl disable --no-reload "${unit}" >/dev/null 2>&1 || true
  fi
  active_state="$(unit_active_state "${unit}")"
  case "${active_state}" in
    active|reloading) ;;
    failed)
      systemctl reset-failed "${unit}" >/dev/null 2>&1 || true
      continue
      ;;
    *) continue ;;
  esac
  if (( snapshot_ready == 0 )) && ! take_snapshot; then
    # Exit 0 sengaja: kegagalan sesaat bukan kerusakan unit drain. Status failed
    # hanya menambah sampah di `systemctl --failed`; timer mencoba lagi 2 menit
    # kemudian. Tidak ada alias yang di-stop tanpa data koneksi yang valid.
    logger -t sc-qproject-udpgw "Drain ditunda: snapshot koneksi (ss) gagal; alias UDPGW yang aktif dibiarkan jalan." || true
    exit 0
  fi
  established="${established_by_port[$(( 10#${alias_port} ))]:-0}"
  if [[ "${established}" == "0" ]]; then
    systemctl stop "${unit}" >/dev/null 2>&1 || true
    if [[ "$(unit_active_state "${unit}")" == failed ]]; then
      systemctl reset-failed "${unit}" >/dev/null 2>&1 || true
    fi
    logger -t sc-qproject-udpgw "Drain selesai; proses alias UDPGW port ${alias_port} dihentikan." || true
  fi
done
exit 0
EOF
  chmod 755 /usr/local/sbin/sc-qproject-udpgw-drain

  cat > /etc/systemd/system/sc-qproject-udpgw-alias.service <<'EOF'
[Unit]
Description=SC QPROJECT UDPGW local port alias
After=network.target
Before=sc-qproject-sshws.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-udpgw-alias apply-or-fallback
ExecStop=/usr/local/sbin/sc-qproject-udpgw-alias clear
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

  cat > /etc/systemd/system/sc-qproject-udpgw-drain.service <<'EOF'
[Unit]
Description=SC QPROJECT UDPGW legacy process drain
After=sc-qproject-udpgw-alias.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-udpgw-drain
NoNewPrivileges=true
PrivateTmp=true
EOF

  cat > /etc/systemd/system/sc-qproject-udpgw-drain.timer <<'EOF'
[Unit]
Description=Drain unused SC QPROJECT UDPGW alias processes

[Timer]
OnBootSec=2min
OnUnitInactiveSec=2min
AccuracySec=10s
RandomizedDelaySec=5s
Persistent=false
Unit=sc-qproject-udpgw-drain.service

[Install]
WantedBy=timers.target
EOF

  install -d -m 755 /etc/systemd/system/sc-qproject-sshws.service.d
  cat > /etc/systemd/system/sc-qproject-sshws.service.d/30-udpgw-alias.conf <<'EOF'
[Unit]
Wants=sc-qproject-udpgw-alias.service
After=sc-qproject-udpgw-alias.service
EOF
}

setup_udpgw_service_if_possible() {
  local udpgw_bin udpgw_ports_raw udpgw_ports udpgw_max_clients udpgw_max_connections_per_client
  local udpgw_memory_max udpgw_bind_addr udpgw_client_sndbuf unit_file unit_tmp unit_changed p
  local primary_port alias_ports single_requested
  udpgw_bin=""
  for p in /usr/bin/badvpn-udpgw /usr/sbin/badvpn-udpgw /usr/local/bin/badvpn-udpgw; do
    if [[ -x "${p}" ]]; then
      udpgw_bin="${p}"
      break
    fi
  done

  if [[ -z "${udpgw_bin}" ]]; then
    log "badvpn-udpgw belum ada. Coba install paket 'badvpn'..."
    apt_get_safe install -y badvpn >/dev/null 2>&1 || true
    for p in /usr/bin/badvpn-udpgw /usr/sbin/badvpn-udpgw /usr/local/bin/badvpn-udpgw; do
      if [[ -x "${p}" ]]; then
        udpgw_bin="${p}"
        break
      fi
    done
  fi

  if [[ -z "${udpgw_bin}" ]]; then
    log "Paket badvpn tidak tersedia. Build badvpn-udpgw dari source..."
    apt_get_safe install -y git cmake build-essential libssl-dev zlib1g-dev >/dev/null 2>&1 || true
    (
      set -e
      cd /usr/local/src
      rm -rf badvpn
      git clone --depth 1 https://github.com/ambrop72/badvpn.git >/dev/null 2>&1
      cd badvpn
      mkdir -p build
      cd build
      cmake .. \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DBUILD_NOTHING_BY_DEFAULT=1 \
        -DBUILD_UDPGW=1 \
        -DCMAKE_C_FLAGS=-fcommon >/dev/null
      make -j"$(nproc)" >/dev/null
      install -m 755 udpgw/badvpn-udpgw /usr/local/bin/badvpn-udpgw
    ) || true
    if [[ -x /usr/local/bin/badvpn-udpgw ]]; then
      udpgw_bin="/usr/local/bin/badvpn-udpgw"
    fi
  fi

  if [[ -z "${udpgw_bin}" || ! -x "${udpgw_bin}" ]]; then
    log "Gagal menyiapkan badvpn-udpgw. Skip setup UDPGW service."
    return 0
  fi

  udpgw_ports_raw="$(echo "${SSHWS_UDPGW_PORTS:-7300,7200}" | tr -cd '0-9,')"
  [[ -z "${udpgw_ports_raw}" ]] && udpgw_ports_raw="7300,7200"
  udpgw_ports="$(echo "${udpgw_ports_raw}" | tr ',' '\n' | awk '$1>=1 && $1<=65535 {print $1}' | awk '!seen[$0]++')"
  [[ -z "${udpgw_ports}" ]] && udpgw_ports="7300"$'\n'"7200"

  udpgw_max_clients="$(echo "${SSHWS_UDPGW_MAX_CLIENTS:-64}" | tr -cd '0-9')"
  [[ -z "${udpgw_max_clients}" || "${udpgw_max_clients}" -lt 16 || "${udpgw_max_clients}" -gt 2048 ]] && udpgw_max_clients="64"
  udpgw_max_connections_per_client="$(echo "${SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT:-16}" | tr -cd '0-9')"
  [[ -z "${udpgw_max_connections_per_client}" || "${udpgw_max_connections_per_client}" -lt 4 || "${udpgw_max_connections_per_client}" -gt 256 ]] && udpgw_max_connections_per_client="16"
  udpgw_memory_max="$(printf '%s' "${SSHWS_UDPGW_MEMORY_MAX:-128M}" | tr '[:lower:]' '[:upper:]' | tr -cd '0-9KMG')"
  [[ -z "${udpgw_memory_max}" ]] && udpgw_memory_max="128M"
  udpgw_bind_addr="${SSHWS_UDPGW_BIND_ADDR:-127.0.0.1}"
  case "${udpgw_bind_addr}" in
    127.0.0.1|0.0.0.0) ;;
    *) udpgw_bind_addr="127.0.0.1" ;;
  esac
  udpgw_client_sndbuf="$(echo "${SSHWS_UDPGW_CLIENT_SNDBUF:-262144}" | tr -cd '0-9')"
  [[ -z "${udpgw_client_sndbuf}" || "${udpgw_client_sndbuf}" -lt 65536 || "${udpgw_client_sndbuf}" -gt 4194304 ]] && udpgw_client_sndbuf="262144"

  primary_port="$(printf '%s\n' "${udpgw_ports}" | head -n 1)"
  alias_ports="$(printf '%s\n' "${udpgw_ports}" | tail -n +2)"
  single_requested="0"
  if flag_enabled "${SSHWS_UDPGW_SINGLE_PROCESS:-1}" \
    && [[ "${udpgw_bind_addr}" == "127.0.0.1" ]] \
    && [[ -n "${alias_ports}" ]] \
    && command -v iptables >/dev/null 2>&1; then
    single_requested="1"
  fi

  log "Setup service badvpn-udpgw pada port: $(echo "${udpgw_ports}" | tr '\n' ',' | sed 's/,$//') bind=${udpgw_bind_addr} limit=${udpgw_max_clients}/${udpgw_max_connections_per_client} mem=${udpgw_memory_max} single=${single_requested}"
  unit_file="/etc/systemd/system/sc-qproject-udpgw@.service"
  unit_tmp="$(mktemp)"
  cat > "${unit_tmp}" <<EOF
[Unit]
Description=SC QPROJECT UDPGW on ${udpgw_bind_addr}:%i
After=network.target

[Service]
Type=simple
ExecStart=${udpgw_bin} --listen-addr ${udpgw_bind_addr}:%i --max-clients ${udpgw_max_clients} --max-connections-for-client ${udpgw_max_connections_per_client} --client-socket-sndbuf ${udpgw_client_sndbuf} --loglevel none
Restart=on-failure
RestartSec=5
Nice=5
CPUWeight=20
NoNewPrivileges=true
PrivateTmp=true
MemoryAccounting=true
MemoryMax=${udpgw_memory_max}
TasksMax=512
LimitNOFILE=16384
StandardOutput=null
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

  unit_changed="0"
  if [[ ! -f "${unit_file}" ]] || ! cmp -s "${unit_tmp}" "${unit_file}"; then
    install -m 644 "${unit_tmp}" "${unit_file}"
    unit_changed="1"
  fi
  rm -f "${unit_tmp}" >/dev/null 2>&1 || true
  if [[ "${unit_changed}" == "1" ]]; then
    systemctl daemon-reload
  fi

  write_udpgw_refactor_helpers
  systemctl daemon-reload >/dev/null 2>&1 || true

  systemctl enable "sc-qproject-udpgw@${primary_port}.service" >/dev/null 2>&1 || true
  if [[ "${UPDATE_SAFE_MODE:-0}" == "1" ]]; then
    if [[ "${unit_changed}" == "1" ]]; then
      systemctl try-restart "sc-qproject-udpgw@${primary_port}.service" >/dev/null 2>&1 || true
    fi
    systemctl start "sc-qproject-udpgw@${primary_port}.service" >/dev/null 2>&1 || true
  else
    systemctl restart "sc-qproject-udpgw@${primary_port}.service" >/dev/null 2>&1 || true
  fi

  if [[ "${single_requested}" == "1" ]] && /usr/local/sbin/sc-qproject-udpgw-alias apply; then
    systemctl enable --now sc-qproject-udpgw-alias.service >/dev/null 2>&1 || true
    systemctl enable --now sc-qproject-udpgw-drain.timer >/dev/null 2>&1 || true
    for p in ${alias_ports}; do
      systemctl disable "sc-qproject-udpgw@${p}.service" >/dev/null 2>&1 || true
    done
    systemctl start sc-qproject-udpgw-drain.service >/dev/null 2>&1 || true
    log "UDPGW hemat RAM aktif: proses utama=${primary_port}; alias=$(echo "${alias_ports}" | tr '\n' ',' | sed 's/,$//'). Sesi lama akan di-drain tanpa diputus."
  else
    /usr/local/sbin/sc-qproject-udpgw-alias fallback >/dev/null 2>&1 || true
    systemctl disable --now sc-qproject-udpgw-alias.service sc-qproject-udpgw-drain.timer >/dev/null 2>&1 || true
    log "UDPGW mode kompatibilitas aktif: satu proses per port (alias lokal tidak tersedia)."
  fi

  for p in ${udpgw_ports}; do
    if [[ "${udpgw_bind_addr}" == "0.0.0.0" ]] && command -v iptables >/dev/null 2>&1; then
      iptables -w 10 -C INPUT -p tcp --dport "${p}" -j ACCEPT >/dev/null 2>&1 || \
        iptables -w 10 -I INPUT -p tcp --dport "${p}" -j ACCEPT
    elif [[ "${udpgw_bind_addr}" == "0.0.0.0" ]] && command -v nft >/dev/null 2>&1; then
      if nft list chain inet filter input >/dev/null 2>&1; then
        nft list chain inet filter input | grep -F -- "tcp dport ${p} accept" >/dev/null 2>&1 || \
          nft add rule inet filter input tcp dport "${p}" accept
      elif nft list chain ip filter input >/dev/null 2>&1; then
        nft list chain ip filter input | grep -F -- "tcp dport ${p} accept" >/dev/null 2>&1 || \
          nft add rule ip filter input tcp dport "${p}" accept
      fi
    fi
  done
  fw_persist_rules
}

setup_udp_bootfix_service() {
  log "Setup UDP boot-fix service..."

  cat > /usr/local/sbin/sc-qproject-udp-bootfix <<'EOF'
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

ZIVPN_SERVICE="${ZIVPN_SERVICE:-zivpn}"
UDPCUSTOM_SERVICE="${UDPCUSTOM_SERVICE:-sc-qproject-udpcustom}"
ACTIVE_UDP_BACKEND="$(echo "${ACTIVE_UDP_BACKEND:-zivpn}" | tr '[:upper:]' '[:lower:]')"
ZIVPN_DNAT_RANGE="${ZIVPN_DNAT_RANGE:-6000:19999}"
ZIVPN_EXTRA_UDP_PORTS="${ZIVPN_EXTRA_UDP_PORTS:-553}"
UDPCUSTOM_DNAT_RANGE="${UDPCUSTOM_DNAT_RANGE:-}"
UDPCUSTOM_DNAT_AUTO_RANGE="${UDPCUSTOM_DNAT_AUTO_RANGE:-}"

fw_backend_kind() {
  if command -v iptables >/dev/null 2>&1; then
    echo "iptables"
    return 0
  fi
  if command -v nft >/dev/null 2>&1; then
    echo "nft"
    return 0
  fi
  echo "none"
}

fw_allow_udp_input() {
  local port="$1"
  case "$(fw_backend_kind)" in
    iptables)
      iptables -w 10 -C INPUT -p udp --dport "${port}" -j ACCEPT >/dev/null 2>&1 || \
        iptables -w 10 -I INPUT -p udp --dport "${port}" -j ACCEPT
      ;;
    nft)
      if nft list chain inet filter input >/dev/null 2>&1; then
        nft list chain inet filter input | grep -F -- "udp dport ${port} accept" >/dev/null 2>&1 || \
          nft add rule inet filter input udp dport "${port}" accept
      elif nft list chain ip filter input >/dev/null 2>&1; then
        nft list chain ip filter input | grep -F -- "udp dport ${port} accept" >/dev/null 2>&1 || \
          nft add rule ip filter input udp dport "${port}" accept
      fi
      ;;
  esac
}

fw_add_udp_dnat_range() {
  local range="$1" to_port="$2"
  [[ -z "${range}" ]] && return 0
  case "$(fw_backend_kind)" in
    iptables)
      iptables -w 10 -t nat -C PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}" >/dev/null 2>&1 || \
        iptables -w 10 -t nat -I PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}"
      ;;
    nft)
      local range_nft
      range_nft="${range/:/-}"
      nft add table ip nat >/dev/null 2>&1 || true
      nft 'add chain ip nat prerouting { type nat hook prerouting priority dstnat; }' >/dev/null 2>&1 || true
      nft list chain ip nat prerouting 2>/dev/null | grep -F -- "udp dport ${range_nft} dnat to :${to_port}" >/dev/null 2>&1 || \
        nft add rule ip nat prerouting udp dport "${range_nft}" dnat to ":${to_port}"
      ;;
  esac
}

fw_delete_udp_dnat_range() {
  local range="$1" to_port="$2"
  [[ -z "${range}" ]] && return 0
  case "$(fw_backend_kind)" in
    iptables)
      while iptables -w 10 -t nat -C PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}" >/dev/null 2>&1; do
        iptables -w 10 -t nat -D PREROUTING -p udp --dport "${range}" -j DNAT --to-destination ":${to_port}" >/dev/null 2>&1 || break
      done
      ;;
    nft)
      local range_nft handle
      range_nft="${range/:/-}"
      while IFS= read -r handle; do
        [[ -z "${handle}" ]] && continue
        nft delete rule ip nat prerouting handle "${handle}" >/dev/null 2>&1 || true
      done < <(
        nft -a list chain ip nat prerouting 2>/dev/null | \
          awk -v sig="udp dport ${range_nft} dnat to :${to_port}" '$0 ~ sig {for (i=1;i<=NF;i++) if ($i=="handle") print $(i+1)}'
      )
      ;;
  esac
}

# Klien UDP Custom (HTTP Custom, host:1-65535@user:pass) mengirim ke port acak
# di rentang itu, jadi semua port UDP harus dialihkan ke port listen. Binary
# udp-custom memasang DNAT 1:65535 sendiri saat start, tapi rule itu hilang
# kalau dihapus pihak lain sampai binary restart, dan interface-nya ditebak
# dari `ip route get` (bisa salah di VPS tertentu). Rule ini milik SC: ditandai
# comment, hanya untuk paket ke alamat VPS sendiri (trafik docker/forward tidak
# ikut berbelok), dan ditambah di akhir PREROUTING supaya DNAT lain didahulukan.
# Jangan hapus DNAT lain yang menuju port UDP Custom: rule binary ikut terhapus.
# Binary tidak membuang rule-nya saat mati, jadi `del` (backend ZIVPN) membuang
# rule SC dan rule sisa binary; DNAT range milik ZIVPN tidak pernah disentuh.
# Tanpa iptables dilewati (binary udp-custom juga butuh iptables).
udpcustom_port_range_rule() {
  local action="${1:-}" port="${2:-}" line
  local binary_rule='^-A PREROUTING -i [^ ]+ -p udp -m udp --dport 1:65535 -j DNAT --to-destination [0-9.]*:[0-9]+$'
  local -a rule
  command -v iptables >/dev/null 2>&1 || return 0
  [[ "${action}" == "add" && "${port}" =~ ^[0-9]+$ ]] || port=""
  while IFS= read -r line; do
    line="${line//\"/}"
    if [[ "${line} " == *" sc-udpcustom-range "* ]]; then
      [[ -n "${port}" && "${line} " == *" --to-destination :${port} "* ]] && continue
    elif [[ "${action}" != "del" || ! "${line}" =~ ${binary_rule} ]]; then
      continue
    fi
    # shellcheck disable=SC2086
    iptables -w 10 -t nat -D ${line#-A } >/dev/null 2>&1 || true
  done < <(iptables -w 10 -t nat -S PREROUTING 2>/dev/null | grep -F -e 'sc-udpcustom-range' -e '--dport 1:65535 -j DNAT' || true)
  [[ -n "${port}" ]] || return 0
  rule=(-p udp -m udp --dport 1:65535 -m addrtype --dst-type LOCAL -m comment --comment sc-udpcustom-range -j DNAT --to-destination ":${port}")
  iptables -w 10 -t nat -C PREROUTING "${rule[@]}" >/dev/null 2>&1 || \
    iptables -w 10 -t nat -A PREROUTING "${rule[@]}" >/dev/null 2>&1 || true
}

setup_zivpn_extra_udp_ports() {
  local listen_port="$1" ports p
  ports="$(echo "${ZIVPN_EXTRA_UDP_PORTS:-}" | tr ',' ' ')"
  for p in ${ports}; do
    p="$(echo "${p}" | tr -cd '0-9')"
    [[ -z "${p}" || "${p}" -lt 1 || "${p}" -gt 65535 ]] && continue
    fw_allow_udp_input "${p}"
    [[ "${p}" == "${listen_port}" ]] && continue
    fw_add_udp_dnat_range "${p}" "${listen_port}"
  done
}

cleanup_zivpn_extra_udp_ports_to_port() {
  local to_port="$1" ports p
  ports="$(echo "${ZIVPN_EXTRA_UDP_PORTS:-}" | tr ',' ' ')"
  for p in ${ports}; do
    p="$(echo "${p}" | tr -cd '0-9')"
    [[ -z "${p}" || "${p}" -lt 1 || "${p}" -gt 65535 ]] && continue
    [[ "${p}" == "${to_port}" ]] && continue
    fw_delete_udp_dnat_range "${p}" "${to_port}"
  done
}

fw_persist_rules() {
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
    systemctl enable netfilter-persistent >/dev/null 2>&1 || true
    return 0
  fi
  if command -v nft >/dev/null 2>&1 && systemctl is-enabled --quiet nftables 2>/dev/null; then
    nft list ruleset >/etc/nftables.conf 2>/dev/null || true
  fi
  return 0
}

zivpn_port="$(jq -r '.listen // empty' /etc/zivpn/config.json 2>/dev/null | sed -E 's/^:([0-9]+)$/\1/' | tr -cd '0-9')"
[[ -z "${zivpn_port}" ]] && zivpn_port="5667"
udphc_port="$(jq -r '.listen // empty' /root/udp/config.json 2>/dev/null | sed -E 's/^:([0-9]+)$/\1/' | tr -cd '0-9')"
[[ -z "${udphc_port}" ]] && udphc_port="5667"

udp_unit_active_state() {
  systemctl show "$1" --property=ActiveState --value 2>/dev/null || true
}

wait_udp_unit_quiescent() {
  local unit="$1" timeout_seconds="${2:-15}" state consecutive_quiet=0
  while (( timeout_seconds > 0 )); do
    state="$(udp_unit_active_state "${unit}")"
    case "${state}" in
      inactive|failed|not-found|"")
        consecutive_quiet=$((consecutive_quiet + 1))
        (( consecutive_quiet >= 2 )) && return 0
        ;;
      *) consecutive_quiet=0 ;;
    esac
    sleep 1
    timeout_seconds=$((timeout_seconds - 1))
  done
  return 1
}

stop_disable_udp_unit() {
  local unit="$1" process_name="${2:-}"
  systemctl disable "${unit}" >/dev/null 2>&1 || true
  systemctl stop --no-block "${unit}" >/dev/null 2>&1 || true
  if ! wait_udp_unit_quiescent "${unit}" 15; then
    systemctl kill --kill-who=all --signal=SIGKILL "${unit}" >/dev/null 2>&1 || true
    [[ -n "${process_name}" ]] && pkill -KILL -x "${process_name}" >/dev/null 2>&1 || true
    systemctl stop --no-block "${unit}" >/dev/null 2>&1 || true
    wait_udp_unit_quiescent "${unit}" 10 || return 1
  fi
  systemctl reset-failed "${unit}" >/dev/null 2>&1 || true
}

case "${ACTIVE_UDP_BACKEND}" in
  udpcustom|udp-custom|udphc)
    stop_disable_udp_unit "${ZIVPN_SERVICE}" "zivpn" || exit 1
    systemctl enable "${UDPCUSTOM_SERVICE}" >/dev/null 2>&1 || true
    systemctl restart "${UDPCUSTOM_SERVICE}" >/dev/null 2>&1 || true
    fw_allow_udp_input "${udphc_port}"
    fw_delete_udp_dnat_range "${ZIVPN_DNAT_RANGE}" "${udphc_port}"
    cleanup_zivpn_extra_udp_ports_to_port "${udphc_port}"
    udpcustom_port_range_rule add "${udphc_port}"
    ;;
  *)
    stop_disable_udp_unit "${UDPCUSTOM_SERVICE}" "udp-custom" || exit 1
    systemctl enable "${ZIVPN_SERVICE}" >/dev/null 2>&1 || true
    systemctl restart "${ZIVPN_SERVICE}" >/dev/null 2>&1 || true
    fw_allow_udp_input "${zivpn_port}"
    fw_add_udp_dnat_range "${ZIVPN_DNAT_RANGE}" "${zivpn_port}"
    setup_zivpn_extra_udp_ports "${zivpn_port}"
    udpcustom_port_range_rule del
    ;;
esac

fw_persist_rules
EOF
  chmod +x /usr/local/sbin/sc-qproject-udp-bootfix

  cat > /etc/systemd/system/sc-qproject-udp-bootfix.service <<'EOF'
[Unit]
Description=SC QPROJECT UDP Boot Fix
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/sc-qproject-udp-bootfix
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  systemctl enable --now sc-qproject-udp-bootfix.service >/dev/null 2>&1 || true
}
