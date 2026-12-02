# ==============================================================================
# lib/04_resource_autotune.sh
# Auto-tune resource: batas IP limit, RAM, CPU.
# Langkah install yang memanggil fungsi di bagian ini: (tidak dipanggil langsung; dipakai fungsi lain)
# Fungsi: normalize_bool_01, get_total_ram_mib, ram_mib_to_nominal_gb, get_cpu_cores, auto_tune_iplimit_vars, is_auto_value, sanitize_memory_max_value, sanitize_percent_value, auto_tune_resource_vars
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

normalize_bool_01() {
  local raw
  raw="$(echo "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${raw}" in
    1|true|yes|on) echo "1" ;;
    *) echo "0" ;;
  esac
}

get_total_ram_mib() {
  local kib
  kib="$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null || true)"
  if [[ -z "${kib}" || ! "${kib}" =~ ^[0-9]+$ ]]; then
    echo "1024"
    return
  fi
  echo "$((kib / 1024))"
}

ram_mib_to_nominal_gb() {
  local mib="${1:-0}" gb
  if [[ -z "${mib}" || ! "${mib}" =~ ^[0-9]+$ ]]; then
    mib="1024"
  fi
  gb="$(( (mib + 512) / 1024 ))"
  (( gb < 1 )) && gb=1
  echo "${gb}"
}

get_cpu_cores() {
  local cores
  cores="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)"
  if [[ -z "${cores}" || ! "${cores}" =~ ^[0-9]+$ || "${cores}" -lt 1 ]]; then
    echo "1"
    return
  fi
  echo "${cores}"
}

auto_tune_iplimit_vars() {
  local profile_debug profile_dropbear profile_recent profile_udphc_hist profile_udphc_rt profile_udphc_checker profile_users
  profile_debug="1"
  profile_dropbear="12000"
  profile_recent="5000"
  profile_udphc_hist="1200"
  profile_udphc_rt="400"
  profile_udphc_checker="6000"
  profile_users="30-40"

  if [[ "$(normalize_bool_01 "${IPLIMIT_AUTO_TUNE}")" == "1" ]]; then
    local ram_mib ram_gb cores tier
    ram_mib="$(get_total_ram_mib)"
    cores="$(get_cpu_cores)"
    ram_gb="$(ram_mib_to_nominal_gb "${ram_mib}")"

    # Tier konservatif: ambil bottleneck antara RAM dan vCPU.
    tier="${ram_gb}"
    (( cores < tier )) && tier="${cores}"
    (( tier < 1 )) && tier=1

    if (( tier >= 8 )); then
      profile_dropbear="36000"
      profile_recent="14000"
      profile_udphc_hist="3200"
      profile_udphc_rt="1000"
      profile_udphc_checker="18000"
      profile_users="180-260"
    elif (( tier >= 4 )); then
      profile_dropbear="22000"
      profile_recent="9000"
      profile_udphc_hist="2200"
      profile_udphc_rt="700"
      profile_udphc_checker="12000"
      profile_users="100-160"
    elif (( tier >= 2 )); then
      profile_dropbear="16000"
      profile_recent="6500"
      profile_udphc_hist="1600"
      profile_udphc_rt="500"
      profile_udphc_checker="8000"
      profile_users="50-80"
    fi
    log "IPLIMIT auto-tune aktif: RAM=${ram_gb}GB vCPU=${cores} tier=${tier} target_user~${profile_users}"
  fi

  [[ -z "${IPLIMIT_DEBUG}" ]] && IPLIMIT_DEBUG="${profile_debug}"
  [[ -z "${DROPBEAR_LOG_MAX_LINES}" ]] && DROPBEAR_LOG_MAX_LINES="${profile_dropbear}"
  [[ -z "${DROPBEAR_RECENT_LOG_MAX_LINES}" ]] && DROPBEAR_RECENT_LOG_MAX_LINES="${profile_recent}"
  [[ -z "${UDPHC_LOG_LINES_HISTORY}" ]] && UDPHC_LOG_LINES_HISTORY="${profile_udphc_hist}"
  [[ -z "${UDPHC_LOG_LINES_REALTIME}" ]] && UDPHC_LOG_LINES_REALTIME="${profile_udphc_rt}"
  [[ -z "${UDPHC_LOG_LINES_CHECKER}" ]] && UDPHC_LOG_LINES_CHECKER="${profile_udphc_checker}"

  IPLIMIT_DEBUG="$(normalize_bool_01 "${IPLIMIT_DEBUG}")"
  IPLIMIT_LOCK_HISTORY_RETENTION_DAYS="$(echo "${IPLIMIT_LOCK_HISTORY_RETENTION_DAYS:-90}" | tr -cd '0-9')"
  if [[ -z "${IPLIMIT_LOCK_HISTORY_RETENTION_DAYS}" || "${IPLIMIT_LOCK_HISTORY_RETENTION_DAYS}" -lt 7 || "${IPLIMIT_LOCK_HISTORY_RETENTION_DAYS}" -gt 3650 ]]; then
    IPLIMIT_LOCK_HISTORY_RETENTION_DAYS="90"
  fi
  DROPBEAR_LOG_MAX_LINES="$(echo "${DROPBEAR_LOG_MAX_LINES:-12000}" | tr -cd '0-9')"
  DROPBEAR_RECENT_LOG_MAX_LINES="$(echo "${DROPBEAR_RECENT_LOG_MAX_LINES:-5000}" | tr -cd '0-9')"
  UDPHC_LOG_LINES_HISTORY="$(echo "${UDPHC_LOG_LINES_HISTORY:-1200}" | tr -cd '0-9')"
  UDPHC_LOG_LINES_REALTIME="$(echo "${UDPHC_LOG_LINES_REALTIME:-400}" | tr -cd '0-9')"
  UDPHC_LOG_LINES_CHECKER="$(echo "${UDPHC_LOG_LINES_CHECKER:-6000}" | tr -cd '0-9')"
  [[ -z "${DROPBEAR_LOG_MAX_LINES}" || "${DROPBEAR_LOG_MAX_LINES}" -lt 2000 ]] && DROPBEAR_LOG_MAX_LINES="12000"
  [[ -z "${DROPBEAR_RECENT_LOG_MAX_LINES}" || "${DROPBEAR_RECENT_LOG_MAX_LINES}" -lt 500 ]] && DROPBEAR_RECENT_LOG_MAX_LINES="5000"
  [[ -z "${UDPHC_LOG_LINES_HISTORY}" || "${UDPHC_LOG_LINES_HISTORY}" -lt 200 ]] && UDPHC_LOG_LINES_HISTORY="1200"
  [[ -z "${UDPHC_LOG_LINES_REALTIME}" || "${UDPHC_LOG_LINES_REALTIME}" -lt 100 ]] && UDPHC_LOG_LINES_REALTIME="400"
  [[ -z "${UDPHC_LOG_LINES_CHECKER}" || "${UDPHC_LOG_LINES_CHECKER}" -lt 1000 ]] && UDPHC_LOG_LINES_CHECKER="6000"
  return 0
}

is_auto_value() {
  local raw
  raw="$(echo "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  [[ -z "${raw}" || "${raw}" == "auto" ]]
}

sanitize_memory_max_value() {
  local raw fallback
  raw="$(printf '%s' "${1:-}" | tr '[:lower:]' '[:upper:]' | tr -cd '0-9KMG')"
  fallback="${2:-256M}"
  [[ -z "${raw}" ]] && raw="${fallback}"
  echo "${raw}"
}

sanitize_percent_value() {
  local raw fallback
  raw="$(echo "${1:-}" | tr -cd '0-9')"
  fallback="${2:-85}"
  [[ -z "${raw}" || "${raw}" -lt 50 || "${raw}" -gt 95 ]] && raw="${fallback}"
  echo "${raw}"
}

auto_tune_resource_vars() {
  local enabled ram_mib cores tier target interval
  local def_nginx_conn def_nofile def_haproxy_maxconn def_haproxy_thread
  local def_sshws_buffer def_sshws_conn def_api_mem def_sshws_mem def_udpgw_clients def_udpgw_conn def_udpgw_mem def_sshws_session_hard

  enabled="$(normalize_bool_01 "${RESOURCE_AUTOTUNE_ENABLE}")"
  RESOURCE_AUTOTUNE_ENABLE="${enabled}"
  RESOURCE_TARGET_USAGE_PERCENT="$(sanitize_percent_value "${RESOURCE_TARGET_USAGE_PERCENT}" "85")"
  RESOURCE_AUTOTUNE_INTERVAL_MINUTES="$(echo "${RESOURCE_AUTOTUNE_INTERVAL_MINUTES:-15}" | tr -cd '0-9')"
  # Analyzer ikut menjalankan pengumpul data notif online penuh, jadi 5 menit
  # terlalu mahal untuk VPS 1 GB. Nilai 5 di env VPS lama adalah default lama
  # yang ikut tersimpan (tidak ada menu untuk mengubahnya), bukan pilihan pemilik.
  [[ "${RESOURCE_AUTOTUNE_INTERVAL_MINUTES}" == "5" ]] && RESOURCE_AUTOTUNE_INTERVAL_MINUTES="15"
  [[ -z "${RESOURCE_AUTOTUNE_INTERVAL_MINUTES}" || "${RESOURCE_AUTOTUNE_INTERVAL_MINUTES}" -lt 1 || "${RESOURCE_AUTOTUNE_INTERVAL_MINUTES}" -gt 60 ]] && RESOURCE_AUTOTUNE_INTERVAL_MINUTES="15"
  [[ -z "${RESOURCE_CAPACITY_STATE_FILE}" ]] && RESOURCE_CAPACITY_STATE_FILE="/var/lib/sc-qproject/capacity.env"

  ram_mib="$(get_total_ram_mib)"
  cores="$(get_cpu_cores)"
  tier="$(ram_mib_to_nominal_gb "${ram_mib}")"
  (( cores < tier )) && tier="${cores}"
  (( tier < 1 )) && tier=1
  target="${RESOURCE_TARGET_USAGE_PERCENT}"
  interval="${RESOURCE_AUTOTUNE_INTERVAL_MINUTES}"

  def_nginx_conn="2048"
  def_nofile="65536"
  def_haproxy_maxconn="4096"
  def_haproxy_thread="1"
  def_sshws_buffer="8"
  def_sshws_conn="30"
  def_api_mem="320M"
  def_sshws_mem="192M"
  def_udpgw_clients="64"
  def_udpgw_conn="16"
  def_udpgw_mem="128M"
  def_sshws_session_hard="8"

  if (( tier >= 8 )); then
    def_nginx_conn="16384"
    def_nofile="262144"
    def_haproxy_maxconn="24000"
    def_haproxy_thread="4"
    def_sshws_buffer="16"
    def_sshws_conn="80"
    def_api_mem="768M"
    def_sshws_mem="768M"
    def_udpgw_clients="256"
    def_udpgw_conn="32"
    def_udpgw_mem="320M"
    def_sshws_session_hard="16"
  elif (( tier >= 4 )); then
    def_nginx_conn="8192"
    def_nofile="200000"
    def_haproxy_maxconn="16000"
    def_haproxy_thread="2"
    def_sshws_buffer="16"
    def_sshws_conn="60"
    def_api_mem="512M"
    def_sshws_mem="512M"
    def_udpgw_clients="160"
    def_udpgw_conn="24"
    def_udpgw_mem="256M"
    def_sshws_session_hard="12"
  elif (( tier >= 2 )); then
    def_nginx_conn="4096"
    def_nofile="100000"
    def_haproxy_maxconn="8192"
    def_haproxy_thread="1"
    def_sshws_buffer="12"
    def_sshws_conn="45"
    def_api_mem="384M"
    def_sshws_mem="320M"
    def_udpgw_clients="96"
    def_udpgw_conn="20"
    def_udpgw_mem="160M"
    def_sshws_session_hard="10"
  fi

  if [[ "${enabled}" == "1" ]]; then
    is_auto_value "${NGINX_WORKER_CONNECTIONS}" && NGINX_WORKER_CONNECTIONS="${def_nginx_conn}"
    is_auto_value "${NGINX_WORKER_RLIMIT_NOFILE}" && NGINX_WORKER_RLIMIT_NOFILE="${def_nofile}"
    is_auto_value "${NGINX_SERVICE_LIMIT_NOFILE}" && NGINX_SERVICE_LIMIT_NOFILE="${def_nofile}"
    is_auto_value "${HAPROXY_SERVICE_LIMIT_NOFILE}" && HAPROXY_SERVICE_LIMIT_NOFILE="${def_nofile}"
    is_auto_value "${HAPROXY_MAXCONN}" && HAPROXY_MAXCONN="${def_haproxy_maxconn}"
    is_auto_value "${HAPROXY_NBTHREAD}" && HAPROXY_NBTHREAD="${def_haproxy_thread}"
    is_auto_value "${SSHWS_READER_BUFFER_KB}" && SSHWS_READER_BUFFER_KB="${def_sshws_buffer}"
    is_auto_value "${SSHWS_NGINX_LIMIT_CONN}" && SSHWS_NGINX_LIMIT_CONN="${def_sshws_conn}"
    is_auto_value "${SC_API_MEMORY_MAX}" && SC_API_MEMORY_MAX="${def_api_mem}"
    is_auto_value "${SSHWS_SERVICE_MEMORY_MAX}" && SSHWS_SERVICE_MEMORY_MAX="${def_sshws_mem}"
    is_auto_value "${SSHWS_UDPGW_MAX_CLIENTS}" && SSHWS_UDPGW_MAX_CLIENTS="${def_udpgw_clients}"
    is_auto_value "${SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT}" && SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT="${def_udpgw_conn}"
    is_auto_value "${SSHWS_UDPGW_MEMORY_MAX}" && SSHWS_UDPGW_MEMORY_MAX="${def_udpgw_mem}"
    is_auto_value "${SSHWS_ACCOUNT_SESSION_HARD_LIMIT}" && SSHWS_ACCOUNT_SESSION_HARD_LIMIT="${def_sshws_session_hard}"
    log "Resource auto-tune aktif: RAM=${ram_mib}MiB vCPU=${cores} tier=${tier} target=${target}% interval=${interval}m"
  fi

  NGINX_WORKER_CONNECTIONS="$(echo "${NGINX_WORKER_CONNECTIONS:-${def_nginx_conn}}" | tr -cd '0-9')"
  NGINX_WORKER_RLIMIT_NOFILE="$(echo "${NGINX_WORKER_RLIMIT_NOFILE:-${def_nofile}}" | tr -cd '0-9')"
  NGINX_SERVICE_LIMIT_NOFILE="$(echo "${NGINX_SERVICE_LIMIT_NOFILE:-${def_nofile}}" | tr -cd '0-9')"
  HAPROXY_SERVICE_LIMIT_NOFILE="$(echo "${HAPROXY_SERVICE_LIMIT_NOFILE:-${def_nofile}}" | tr -cd '0-9')"
  HAPROXY_MAXCONN="$(echo "${HAPROXY_MAXCONN:-${def_haproxy_maxconn}}" | tr -cd '0-9')"
  HAPROXY_NBTHREAD="$(echo "${HAPROXY_NBTHREAD:-${def_haproxy_thread}}" | tr -cd '0-9')"
  SSHWS_READER_BUFFER_KB="$(echo "${SSHWS_READER_BUFFER_KB:-${def_sshws_buffer}}" | tr -cd '0-9')"
  SSHWS_NGINX_LIMIT_CONN="$(echo "${SSHWS_NGINX_LIMIT_CONN:-${def_sshws_conn}}" | tr -cd '0-9')"
  SC_API_MEMORY_MAX="$(sanitize_memory_max_value "${SC_API_MEMORY_MAX}" "${def_api_mem}")"
  SSHWS_SERVICE_MEMORY_MAX="$(sanitize_memory_max_value "${SSHWS_SERVICE_MEMORY_MAX}" "${def_sshws_mem}")"
  SSHWS_UDPGW_MAX_CLIENTS="$(echo "${SSHWS_UDPGW_MAX_CLIENTS:-${def_udpgw_clients}}" | tr -cd '0-9')"
  SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT="$(echo "${SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT:-${def_udpgw_conn}}" | tr -cd '0-9')"
  SSHWS_UDPGW_MEMORY_MAX="$(sanitize_memory_max_value "${SSHWS_UDPGW_MEMORY_MAX}" "${def_udpgw_mem}")"
  SSHWS_UDPGW_CLIENT_SNDBUF="$(echo "${SSHWS_UDPGW_CLIENT_SNDBUF:-262144}" | tr -cd '0-9')"
  SSHWS_ACCOUNT_SESSION_HARD_LIMIT="$(echo "${SSHWS_ACCOUNT_SESSION_HARD_LIMIT:-${def_sshws_session_hard}}" | tr -cd '0-9')"

  case "${SSHWS_UDPGW_BIND_ADDR:-127.0.0.1}" in
    127.0.0.1|0.0.0.0) ;;
    *) SSHWS_UDPGW_BIND_ADDR="127.0.0.1" ;;
  esac

  [[ -z "${NGINX_WORKER_CONNECTIONS}" || "${NGINX_WORKER_CONNECTIONS}" -lt 1024 ]] && NGINX_WORKER_CONNECTIONS="${def_nginx_conn}"
  [[ -z "${NGINX_WORKER_RLIMIT_NOFILE}" || "${NGINX_WORKER_RLIMIT_NOFILE}" -lt 32768 ]] && NGINX_WORKER_RLIMIT_NOFILE="${def_nofile}"
  [[ -z "${NGINX_SERVICE_LIMIT_NOFILE}" || "${NGINX_SERVICE_LIMIT_NOFILE}" -lt 32768 ]] && NGINX_SERVICE_LIMIT_NOFILE="${def_nofile}"
  [[ -z "${HAPROXY_SERVICE_LIMIT_NOFILE}" || "${HAPROXY_SERVICE_LIMIT_NOFILE}" -lt 32768 ]] && HAPROXY_SERVICE_LIMIT_NOFILE="${def_nofile}"
  [[ -z "${HAPROXY_MAXCONN}" || "${HAPROXY_MAXCONN}" -lt 1024 ]] && HAPROXY_MAXCONN="${def_haproxy_maxconn}"
  [[ -z "${HAPROXY_NBTHREAD}" || "${HAPROXY_NBTHREAD}" -lt 1 ]] && HAPROXY_NBTHREAD="${def_haproxy_thread}"
  [[ -z "${SSHWS_READER_BUFFER_KB}" || "${SSHWS_READER_BUFFER_KB}" -lt 8 ]] && SSHWS_READER_BUFFER_KB="${def_sshws_buffer}"
  [[ "${SSHWS_READER_BUFFER_KB}" -gt 64 ]] && SSHWS_READER_BUFFER_KB="64"
  [[ -z "${SSHWS_NGINX_LIMIT_CONN}" || "${SSHWS_NGINX_LIMIT_CONN}" -lt 10 ]] && SSHWS_NGINX_LIMIT_CONN="${def_sshws_conn}"
  [[ -z "${SSHWS_UDPGW_MAX_CLIENTS}" || "${SSHWS_UDPGW_MAX_CLIENTS}" -lt 16 ]] && SSHWS_UDPGW_MAX_CLIENTS="${def_udpgw_clients}"
  [[ -z "${SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT}" || "${SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT}" -lt 4 ]] && SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT="${def_udpgw_conn}"
  [[ -z "${SSHWS_UDPGW_CLIENT_SNDBUF}" || "${SSHWS_UDPGW_CLIENT_SNDBUF}" -lt 65536 || "${SSHWS_UDPGW_CLIENT_SNDBUF}" -gt 4194304 ]] && SSHWS_UDPGW_CLIENT_SNDBUF="262144"
  [[ -z "${SSHWS_ACCOUNT_SESSION_HARD_LIMIT}" || "${SSHWS_ACCOUNT_SESSION_HARD_LIMIT}" -lt 4 ]] && SSHWS_ACCOUNT_SESSION_HARD_LIMIT="${def_sshws_session_hard}"
  [[ "${SSHWS_ACCOUNT_SESSION_HARD_LIMIT}" -gt 64 ]] && SSHWS_ACCOUNT_SESSION_HARD_LIMIT="64"
  if [[ "${enabled}" == "1" ]]; then
    (( SSHWS_UDPGW_MAX_CLIENTS > def_udpgw_clients )) && SSHWS_UDPGW_MAX_CLIENTS="${def_udpgw_clients}"
    (( SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT > def_udpgw_conn )) && SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT="${def_udpgw_conn}"
    (( SSHWS_ACCOUNT_SESSION_HARD_LIMIT > def_sshws_session_hard )) && SSHWS_ACCOUNT_SESSION_HARD_LIMIT="${def_sshws_session_hard}"
  fi
  return 0
}
