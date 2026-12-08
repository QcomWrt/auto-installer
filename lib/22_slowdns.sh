# ==============================================================================
# lib/22_slowdns.sh
# SlowDNS / DNSTT (opsional).
# Langkah install yang memanggil fungsi di bagian ini: 38a_slowdns
# Fungsi: install_slowdns_manager, setup_slowdns
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

install_slowdns_manager() {
  mkdir -p /usr/local/sbin /var/lib/sc-qproject
  cat > /usr/local/sbin/sc-qproject-slowdns <<'SLOWDNS_EOF'
#!/usr/bin/env bash
# sc-qproject-slowdns {setup|apply|enable [NS]|disable|set-ns NS|regen-key|set-key|status|brief|online|sessions|set-lock 0/1|set-kcp INTERVAL ACK|set-direct on/off|set-batch on/off/N|set-queue N/auto|cpu-stat [DETIK] [JENDELA]|xray-enable [NS]|xray-disable|set-xray-ns NS|ssh-route on/off|records|suggest [xray]|check|info|clear}
#
# - set-direct : bind langsung UDP 53 tanpa conntrack/NAT per query (opt-in,
#               butuh binary sc-fast13). "off" = rollback ke REDIRECT.
# - set-batch  : batch recvmmsg/sendmmsg (opt-in, Linux, binary sc-fast13).
# - set-queue  : kapasitas antrean jawaban DNS (binary sc-fast14); auto = per
#               tier VPS (512/1024/2048).
# - cpu-stat   : ukur CPU dnstt per jendela (user/sys per jawaban, query/s,
#               Udp snmp, conntrack, softirq). Read-only.
#
# - set-mode dnstt|hc|both [NS_DNSTT] [NS_HC] [ARCHIVE] : pilih jalur SSH SlowDNS.
# - hc-enable NS ARCHIVE / hc-disable / hc-status : endpoint HTTP Custom
#   terpisah menggunakan binary amd64 yang disediakan admin.
# - xray-enable/xray-disable/set-xray-ns : jalur Xray (domain NS kedua, kunci
#               sama). Query domain itu diteruskan dnstt ke inbound WS Xray
#               lokal sesuai path (/vmess, /vless, /trojan). Butuh binary sc-fast12.
# - ssh-route : ON/OFF jalur SSH SlowDNS. ON/OFF jalur ditulis ke file state
#               (ROUTE_SSH/ROUTE_XRAY) dan dibaca dnstt tanpa restart.
#
# - setup     : pasang binary, kunci, dan unit lalu nyalakan atau matikan service
#               sesuai SLOWDNS_ENABLE. Dipanggil install/update dan menu. Hanya
#               perintah ini (dan perintah menu) yang boleh daemon-reload/restart.
# - apply     : pasang ulang aturan UDP 53 -> port dnstt dan tulis file state.
#               Aman untuk tiap siklus watchdog: tidak menyentuh systemd, dan
#               iptables hanya ditulis kalau aturan hilang atau tergeser.
# - enable/disable/set-ns/regen-key : menu Tools > SlowDNS.
# - set-key   : pasang kunci sendiri (pindah dari VPS lain tanpa restore).
#               stdin baris 1 = private key, baris 2 = pubkey (opsional, wajib
#               cocok). Private key tidak lewat argumen supaya tidak terlihat di ps.
# - set-kcp   : uji CPU KCP, interval 10-50 ms + ACK langsung 0/1 (default 10 0).
# - records   : record DNS yang harus dibuat pemilik domain.
# - check     : uji delegasi NS lewat resolver publik (DoH Google/Cloudflare).
# - online    : akun SSH unik dan koneksi yang benar-benar melalui proses dnstt.
# - clear     : lepas semuanya (uninstall). Kunci server sengaja disimpan.
#
# Binary dibangun dari source resmi dnstt (versi dipin, checksum modul
# diverifikasi sum.golang.org). Kalau Go sistem lebih tua dari 1.21, toolchain
# resmi (checksum dipin) diunduh ke /var/tmp lalu dihapus setelah build, jadi Go
# distro yang dipakai mux tidak tersentuh. dnstt-server jalan sebagai user
# sistem sendiri (bukan root dan bukan grup tunnel); forwarding pengguna tetap
# dibuka Dropbear, jadi pembatas trafik tunnel berlaku seperti SSH-WS.
set -uo pipefail

SC_ENV="${SC_ENV_FILE:-/etc/sc-qproject.env}"
STATE_FILE="${SLOWDNS_STATE_FILE:-/var/lib/sc-qproject/slowdns.state}"
KEY_DIR="${SLOWDNS_KEY_DIR:-/etc/sc-qproject/slowdns}"
BIN="${SLOWDNS_BIN_PATH:-/usr/local/lib/sc-qproject/dnstt-server}"
UNIT_FILE="${SLOWDNS_UNIT_FILE:-/etc/systemd/system/sc-qproject-slowdns.service}"
HC_UNIT_FILE="${SLOWDNS_HC_UNIT_FILE:-${UNIT_FILE%/*}/sc-qproject-slowdns-hc.service}"
HC_KEY_DIR="${KEY_DIR}-hc"
HC_BIN="${BIN%/*}/slowdns-hc"
HC_SERVICE="sc-qproject-slowdns-hc.service"
HC_USER="sc-qproject-slowdns-hc"
HC_PORT=15353
HC_XRAY_SERVICE="sc-qproject-slowdns-hcx.service"
HC_XRAY_UNIT_FILE="${SLOWDNS_HC_XRAY_UNIT_FILE:-${UNIT_FILE%/*}/sc-qproject-slowdns-hcx.service}"
HC_XRAY_PORT=15354
# The amd64 executable supplied in slowdns-linux-amd64.tar.gz.
HC_ARCHIVE_SHA256="a0799f9a3cfb9b5a7633af4d8c38dede50e89f0c33e2f5ad42b8c3ad1ae97895"
HC_SHA256="4a455c89e219cc7d045beaf425f3870a023056bbe593aeb9be55f2f2948f98b7"
LOCK_FILE="${SLOWDNS_LOCK_FILE:-/run/sc-qproject-slowdns.lock}"
BUILD_ROOT="${SLOWDNS_BUILD_ROOT:-/var/tmp}"
SERVICE_GATE_BIN="${SLOWDNS_SERVICE_GATE_BIN:-/usr/local/sbin/sc-qproject-service-gate}"
SSH_LIVE_BIN="${SLOWDNS_SSH_LIVE_BIN:-/usr/local/sbin/sc-qproject-ssh-live}"
SSH_LIVE_MAP="${SSH_LIVE_STATE_FILE:-/run/sc-qproject/ssh-live.map}"
SESSION_SOCKET="${SLOWDNS_SESSION_SOCKET:-/run/sc-qproject-slowdns/sessions.sock}"
XRAY_LIVE_BIN="${SLOWDNS_XRAY_LIVE_BIN:-/usr/local/sbin/sc-qproject-xray-live}"
XRAY_LIVE_MAP="${XRAY_LIVE_STATE_FILE:-/run/sc-qproject/xray-live.map}"
# Inbound WebSocket Xray lokal (path dikunci installer ke /vmess /vless /trojan).
# Port yang sama dipakai gerbang ON/OFF, jadi VMess/VLESS/Trojan OFF ikut
# menutup jalurnya lewat SlowDNS.
XRAY_ROUTE="/vmess=127.0.0.1:10001,/vless=127.0.0.1:10002,/trojan=127.0.0.1:10003"
SERVICE="sc-qproject-slowdns.service"
SVC_USER="sc-qproject-slowdns"
CHAIN="SCQPROJECT_SLOWDNS"
TAG="sc-slowdns"
PUBLIC_PORT="53"
# DNS di aplikasi: q-slows(QTUN) memakai resolver `auto` otomatis (sama dengan SLOWDNS_PUBLIC_DNS di api.js).
PUBLIC_DNS_HINT="auto (DNS perangkat di q-slows(QTUN))"
DNSTT_VERSION="v1.20260501.0"
DNSTT_MODULE="www.bamsoftware.com/git/dnstt.git"
# Checksum zip source module (proxy.golang.org) untuk versi di atas. Deps lain
# tetap diverifikasi go.sum + GOSUMDB saat build.
DNSTT_ZIP_SHA256="e19ef0719ec5de95b5fc38f6ea36646a46e815e22c78b56f25a8dbb399866ee5"
# Penanda patch SC di atas dnstt resmi. Naikkan kalau isi patch berubah supaya
# VPS lama rebuild. sc-fast1: terima QTYPE=NULL (record NULL, app HTTP Custom
# dkk), terima EDNS kecil (buang FORMERR minimum), ukuran jawaban per-query,
# plus KCP mode cepat + window besar (throughput di jalur DNS RTT tinggi).
# sc-fast8: interval KCP dan ACK langsung bisa diatur lewat environment.
# sc-fast9: tahan banjir sesi palsu (batas waktu handshake, entri EDNS basi
# dibuang, antrean kirim baru dibuat saat ada paket untuk klien).
# sc-fast10: byte download per stream + stream putus disimpan 30 menit (kuota SSH).
# sc-fast11: ukuran respons terbukti per klien. Lewat resolver (8.8.8.8 dkk)
# EDNS di query milik resolver, jadi app ber-buffer kecil dulu tidak bisa konek.
# sc-fast12: domain NS kedua untuk Xray (path WS ke inbound lokal) + ON/OFF
# jalur SSH/Xray dari file state tanpa restart.
# sc-fast13: hemat CPU per query (satu timer sendLoop, log per query dibatasi,
# query dibuang dihitung), -udp beberapa alamat (bind langsung IP:53), dan
# batch recvmmsg/sendmmsg opsional (SLOWDNS_UDP_BATCH).
# sc-fast14: kapasitas antrean jawaban lewat -record-queue (upstream tetap 100,
# terbukti membuang ratusan sampai ribuan query per menit saat ramai).
# sc-fast17: salinan query dari resolver dijawab dengan byte yang sama, dan
# MTU KCP sesi AAAA naik setelah respons besar terbukti sampai (window kirim
# diperkecil proporsional). Env SLOWDNS_DUPQ / SLOWDNS_AAAA_GROW (0 = mati).
# sc-fast18: encoder langsung untuk respons A/AAAA multi-record (identik byte
# demi byte dengan encoder upstream, CPU dnstt per MB turun 14-38%).
# sc-fast19: record SVCB/HTTPS (64/65) dengan format HTTP Custom (satu SvcParam
# key65280 berisi data). Lewat DNS XL membawa ±2x data per jawaban dibanding AAAA;
# terukur 8,1 Mbps vs 2,1 Mbps (AAAA) di HP XL OPOK. MTU sesi ikut naik lewat bukti.
DNSTT_PATCH_ID="sc-fast19"
GO_VERSION="go1.27.3"
GO_SHA256_AMD64="65efbc80fdc1fa2cd2631cad5b481777a68e8725f34e89f50fc6ac714e379b40"
GO_SHA256_ARM64="a06e99309dbcbdca1a8ccd2282c3ee146e55930886e26b4f1193269587165f49"
GO_MIN_MINOR=21
BUILD_MIN_FREE_KB=819200
WAIT_SECONDS="${SLOWDNS_WAIT_SECONDS:-8}"
WAIT_SECONDS="${WAIT_SECONDS//[^0-9]/}"
WAIT_SECONDS="${WAIT_SECONDS:-8}"
BINARY_CHANGED=0
KEY_CHANGED=0
# set-key mengganti isi file kunci yang sudah ada (ensure_key tidak melihatnya
# sebagai perubahan), jadi restart service dipaksa lewat penanda ini.
FORCE_RESTART=0
RULES_CHANGED=0
RULES_OK=0
PUBLIC_IP_NEW=""
declare -A ENVV=() STATEV=()
ENV_LOADED=0
STATE_LOADED=0

say() { printf '%s\n' "$*"; }
die() { echo "Gagal: $*" >&2; exit 1; }

# File KEY=VALUE dibaca sekali dengan builtin bash (nilai terakhir menang).
# Watchdog memanggil apply tiap 5 menit; saat SlowDNS mati (default) jalur itu
# selesai tanpa satu pun proses eksternal.
read_kv_file() {
  local file="$1" arr="$2" line key
  [[ -r "${file}" ]] || return 0
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ "${line}" == *=* ]] || continue
    key="${line%%=*}"
    [[ "${key}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    line="${line#*=}"
    printf -v "${arr}[${key}]" '%s' "${line%$'\r'}"
  done < "${file}"
}

# Hasil di REPLY (tanpa subshell).
env_val() {
  if (( ENV_LOADED == 0 )); then
    ENVV=()
    read_kv_file "${SC_ENV}" ENVV
    ENV_LOADED=1
  fi
  REPLY="${ENVV[$1]:-}"
  REPLY="${REPLY//[\"\'[:space:]]/}"
}

env_get() { env_val "$1"; printf '%s' "${REPLY}"; }

state_val() {
  if (( STATE_LOADED == 0 )); then
    STATEV=()
    read_kv_file "${STATE_FILE}" STATEV
    STATE_LOADED=1
  fi
  REPLY="${STATEV[$1]:-}"
}

state_get() { state_val "$1"; printf '%s' "${REPLY}"; }

# Baris pertama file -> REPLY tanpa spasi.
first_line() {
  REPLY=""
  [[ -r "$1" ]] || return 1
  IFS= read -r REPLY < "$1" || true
  REPLY="${REPLY//[[:space:]]/}"
}

set_env_value() {
  local dir tmp updates=""
  # Write every key/value pair in one rename so mode switches are atomic.
  while (( $# >= 2 )); do
    updates+="$1=$2"$'\n'
    shift 2
  done
  [[ -n "${updates}" && $# == 0 ]] || return 1
  dir="$(dirname "${SC_ENV}")"
  mkdir -p "${dir}" || return 1
  [[ -f "${SC_ENV}" ]] || : > "${SC_ENV}"
  tmp="$(mktemp "${dir}/.sc-slowdns-env.XXXXXX")" || return 1
  if ! awk -F= -v updates="${updates}" '
    BEGIN {
      count=split(updates, lines, "\n")
      for (i=1; i<=count; i++) {
        if (lines[i]=="") continue
        key=substr(lines[i], 1, index(lines[i], "=")-1)
        keys[i]=key
        replacement[key]=lines[i]
      }
    }
    $1 in replacement { if (!done[$1]++) print replacement[$1]; next }
    { print }
    END {
      for (i=1; i<=count; i++)
        if (i in keys && !done[keys[i]]++) print replacement[keys[i]]
    }
  ' "${SC_ENV}" > "${tmp}"; then
    rm -f "${tmp}"
    return 1
  fi
  chmod 600 "${tmp}" 2>/dev/null || true
  mv -f "${tmp}" "${SC_ENV}" || return 1
  ENV_LOADED=0
}

flag_on() {
  local v="${1:-}"
  case "${v,,}" in
    1|true|yes|on) return 0 ;;
  esac
  return 1
}

# Port valid -> REPLY, selain itu nilai cadangan $2.
port_or() {
  local p="${1:-}"
  p="${p//[^0-9]/}"
  if [[ -n "${p}" && ${#p} -le 5 ]] && (( 10#${p} >= 1 && 10#${p} <= 65535 )); then
    REPLY="$((10#${p}))"
  else
    REPLY="$2"
  fi
}

# Domain tunnel -> REPLY: subdomain yang didelegasikan (minimal 3 label), huruf
# kecil, tanpa titik di ujung. Makin pendek makin besar data per query.
normalize_ns() {
  local d="${1:-}"
  REPLY=""
  d="${d,,}"
  d="${d//[[:space:]]/}"
  d="${d%.}"
  (( ${#d} >= 1 && ${#d} <= 100 )) || return 1
  [[ "${d}" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.){2,}[a-z]{2,63}$ ]] || return 1
  REPLY="${d}"
}

# Usulan nama: sg.contoh.net -> ns-sg.contoh.net, contoh.net -> ns.contoh.net.
suggest_ns() {
  local d="${1:-}"
  [[ -n "${d}" ]] || return 0
  if [[ "${d}" == *.*.* ]]; then printf 'ns-%s' "${d}"; else printf 'ns.%s' "${d}"; fi
}

valid_hex_key() { [[ "${1:-}" =~ ^[0-9a-f]{64}$ ]]; }

# Kunci hex dari file -> REPLY (huruf kecil); status 0 kalau formatnya benar.
read_key_file() {
  first_line "$1" || return 1
  REPLY="${REPLY,,}"
  valid_hex_key "${REPLY}"
}

key_ready() {
  read_key_file "${KEY_DIR}/server.key" && read_key_file "${KEY_DIR}/server.pub"
}

# Pubkey -> REPLY ("" kalau belum ada).
pubkey_val() {
  read_key_file "${KEY_DIR}/server.pub" || REPLY=""
}

valid_ipv4() {
  [[ "${1:-}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  (( BASH_REMATCH[1] <= 255 && BASH_REMATCH[2] <= 255 && BASH_REMATCH[3] <= 255 && BASH_REMATCH[4] <= 255 ))
}

# Batas RAM: 128M di VPS 1 GB / 1 vCPU. dnstt-server ~10 MB saat sepi; naik saat
# throughput tinggi karena window KCP besar (QueueSize 8192) dan buffer smux.
memory_max() {
  local raw ram_kb cores
  raw="$(env_get SLOWDNS_MEMORY_MAX | tr '[:lower:]' '[:upper:]')"
  if [[ "${raw}" =~ ^([0-9]{1,5})M$ ]] && (( 10#${BASH_REMATCH[1]} >= 32 )); then
    printf '%sM' "$((10#${BASH_REMATCH[1]}))"
    return 0
  fi
  ram_kb="$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null || echo 0)"
  cores="$(nproc 2>/dev/null || echo 1)"
  if (( ${ram_kb:-0} >= 3600000 && ${cores:-1} >= 4 )); then
    printf '256M'
  elif (( ${ram_kb:-0} >= 1800000 && ${cores:-1} >= 2 )); then
    printf '192M'
  else
    printf '128M'
  fi
}

# GOMEMLIMIT 75% dari MemoryMax: GC bekerja lebih keras sebelum batas cgroup
# tercapai, jadi service tidak dibunuh OOM saat trafik naik.
go_mem_limit() {
  local mib="${1%M}"
  [[ "${mib}" =~ ^[0-9]+$ ]] || mib=64
  printf '%sMiB' "$(( mib * 3 / 4 ))"
}

# Window KCP per sesi (jumlah paket). MTU per sesi bisa besar (sampai ~932 di
# -mtu 1232), dan buffer per sesi ~ window x MTU, jadi window dibatasi per tier
# supaya RAM aman saat banyak user di VPS kecil. 1 GB lebih kecil, VPS besar
# lebih lega. Override lewat SLOWDNS_KCP_WINDOW (128..16384); binary meng-clamp
# ke rentang itu dan jatuh ke 4096 kalau env tak valid.
kcp_window() {
  local raw ram_kb cores
  raw="$(env_get SLOWDNS_KCP_WINDOW | tr -cd '0-9')"
  if [[ -n "${raw}" ]] && (( 10#${raw} >= 128 && 10#${raw} <= 16384 )); then
    printf '%s' "$((10#${raw}))"
    return 0
  fi
  ram_kb="$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null || echo 0)"
  cores="$(nproc 2>/dev/null || echo 1)"
  if (( ${ram_kb:-0} >= 3600000 && ${cores:-1} >= 4 )); then
    printf '4096'
  elif (( ${ram_kb:-0} >= 1800000 && ${cores:-1} >= 2 )); then
    printf '3072'
  else
    printf '2048'
  fi
}

# Kapasitas antrean jawaban (sc-fast14, query yang menunggu sendLoop). Upstream
# 100 membuang query saat datang beruntun (id2: 700-3.700 query per menit di jam
# ramai), dan resolver lalu mengulang. Antrean hanya berisi query (beberapa
# ratus byte per entri, 2048 < 2 MB), jadi batasnya latensi, bukan RAM: query
# di ujung antrean menunggu panjang antrean dibagi laju jawab, dan VPS dengan
# core lebih sedikit menjawab lebih lambat. Tier sama dengan kcp_window.
# Override SLOWDNS_RECORD_QUEUE (100..8192). Hasil di stdout.
record_queue() {
  local raw ram_kb cores
  raw="$(env_get SLOWDNS_RECORD_QUEUE | tr -cd '0-9')"
  if [[ -n "${raw}" ]] && (( ${#raw} <= 5 )) && (( 10#${raw} >= 100 && 10#${raw} <= 8192 )); then
    printf '%s' "$((10#${raw}))"
    return 0
  fi
  ram_kb="$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null || echo 0)"
  cores="$(nproc 2>/dev/null || echo 1)"
  if (( ${ram_kb:-0} >= 3600000 && ${cores:-1} >= 4 )); then
    printf '2048'
  elif (( ${ram_kb:-0} >= 1800000 && ${cores:-1} >= 2 )); then
    printf '1024'
  else
    printf '512'
  fi
}

# Interval KCP (ms) dan ACK langsung untuk uji CPU (patch sc-fast8). Default
# 10 ms + ACK biasa = perilaku sc-fast7. Nilai di luar 10..50 atau rusak kembali
# ke default; binary memvalidasi ulang dengan aturan yang sama. Hasil di REPLY
# (builtin bash saja).
kcp_interval_val() {
  env_val SLOWDNS_KCP_INTERVAL
  REPLY="${REPLY,,}"
  REPLY="${REPLY%ms}"
  if [[ "${REPLY}" =~ ^[0-9]{1,3}$ ]] && (( 10#${REPLY} >= 10 && 10#${REPLY} <= 50 )); then
    REPLY="$((10#${REPLY}))"
  else
    REPLY=10
  fi
}

kcp_ack_nodelay_val() {
  env_val SLOWDNS_KCP_ACK_NODELAY
  if flag_on "${REPLY}"; then REPLY=1; else REPLY=0; fi
}

kcp_interval() { kcp_interval_val; printf '%s' "${REPLY}"; }
kcp_ack_nodelay() { kcp_ack_nodelay_val; printf '%s' "${REPLY}"; }

# GOMAXPROCS: default = SEMUA core (perilaku bawaan Go). Membatasi ke sedikit core
# memang menurunkan overhead context-switch, TAPI terbukti di lapangan (V.QPJ.117)
# menurunkan throughput SlowDNS saat rame di VPS multi-core (speed prioritas utama).
# Jadi tidak di-cap by default; cap hanya opt-in lewat SLOWDNS_GOMAXPROCS buat yang
# mau menukar speed dengan CPU.
go_maxprocs() {
  local raw cores
  raw="$(env_get SLOWDNS_GOMAXPROCS | tr -cd '0-9')"
  if [[ -n "${raw}" ]] && (( 10#${raw} >= 1 && 10#${raw} <= 64 )); then
    printf '%s' "$((10#${raw}))"
    return 0
  fi
  cores="$(nproc 2>/dev/null || echo 1)"
  (( ${cores:-1} < 1 )) && cores=1
  printf '%s' "${cores}"
}

# GOGC lebih tinggi dari default 100: GC lebih jarang -> CPU dan context-switch
# turun (terukur ~-7% + context-switch separuh). RAM tetap dibatasi GOMEMLIMIT.
go_gc() {
  local raw
  raw="$(env_get SLOWDNS_GOGC | tr -cd '0-9')"
  if [[ -n "${raw}" ]] && (( 10#${raw} >= 50 && 10#${raw} <= 1000 )); then
    printf '%s' "$((10#${raw}))"
  else
    printf '300'
  fi
}

load_config() {
  local hc_enable
  ENABLED=0
  env_val SLOWDNS_ENABLE
  if flag_on "${REPLY}"; then ENABLED=1; fi
  env_val SLOWDNS_NS_DOMAIN
  NS=""
  if normalize_ns "${REPLY}"; then NS="${REPLY}"; fi
  env_val SLOWDNS_LISTEN_PORT
  port_or "${REPLY}" 5300
  LISTEN="${REPLY}"
  if [[ "${LISTEN}" == "${PUBLIC_PORT}" ]]; then LISTEN=5300; fi
  # Batas ATAS ukuran respons DNS. Patch SC menerima query ber-buffer EDNS kecil
  # dan mengepas tiap jawaban ke ukuran yang diiklankan query, jadi 1232 aman
  # untuk semua app sekaligus memberi jawaban besar saat app mengizinkan.
  env_val SLOWDNS_MTU
  MTU="${REPLY//[^0-9]/}"
  if [[ -z "${MTU}" || ${#MTU} -gt 4 ]] || (( 10#${MTU} < 512 || 10#${MTU} > 1400 )); then
    MTU=1232
  else
    MTU=$((10#${MTU}))
  fi
  # 512 adalah default lama V.QPJ.111 yang memaksa semua sesi ke MTU 215 dan
  # mencekik app ber-buffer EDNS besar (mis. HTTP Custom yang mengiklankan 1232).
  # 1232 aman untuk semua: app kecil tetap dilayani di MTU-nya sendiri per sesi.
  # Jadi nilai lama 512 dinaikkan otomatis saat update (env lama tidak ikut naik).
  if (( MTU == 512 )); then MTU=1232; fi
  env_val DROPBEAR_PORT
  port_or "${REPLY}" 109
  TARGET_PORT="${REPLY}"
  env_val DOMAIN
  DOMAIN_MAIN="${REPLY,,}"
  # Jalur Xray (sc-fast12): domain NS kedua, kunci dan proses yang sama.
  XRAY_ENABLED=0
  env_val SLOWDNS_XRAY_ENABLE
  if flag_on "${REPLY}"; then XRAY_ENABLED=1; fi
  XRAY_NS=""
  env_val SLOWDNS_XRAY_NS_DOMAIN
  if normalize_ns "${REPLY}" && [[ "${REPLY}" != "${NS}" ]]; then XRAY_NS="${REPLY}"; fi
  HC_NS_SAVED=""
  if first_line "${HC_KEY_DIR}/domain" && normalize_ns "${REPLY}"; then HC_NS_SAVED="${REPLY}"; fi
  SSH_ROUTE_ENABLED=1
  env_val SLOWDNS_SSH_ENABLE
  if [[ -n "${REPLY}" ]] && ! flag_on "${REPLY}"; then SSH_ROUTE_ENABLED=0; fi
  HC_ROUTE_ENABLED=0
  env_val SLOWDNS_HC_ENABLE
  hc_enable="${REPLY:-${SSH_ROUTE_ENABLED}}"
  HC_USE_PRIMARY=0
  HC_NS="${HC_NS_SAVED}"
  HC_PUB_FILE="${HC_KEY_DIR}/keys/server.pub"
  LISTENER_NS="${NS:-listener.slowdns.invalid}"
  env_val SLOWDNS_HC_USE_PRIMARY
  if (( ! SSH_ROUTE_ENABLED )) && flag_on "${hc_enable}" && flag_on "${REPLY}"; then
    HC_USE_PRIMARY=1
    HC_NS="${NS}"
    HC_PUB_FILE="${KEY_DIR}/server.pub"
    LISTENER_NS=listener.slowdns.invalid
  fi
  if [[ -n "${HC_NS}" ]] && flag_on "${hc_enable}"; then HC_ROUTE_ENABLED=1; fi
  # HTTP Custom Xray: NS sendiri (mis. hc-nsx) diteruskan ke daemon Xray kedua.
  # Ikut saklar ON/OFF protokol Xray; NS tidak boleh sama dengan NS lain.
  HC_XRAY_NS=""
  HC_XRAY_ROUTE_ENABLED=0
  env_val SLOWDNS_HC_XRAY_NS
  if normalize_ns "${REPLY}" && [[ "${REPLY}" != "${NS}" && "${REPLY}" != "${HC_NS}" && "${REPLY}" != "${XRAY_NS}" ]]; then
    HC_XRAY_NS="${REPLY}"
  fi
  if [[ -n "${HC_XRAY_NS}" ]] && (( ENABLED )) && \
     { svc_on SERVICE_VMESS_ENABLE || svc_on SERVICE_VLESS_ENABLE || svc_on SERVICE_TROJAN_ENABLE; }; then
    HC_XRAY_ROUTE_ENABLED=1
  fi
  # Jalur ikut saklar layanan global (menu ON/OFF): SSH OFF menutup SlowDNS SSH,
  # VMess/VLESS/Trojan OFF semua menutup SlowDNS Xray (per protokol ditutup
  # gerbang lewat port inbound-nya).
  ROUTE_SSH=0
  ROUTE_HC=0
  if svc_on SERVICE_SSH_ENABLE; then
    if (( SSH_ROUTE_ENABLED )) && [[ -n "${NS}" ]]; then ROUTE_SSH=1; fi
    if (( HC_ROUTE_ENABLED )); then ROUTE_HC=1; fi
  fi
  ROUTE_XRAY=0
  if (( XRAY_ENABLED )) && [[ -n "${XRAY_NS}" ]] && \
     { svc_on SERVICE_VMESS_ENABLE || svc_on SERVICE_VLESS_ENABLE || svc_on SERVICE_TROJAN_ENABLE; }; then
    ROUTE_XRAY=1
  fi
  # Bind langsung UDP 53 (V.QPJ.136, opt-in): dnstt mendengar IP:53 sendiri
  # dan query-nya dikecualikan dari conntrack, tanpa NAT per query.
  DIRECT_WANT=0
  env_val SLOWDNS_DIRECT_BIND
  if flag_on "${REPLY}"; then DIRECT_WANT=1; fi
}

# Batch recvmmsg/sendmmsg (sc-fast13, Linux, opt-in): 0 = mati, on/1 = 16,
# atau 2..64 paket per syscall. Hasil di REPLY.
udp_batch_val() {
  env_val SLOWDNS_UDP_BATCH
  REPLY="${REPLY,,}"
  case "${REPLY}" in
    on|true|yes|1) REPLY=16 ;;
    *)
      if [[ "${REPLY}" =~ ^[0-9]{1,2}$ ]] && (( 10#${REPLY} >= 2 && 10#${REPLY} <= 64 )); then
        REPLY="$((10#${REPLY}))"
      else
        REPLY=0
      fi
      ;;
  esac
}

# Saklar layanan global; kosong = ON (default menu ON/OFF).
svc_on() {
  env_val "$1"
  [[ -z "${REPLY}" ]] || flag_on "${REPLY}"
}

# Binary mendukung jalur Xray + file routes (sc-fast12)? Dicek lewat -h hanya
# saat menyusun unit, supaya unit tidak pernah memakai flag yang belum dikenal
# binary lama (build gagal saat update = binary lama tetap jalan).
bin_has_routes() {
  bin_help
  [[ "${REPLY}" == *"-routes-file"* ]]
}

# Teks -h binary (sekali per proses helper) -> REPLY.
BIN_HELP=""
BIN_HELP_DONE=0
bin_help() {
  if (( BIN_HELP_DONE == 0 )); then
    BIN_HELP=""
    if [[ -x "${BIN}" ]]; then BIN_HELP="$("${BIN}" -h 2>&1 || true)"; fi
    BIN_HELP_DONE=1
  fi
  REPLY="${BIN_HELP}"
}

# Binary sc-fast13: -udp menerima beberapa alamat (pisah koma) dan mendukung
# batch UDP. Dipakai untuk bind langsung UDP 53 dan SLOWDNS_UDP_BATCH.
bin_has_multi_listen() {
  bin_help
  [[ "${REPLY}" == *"comma-separated"* ]]
}

# Binary sc-fast14: kapasitas antrean jawaban lewat -record-queue.
bin_has_record_queue() {
  bin_help
  [[ "${REPLY}" == *"-record-queue"* ]]
}

# Argumen tambahan ExecStart -> REPLY. Flag Xray dipasang selama domain NS
# Xray terisi (ON/OFF lewat file state), jadi menyalakan/mematikan jalur Xray
# tidak me-restart service.
route_args() {
  REPLY=""
  bin_has_routes || return 0
  REPLY=" -routes-file ${STATE_FILE}"
  if [[ -n "${XRAY_NS}" ]]; then
    REPLY+=" -xray-domain ${XRAY_NS} -xray-route ${XRAY_ROUTE}"
  fi
}

# Unit yang terpasang sudah melayani domain Xray?
unit_has_xray() {
  [[ -n "${XRAY_NS}" && -r "${UNIT_FILE}" ]] || return 1
  [[ "$(< "${UNIT_FILE}")" == *" -xray-domain ${XRAY_NS} "* ]]
}

go_arch() {
  case "$(uname -m)" in
    x86_64|amd64) echo amd64 ;;
    aarch64|arm64) echo arm64 ;;
    *) return 1 ;;
  esac
}

go_minor() {
  local v
  v="$("$1" env GOVERSION 2>/dev/null | head -n1)"
  if [[ "${v}" =~ ^go1\.([0-9]+) ]]; then echo "${BASH_REMATCH[1]}"; else echo 0; fi
}

wanted_binary_id() {
  if [[ -n "$(env_get SLOWDNS_BIN_URL)" ]]; then
    printf 'sha256:%s' "$(env_get SLOWDNS_BIN_SHA256 | tr '[:upper:]' '[:lower:]')"
  else
    printf '%s+%s' "${DNSTT_VERSION}" "${DNSTT_PATCH_ID}"
  fi
}

# Uji fungsi binary: -gen-key harus menghasilkan pasangan kunci 64 hex.
binary_works() {
  local bin="$1" t ok=1
  t="$(mktemp -d "${BUILD_ROOT}/sc-dnstt-test.XXXXXX")" || return 1
  if gen_key_files "${bin}" "${t}/k" "${t}/p"; then
    ok=0
  fi
  rm -rf "${t}"
  return "${ok}"
}

install_binary() {
  local src="$1" id="$2"
  mkdir -p "$(dirname "${BIN}")" || return 1
  cp -f "${src}" "${BIN}.new" && chmod 755 "${BIN}.new" && mv -f "${BIN}.new" "${BIN}" || return 1
  printf '%s\n' "${id}" > "${BIN}.version"
  BINARY_CHANGED=1
  BIN_HELP_DONE=0
}

# Binary siap pakai dari URL sendiri (VPS yang tidak bisa menjangkau go.dev).
# Checksum wajib, supaya binary root-adjacent tidak bisa diganti diam-diam.
fetch_binary_url() {
  local url="$1" sha="$2" work t got rc=1
  if [[ ! "${sha}" =~ ^[0-9a-f]{64}$ ]]; then
    echo "SLOWDNS_BIN_SHA256 (64 hex) wajib diisi kalau SLOWDNS_BIN_URL dipakai." >&2
    return 1
  fi
  mkdir -p "${BUILD_ROOT}" || return 1
  t="$(mktemp "${BUILD_ROOT}/sc-dnstt-bin.XXXXXX")" || return 1
  if ! curl -fsSL --connect-timeout 15 --max-time 300 --retry 2 -o "${t}" "${url}"; then
    echo "Download binary dnstt dari ${url} gagal." >&2
  else
    got="$(sha256sum "${t}" | awk '{ print $1 }')"
    if [[ "${got}" != "${sha}" ]]; then
      echo "Checksum binary dnstt tidak cocok (${got})." >&2
    else
      work="$(mktemp -d "${BUILD_ROOT}/sc-dnstt-extract.XXXXXX")" || { rm -f "${t}"; return 1; }
      if tar -xzf "${t}" -C "${work}" 2>/dev/null; then
        local found_bin="" want
        # Arsip bisa berisi beberapa file executable (mis. install.sh + slowdns),
        # dan file di arsip sering tidak punya bit x. Pilih nama yang dikenal
        # dulu, lalu file terbesar (binary), baru chmod di bawah.
        for want in dnstt-server slowdns; do
          found_bin="$(find "${work}" -type f -name "${want}" | head -n 1)"
          [[ -n "${found_bin}" ]] && break
        done
        if [[ -z "${found_bin}" ]]; then
          found_bin="$(find "${work}" -type f -size +512k -printf '%s %p\n' | sort -rn | head -n 1 | cut -d' ' -f2-)"
        fi
        if [[ -n "${found_bin}" ]] && chmod 755 "${found_bin}" && install_binary "${found_bin}" "sha256:${sha}"; then
          rc=0
        else
          echo "Binary di dalam arsip tidak dapat dipasang." >&2
        fi
      elif chmod 755 "${t}" && install_binary "${t}" "sha256:${sha}"; then
        rc=0
      else
        echo "Binary dnstt dari URL tidak bisa dipasang." >&2
      fi
      rm -rf "${work}"
    fi
  fi
  rm -f "${t}"
  return "${rc}"
}

build_binary() {
  local arch sha work go_bin="" url proxy avail rc=1
  arch="$(go_arch)" || { echo "Arsitektur $(uname -m) belum didukung untuk build dnstt." >&2; return 1; }
  mkdir -p "${BUILD_ROOT}" || return 1
  avail="$(df -Pk "${BUILD_ROOT}" 2>/dev/null | awk 'NR == 2 { print $4 }')"
  if [[ "${avail}" =~ ^[0-9]+$ ]] && (( avail < BUILD_MIN_FREE_KB )); then
    echo "Ruang disk ${BUILD_ROOT} kurang; build dnstt butuh sekitar 800 MB sementara." >&2
    return 1
  fi
  work="$(mktemp -d "${BUILD_ROOT}/sc-qproject-dnstt.XXXXXX")" || return 1
  if command -v go >/dev/null 2>&1 && (( $(go_minor "$(command -v go)") >= GO_MIN_MINOR )); then
    go_bin="$(command -v go)"
    say "Memakai Go sistem $("${go_bin}" env GOVERSION 2>/dev/null)."
  else
    if [[ "${arch}" == "amd64" ]]; then sha="${GO_SHA256_AMD64}"; else sha="${GO_SHA256_ARM64}"; fi
    say "Unduh toolchain ${GO_VERSION} sementara (~70 MB, dihapus setelah build)..."
    # Tiga sumber pertama sama-sama server Google. Pernah terjadi (VPS Linode,
    # V.QPJ.127): ketiganya menjawab 404 dari VPS itu sementara normal dari luar,
    # jadi mirror non-Google ikut dicoba. Isi tarball identik; checksum tetap
    # dipin, jadi file berbeda ditolak.
    for url in "https://go.dev/dl/${GO_VERSION}.linux-${arch}.tar.gz" \
               "https://dl.google.com/go/${GO_VERSION}.linux-${arch}.tar.gz" \
               "https://golang.google.cn/dl/${GO_VERSION}.linux-${arch}.tar.gz" \
               "https://mirrors.aliyun.com/golang/${GO_VERSION}.linux-${arch}.tar.gz" \
               "https://mirrors.nju.edu.cn/golang/${GO_VERSION}.linux-${arch}.tar.gz"; do
      rm -f "${work}/go.tgz"
      curl -fsSL --connect-timeout 15 --max-time 900 --retry 2 -o "${work}/go.tgz" "${url}" || continue
      if [[ "$(sha256sum "${work}/go.tgz" | awk '{ print $1 }')" != "${sha}" ]]; then
        echo "Checksum toolchain dari ${url} tidak cocok; coba sumber lain." >&2
        continue
      fi
      if tar -xzf "${work}/go.tgz" -C "${work}" && [[ -x "${work}/go/bin/go" ]]; then
        go_bin="${work}/go/bin/go"
      fi
      rm -f "${work}/go.tgz"
      break
    done
  fi
  if [[ -z "${go_bin}" ]]; then
    rm -rf "${work}"
    echo "Toolchain Go tidak bisa diunduh dari go.dev maupun mirror (cek koneksi/DNS VPS: curl -I https://dl.google.com/go/${GO_VERSION}.linux-${arch}.tar.gz)." >&2
    return 1
  fi
  # Unduh source dnstt (versi dipin, zip diverifikasi checksum) lalu patch SC:
  # record NULL, terima EDNS kecil, ukuran jawaban per-query, KCP cepat + window
  # besar. Deps lain diverifikasi go.sum (ada di zip) + GOSUMDB saat build.
  if ! command -v python3 >/dev/null 2>&1; then
    rm -rf "${work}"
    echo "python3 tidak ada; patch dnstt tidak bisa diterapkan." >&2
    return 1
  fi
  local zurl moddir dlok=1
  for zurl in "https://proxy.golang.org/${DNSTT_MODULE}/@v/${DNSTT_VERSION}.zip" \
              "https://goproxy.io/${DNSTT_MODULE}/@v/${DNSTT_VERSION}.zip" \
              "https://goproxy.cn/${DNSTT_MODULE}/@v/${DNSTT_VERSION}.zip"; do
    rm -f "${work}/dnstt.zip"
    curl -fsSL --connect-timeout 15 --max-time 300 --retry 2 -o "${work}/dnstt.zip" "${zurl}" || continue
    if [[ "$(sha256sum "${work}/dnstt.zip" | awk '{ print $1 }')" == "${DNSTT_ZIP_SHA256}" ]]; then dlok=0; break; fi
    echo "Checksum source dnstt dari ${zurl} tidak cocok; coba sumber lain." >&2
  done
  if (( dlok != 0 )); then
    rm -rf "${work}"
    echo "Source dnstt tidak bisa diunduh/diverifikasi (cek koneksi ke proxy.golang.org)." >&2
    return 1
  fi
  moddir="${work}/${DNSTT_MODULE}@${DNSTT_VERSION}"
  # Ekstrak zip (aman) lalu terapkan patch ke main.go + consts.go. Gagal di sini
  # (mis. struktur source berubah) menggagalkan build, bukan menghasilkan binary
  # upstream tanpa dukungan NULL.
  if ! python3 - "${work}/dnstt.zip" "${work}" "${DNSTT_VERSION}" <<'SLOWDNS_PATCH_PY'
import sys, io, os, zipfile
zippath, dest, ver = sys.argv[1], sys.argv[2], sys.argv[3]
with zipfile.ZipFile(zippath) as z:
    for n in z.namelist():
        if n.startswith('/') or '..' in n.split('/'):
            raise SystemExit('unsafe path in zip: ' + n)
    z.extractall(dest)
mod = os.path.join(dest, 'www.bamsoftware.com', 'git', 'dnstt.git@' + ver)
mainpath = os.path.join(mod, 'dnstt-server', 'main.go')
conspath = os.path.join(mod, 'turbotunnel', 'consts.go')
src = io.open(mainpath, encoding='utf-8').read()
orig = src
def repl(old, new):
    global src
    if src.count(old) != 1:
        raise SystemExit('anchor count %d != 1: %r' % (src.count(old), old[:50]))
    src = src.replace(old, new)
repl("\tresponseTTL = 60\n",
     "\tresponseTTL = 60\n\n\t// rrTypeNULL (RFC 1035 3.3.10): raw bytes in RDATA, no character-string\n\t// chunking. Clients with record type NULL send QTYPE=NULL; answer in kind.\n\trrTypeNULL = 10\n")
repl("\tif question.Type != dns.RRTypeTXT {\n\t\t// We only support QTYPE == TXT.\n",
     "\tif question.Type != dns.RRTypeTXT && question.Type != rrTypeNULL {\n\t\t// We only support QTYPE == TXT or NULL.\n")
repl(
"\t// We require clients to support EDNS(0) with a minimum payload size;\n"
"\t// otherwise we would have to set a small KCP MTU (only around 200\n"
"\t// bytes). https://tools.ietf.org/html/rfc6891#section-7 \"If there is a\n"
"\t// problem with processing the OPT record itself, such as an option\n"
"\t// value that is badly formatted or that includes out-of-range values, a\n"
"\t// FORMERR MUST be returned.\"\n"
"\tif payloadSize < maxUDPPayload {\n"
"\t\tresp.Flags |= dns.RcodeFormatError\n"
"\t\tlog.Printf(\"FORMERR: requester payload size %d is too small (minimum %d)\", payloadSize, maxUDPPayload)\n"
"\t\treturn resp, nil\n"
"\t}\n",
"\t// Accept any EDNS buffer (clamped to >= 512 above); KCP MTU floors at the\n"
"\t// 512 minimum and sendLoop sizes each response to the requester's buffer.\n"
"\t_ = payloadSize\n")
repl("\t\t\trec.Resp.Answer[0].Data = dns.EncodeRDataTXT(payload.Bytes())\n",
     "\t\t\tif rec.Resp.Answer[0].Type == rrTypeNULL {\n"
     "\t\t\t\trec.Resp.Answer[0].Data = append([]byte(nil), payload.Bytes()...)\n"
     "\t\t\t} else {\n"
     "\t\t\t\trec.Resp.Answer[0].Data = dns.EncodeRDataTXT(payload.Bytes())\n"
     "\t\t\t}\n")
repl("\t\t\tlimit := maxEncodedPayload\n",
     "\t\t\tlimit := maxPayloadForResponse(rec.Resp, rec.Size)\n")
repl("type record struct {\n\tResp     *dns.Message\n\tAddr     net.Addr\n\tClientID turbotunnel.ClientID\n}\n",
     "type record struct {\n\tResp     *dns.Message\n\tAddr     net.Addr\n\tClientID turbotunnel.ClientID\n\tSize     int\n}\n")
repl("\t\tresp, payload := responseFor(&query, domain)\n",
     "\t\tresp, payload := responseFor(&query, domain)\n\t\tsize := requesterPayloadSize(&query)\n")
repl("\t\t\tcase ch <- &record{resp, addr, clientID}:\n",
     "\t\t\tcase ch <- &record{resp, addr, clientID, size}:\n")
repl("\tmaxEncodedPayload := computeMaxEncodedPayload(maxUDPPayload)\n\t// 2 bytes accounts for a packet length prefix.\n",
     "\t// KCP segments must fit the smallest response (a requester at the 512-byte\n"
     "\t// EDNS minimum), so the MTU floors at 512's capacity; larger requesters go\n"
     "\t// faster because sendLoop packs several segments per response.\n"
     "\tkcpLimit := maxUDPPayload\n\tif kcpLimit > 512 {\n\t\tkcpLimit = 512\n\t}\n"
     "\tmaxEncodedPayload := computeMaxEncodedPayload(kcpLimit)\n\t// 2 bytes accounts for a packet length prefix.\n")
repl("// sendLoop repeatedly receives records from ch. Those that represent an error\n",
     "// requesterPayloadSize returns the requester's advertised EDNS UDP payload\n"
     "// size, clamped to [512, maxUDPPayload].\n"
     "func requesterPayloadSize(query *dns.Message) int {\n"
     "\tsize := 512\n\tfor _, rr := range query.Additional {\n\t\tif rr.Type == dns.RRTypeOPT {\n"
     "\t\t\tif int(rr.Class) > size {\n\t\t\t\tsize = int(rr.Class)\n\t\t\t}\n\t\t\tbreak\n\t\t}\n\t}\n"
     "\tif size < 512 {\n\t\tsize = 512\n\t}\n\tif size > maxUDPPayload {\n\t\tsize = maxUDPPayload\n\t}\n\treturn size\n}\n\n"
     "// maxPayloadForResponse returns the largest inner-payload length whose\n"
     "// encoding in resp.Answer[0] keeps the message within sizeCap, for this\n"
     "// response's actual name and record type.\n"
     "func maxPayloadForResponse(resp *dns.Message, sizeCap int) int {\n"
     "\tif len(resp.Answer) == 0 {\n\t\treturn 0\n\t}\n"
     "\tsaved := resp.Answer[0].Data\n\tdefer func() { resp.Answer[0].Data = saved }()\n"
     "\tisNull := resp.Answer[0].Type == rrTypeNULL\n\tlow, high := 0, sizeCap+1\n"
     "\tfor low+1 < high {\n\t\tmid := (low + high) / 2\n"
     "\t\tif isNull {\n\t\t\tresp.Answer[0].Data = make([]byte, mid)\n"
     "\t\t} else {\n\t\t\tresp.Answer[0].Data = dns.EncodeRDataTXT(make([]byte, mid))\n\t\t}\n"
     "\t\tbuf, err := resp.WireFormat()\n"
     "\t\tif err == nil && len(buf) <= sizeCap {\n\t\t\tlow = mid\n\t\t} else {\n\t\t\thigh = mid\n\t\t}\n"
     "\t}\n\treturn low\n}\n\n"
     "// sendLoop repeatedly receives records from ch. Those that represent an error\n")
repl("\t\tconn.SetNoDelay(\n\t\t\t0, // default nodelay\n\t\t\t0, // default interval\n\t\t\t0, // default resend\n\t\t\t1, // nc=1 => congestion window off\n\t\t)\n",
     "\t\tconn.SetNoDelay(\n\t\t\t1,  // nodelay on (fast flush)\n\t\t\t10, // 10ms flush interval\n\t\t\t2,  // fast resend after 2 dup-acks\n\t\t\t1,  // nc=1 => congestion window off\n\t\t)\n")
# --- sc-fast2: MTU KCP per sesi (ukuran segmen sesuai buffer EDNS tiap
# klien) + window KCP dari env SLOWDNS_KCP_WINDOW. Dipakai di atas sc-fast1.
# F2-A: clientEdns map + helpers + kcpWindow, and widen acceptSessions signature.
repl(
    "// acceptSessions listens for incoming KCP connections and passes them to\n"
    "// acceptStreams.\n"
    "func acceptSessions(ln *kcp.Listener, privkey []byte, mtu int, upstream string) error {\n",
    "// clientEdns records the EDNS UDP payload size each tunnel client advertised,\n"
    "// keyed by ClientID (turbotunnel also uses ClientID as the KCP remote address).\n"
    "// acceptSessions reads it to pick a per-session KCP MTU: a client that\n"
    "// advertised a large buffer gets large, fast segments, while a small-buffer\n"
    "// client still gets one segment per DNS response. Entries drop when the\n"
    "// session ends, and the map is capped so query floods cannot grow it forever.\n"
    "var (\n"
    "\tclientEdnsMu sync.Mutex\n"
    "\tclientEdns   = make(map[turbotunnel.ClientID]int)\n"
    ")\n\n"
    "const clientEdnsMax = 8192\n\n"
    "func clientEdnsRecord(cid turbotunnel.ClientID, size int) {\n"
    "\tclientEdnsMu.Lock()\n"
    "\tif cur, ok := clientEdns[cid]; ok {\n"
    "\t\tif size > cur {\n"
    "\t\t\tclientEdns[cid] = size\n"
    "\t\t}\n"
    "\t} else if len(clientEdns) < clientEdnsMax {\n"
    "\t\tclientEdns[cid] = size\n"
    "\t}\n"
    "\tclientEdnsMu.Unlock()\n"
    "}\n\n"
    "func clientEdnsSize(cid turbotunnel.ClientID) int {\n"
    "\tclientEdnsMu.Lock()\n"
    "\tn := clientEdns[cid]\n"
    "\tclientEdnsMu.Unlock()\n"
    "\treturn n\n"
    "}\n\n"
    "func clientEdnsForget(cid turbotunnel.ClientID) {\n"
    "\tclientEdnsMu.Lock()\n"
    "\tdelete(clientEdns, cid)\n"
    "\tclientEdnsMu.Unlock()\n"
    "}\n\n"
    "// kcpWindow is the KCP window (in packets) per session. It defaults to the\n"
    "// turbotunnel queue half-depth but can be lowered on a small VPS via the\n"
    "// SLOWDNS_KCP_WINDOW env var, so a larger per-session MTU does not multiply\n"
    "// RAM when many clients connect at once.\n"
    "func kcpWindow() int {\n"
    "\tif s := os.Getenv(\"SLOWDNS_KCP_WINDOW\"); s != \"\" {\n"
    "\t\tvar n int\n"
    "\t\tif _, err := fmt.Sscanf(s, \"%d\", &n); err == nil && n >= 128 && n <= 16384 {\n"
    "\t\t\treturn n\n"
    "\t\t}\n"
    "\t}\n"
    "\treturn turbotunnel.QueueSize / 2\n"
    "}\n\n"
    "// acceptSessions listens for incoming KCP connections and passes them to\n"
    "// acceptStreams. mtu is the fallback (512-floor) MTU for a client we have not\n"
    "// seen a query from yet; mtuCeil caps the per-session MTU chosen from each\n"
    "// client's advertised EDNS buffer.\n"
    "func acceptSessions(ln *kcp.Listener, privkey []byte, mtu, mtuCeil int, upstream string) error {\n")

# F2-B: per-session window + MTU (sized to the client's advertised EDNS buffer).
repl(
    "\t\tconn.SetWindowSize(turbotunnel.QueueSize/2, turbotunnel.QueueSize/2)\n"
    "\t\tif rc := conn.SetMtu(mtu); !rc {\n"
    "\t\t\tpanic(rc)\n"
    "\t\t}\n",
    "\t\t// Per-session window (tunable) and MTU. The MTU is sized to the EDNS\n"
    "\t\t// buffer this client advertised, so capable clients get large segments.\n"
    "\t\twin := kcpWindow()\n"
    "\t\tconn.SetWindowSize(win, win)\n"
    "\t\tpermtu := mtu\n"
    "\t\tedns := 0\n"
    "\t\tif cid, ok := conn.RemoteAddr().(turbotunnel.ClientID); ok {\n"
    "\t\t\tedns = clientEdnsSize(cid)\n"
    "\t\t\tif edns > 0 {\n"
    "\t\t\t\tif cand := computeMaxEncodedPayload(edns) - 2; cand > permtu {\n"
    "\t\t\t\t\tpermtu = cand\n"
    "\t\t\t\t}\n"
    "\t\t\t}\n"
    "\t\t}\n"
    "\t\tif permtu > mtuCeil {\n"
    "\t\t\tpermtu = mtuCeil\n"
    "\t\t}\n"
    "\t\tif rc := conn.SetMtu(permtu); !rc {\n"
    "\t\t\tpanic(rc)\n"
    "\t\t}\n"
    "\t\tlog.Printf(\"session %08x edns %d mtu %d win %d\", conn.GetConv(), edns, permtu, win)\n")

# F2-C: forget the client's EDNS entry when its session ends (bounds the map).
repl(
    "\t\t\tdefer func() {\n"
    "\t\t\t\tlog.Printf(\"end session %08x\", conn.GetConv())\n"
    "\t\t\t\tconn.Close()\n"
    "\t\t\t}()\n",
    "\t\t\tdefer func() {\n"
    "\t\t\t\tlog.Printf(\"end session %08x\", conn.GetConv())\n"
    "\t\t\t\tif cid, ok := conn.RemoteAddr().(turbotunnel.ClientID); ok {\n"
    "\t\t\t\t\tclientEdnsForget(cid)\n"
    "\t\t\t\t}\n"
    "\t\t\t\tconn.Close()\n"
    "\t\t\t}()\n")

# F2-D: compute the per-session MTU ceiling in run() (full maxUDPPayload capacity).
repl(
    "\tmaxEncodedPayload := computeMaxEncodedPayload(kcpLimit)\n"
    "\t// 2 bytes accounts for a packet length prefix.\n"
    "\tmtu := maxEncodedPayload - 2\n",
    "\tmaxEncodedPayload := computeMaxEncodedPayload(kcpLimit)\n"
    "\t// 2 bytes accounts for a packet length prefix.\n"
    "\tmtu := maxEncodedPayload - 2\n"
    "\t// mtuCeil is the largest MTU any requester could support (full\n"
    "\t// maxUDPPayload), used to cap the per-session MTU in acceptSessions.\n"
    "\tmtuCeil := computeMaxEncodedPayload(maxUDPPayload) - 2\n")

# F2-E: pass the ceiling to acceptSessions.
repl(
    "\t\terr := acceptSessions(ln, privkey, mtu, upstream)\n",
    "\t\terr := acceptSessions(ln, privkey, mtu, mtuCeil, upstream)\n")

# F2-F: record each client's advertised EDNS size as its packets arrive.
repl(
    "\t\tif n == len(clientID) {\n"
    "\t\t\t// Discard padding and pull out the packets contained in\n",
    "\t\tif n == len(clientID) {\n"
    "\t\t\tclientEdnsRecord(clientID, size)\n"
    "\t\t\t// Discard padding and pull out the packets contained in\n")
# --- sc-fast3: ganti binary-search maxPayloadForResponse dengan hitung
# aritmatika (hasil identik, ~24x lebih ringan, nol alokasi di loop).
# F3: ganti binary-search maxPayloadForResponse (serialisasi ulang ~11x per
# respons) dengan hitung aritmatika (satu WireFormat untuk overhead, lalu
# kurangi). Hasil identik, jauh lebih hemat CPU + nol alokasi di loop.
repl(
    "\tisNull := resp.Answer[0].Type == rrTypeNULL\n"
    "\tlow, high := 0, sizeCap+1\n"
    "\tfor low+1 < high {\n"
    "\t\tmid := (low + high) / 2\n"
    "\t\tif isNull {\n"
    "\t\t\tresp.Answer[0].Data = make([]byte, mid)\n"
    "\t\t} else {\n"
    "\t\t\tresp.Answer[0].Data = dns.EncodeRDataTXT(make([]byte, mid))\n"
    "\t\t}\n"
    "\t\tbuf, err := resp.WireFormat()\n"
    "\t\tif err == nil && len(buf) <= sizeCap {\n"
    "\t\t\tlow = mid\n"
    "\t\t} else {\n"
    "\t\t\thigh = mid\n"
    "\t\t}\n"
    "\t}\n"
    "\treturn low\n",
    "\t// One serialization with empty RDATA gives the fixed overhead; the\n"
    "\t// payload length is then solved arithmetically (the old code binary-\n"
    "\t// searched, re-serializing the whole message ~log2(sizeCap) times).\n"
    "\tresp.Answer[0].Data = nil\n"
    "\tbuf, err := resp.WireFormat()\n"
    "\tif err != nil {\n"
    "\t\treturn 0\n"
    "\t}\n"
    "\tavail := sizeCap - len(buf)\n"
    "\tif avail <= 0 {\n"
    "\t\treturn 0\n"
    "\t}\n"
    "\tif resp.Answer[0].Type == rrTypeNULL {\n"
    "\t\t// NULL RDATA is raw: each payload byte adds exactly one wire byte.\n"
    "\t\treturn avail\n"
    "\t}\n"
    "\t// TXT splits payload into 255-byte character-strings, each with a 1-byte\n"
    "\t// length prefix: L payload bytes encode to L + ceil(L/255) wire bytes.\n"
    "\tl := avail\n"
    "\tfor l > 0 && l+(l+254)/255 > avail {\n"
    "\t\tl--\n"
    "\t}\n"
    "\treturn l\n")
if src == orig:
    raise SystemExit('no change applied to main.go')
io.open(mainpath, 'w', encoding='utf-8', newline='\n').write(src)
cc = io.open(conspath, encoding='utf-8').read()
if cc.count('const QueueSize = 128') != 1:
    raise SystemExit('QueueSize anchor not found')
cc = cc.replace('const QueueSize = 128', 'const QueueSize = 8192')
io.open(conspath, 'w', encoding='utf-8', newline='\n').write(cc)
# sc-fast4: IPC lokal untuk ClientID -> socket upstream dan trafik dari klien.
# Tidak ada listener publik/flush file berkala. Data hanya disalin saat diminta.
repl('func handleStream(stream *smux.Stream, upstream string, conv uint32) error {',
     'func handleStream(stream *smux.Stream, upstream string, conv uint32, clientID string) error {')
repl('\tupstreamTCPConn := upstreamConn.(*net.TCPConn)\n',
     '\tupstreamTCPConn := upstreamConn.(*net.TCPConn)\n\ttracked := scTrackStream(upstreamTCPConn, clientID)\n\tdefer scUntrackStream(tracked)\n')
repl('\t\t_, err := io.Copy(upstreamTCPConn, stream)\n',
     '\t\t_, err := io.Copy(scSessionWriter(upstreamTCPConn, tracked), stream)\n')
repl('\t\t\terr := handleStream(stream, upstream, conn.GetConv())\n',
     '\t\t\tclientID := ""\n\t\t\tif cid, ok := conn.RemoteAddr().(turbotunnel.ClientID); ok {\n\t\t\t\tclientID = fmt.Sprintf("%x", cid[:])\n\t\t\t}\n\t\t\terr := handleStream(stream, upstream, conn.GetConv(), clientID)\n')
repl('\tdefer dnsConn.Close()\n', '\tdefer dnsConn.Close()\n\tstopMonitor := scStartSessionMonitor()\n\tdefer stopMonitor()\n')
repl('\tvar genKey bool\n', '\tvar genKey bool\n\tvar scOnlineSocket string\n')
repl('\tflag.Parse()\n',
     '\tflag.StringVar(&scOnlineSocket, "sc-online", "", "read SC session monitor Unix socket")\n\tflag.Parse()\n\tif scOnlineSocket != "" {\n\t\tif err := scReadSessionMonitor(scOnlineSocket); err != nil {\n\t\t\tfmt.Fprintln(os.Stderr, err)\n\t\t\tos.Exit(1)\n\t\t}\n\t\treturn\n\t}\n')
io.open(mainpath, 'w', encoding='utf-8', newline='\n').write(src)
io.open(os.path.join(mod, 'dnstt-server', 'sc_sessions.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
    "bytes"
    "fmt"
    "io"
    "log"
    "net"
    "os"
    "sync"
    "sync/atomic"
    "time"
)

// Satu ClientID dapat memiliki banyak stream SSH; penghitung tunnel melakukan
// deduplikasi ClientID setelah username dibuktikan oleh tracker autentikasi SSH.
type scSession struct {
    up uint64
    port int
    clientID string
    started int64
}

var scSessionsMu sync.Mutex
var scSessions = make(map[int]*scSession)
var scMonitorEnabled bool
var scMonitorStarted = time.Now().UnixNano()

func scTrackStream(conn *net.TCPConn, clientID string) *scSession {
    if !scMonitorEnabled || len(clientID) != 16 { return nil }
    addr, ok := conn.LocalAddr().(*net.TCPAddr)
    if !ok { return nil }
    s := &scSession{port: addr.Port, clientID: clientID, started: time.Now().UnixNano()}
    scSessionsMu.Lock()
    scSessions[s.port] = s
    scSessionsMu.Unlock()
    return s
}

func scUntrackStream(s *scSession) {
    if s == nil { return }
    scSessionsMu.Lock()
    if scSessions[s.port] == s { delete(scSessions, s.port) }
    scSessionsMu.Unlock()
}

type scCountingWriter struct { io.Writer; session *scSession }
func (w scCountingWriter) Write(p []byte) (int, error) {
    n, err := w.Writer.Write(p)
    if n > 0 { atomic.AddUint64(&w.session.up, uint64(n)) }
    return n, err
}

func scSessionWriter(conn *net.TCPConn, s *scSession) io.Writer {
    if s == nil { return conn }
    return scCountingWriter{conn, s}
}

func scSessionSnapshot() []byte {
    var b bytes.Buffer
    fmt.Fprintf(&b, "SC_SLOWDNS_SESSIONS_V1|%d|%d\n", os.Getpid(), scMonitorStarted)
    scSessionsMu.Lock()
    for _, s := range scSessions {
        fmt.Fprintf(&b, "%d|%s|%d|%d\n", s.port, s.clientID, atomic.LoadUint64(&s.up), s.started)
    }
    scSessionsMu.Unlock()
    b.WriteString("END\n")
    return b.Bytes()
}

func scStartSessionMonitor() func() {
    path := os.Getenv("SLOWDNS_SESSION_SOCKET")
    if path == "" { return func() {} }
    if st, err := os.Lstat(path); err == nil {
        if st.Mode()&os.ModeSocket == 0 {
            log.Printf("SlowDNS monitor: path bukan socket")
            return func() {}
        }
        if err := os.Remove(path); err != nil { return func() {} }
    }
    ln, err := net.Listen("unix", path)
    if err != nil {
        log.Printf("SlowDNS monitor tidak tersedia: %v", err)
        return func() {}
    }
    if err := os.Chmod(path, 0600); err != nil {
        ln.Close()
        os.Remove(path)
        return func() {}
    }
    scMonitorEnabled = true
    go func() {
        for {
            conn, err := ln.Accept()
            if err != nil { return }
            conn.SetWriteDeadline(time.Now().Add(time.Second))
            conn.Write(scSessionSnapshot())
            conn.Close()
        }
    }()
    return func() { ln.Close(); os.Remove(path) }
}

func scReadSessionMonitor(path string) error {
    conn, err := net.DialTimeout("unix", path, time.Second)
    if err != nil { return err }
    defer conn.Close()
    conn.SetReadDeadline(time.Now().Add(time.Second))
    _, err = io.Copy(os.Stdout, io.LimitReader(conn, 1<<20))
    return err
}
''')
# sc-fast5: jalur respons normal tanpa serializer sementara/name-cache. Bentuk
# selain satu question + satu answer TXT/NULL dengan nama sama tetap memakai
# serializer upstream. Byte wire, EDNS, TTL, dan kapasitas payload tidak berubah.
repl(
    '\tbuf, err := resp.WireFormat()\n\tif err != nil {\n\t\treturn 0\n\t}\n\tavail := sizeCap - len(buf)\n',
    '\toverhead, ok := scResponseOverhead(resp)\n'
    '\tif !ok {\n\t\tbuf, err := resp.WireFormat()\n\t\tif err != nil {\n\t\t\treturn 0\n\t\t}\n\t\toverhead = len(buf)\n\t}\n'
    '\tavail := sizeCap - overhead\n')
repl('\t\tbuf, err := rec.Resp.WireFormat()\n',
     '\t\tbuf, err := scResponseWireFormat(rec.Resp)\n')
io.open(mainpath, 'w', encoding='utf-8', newline='\n').write(src)
io.open(os.path.join(mod, 'dnstt-server', 'sc_wire.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
    "bytes"
    "encoding/binary"

    "www.bamsoftware.com/git/dnstt.git/dns"
)

// Hitung overhead hanya untuk bentuk respons yang dibangun responseFor.
// Nama question pertama belum terkompresi; answer menunjuk ke offset 12.
// Root memakai satu byte nol, termasuk OPT. Tidak ada cache global/buffer pool.
func scResponseOverhead(resp *dns.Message) (int, bool) {
    if len(resp.Question) != 1 || len(resp.Answer) != 1 ||
        len(resp.Authority) != 0 || len(resp.Additional) > 1 {
        return 0, false
    }
    q, a := &resp.Question[0], &resp.Answer[0]
    if (a.Type != dns.RRTypeTXT && a.Type != rrTypeNULL) ||
        q.Type != a.Type || len(q.Name) != len(a.Name) {
        return 0, false
    }
    nameLen := 1
    for i, label := range q.Name {
        if len(label) == 0 || len(label) > 63 || !bytes.Equal(label, a.Name[i]) {
            return 0, false
        }
        nameLen += 1 + len(label)
    }
    if nameLen > 255 {
        return 0, false
    }
    answerNameLen := 2
    if len(q.Name) == 0 {
        answerNameLen = 1
    }
    overhead := 12 + nameLen + 4 + answerNameLen + 10
    if len(resp.Additional) == 1 {
        opt := &resp.Additional[0]
        if opt.Type != dns.RRTypeOPT || len(opt.Name) != 0 || len(opt.Data) > 65535 {
            return 0, false
        }
        overhead += 11 + len(opt.Data)
    }
    return overhead, true
}

func scAppend16(buf []byte, value uint16) []byte {
    return append(buf, byte(value >> 8), byte(value))
}

func scAppendRRBody(buf []byte, rr *dns.RR) []byte {
    buf = scAppend16(buf, rr.Type)
    buf = scAppend16(buf, rr.Class)
    buf = append(buf, byte(rr.TTL >> 24), byte(rr.TTL >> 16), byte(rr.TTL >> 8), byte(rr.TTL))
    buf = scAppend16(buf, uint16(len(rr.Data)))
    return append(buf, rr.Data...)
}

// Satu alokasi dengan ukuran tepat; kepemilikan buffer tetap per respons.
// Seluruh bentuk lain dan error integer overflow memakai implementasi upstream.
func scResponseWireFormat(resp *dns.Message) ([]byte, error) {
    overhead, ok := scResponseOverhead(resp)
    if !ok || len(resp.Answer[0].Data) > 65535 {
        return resp.WireFormat()
    }
    q, a := &resp.Question[0], &resp.Answer[0]
    buf := make([]byte, 12, overhead + len(a.Data))
    binary.BigEndian.PutUint16(buf[0:2], resp.ID)
    binary.BigEndian.PutUint16(buf[2:4], resp.Flags)
    binary.BigEndian.PutUint16(buf[4:6], 1)
    binary.BigEndian.PutUint16(buf[6:8], 1)
    binary.BigEndian.PutUint16(buf[10:12], uint16(len(resp.Additional)))
    for _, label := range q.Name {
        buf = append(buf, byte(len(label)))
        buf = append(buf, label...)
    }
    buf = append(buf, 0)
    buf = scAppend16(buf, q.Type)
    buf = scAppend16(buf, q.Class)
    if len(q.Name) == 0 {
        buf = append(buf, 0)
    } else {
        buf = append(buf, 0xc0, 0x0c)
    }
    buf = scAppendRRBody(buf, a)
    if len(resp.Additional) == 1 {
        buf = append(buf, 0)
        buf = scAppendRRBody(buf, &resp.Additional[0])
    }
    return buf, nil
}
''')
# sc-fast6: satu buffer baca untuk umur recvLoop. Parser DNS menyalin label dan
# RDATA; payload base32/nextPacket juga punya buffer sendiri. Record tertunda
# tidak meminjam buf ini, sehingga paket berikutnya boleh menimpanya.
repl('\tfor {\n\t\tvar buf [4096]byte\n\t\tn, addr, err := dnsConn.ReadFrom(buf[:])',
     '\tvar buf [4096]byte\n\tfor {\n\t\tn, addr, err := dnsConn.ReadFrom(buf[:])')
io.open(mainpath, 'w', encoding='utf-8', newline='\n').write(src)
# NewName hanya perlu validasi batas 255 byte. Hindari membangun nama/cache
# sementara untuk menghitung panjang. Validasi label upstream tetap didahulukan
# agar ErrZeroLengthLabel/ErrLabelTooLong tidak berubah ketika nama terlalu panjang.
dnspath = os.path.join(mod, 'dns', 'dns.go')
ds = io.open(dnspath, encoding='utf-8').read()
old = '\t// Check the total length.\n\tbuilder := newMessageBuilder()\n\tbuilder.WriteName(name)\n\tif len(builder.Bytes()) > 255 {\n'
if ds.count(old) != 1:
    raise SystemExit('NewName length anchor not found')
ds = ds.replace(old,
    '\t// Panjang wire nama = byte root + panjang setiap label dan prefiksnya.\n'
    '\tlength := 1\n\tfor _, label := range labels {\n'
    '\t\t// Batasi akumulator, tetapi seluruh label telah divalidasi di atas.\n'
    '\t\tif length <= 255 {\n\t\t\tlength += 1 + len(label)\n\t\t}\n\t}\n'
    '\tif length > 255 {\n')
io.open(dnspath, 'w', encoding='utf-8', newline='\n').write(ds)
# sc-fast7: format RR bersama klien Android; TXT/NULL tetap kompatibel.
from pathlib import Path
io.open(os.path.join(mod, 'dns', 'sc_records.go'), 'w', encoding='utf-8', newline='\n').write('package dns\n\n// Shared by the Android client and AutoSC server. TXT/NULL retain upstream wire compatibility.\nimport (\n\t"bytes"\n\t"encoding/base32"\n\t"encoding/binary"\n\t"errors"\n\t"io"\n\t"strings"\n)\n\nvar tunnelEncoding = base32.StdEncoding.WithPadding(base32.NoPadding)\nvar tunnelSuffix = Name{[]byte("dnstt"), []byte("invalid")}\nvar errTunnelRecord = errors.New("invalid tunnel DNS record")\n\nfunc TunnelType(t uint16) bool {\n\tswitch t {\n\tcase 1, 2, 5, 10, 15, 16, 28, 33:\n\t\treturn true\n\t}\n\treturn false\n}\n\n// TunnelCapacity includes the two-byte packet prefixes carried inside the payload.\n// nameLen is the uncompressed question name length, including the root label.\nfunc TunnelCapacity(t uint16, size, nameLen int) int {\n\tbase := 12 + nameLen + 4 + 11 // header, question, OPT\n\tavail := size - base - 12     // one answer header with compressed owner name\n\tif avail < 0 {\n\t\treturn 0\n\t}\n\tswitch t {\n\tcase 10:\n\t\treturn avail\n\tcase 16:\n\t\tn := avail\n\t\tfor n > 0 && n+(n+254)/255 > avail {\n\t\t\tn--\n\t\t}\n\t\treturn n\n\tcase 1, 28:\n\t\tunit, chunk := 16, 3\n\t\tif t == 28 {\n\t\t\tunit, chunk = 28, 15\n\t\t}\n\t\tcount := (size - base) / unit\n\t\tif count > 256 {\n\t\t\tcount = 256\n\t\t}\n\t\tif count < 1 {\n\t\t\treturn 0\n\t\t}\n\t\treturn count*chunk - 2\n\tcase 2, 5, 15, 33:\n\t\tprefix := 0\n\t\tif t == 15 {\n\t\t\tprefix = 2\n\t\t}\n\t\tif t == 33 {\n\t\t\tprefix = 6\n\t\t}\n\t\tavail -= prefix\n\t\tif avail > 255 {\n\t\t\tavail = 255\n\t\t}\n\t\t// The suffix occupies 15 octets. Each data label adds a length octet.\n\t\tfor n := 147; n >= 0; n-- {\n\t\t\tchars := tunnelEncoding.EncodedLen(n)\n\t\t\tlabels := (chars + 62) / 63\n\t\t\tif chars+labels+15 <= avail {\n\t\t\t\treturn n\n\t\t\t}\n\t\t}\n\t}\n\treturn 0\n}\n\nfunc TunnelAnswers(q Question, ttl uint32, payload []byte) ([]RR, error) {\n\trr := RR{Name: q.Name, Type: q.Type, Class: q.Class, TTL: ttl}\n\tswitch q.Type {\n\tcase 16:\n\t\trr.Data = EncodeRDataTXT(payload)\n\tcase 10:\n\t\trr.Data = append([]byte(nil), payload...)\n\tcase 2, 5, 15, 33:\n\t\tencoded := strings.ToLower(tunnelEncoding.EncodeToString(payload))\n\t\tlabels := Name{}\n\t\tfor len(encoded) > 0 {\n\t\t\tn := len(encoded)\n\t\t\tif n > 63 {\n\t\t\t\tn = 63\n\t\t\t}\n\t\t\tlabels = append(labels, []byte(encoded[:n]))\n\t\t\tencoded = encoded[n:]\n\t\t}\n\t\tlabels = append(labels, tunnelSuffix...)\n\t\tif _, err := NewName(labels); err != nil {\n\t\t\treturn nil, err\n\t\t}\n\t\tprefix := 0\n\t\tif q.Type == 15 {\n\t\t\tprefix = 2\n\t\t}\n\t\tif q.Type == 33 {\n\t\t\tprefix = 6\n\t\t}\n\t\trr.Data = make([]byte, prefix)\n\t\tfor _, label := range labels {\n\t\t\trr.Data = append(rr.Data, byte(len(label)))\n\t\t\trr.Data = append(rr.Data, label...)\n\t\t}\n\t\trr.Data = append(rr.Data, 0)\n\tcase 1, 28:\n\t\twidth := 4\n\t\tif q.Type == 28 {\n\t\t\twidth = 16\n\t\t}\n\t\tchunk := width - 1\n\t\tif len(payload)+2 > 256*chunk {\n\t\t\treturn nil, errTunnelRecord\n\t\t}\n\t\tframed := make([]byte, 2+len(payload))\n\t\tbinary.BigEndian.PutUint16(framed, uint16(len(payload)))\n\t\tcopy(framed[2:], payload)\n\t\tresult := make([]RR, 0, (len(framed)+chunk-1)/chunk)\n\t\tfor i, off := 0, 0; off < len(framed); i, off = i+1, off+chunk {\n\t\t\tpart := rr\n\t\t\tpart.Data = make([]byte, width)\n\t\t\tpart.Data[0] = byte(i)\n\t\t\tcopy(part.Data[1:], framed[off:])\n\t\t\tresult = append(result, part)\n\t\t}\n\t\treturn result, nil\n\tdefault:\n\t\treturn nil, errTunnelRecord\n\t}\n\treturn []RR{rr}, nil\n}\n\n// DecodeTunnelResponse resolves compressed RDATA names against the original message,\n// rather than interpreting a copied RDATA slice as an independent DNS packet.\nfunc DecodeTunnelResponse(wire []byte, domain Name, kind uint16) ([]byte, error) {\n\tmsg, err := MessageFromWireFormat(wire)\n\tif err != nil {\n\t\treturn nil, err\n\t}\n\tif msg.Flags&0x820f != 0x8000 || len(msg.Question) != 1 || msg.Question[0].Type != kind {\n\t\treturn nil, errTunnelRecord\n\t}\n\tif _, ok := msg.Question[0].Name.TrimSuffix(domain); !ok {\n\t\treturn nil, errTunnelRecord\n\t}\n\t// Preserve the one-parse fast path for the default TXT/NULL transports.\n\tif kind == 16 || kind == 10 {\n\t\tif len(msg.Answer) != 1 {\n\t\t\treturn nil, errTunnelRecord\n\t\t}\n\t\trr := msg.Answer[0]\n\t\tif rr.Type != kind || rr.Class != ClassIN || !tunnelNameEqual(rr.Name, msg.Question[0].Name) {\n\t\t\treturn nil, errTunnelRecord\n\t\t}\n\t\tif kind == 10 {\n\t\t\treturn rr.Data, nil\n\t\t}\n\t\treturn DecodeRDataTXT(rr.Data)\n\t}\n\tvar r *bytes.Reader\n\tif kind != 1 && kind != 28 {\n\t\tr = bytes.NewReader(wire)\n\t\tr.Seek(12, io.SeekStart)\n\t\tif _, err = readQuestion(r); err != nil {\n\t\t\treturn nil, err\n\t\t}\n\t}\n\tvar single []byte\n\tfound := false\n\tparts := make(map[int][]byte)\n\twidth := 4\n\tif kind == 28 {\n\t\twidth = 16\n\t}\n\tfor _, answer := range msg.Answer {\n\t\trr := answer\n\t\tvar end int64\n\t\tif r != nil {\n\t\t\trr, err = readRR(r)\n\t\t\tif err != nil {\n\t\t\t\treturn nil, err\n\t\t\t}\n\t\t\tend, _ = r.Seek(0, io.SeekCurrent)\n\t\t}\n\t\tif rr.Type != kind || rr.Class != ClassIN || !tunnelNameEqual(rr.Name, msg.Question[0].Name) {\n\t\t\tcontinue\n\t\t}\n\t\tswitch kind {\n\t\tcase 1, 28:\n\t\t\tif len(rr.Data) != width {\n\t\t\t\treturn nil, errTunnelRecord\n\t\t\t}\n\t\t\tindex := int(rr.Data[0])\n\t\t\tpart := rr.Data[1:]\n\t\t\tif old, ok := parts[index]; ok && !bytes.Equal(old, part) {\n\t\t\t\treturn nil, errTunnelRecord\n\t\t\t}\n\t\t\tparts[index] = part\n\t\tcase 16, 10, 2, 5, 15, 33:\n\t\t\tif found {\n\t\t\t\treturn nil, errTunnelRecord\n\t\t\t}\n\t\t\tfound = true\n\t\t\tswitch kind {\n\t\t\tcase 16:\n\t\t\t\tsingle, err = DecodeRDataTXT(rr.Data)\n\t\t\tcase 10:\n\t\t\t\tsingle = rr.Data\n\t\t\tdefault:\n\t\t\t\tprefix := 0\n\t\t\t\tif kind == 15 {\n\t\t\t\t\tprefix = 2\n\t\t\t\t}\n\t\t\t\tif kind == 33 {\n\t\t\t\t\tprefix = 6\n\t\t\t\t}\n\t\t\t\tif len(rr.Data) < prefix+1 {\n\t\t\t\t\treturn nil, errTunnelRecord\n\t\t\t\t}\n\t\t\t\tnr := bytes.NewReader(wire)\n\t\t\t\tnr.Seek(end-int64(len(rr.Data))+int64(prefix), io.SeekStart)\n\t\t\t\tname, e := readName(nr)\n\t\t\t\tif e != nil {\n\t\t\t\t\treturn nil, e\n\t\t\t\t}\n\t\t\t\tpos, _ := nr.Seek(0, io.SeekCurrent)\n\t\t\t\tif pos != end {\n\t\t\t\t\treturn nil, errTunnelRecord\n\t\t\t\t}\n\t\t\t\tlabels, ok := name.TrimSuffix(tunnelSuffix)\n\t\t\t\tif !ok {\n\t\t\t\t\treturn nil, errTunnelRecord\n\t\t\t\t}\n\t\t\t\tsingle, err = tunnelEncoding.DecodeString(strings.ToUpper(string(bytes.Join(labels, nil))))\n\t\t\t}\n\t\t\tif err != nil {\n\t\t\t\treturn nil, err\n\t\t\t}\n\t\tdefault:\n\t\t\treturn nil, errTunnelRecord\n\t\t}\n\t}\n\tif kind != 1 && kind != 28 {\n\t\tif !found {\n\t\t\treturn nil, errTunnelRecord\n\t\t}\n\t\treturn single, nil\n\t}\n\tif len(parts) == 0 {\n\t\treturn nil, errTunnelRecord\n\t}\n\tjoined := make([]byte, 0, len(parts)*(width-1))\n\tfor i := 0; i < len(parts); i++ {\n\t\tp, ok := parts[i]\n\t\tif !ok {\n\t\t\treturn nil, errTunnelRecord\n\t\t}\n\t\tjoined = append(joined, p...)\n\t}\n\tif len(joined) < 2 {\n\t\treturn nil, errTunnelRecord\n\t}\n\tn := int(binary.BigEndian.Uint16(joined))\n\tif n > len(joined)-2 || (n+2+width-2)/(width-1) != len(parts) {\n\t\treturn nil, errTunnelRecord\n\t}\n\treturn joined[2 : 2+n], nil\n}\n\nfunc tunnelNameEqual(a, b Name) bool {\n\tif len(a) != len(b) {\n\t\treturn false\n\t}\n\tfor i := range a {\n\t\tif !bytes.EqualFold(a[i], b[i]) {\n\t\t\treturn false\n\t\t}\n\t}\n\treturn true\n}\n')
def patch_server(mod):
    path = Path(mod) / 'dnstt-server/main.go'
    src = path.read_text(encoding='utf-8')
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('server anchor count: ' + repr(old[:90]))
        src = src.replace(old, new)
    replace('if question.Type != dns.RRTypeTXT && question.Type != rrTypeNULL {',
            'if !dns.TunnelType(question.Type) {')
    replace('\t_ = payloadSize', '''\tcapacitySize := payloadSize
    if capacitySize > maxUDPPayload { capacitySize = maxUDPPayload }
    if len(payload) >= 8 && ((question.Type == 1 && capacitySize < 1232) || dns.TunnelCapacity(question.Type, capacitySize, 255) < 52) {
        resp.Flags |= dns.RcodeFormatError
        return resp, nil
    }''')
    # Keep the existing bounded map and lock. New types need their own downstream MTU.
    replace('clientEdns   = make(map[turbotunnel.ClientID]int)',
            'clientEdns   = make(map[turbotunnel.ClientID]int)\n clientKinds = make(map[turbotunnel.ClientID]uint16)')
    replace('delete(clientEdns, cid)', 'delete(clientEdns, cid)\n delete(clientKinds, cid)')
    replace('func clientEdnsRecord(cid turbotunnel.ClientID, size int) {',
            'func clientEdnsRecord(cid turbotunnel.ClientID, size int, kinds ...uint16) {')
    replace('} else if len(clientEdns) < clientEdnsMax {\n\t\tclientEdns[cid] = size',
            '} else if len(clientEdns) < clientEdnsMax {\n\t\tclientEdns[cid] = size\n        if len(kinds) != 0 { clientKinds[cid] = kinds[0] }')
    replace('clientEdnsRecord(clientID, size)', 'clientEdnsRecord(clientID, size, query.Question[0].Type)')
    replace('\t\t\tedns = clientEdnsSize(cid)', '''\t\t\tedns = clientEdnsSize(cid)
            clientEdnsMu.Lock()
            kind := clientKinds[cid]
            clientEdnsMu.Unlock()
            if kind != 0 && kind != dns.RRTypeTXT && kind != rrTypeNULL {
                // Fixed for the lifetime of the ClientID; never shrink a live KCP session.
                permtu = dns.TunnelCapacity(kind, 512, 255) - 2
                if kind == 1 { permtu = dns.TunnelCapacity(kind, 1232, 255) - 2 }
                edns = 0
            }''')
    replace('\tsaved := resp.Answer[0].Data', '''\tif kind := resp.Answer[0].Type; kind != dns.RRTypeTXT && kind != rrTypeNULL {
        nameLen := 1
        for _, label := range resp.Question[0].Name { nameLen += len(label)+1 }
        return dns.TunnelCapacity(kind, sizeCap, nameLen)
    }
    saved := resp.Answer[0].Data''')
    old='''\t\t\tif rec.Resp.Answer[0].Type == rrTypeNULL {
\t\t\t\trec.Resp.Answer[0].Data = append([]byte(nil), payload.Bytes()...)
\t\t\t} else {
\t\t\t\trec.Resp.Answer[0].Data = dns.EncodeRDataTXT(payload.Bytes())
\t\t\t}'''
    replace(old, '''            answers, encodeErr := dns.TunnelAnswers(rec.Resp.Question[0], responseTTL, payload.Bytes())
            if encodeErr != nil { continue }
            rec.Resp.Answer = answers''')
    # io.open, bukan Path.write_text(newline=): parameter itu baru ada di
    # Python 3.10, sedangkan Ubuntu 20.04 (3.8) dan Debian 11 (3.9) masih dipakai.
    io.open(str(path), 'w', encoding='utf-8', newline='\n').write(src)


patch_server(mod)

# sc-fast8: interval KCP dan ACK langsung dari environment, dibaca sekali saat
# server start. Default identik sc-fast7 (10 ms, ACK biasa); nilai rusak kembali
# ke default. Window, MTU per sesi, EDNS, tipe record, dan smux tidak berubah.
def patch_kcp_tuning(mod):
    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('kcp anchor count: ' + repr(old[:90]))
        src = src.replace(old, new)
    replace('mtu, mtuCeil int, upstream string) error {\n\tfor {\n\t\tconn, err := ln.AcceptKCP()\n',
            'mtu, mtuCeil int, upstream string) error {\n\tkcpTuning := scLoadKCPTuning()\n'
            '\tfor {\n\t\tconn, err := ln.AcceptKCP()\n')
    replace('\t\t\t10, // 10ms flush interval\n',
            '\t\t\tkcpTuning.interval, // SLOWDNS_KCP_INTERVAL, default 10 ms\n')
    replace('\t\t\t1,  // nc=1 => congestion window off\n\t\t)\n',
            '\t\t\t1,  // nc=1 => congestion window off\n\t\t)\n'
            '\t\t// SLOWDNS_KCP_ACK_NODELAY=1: ACK dikirim segera untuk tiap paket masuk.\n'
            '\t\tconn.SetACKNoDelay(kcpTuning.ackNoDelay)\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)
    io.open(os.path.join(mod, 'dnstt-server', 'sc_kcp.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"log"
	"os"
	"strconv"
	"strings"
)

// Pengaturan KCP dari environment (sc-fast8). Default sama persis dengan
// sc-fast7: interval 10 ms dan ACK tidak dikirim langsung. Nilai kosong atau
// rusak selalu kembali ke default supaya salah ketik tidak memperlambat tunnel.
const (
	scKCPIntervalDefault = 10
	scKCPIntervalMin     = 10
	scKCPIntervalMax     = 50
)

type scKCPTuning struct {
	interval   int
	ackNoDelay bool
}

// scParseKCPInterval menerima milidetik bulat 10..50. ok=false berarti ditolak.
func scParseKCPInterval(raw string) (int, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return scKCPIntervalDefault, true
	}
	n, err := strconv.Atoi(raw)
	if err != nil || n < scKCPIntervalMin || n > scKCPIntervalMax {
		return scKCPIntervalDefault, false
	}
	return n, true
}

// scParseKCPAckNoDelay: 1/true/yes/on menyalakan; 0/false/no/off/kosong mematikan.
func scParseKCPAckNoDelay(raw string) (bool, bool) {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "", "0", "false", "no", "off":
		return false, true
	case "1", "true", "yes", "on":
		return true, true
	}
	return false, false
}

// scLoadKCPTuning dipanggil sekali saat acceptSessions mulai; semua sesi memakai
// nilai yang sama sampai service di-restart.
func scLoadKCPTuning() scKCPTuning {
	var t scKCPTuning
	var ok bool
	raw := os.Getenv("SLOWDNS_KCP_INTERVAL")
	if t.interval, ok = scParseKCPInterval(raw); !ok {
		log.Printf("SLOWDNS_KCP_INTERVAL=%q tidak valid (%d..%d); memakai %d ms",
			raw, scKCPIntervalMin, scKCPIntervalMax, scKCPIntervalDefault)
	}
	raw = os.Getenv("SLOWDNS_KCP_ACK_NODELAY")
	if t.ackNoDelay, ok = scParseKCPAckNoDelay(raw); !ok {
		log.Printf("SLOWDNS_KCP_ACK_NODELAY=%q tidak valid (0/1); ACK langsung mati", raw)
	}
	log.Printf("KCP interval %d ms ack-nodelay %t window %d", t.interval, t.ackNoDelay, kcpWindow())
	return t
}
''')


patch_kcp_tuning(mod)

# sc-fast9: tahan banjir sesi palsu. Terbukti di sg4 (12-11-2026): query sampah
# dengan ClientID acak membuat 1.297 sesi KCP yang tidak pernah handshake dan
# tidak pernah ditutup (tiap sesi di-flush tiap 10 ms selamanya -> dnstt rata
# 115% satu core), map EDNS penuh sehingga klien asli turun ke MTU 173, dan tiap
# ClientID sampah mendapat antrean kirim QueueSize slot (~196 KB) selama 4 menit.
# (1) handshake Noise wajib selesai dalam batas waktu; (2) entri EDNS ClientID
# yang lama tidak bertanya dibuang saat map penuh; (3) antrean kirim besar baru
# dibuat saat server benar-benar menulis paket ke klien itu.
def patch_session_guard(mod):
    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('guard anchor count: ' + repr(old[:90]))
        src = src.replace(old, new)
    # (1) batas waktu handshake. Error timeout kcp-go bukan net.Error, jadi
    # timeout dikenali dari tenggat yang sudah lewat.
    replace('\t// Put a Noise channel on top of the KCP conn.\n'
            '\trw, err := noise.NewServer(conn, privkey)\n'
            '\tif err != nil {\n\t\treturn err\n\t}\n',
            '\t// Put a Noise channel on top of the KCP conn. SC: handshake wajib selesai\n'
            '\t// sebelum tenggat; sesi dari paket sampah tidak boleh hidup selamanya.\n'
            '\thandshakeDeadline := time.Now().Add(scHandshakeTimeout)\n'
            '\tconn.SetReadDeadline(handshakeDeadline)\n'
            '\trw, err := noise.NewServer(conn, privkey)\n'
            '\tif err != nil {\n\t\treturn scHandshakeError(err, handshakeDeadline)\n\t}\n'
            '\tconn.SetReadDeadline(time.Time{})\n')
    replace('\t\t\tif err != nil && !errors.Is(err, io.ErrClosedPipe) {\n'
            '\t\t\t\tlog.Printf("session %08x acceptStreams: %v", conn.GetConv(), err)\n',
            '\t\t\tif err != nil && !errors.Is(err, io.ErrClosedPipe) && !errors.Is(err, errSCHandshakeTimeout) {\n'
            '\t\t\t\tlog.Printf("session %08x acceptStreams: %v", conn.GetConv(), err)\n')
    replace('\tkcpTuning := scLoadKCPTuning()\n',
            '\tkcpTuning := scLoadKCPTuning()\n\tscLoadSessionGuard()\n')
    # (2) entri EDNS kedaluwarsa. Semua akses map tetap di bawah clientEdnsMu.
    replace('func clientEdnsRecord(cid turbotunnel.ClientID, size int, kinds ...uint16) {\n'
            '\tclientEdnsMu.Lock()\n',
            'func clientEdnsRecord(cid turbotunnel.ClientID, size int, kinds ...uint16) {\n'
            '\tclientEdnsMu.Lock()\n\tscEdnsSweepIfFull(cid)\n')
    replace('\t}\n\tclientEdnsMu.Unlock()\n}\n\nfunc clientEdnsSize(',
            '\t}\n\tscEdnsMarkSeen(cid)\n\tclientEdnsMu.Unlock()\n}\n\nfunc clientEdnsSize(')
    replace('\tdelete(clientEdns, cid)\n delete(clientKinds, cid)\n',
            '\tdelete(clientEdns, cid)\n delete(clientKinds, cid)\n\tdelete(clientSeen, cid)\n')
    # (3) sendLoop tidak lagi membuat antrean kirim untuk ClientID yang belum
    # pernah dikirimi paket. wake membangunkan penantian saat antrean dibuat.
    replace('\t\t\t\tunstash := ttConn.Unstash(rec.ClientID)\n'
            '\t\t\t\toutgoing := ttConn.OutgoingQueue(rec.ClientID)\n',
            '\t\t\t\tunstash, outgoing, wake := ttConn.PeekQueues(rec.ClientID)\n')
    replace('\t\t\t\t\t\tcase <-timer.C:\n\t\t\t\t\t\t\ttimerExpired = true\n'
            '\t\t\t\t\t\tcase nextRec = <-ch:\n\t\t\t\t\t\t}\n',
            '\t\t\t\t\t\tcase <-timer.C:\n\t\t\t\t\t\t\ttimerExpired = true\n'
            '\t\t\t\t\t\tcase nextRec = <-ch:\n'
            '\t\t\t\t\t\tcase <-wake:\n'
            '\t\t\t\t\t\t\t// Antrean kirim baru dibuat: ambil ulang, timer tetap jalan.\n'
            '\t\t\t\t\t\t\tcontinue\n'
            '\t\t\t\t\t\t}\n')
    # (4) buffer terima socket UDP DNS diminta sendiri, bukan rmem_default global.
    replace('\t\t\tfmt.Fprintf(os.Stderr, "opening UDP listener: %v\\n", err)\n'
            '\t\t\tos.Exit(1)\n\t\t}\n',
            '\t\t\tfmt.Fprintf(os.Stderr, "opening UDP listener: %v\\n", err)\n'
            '\t\t\tos.Exit(1)\n\t\t}\n'
            '\t\tscSetUDPReadBuffer(dnsConn)\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)

    rpath = os.path.join(mod, 'turbotunnel', 'remotemap.go')
    rsrc = io.open(rpath, encoding='utf-8').read()
    def rreplace(old, new):
        nonlocal rsrc
        if rsrc.count(old) != 1:
            raise RuntimeError('remotemap anchor count: ' + repr(old[:90]))
        rsrc = rsrc.replace(old, new)
    rreplace('\tSendQueue chan []byte\n\tStash     chan []byte\n}\n',
             '\tSendQueue chan []byte\n\tStash     chan []byte\n'
             '\t// Wake (SC) menerima satu tanda saat SendQueue dibuat.\n'
             '\tWake chan struct{}\n}\n')
    rreplace('\t\t\tSendQueue: make(chan []byte, QueueSize),\n\t\t\tStash:     make(chan []byte, 1),\n',
             '\t\t\tStash:     make(chan []byte, 1),\n\t\t\tWake:      make(chan struct{}, 1),\n')
    rreplace('\treturn m.inner.Lookup(addr, time.Now()).SendQueue\n',
             '\treturn m.inner.Lookup(addr, time.Now()).ensureSendQueue()\n')
    rreplace('\t\tclose(record.SendQueue)\n',
             '\t\tif record.SendQueue != nil {\n\t\t\tclose(record.SendQueue)\n\t\t}\n')
    io.open(rpath, 'w', encoding='utf-8', newline='\n').write(rsrc)

    io.open(os.path.join(mod, 'turbotunnel', 'sc_lazy.go'), 'w', encoding='utf-8', newline='\n').write(r'''package turbotunnel

import (
	"net"
	"time"
)

// Antrean kirim malas (SC sc-fast9). Record dibuat ringan oleh Lookup; antrean
// QueueSize slot baru dialokasikan saat ada paket untuk addr (SendQueue/WriteTo),
// supaya ClientID dari query sampah tidak memakan ~196 KB masing-masing.

// ensureSendQueue dipanggil dengan RemoteMap.lock terpegang.
func (record *remoteRecord) ensureSendQueue() chan []byte {
	if record.SendQueue == nil {
		record.SendQueue = make(chan []byte, QueueSize)
		select {
		case record.Wake <- struct{}{}:
		default:
		}
	}
	return record.SendQueue
}

// Peek mengembalikan stash, antrean kirim (nil kalau belum pernah ada paket
// untuk addr), dan kanal wake, tanpa membuat antrean kirim. LastSeen diperbarui
// seperti Lookup biasa.
func (m *RemoteMap) Peek(addr net.Addr) (<-chan []byte, <-chan []byte, <-chan struct{}) {
	m.lock.Lock()
	defer m.lock.Unlock()
	record := m.inner.Lookup(addr, time.Now())
	return record.Stash, record.SendQueue, record.Wake
}

// PeekQueues: lihat RemoteMap.Peek. OutgoingQueue tetap selalu membuat antrean.
func (c *QueuePacketConn) PeekQueues(addr net.Addr) (<-chan []byte, <-chan []byte, <-chan struct{}) {
	return c.remotes.Peek(addr)
}
''')

    io.open(os.path.join(mod, 'dnstt-server', 'sc_guard.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"errors"
	"log"
	"net"
	"os"
	"strconv"
	"strings"
	"sync/atomic"
	"time"

	"www.bamsoftware.com/git/dnstt.git/turbotunnel"
)

// Buffer terima socket UDP DNS (sc-fast9). Bawaan Linux ~208 KB meluap saat
// lonjakan query (id3: 3,8 juta paket dibuang dalam 3 jam). 2 MiB diminta dan
// kernel menggandakannya jadi 4 MiB selama net.core.rmem_max mengizinkan
// (installer menaikkannya ke >= 4 MiB). SLOWDNS_UDP_RCVBUF=0 = bawaan OS.
const (
	scUDPRcvbufDefault = 2 << 20
	scUDPRcvbufMin     = 64 << 10
	scUDPRcvbufMax     = 32 << 20
)

func scParseUDPRcvbuf(raw string) (int, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return scUDPRcvbufDefault, true
	}
	n, err := strconv.Atoi(raw)
	if err != nil || n < 0 || n > scUDPRcvbufMax || (n > 0 && n < scUDPRcvbufMin) {
		return scUDPRcvbufDefault, false
	}
	return n, true
}

func scSetUDPReadBuffer(c net.PacketConn) {
	raw := os.Getenv("SLOWDNS_UDP_RCVBUF")
	size, ok := scParseUDPRcvbuf(raw)
	if !ok {
		log.Printf("SLOWDNS_UDP_RCVBUF=%q tidak valid (0 atau %d..%d byte); memakai %d",
			raw, scUDPRcvbufMin, scUDPRcvbufMax, size)
	}
	if size == 0 {
		return
	}
	s, ok := c.(interface{ SetReadBuffer(int) error })
	if !ok {
		return
	}
	if err := s.SetReadBuffer(size); err != nil {
		log.Printf("UDP receive buffer %d byte gagal: %v", size, err)
		return
	}
	log.Printf("UDP receive buffer diminta %d byte (dibatasi net.core.rmem_max)", size)
}

// Penjaga banjir sesi palsu (sc-fast9).
const (
	scHandshakeTimeoutDefault = 30 * time.Second
	scHandshakeTimeoutMin     = 3 * time.Second
	scHandshakeTimeoutMax     = 300 * time.Second
	// Entri EDNS ClientID yang tidak bertanya selama ini boleh dibuang saat map
	// penuh. Klien hidup bertanya paling lambat tiap ~10 detik.
	scEdnsTTL = int64(idleTimeout / time.Second)
	// Sapuan map paling sering sekali per sekian detik.
	scEdnsSweepEvery = 10
)

var (
	// scHandshakeTimeout dihitung sejak sesi KCP dibuat. Klien asli mengirim
	// pesan handshake di paket pertamanya, jadi 30 detik sangat longgar.
	scHandshakeTimeout    = scHandshakeTimeoutDefault
	errSCHandshakeTimeout = errors.New("handshake Noise tidak selesai sebelum tenggat")
	scHandshakeTimeouts   uint64
	// clientSeen: waktu terakhir (detik Unix) tiap ClientID di clientEdns
	// bertanya. Dijaga clientEdnsMu, kuncinya selalu sama dengan clientEdns.
	clientSeen      = make(map[turbotunnel.ClientID]int64)
	scEdnsLastSweep int64
)

// scParseHandshakeTimeout menerima detik bulat 3..300; kosong = default.
func scParseHandshakeTimeout(raw string) (time.Duration, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return scHandshakeTimeoutDefault, true
	}
	n, err := strconv.Atoi(raw)
	d := time.Duration(n) * time.Second
	if err != nil || d < scHandshakeTimeoutMin || d > scHandshakeTimeoutMax {
		return scHandshakeTimeoutDefault, false
	}
	return d, true
}

// scLoadSessionGuard dipanggil sekali saat acceptSessions mulai.
func scLoadSessionGuard() {
	raw := os.Getenv("SLOWDNS_HANDSHAKE_TIMEOUT")
	d, ok := scParseHandshakeTimeout(raw)
	if !ok {
		log.Printf("SLOWDNS_HANDSHAKE_TIMEOUT=%q tidak valid (3..300 detik); memakai %d", raw, int(d/time.Second))
	}
	scHandshakeTimeout = d
	log.Printf("handshake timeout %d s", int(d/time.Second))
	go scHandshakeReport()
}

// scHandshakeError mengganti error handshake yang terjadi setelah tenggat
// dengan errSCHandshakeTimeout (tidak dilog per sesi, hanya dihitung).
func scHandshakeError(err error, deadline time.Time) error {
	if err != nil && !time.Now().Before(deadline) {
		atomic.AddUint64(&scHandshakeTimeouts, 1)
		return errSCHandshakeTimeout
	}
	return err
}

// scHandshakeReport menulis satu baris per menit selama ada sesi yang ditutup
// karena handshake tidak selesai, supaya banjir sesi palsu terlihat di journal.
func scHandshakeReport() {
	t := time.NewTicker(time.Minute)
	defer t.Stop()
	for range t.C {
		if n := atomic.SwapUint64(&scHandshakeTimeouts, 0); n > 0 {
			log.Printf("handshake timeout: %d sesi tanpa handshake ditutup dalam 1 menit terakhir", n)
		}
	}
}

// scEdnsSweepIfFull dipanggil dengan clientEdnsMu terkunci sebelum entri
// dicatat. Kalau map penuh dan cid belum ada, entri yang tidak bertanya selama
// scEdnsTTL dibuang (paling sering sekali per scEdnsSweepEvery detik).
func scEdnsSweepIfFull(cid turbotunnel.ClientID) {
	if _, ok := clientEdns[cid]; ok || len(clientEdns) < clientEdnsMax {
		return
	}
	now := time.Now().Unix()
	if now-scEdnsLastSweep < scEdnsSweepEvery {
		return
	}
	scEdnsLastSweep = now
	for k, seen := range clientSeen {
		if now-seen >= scEdnsTTL {
			delete(clientEdns, k)
			delete(clientKinds, k)
			delete(clientSeen, k)
		}
	}
}

// scEdnsMarkSeen dipanggil dengan clientEdnsMu terkunci setelah entri dicatat.
func scEdnsMarkSeen(cid turbotunnel.ClientID) {
	if _, ok := clientEdns[cid]; ok {
		clientSeen[cid] = time.Now().Unix()
	}
}
''')


patch_session_guard(mod)

# sc-fast10: kuota SSH lewat SlowDNS. Monitor sesi (sc-fast4) hanya menghitung
# byte klien untuk bukti aktivitas, dan stream langsung hilang saat putus.
# Sekarang byte download ikut dihitung, dan stream yang putus disimpan 30 menit
# (maks 4096) dengan penghitung akhirnya, supaya pemeriksa kuota tidak
# kehilangan trafik sejak sampel terakhir. Format monitor naik ke V2: baris
# stream hidup = format V1 + kolom down; baris "E|" = stream yang sudah putus.
def patch_session_bytes(mod):
    spath = os.path.join(mod, 'dnstt-server', 'sc_sessions.go')
    ssrc = io.open(spath, encoding='utf-8').read()
    def sreplace(old, new):
        nonlocal ssrc
        if ssrc.count(old) != 1:
            raise RuntimeError('sessions anchor count: ' + repr(old[:90]))
        ssrc = ssrc.replace(old, new)
    sreplace(r'''type scSession struct {
    up uint64
    port int
''', r'''type scSession struct {
    up uint64
    down uint64
    ended int64
    port int
''')
    sreplace(r'''func scUntrackStream(s *scSession) {
    if s == nil { return }
    scSessionsMu.Lock()
    if scSessions[s.port] == s { delete(scSessions, s.port) }
    scSessionsMu.Unlock()
}
''', r'''// Stream yang sudah putus disimpan sebentar beserta penghitung akhirnya.
const (
    scEndedKeepNanos = int64(30 * time.Minute)
    scEndedMax = 4096
)

var scEnded []*scSession

func scPruneEndedLocked(now int64) {
    drop := 0
    for drop < len(scEnded) && (now-scEnded[drop].ended > scEndedKeepNanos || len(scEnded)-drop > scEndedMax) {
        drop++
    }
    if drop > 0 {
        n := copy(scEnded, scEnded[drop:])
        for i := n; i < len(scEnded); i++ { scEnded[i] = nil }
        scEnded = scEnded[:n]
    }
}

func scUntrackStream(s *scSession) {
    if s == nil { return }
    now := time.Now().UnixNano()
    scSessionsMu.Lock()
    if scSessions[s.port] == s { delete(scSessions, s.port) }
    s.ended = now
    scEnded = append(scEnded, s)
    scPruneEndedLocked(now)
    scSessionsMu.Unlock()
}

// Byte dari Dropbear ke klien (download), untuk kuota.
type scDownWriter struct { io.Writer; session *scSession }
func (w scDownWriter) Write(p []byte) (int, error) {
    n, err := w.Writer.Write(p)
    if n > 0 { atomic.AddUint64(&w.session.down, uint64(n)) }
    return n, err
}

func scStreamWriter(stream io.Writer, s *scSession) io.Writer {
    if s == nil { return stream }
    return scDownWriter{stream, s}
}
''')
    sreplace(r'''    fmt.Fprintf(&b, "SC_SLOWDNS_SESSIONS_V1|%d|%d\n", os.Getpid(), scMonitorStarted)
    scSessionsMu.Lock()
    for _, s := range scSessions {
        fmt.Fprintf(&b, "%d|%s|%d|%d\n", s.port, s.clientID, atomic.LoadUint64(&s.up), s.started)
    }
    scSessionsMu.Unlock()
''', r'''    fmt.Fprintf(&b, "SC_SLOWDNS_SESSIONS_V2|%d|%d\n", os.Getpid(), scMonitorStarted)
    scSessionsMu.Lock()
    for _, s := range scSessions {
        fmt.Fprintf(&b, "%d|%s|%d|%d|%d\n", s.port, s.clientID, atomic.LoadUint64(&s.up), s.started, atomic.LoadUint64(&s.down))
    }
    scPruneEndedLocked(time.Now().UnixNano())
    for _, s := range scEnded {
        fmt.Fprintf(&b, "E|%d|%s|%d|%d|%d|%d\n", s.port, s.clientID, atomic.LoadUint64(&s.up), s.started, atomic.LoadUint64(&s.down), s.ended)
    }
    scSessionsMu.Unlock()
''')
    io.open(spath, 'w', encoding='utf-8', newline='\n').write(ssrc)

    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    old = '\t\t_, err := io.Copy(stream, upstreamTCPConn)\n'
    if src.count(old) != 1:
        raise RuntimeError('download anchor count: ' + str(src.count(old)))
    src = src.replace(old, '\t\t_, err := io.Copy(scStreamWriter(stream, tracked), upstreamTCPConn)\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)


patch_session_bytes(mod)

# sc-fast11: ukuran respons terbukti per klien. Lewat resolver publik (8.8.8.8,
# 1.1.1.1, 9.9.9.9) buffer EDNS di query adalah milik resolver, bukan milik app.
# App yang mengiklankan buffer kecil (512 / tanpa EDNS) ke resolver menerima
# TC=1 tanpa jawaban setiap kali respons lebih besar dari buffernya, sehingga
# sesi tidak pernah naik (terbukti di sg4 14-11-2026: buffer klien 512/1024/
# tanpa EDNS gagal lewat 8.8.8.8, 1.1.1.1, dan 9.9.9.9; 1100 ke atas jalan).
# Respons TXT/NULL kini dibatasi ke ukuran yang sudah terbukti sampai (mulai
# 512, MTU KCP 215). Ukuran lebih besar dicoba lewat respons probe yang membawa
# segmen PUSH KCP baru dan diisi padding sampai ukuran probe; terbukti saat
# klien menerima segmen itu (una melewatinya atau ACK sn+ts yang sama) tanpa
# transmisi ulang di respons lain. Terbukti = batas dan MTU sesi naik; gagal =
# pencarian biner ke bawah. Detail di sc_size.go.
def patch_response_size(mod):
    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('size anchor count %d: %r' % (src.count(old), old[:90]))
        src = src.replace(old, new)
    # recvLoop tahu klien mana yang sedang diuji tanpa kunci tambahan.
    replace('func clientEdnsRecord(cid turbotunnel.ClientID, size int, kinds ...uint16) {',
            'func clientEdnsRecord(cid turbotunnel.ClientID, size int, kinds ...uint16) bool {')
    replace('\tscEdnsMarkSeen(cid)\n\tclientEdnsMu.Unlock()\n}\n',
            '\tscEdnsMarkSeen(cid)\n\twatch := scSizeWatchLocked(cid)\n\tclientEdnsMu.Unlock()\n\treturn watch\n}\n')
    replace('\tdelete(clientSeen, cid)\n\tclientEdnsMu.Unlock()\n',
            '\tdelete(clientSeen, cid)\n\tdelete(clientSize, cid)\n\tclientEdnsMu.Unlock()\n')
    replace('\t\t\tclientEdnsRecord(clientID, size, query.Question[0].Type)\n',
            '\t\t\twatch := clientEdnsRecord(clientID, size, query.Question[0].Type)\n')
    replace('\t\t\t\t// Feed the incoming packet to KCP.\n\t\t\t\tttConn.QueueIncoming(p, clientID)\n',
            '\t\t\t\tif watch {\n\t\t\t\t\tscSizeCheckClient(clientID, p)\n\t\t\t\t}\n'
            '\t\t\t\t// Feed the incoming packet to KCP.\n\t\t\t\tttConn.QueueIncoming(p, clientID)\n')
    # MTU awal TXT/NULL = kapasitas respons 512 byte; naik lewat bukti.
    replace('\t\t\tif edns > 0 {\n'
            '\t\t\t\tif cand := computeMaxEncodedPayload(edns) - 2; cand > permtu {\n'
            '\t\t\t\t\tpermtu = cand\n'
            '\t\t\t\t}\n'
            '\t\t\t}\n',
            '\t\t\t// sc-fast11: EDNS di query bisa milik resolver, jadi MTU awal\n'
            '\t\t\t// TXT/NULL tetap kapasitas respons 512 byte. MTU naik setelah\n'
            '\t\t\t// klien terbukti menerima respons lebih besar (sc_size.go).\n')
    replace('\t\tif rc := conn.SetMtu(permtu); !rc {\n\t\t\tpanic(rc)\n\t\t}\n',
            '\t\tif rc := conn.SetMtu(permtu); !rc {\n\t\t\tpanic(rc)\n\t\t}\n\t\tscSizeAttach(conn, permtu)\n')
    replace('\tmtuCeil := computeMaxEncodedPayload(maxUDPPayload) - 2\n',
            '\tmtuCeil := computeMaxEncodedPayload(maxUDPPayload) - 2\n\tscMTUCeil = mtuCeil\n')
    # sendLoop: batas terbukti + satu perpanjangan probe per respons.
    replace('\t\tif rec.Resp.Rcode() == dns.RcodeNoError && len(rec.Resp.Question) == 1 {\n',
            '\t\tvar scPayload []byte\n'
            '\t\tscProbe := 0\n'
            '\t\tif rec.Resp.Rcode() == dns.RcodeNoError && len(rec.Resp.Question) == 1 {\n')
    replace('\t\t\tlimit := maxPayloadForResponse(rec.Resp, rec.Size)\n',
            '\t\t\tplan := scSizeCaps(rec)\n'
            '\t\t\tlimit := maxPayloadForResponse(rec.Resp, plan.base)\n'
            '\t\t\tprobeLimit, probeExtra, probing := 0, 0, false\n'
            '\t\t\tif plan.probe > plan.base {\n'
            '\t\t\t\tprobeLimit = maxPayloadForResponse(rec.Resp, plan.probe)\n'
            '\t\t\t\tprobeExtra = probeLimit - limit\n'
            '\t\t\t}\n')
    replace('\t\t\t\t} else if limit < 0 {\n',
            '\t\t\t\t} else if limit < 0 && !scSizeExtend(&limit, &probeExtra, &probing, p, plan.fresh) {\n')
    replace('            answers, encodeErr := dns.TunnelAnswers(rec.Resp.Question[0], responseTTL, payload.Bytes())\n',
            '            if !probing && probeLimit > 0 && scPayloadHasFreshPush(payload.Bytes(), plan.fresh) {\n'
            '                probing = true\n'
            '            }\n'
            '            if probing {\n'
            '                scSizePad(&payload, probeLimit)\n'
            '                scProbe = plan.probe\n'
            '            }\n'
            '            if probing || plan.track {\n'
            '                scPayload = payload.Bytes()\n'
            '            }\n'
            '            answers, encodeErr := dns.TunnelAnswers(rec.Resp.Question[0], responseTTL, payload.Bytes())\n')
    # Dicatat sebelum dikirim, supaya ACK klien tidak pernah mendahului catatan.
    replace('\t\t// Now we actually send the message as a UDP packet.\n',
            '\t\tif scPayload != nil {\n\t\t\tscSizeSent(rec.ClientID, scPayload, len(buf), scProbe)\n\t\t}\n'
            '\t\t// Now we actually send the message as a UDP packet.\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)

    gpath = os.path.join(mod, 'dnstt-server', 'sc_guard.go')
    gsrc = io.open(gpath, encoding='utf-8').read()
    old = '\t\t\tdelete(clientSeen, k)\n'
    if gsrc.count(old) != 1:
        raise RuntimeError('size sweep anchor count: ' + str(gsrc.count(old)))
    gsrc = gsrc.replace(old, old + '\t\t\tdelete(clientSize, k)\n')
    io.open(gpath, 'w', encoding='utf-8', newline='\n').write(gsrc)

    io.open(os.path.join(mod, 'dnstt-server', 'sc_size.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"bytes"
	"encoding/binary"
	"log"
	"time"

	"github.com/xtaci/kcp-go/v5"
	"www.bamsoftware.com/git/dnstt.git/dns"
	"www.bamsoftware.com/git/dnstt.git/turbotunnel"
)

// Ukuran respons terbukti per klien (sc-fast11).
//
// Lewat resolver publik, buffer EDNS di query adalah milik resolver (>= 1232),
// bukan milik app. App yang mengiklankan buffer lebih kecil menerima TC=1
// tanpa jawaban setiap kali respons lebih besar, jadi sesi macet. Respons
// TXT/NULL dibatasi ke ukuran yang sudah terbukti sampai ke klien (mulai 512,
// MTU KCP awal 215). Ukuran lebih besar dicoba lewat respons probe: respons
// pertama yang membawa segmen PUSH KCP baru (biasanya balasan handshake Noise),
// atau respons yang datanya melebihi batas terbukti, lalu diisi paket padding
// sampai tepat ukuran probe. Paket padding berisi nol: kcp-go klien
// membuangnya (kurang dari 24 byte, atau conv 0 tidak cocok).
//
// Probe dini itu penting untuk RAM: selama MTU masih 215, data unduhan besar
// dipecah menjadi segmen 191 byte yang masing-masing memegang buffer 1500 byte
// kcp-go, sehingga window 2048 segmen penuh (~3 MB per sesi, bukan ~1,7 MB).
// Dengan probe di balasan handshake, MTU sudah naik sebelum unduhan dimulai.
//
// Probe terbukti sampai kalau klien menerima salah satu segmennya: una klien
// melewati sn segmen itu, atau ACK dengan sn+ts transmisi yang sama. kcp-go
// hanya mengirim ACK satuan untuk segmen terakhir/di luar urutan, jadi una
// bukti utama. Karena itu hanya transmisi pertama (sn >= freshSn) yang dicatat
// sebagai bukti, dan catatan batal kalau sn yang sama dikirim ulang di respons
// lain. Selama sesi diuji, setiap respons dicatat supaya freshSn tepat.
//
// Terbukti = batas naik dan MTU KCP sesi dinaikkan (aman: segmen lama yang
// kecil tetap muat). Probe tanpa bukti dalam scSizeTimeout dihitung gagal
// (ukuran awal dicoba scSizeTopTries kali karena paket bisa hilang biasa).
// Ukuran berikutnya dicari secara biner di antara terbukti dan gagal terkecil,
// sampai selisihnya kurang dari scSizeMinStep. Setelah itu sesi tidak diuji
// dan tidak dicatat lagi.
const (
	scSizeFloor    = 512
	scSizeTimeout  = int64(2500 * time.Millisecond)
	scSizeWatchFor = int64(15 * time.Second)
	scSizeTopTries = 2
	scSizeMinStep  = 128
	scSizeRing     = 8
	scSizePerProbe = 4
	scKCPOverhead  = 24
	scKCPCmdPush   = 81
	scKCPCmdAck    = 82
)

type scSizeState struct {
	proven, ceil, top int    // terbukti, ukuran probe berikut, batas awal
	failedAt          int    // ukuran probe gagal terkecil (top+1 = belum ada)
	fails             int    // probe gagal beruntun di ukuran awal
	pendingSize       int    // ukuran probe yang buktinya ditunggu (0 = tidak ada)
	pendingAt         int64  // UnixNano probe dikirim
	watchUntil        int64  // paket klien dibaca sampai saat ini (0 = tidak)
	freshSn           uint32 // segmen PUSH dengan sn >= ini belum pernah dikirim
	sn, ts            [scSizeRing]uint32
	sizes             [scSizeRing]int // 0 = kosong / tidak berlaku lagi
	next              int
	mtu               int
	sess              *kcp.UDPSession
}

// scSizePlan: batas respons biasa, batas probe (0 = tanpa probe), apakah isi
// respons perlu dicatat (scSizeSent), dan sn pertama yang belum pernah dikirim.
type scSizePlan struct {
	base, probe int
	track       bool
	fresh       uint32
}

var (
	// Dijaga clientEdnsMu. Umur entri = umur sesi KCP: dibuat saat sesi
	// diterima, dibuang bersama clientEdns saat sesi berakhir atau disapu.
	clientSize = make(map[turbotunnel.ClientID]*scSizeState)
	// scMTUCeil diisi run() sebelum goroutine mulai.
	scMTUCeil int
	scZeros   [2048]byte
)

// scSizeAttach dipanggil acceptSessions setelah MTU awal sesi dipasang.
func scSizeAttach(conn *kcp.UDPSession, mtu int) {
	cid, ok := conn.RemoteAddr().(turbotunnel.ClientID)
	if !ok {
		return
	}
	st := &scSizeState{proven: scSizeFloor, ceil: maxUDPPayload, top: maxUDPPayload, failedAt: maxUDPPayload + 1, mtu: mtu, sess: conn}
	clientEdnsMu.Lock()
	clientSize[cid] = st
	clientEdnsMu.Unlock()
}

// scSizeWatchLocked (clientEdnsMu terkunci): true selama probe klien ini masih
// bisa dibuktikan, supaya hanya paket klien itu yang dibaca header KCP-nya.
func scSizeWatchLocked(cid turbotunnel.ClientID) bool {
	st := clientSize[cid]
	if st == nil || st.watchUntil == 0 {
		return false
	}
	if time.Now().UnixNano() < st.watchUntil {
		return true
	}
	st.watchUntil = 0
	return false
}

// scSizeCaps menyusun rencana ukuran untuk respons ini. Tipe selain TXT/NULL
// punya MTU sendiri dan tidak diubah.
func scSizeCaps(rec *record) scSizePlan {
	if t := rec.Resp.Question[0].Type; t != dns.RRTypeTXT && t != rrTypeNULL {
		return scSizePlan{base: rec.Size}
	}
	clientEdnsMu.Lock()
	defer clientEdnsMu.Unlock()
	st := clientSize[rec.ClientID]
	if st == nil {
		return scSizePlan{base: scMinInt(rec.Size, scSizeFloor)}
	}
	if st.pendingSize != 0 && time.Now().UnixNano()-st.pendingAt > scSizeTimeout {
		scSizeFailLocked(st)
	}
	plan := scSizePlan{
		base:  scMinInt(rec.Size, st.proven),
		track: st.ceil > st.proven || st.pendingSize != 0 || st.watchUntil != 0,
		fresh: st.freshSn,
	}
	if st.pendingSize == 0 && st.ceil > st.proven {
		if probe := scMinInt(rec.Size, st.ceil); probe > plan.base {
			plan.probe = probe
		}
	}
	return plan
}

// scSizeNextLocked memilih ukuran probe berikut (pencarian biner).
func scSizeNextLocked(st *scSizeState) {
	st.ceil = (st.proven + st.failedAt) / 2
	if st.ceil > st.top {
		st.ceil = st.top
	}
	if st.ceil-st.proven < scSizeMinStep {
		st.ceil = st.proven
	}
}

// scSizeFailLocked: probe tidak terbukti sampai sebelum tenggat.
func scSizeFailLocked(st *scSizeState) {
	failed := st.pendingSize
	st.pendingSize = 0
	st.fails++
	if failed >= st.top && st.fails < scSizeTopTries {
		return
	}
	st.fails = 0
	if failed < st.failedAt {
		st.failedAt = failed
	}
	scSizeNextLocked(st)
	if st.ceil == st.proven && st.sess != nil {
		log.Printf("session %08x respons dibatasi %d byte (respons %d byte tidak sampai ke klien)", st.sess.GetConv(), st.proven, st.failedAt)
	}
}

// scSizeExtend: paket p tidak muat di batas terbukti. Kalau probe diizinkan,
// p membawa data baru (segmen PUSH yang belum pernah dikirim), dan p muat di
// ruang probe, respons ini dijadikan probe dengan menaikkan batasnya sekali.
func scSizeExtend(limit, extra *int, probing *bool, p []byte, fresh uint32) bool {
	if *extra <= 0 || *limit+*extra < 0 || !scKCPHasFreshPush(p, fresh) {
		return false
	}
	*limit += *extra
	*extra = 0
	*probing = true
	return true
}

// scPayloadHasFreshPush: payload respons (paket berawalan panjang 2 byte)
// memuat segmen PUSH transmisi pertama.
func scPayloadHasFreshPush(payload []byte, fresh uint32) bool {
	for len(payload) >= 2 {
		n := int(binary.BigEndian.Uint16(payload))
		payload = payload[2:]
		if n > len(payload) {
			return false
		}
		if scKCPHasFreshPush(payload[:n], fresh) {
			return true
		}
		payload = payload[n:]
	}
	return false
}

// scKCPHasFreshPush memeriksa apakah paket KCP p memuat segmen PUSH dengan
// sn >= fresh (transmisi pertama).
func scKCPHasFreshPush(p []byte, fresh uint32) bool {
	for off := 0; off+scKCPOverhead <= len(p); {
		if p[off+4] == scKCPCmdPush && int32(binary.LittleEndian.Uint32(p[off+12:])-fresh) >= 0 {
			return true
		}
		n := binary.LittleEndian.Uint32(p[off+20:])
		if uint64(n) > uint64(len(p)-off-scKCPOverhead) {
			return false
		}
		off += scKCPOverhead + int(n)
	}
	return false
}

// scSizePad mengisi payload probe dengan satu paket nol sampai limit, supaya
// respons tepat seukuran probe dan buktinya berlaku untuk ukuran itu.
func scSizePad(payload *bytes.Buffer, limit int) {
	n := limit - payload.Len() - 2
	if n < 1 || n > len(scZeros) {
		return
	}
	var prefix [2]byte
	binary.BigEndian.PutUint16(prefix[:], uint16(n))
	payload.Write(prefix[:])
	payload.Write(scZeros[:n])
}

// scSizeSent dipanggil sebelum respons dikirim, selama sesi diuji atau saat
// respons ini probe (probe = ukuran probe, 0 = bukan probe). payload = paket
// berawalan panjang 2 byte dari sendLoop, size = ukuran wire. Setiap segmen
// PUSH membatalkan catatan probe lama untuk sn yang sama (transmisi ulang).
// Kalau respons ini probe, hanya segmen transmisi pertama yang dicatat: una
// klien yang melewati segmen kiriman ulang tidak membuktikan probe ini sampai.
func scSizeSent(cid turbotunnel.ClientID, payload []byte, size, probe int) {
	if probe > size {
		size = probe
	}
	clientEdnsMu.Lock()
	defer clientEdnsMu.Unlock()
	st := clientSize[cid]
	if st == nil {
		return
	}
	probing := probe > 0 && size > st.proven
	added := 0
	for len(payload) >= 2 {
		n := int(binary.BigEndian.Uint16(payload))
		payload = payload[2:]
		if n > len(payload) {
			break
		}
		p := payload[:n]
		payload = payload[n:]
		for off := 0; off+scKCPOverhead <= len(p); {
			l := binary.LittleEndian.Uint32(p[off+20:])
			if p[off+4] == scKCPCmdPush {
				ts := binary.LittleEndian.Uint32(p[off+8:])
				sn := binary.LittleEndian.Uint32(p[off+12:])
				for i := range st.sn {
					if st.sizes[i] != 0 && st.sn[i] == sn {
						st.sizes[i] = 0
					}
				}
				if int32(sn-st.freshSn) >= 0 {
					if probing && added < scSizePerProbe {
						st.sn[st.next], st.ts[st.next], st.sizes[st.next] = sn, ts, size
						st.next = (st.next + 1) % scSizeRing
						added++
					}
					st.freshSn = sn + 1
				}
			}
			if uint64(l) > uint64(len(p)-off-scKCPOverhead) {
				break
			}
			off += scKCPOverhead + int(l)
		}
	}
	if added > 0 {
		now := time.Now().UnixNano()
		st.pendingSize = size
		st.pendingAt = now
		st.watchUntil = now + scSizeWatchFor
	}
}

// scSizeCheckClient membaca header segmen KCP dari klien yang sedang diuji.
// Probe terbukti kalau una klien melewati sn segmennya atau ada ACK dengan
// sn+ts yang sama; batas dan MTU sesi lalu naik.
func scSizeCheckClient(cid turbotunnel.ClientID, p []byte) {
	if len(p) < scKCPOverhead {
		return
	}
	clientEdnsMu.Lock()
	st := clientSize[cid]
	if st == nil {
		clientEdnsMu.Unlock()
		return
	}
	best := 0
	for off := 0; off+scKCPOverhead <= len(p); {
		cmd := p[off+4]
		ts := binary.LittleEndian.Uint32(p[off+8:])
		sn := binary.LittleEndian.Uint32(p[off+12:])
		una := binary.LittleEndian.Uint32(p[off+16:])
		l := binary.LittleEndian.Uint32(p[off+20:])
		for i := range st.sn {
			if st.sizes[i] == 0 {
				continue
			}
			if int32(una-st.sn[i]) > 0 || (cmd == scKCPCmdAck && sn == st.sn[i] && ts == st.ts[i]) {
				if st.sizes[i] > best {
					best = st.sizes[i]
				}
				st.sizes[i] = 0
			}
		}
		if uint64(l) > uint64(len(p)-off-scKCPOverhead) {
			break
		}
		off += scKCPOverhead + int(l)
	}
	if best == 0 {
		clientEdnsMu.Unlock()
		return
	}
	if best >= st.pendingSize {
		st.pendingSize = 0
		st.fails = 0
	}
	if best <= st.proven {
		clientEdnsMu.Unlock()
		return
	}
	st.proven = best
	if st.failedAt <= st.proven {
		st.failedAt = st.top + 1
	}
	scSizeNextLocked(st)
	if st.pendingSize == 0 && st.ceil <= st.proven {
		st.watchUntil = 0
	}
	sess, cur, proven := st.sess, st.mtu, st.proven
	clientEdnsMu.Unlock()
	if sess == nil {
		return
	}
	m := computeMaxEncodedPayload(proven) - 2
	if m > scMTUCeil {
		m = scMTUCeil
	}
	if m <= cur {
		return
	}
	clientEdnsMu.Lock()
	if clientSize[cid] != st || m <= st.mtu {
		clientEdnsMu.Unlock()
		return
	}
	st.mtu = m
	clientEdnsMu.Unlock()
	sess.SetMtu(m)
	log.Printf("session %08x mtu %d (respons %d byte terbukti sampai)", sess.GetConv(), m, proven)
}

func scMinInt(a, b int) int {
	if a < b {
		return a
	}
	return b
}
''')


patch_response_size(mod)

# sc-fast12: SlowDNS untuk Xray lewat domain NS kedua. Satu proses dnstt dan
# satu kunci melayani dua domain: query untuk -xray-domain menandai ClientID
# sebagai jalur Xray, dan stream sesi itu diteruskan ke inbound WebSocket Xray
# lokal sesuai path di baris permintaan HTTP pertama (-xray-route). Jalur SSH
# tetap ke Dropbear seperti sebelumnya. ON/OFF tiap jalur dibaca dari file state
# helper (ROUTE_SSH/ROUTE_XRAY), dicek paling sering tiap 3 detik, tanpa restart:
# query jalur yang OFF dijawab NXDOMAIN tanpa membuat sesi KCP.
def patch_xray_route(mod):
    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('route anchor count %d: %r' % (src.count(old), old[:90]))
        src = src.replace(old, new)
    replace('\tflag.StringVar(&scOnlineSocket, "sc-online", "", "read SC session monitor Unix socket")\n',
            '\tflag.StringVar(&scOnlineSocket, "sc-online", "", "read SC session monitor Unix socket")\n'
            '\tscRouteFlags()\n')
    replace('\t\terr = run(privkey, domain, upstream, dnsConn)\n',
            '\t\tif err := scRouteSetup(domain); err != nil {\n'
            '\t\t\tfmt.Fprintf(os.Stderr, "%v\\n", err)\n'
            '\t\t\tos.Exit(1)\n'
            '\t\t}\n'
            '\t\terr = run(privkey, domain, upstream, dnsConn)\n')
    replace('\tprefix, ok := question.Name.TrimSuffix(domain)\n',
            '\tprefix, ok := scTrimTunnelDomain(question.Name, domain)\n')
    replace('\t\tresp, payload := responseFor(&query, domain)\n',
            '\t\tresp, payload := responseFor(&query, domain)\n'
            '\t\t// Jalur yang OFF: NXDOMAIN tanpa sesi KCP (hemat CPU).\n'
            '\t\troute := scQueryRoute(&query, domain)\n'
            '\t\tif route == scRouteRefused {\n'
            '\t\t\tif resp != nil && resp.Rcode() == dns.RcodeNoError {\n'
            '\t\t\t\tresp.Flags |= dns.RcodeNameError\n'
            '\t\t\t}\n'
            '\t\t\tpayload = nil\n'
            '\t\t}\n')
    replace('\t\t\twatch := clientEdnsRecord(clientID, size, query.Question[0].Type)\n',
            '\t\t\twatch := clientEdnsRecord(clientID, size, query.Question[0].Type, uint16(route))\n')
    replace('        if len(kinds) != 0 { clientKinds[cid] = kinds[0] }\n',
            '        if len(kinds) != 0 { clientKinds[cid] = kinds[0] }\n'
            '\t\tif len(kinds) > 1 && kinds[1] == scRouteXray {\n'
            '\t\t\tclientRoute[cid] = scRouteXray\n'
            '\t\t}\n')
    replace('\tdelete(clientSize, cid)\n\tclientEdnsMu.Unlock()\n',
            '\tdelete(clientSize, cid)\n\tdelete(clientRoute, cid)\n\tclientEdnsMu.Unlock()\n')
    replace('\t\t\terr := handleStream(stream, upstream, conn.GetConv(), clientID)\n',
            '\t\t\terr := scHandleStream(conn, stream, upstream, clientID)\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)

    gpath = os.path.join(mod, 'dnstt-server', 'sc_guard.go')
    gsrc = io.open(gpath, encoding='utf-8').read()
    old = '\t\t\tdelete(clientSize, k)\n'
    if gsrc.count(old) != 1:
        raise RuntimeError('route sweep anchor count: ' + str(gsrc.count(old)))
    gsrc = gsrc.replace(old, old + '\t\t\tdelete(clientRoute, k)\n')
    io.open(gpath, 'w', encoding='utf-8', newline='\n').write(gsrc)

    # Monitor sesi: stream Xray ikut dicatat sebagai baris "X|..." (hanya ada
    # kalau -xray-domain dipasang, jadi pembaca lama tidak pernah melihatnya).
    spath = os.path.join(mod, 'dnstt-server', 'sc_sessions.go')
    ssrc = io.open(spath, encoding='utf-8').read()
    old = '    scPruneEndedLocked(time.Now().UnixNano())\n    for _, s := range scEnded {\n'
    if ssrc.count(old) != 1:
        raise RuntimeError('route monitor anchor count: ' + str(ssrc.count(old)))
    ssrc = ssrc.replace(old,
        '    for _, s := range scXSessions {\n'
        '        fmt.Fprintf(&b, "X|%d|%s|%d|%d|%d\\n", s.port, s.clientID, atomic.LoadUint64(&s.up), s.started, atomic.LoadUint64(&s.down))\n'
        '    }\n' + old)
    io.open(spath, 'w', encoding='utf-8', newline='\n').write(ssrc)

    io.open(os.path.join(mod, 'dnstt-server', 'sc_route.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"bufio"
	"bytes"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/xtaci/kcp-go/v5"
	"github.com/xtaci/smux"
	"www.bamsoftware.com/git/dnstt.git/dns"
	"www.bamsoftware.com/git/dnstt.git/turbotunnel"
)

// Jalur SlowDNS kedua untuk Xray (sc-fast12).
//
// Satu proses dan satu kunci melayani dua domain NS. Query untuk -xray-domain
// menandai ClientID sebagai jalur Xray (tanda pertama yang menang); stream sesi
// itu dibaca baris permintaan HTTP-nya ("GET /vless HTTP/1.1"), lalu
// diteruskan apa adanya ke inbound WebSocket Xray lokal milik path itu
// (-xray-route). Tujuan wajib alamat loopback, jadi salah konfigurasi tidak
// membuka proxy ke luar. Koneksi masuk langsung ke port inbound, sehingga log
// akses Xray mencatat port sumber dnstt dan tracker xray-live bisa memetakan
// stream ke akun; kuota tetap dari statistik per akun Xray.
//
// The route switches are reloaded from -routes-file at most once every 3 seconds.
// Without ROUTE_HC, the HC endpoint follows ROUTE_SSH for older state files.
// The file is read again only when its size or modification time changes.
const (
	scRouteSSH     = 0
	scRouteXray    = 1
	scRouteRefused = -1

	scXrayHeadTimeout  = 20 * time.Second
	scXrayHeadMax      = 2048
	scRoutesCheckEvery = int64(3 * time.Second)
	scRoutesFileMax    = 64 << 10
)

var (
	scXrayDomainFlag string
	scXrayRouteFlag  string
	scRoutesFileFlag string

	scXrayDomain dns.Name
	scXrayRoutes map[string]string

	// Nilai nol = ON: jalur yang belum disetel (mis. test yang memanggil
	// recvLoop langsung) tidak pernah mati diam-diam.
	scRouteSSHOff  atomic.Bool
	scRouteXrayOff atomic.Bool
	scRouteHCOff   atomic.Bool

	// Hanya disentuh goroutine recvLoop (dan scRouteSetup sebelum goroutine mulai).
	scRoutesNextCheck atomic.Int64
	scRoutesReloadMu sync.Mutex
	scRoutesModTime   int64
	scRoutesSize      int64

	// Dijaga clientEdnsMu; hanya jalur Xray yang disimpan (tidak ada = SSH).
	clientRoute = make(map[turbotunnel.ClientID]uint16)

	errSCRouteDisabled = errors.New("jalur SlowDNS ini sedang OFF")

	// Stream jalur Xray untuk monitor sesi (baris "X|"), dijaga scSessionsMu.
	scXSessions = make(map[int]*scSession)
)

func scRouteFlags() {
	flag.StringVar(&scXrayDomainFlag, "xray-domain", "", "second tunnel domain whose sessions are forwarded to Xray")
	flag.StringVar(&scXrayRouteFlag, "xray-route", "", "Xray WebSocket routes PATH=HOST:PORT[,PATH=HOST:PORT...] (loopback only)")
	flag.StringVar(&scRoutesFileFlag, "routes-file", "", "file with ROUTE_SSH/ROUTE_XRAY/ROUTE_HC switches (0/1), re-read when it changes")
}

// scParseXrayRoutes: "/vmess=127.0.0.1:10001,/vless=127.0.0.1:10002".
func scParseXrayRoutes(raw string) (map[string]string, error) {
	routes := make(map[string]string)
	for _, item := range strings.Split(raw, ",") {
		item = strings.TrimSpace(item)
		if item == "" {
			continue
		}
		eq := strings.IndexByte(item, '=')
		if eq <= 0 {
			return nil, fmt.Errorf("xray-route %q: format PATH=HOST:PORT", item)
		}
		path, addr := item[:eq], item[eq+1:]
		if !strings.HasPrefix(path, "/") || len(path) > 128 || strings.ContainsAny(path, " ?#\t") {
			return nil, fmt.Errorf("xray-route %q: path tidak valid", item)
		}
		host, port, err := net.SplitHostPort(addr)
		if err != nil || port == "" || port == "0" {
			return nil, fmt.Errorf("xray-route %q: alamat tidak valid", item)
		}
		ip := net.ParseIP(host)
		if ip == nil || !ip.IsLoopback() {
			return nil, fmt.Errorf("xray-route %q: tujuan wajib alamat loopback", item)
		}
		routes[path] = addr
	}
	if len(routes) == 0 {
		return nil, errors.New("xray-route kosong")
	}
	return routes, nil
}

// scRouteSetup dipanggil sekali setelah flag dibaca, sebelum goroutine mulai.
func scRouteSetup(domain dns.Name) error {
	scRouteSSHOff.Store(false)
	scRouteXrayOff.Store(false)
	scRouteHCOff.Store(false)
	scXrayDomain = nil
	scXrayRoutes = nil
	if scXrayDomainFlag == "" {
		if scXrayRouteFlag != "" {
			return errors.New("-xray-route butuh -xray-domain")
		}
	} else {
		name, err := dns.ParseName(scXrayDomainFlag)
		if err != nil || len(name) == 0 {
			return fmt.Errorf("invalid xray domain %+q: %v", scXrayDomainFlag, err)
		}
		if scNameEqualFold(name, domain) {
			return errors.New("xray-domain tidak boleh sama dengan domain SSH")
		}
		routes, err := scParseXrayRoutes(scXrayRouteFlag)
		if err != nil {
			return err
		}
		scXrayDomain, scXrayRoutes = name, routes
		log.Printf("xray route: %s (%d path)", name, len(routes))
	}
	scRoutesNextCheck.Store(0)
	scRoutesMaybeReload(time.Now().UnixNano())
	return nil
}

// scLabelEqualFold: label sama, huruf ASCII tanpa membedakan besar-kecil.
// Tanpa alokasi (bytes.ToLower membuat salinan per label).
func scLabelEqualFold(a, b []byte) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		x, y := a[i], b[i]
		if 'A' <= x && x <= 'Z' {
			x += 'a' - 'A'
		}
		if 'A' <= y && y <= 'Z' {
			y += 'a' - 'A'
		}
		if x != y {
			return false
		}
	}
	return true
}

func scNameEqualFold(a, b dns.Name) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if !scLabelEqualFold(a[i], b[i]) {
			return false
		}
	}
	return true
}

func scNameHasSuffix(name, suffix dns.Name) bool {
	if len(suffix) == 0 || len(name) < len(suffix) {
		return false
	}
	off := len(name) - len(suffix)
	for i := range suffix {
		if !scLabelEqualFold(name[off+i], suffix[i]) {
			return false
		}
	}
	return true
}

// scXrayWins: name milik domain Xray (domain yang lebih spesifik menang kalau
// keduanya cocok, misalnya x.ns.contoh.com di bawah ns.contoh.com).
func scXrayWins(name, domain dns.Name) bool {
	if len(scXrayDomain) == 0 || !scNameHasSuffix(name, scXrayDomain) {
		return false
	}
	return len(scXrayDomain) > len(domain) || !scNameHasSuffix(name, domain)
}

// scTrimTunnelDomain menggantikan name.TrimSuffix(domain) di responseFor.
func scTrimTunnelDomain(name, domain dns.Name) (dns.Name, bool) {
	if scXrayWins(name, domain) {
		return name[:len(name)-len(scXrayDomain)], true
	}
	return name.TrimSuffix(domain)
}

// scQueryRoute: jalur query ini, atau scRouteRefused kalau jalurnya OFF.
// Dipanggil hanya dari recvLoop.
func scQueryRoute(query *dns.Message, domain dns.Name) int {
	scRoutesMaybeReload(0)
	route := scRouteSSH
	if len(query.Question) == 1 && scXrayWins(query.Question[0].Name, domain) {
		route = scRouteXray
	}
	if route == scRouteXray && scRouteXrayOff.Load() || route == scRouteSSH && scRouteSSHOff.Load() {
		return scRouteRefused
	}
	return route
}

// scRoutesMaybeReload membaca ulang -routes-file kalau berubah. now 0 = ambil
// jam sendiri (sekali per query; murah dibanding parsing DNS).
func scRoutesMaybeReload(now int64) {
	if scRoutesFileFlag == "" {
		return
	}
	if now == 0 {
		now = time.Now().UnixNano()
	}
	if now < scRoutesNextCheck.Load() || !scRoutesReloadMu.TryLock() {
		return
	}
	defer scRoutesReloadMu.Unlock()
	if now < scRoutesNextCheck.Load() {
		return
	}
	scRoutesNextCheck.Store(now + scRoutesCheckEvery)
	st, err := os.Stat(scRoutesFileFlag)
	if err != nil || !st.Mode().IsRegular() || st.Size() > scRoutesFileMax {
		return
	}
	if st.ModTime().UnixNano() == scRoutesModTime && st.Size() == scRoutesSize {
		return
	}
	data, err := os.ReadFile(scRoutesFileFlag)
	if err != nil {
		return
	}
	scRoutesModTime, scRoutesSize = st.ModTime().UnixNano(), st.Size()
	sshOn, xrayOn, hcOn := scParseRoutes(data)
	sshChanged := scRouteSSHOff.Swap(!sshOn) != !sshOn
	xrayChanged := scRouteXrayOff.Swap(!xrayOn) != !xrayOn
	hcChanged := scRouteHCOff.Swap(!hcOn) != !hcOn
	if sshChanged || xrayChanged || hcChanged {
		log.Printf("jalur SlowDNS: ssh %s, xray %s, http custom %s", scOnOff(sshOn), scOnOff(xrayOn), scOnOff(hcOn))
	}
}

func scParseRoutes(data []byte) (sshOn, xrayOn, hcOn bool) {
	sshOn, xrayOn = true, true
	var hasHC bool
	for _, line := range bytes.Split(data, []byte("\n")) {
		line = bytes.TrimSpace(line)
		switch {
		case bytes.Equal(line, []byte("ROUTE_SSH=0")):
			sshOn = false
		case bytes.Equal(line, []byte("ROUTE_XRAY=0")):
			xrayOn = false
		case bytes.Equal(line, []byte("ROUTE_HC=1")):
			hcOn, hasHC = true, true
		case bytes.Equal(line, []byte("ROUTE_HC=0")):
			hcOn, hasHC = false, true
		}
	}
	if !hasHC {
		hcOn = sshOn
	}
	return
}

func scOnOff(on bool) string {
	if on {
		return "ON"
	}
	return "OFF"
}

func scSessionRoute(conn *kcp.UDPSession) int {
	cid, ok := conn.RemoteAddr().(turbotunnel.ClientID)
	if !ok {
		return scRouteSSH
	}
	clientEdnsMu.Lock()
	route := clientRoute[cid]
	clientEdnsMu.Unlock()
	if route == scRouteXray {
		return scRouteXray
	}
	return scRouteSSH
}

// scHandleStream menggantikan handleStream di acceptStreams.
func scHandleStream(conn *kcp.UDPSession, stream *smux.Stream, upstream, clientID string) error {
	if scSessionRoute(conn) == scRouteXray {
		if scRouteXrayOff.Load() {
			return errSCRouteDisabled
		}
		return scHandleXrayStream(stream, conn.GetConv(), clientID)
	}
	if scRouteSSHOff.Load() {
		return errSCRouteDisabled
	}
	return handleStream(stream, upstream, conn.GetConv(), clientID)
}

// scXrayTarget: tujuan untuk baris permintaan "GET /path?query HTTP/1.1".
func scXrayTarget(line []byte) (string, bool) {
	if !bytes.HasPrefix(line, []byte("GET ")) {
		return "", false
	}
	rest := line[4:]
	sp := bytes.IndexByte(rest, ' ')
	if sp <= 0 || !bytes.HasPrefix(rest[sp+1:], []byte("HTTP/1.")) {
		return "", false
	}
	path := rest[:sp]
	if i := bytes.IndexAny(path, "?#"); i >= 0 {
		path = path[:i]
	}
	addr, ok := scXrayRoutes[string(path)]
	return addr, ok
}

func scTrackXrayStream(conn *net.TCPConn, clientID string) *scSession {
	if !scMonitorEnabled || len(clientID) != 16 {
		return nil
	}
	addr, ok := conn.LocalAddr().(*net.TCPAddr)
	if !ok {
		return nil
	}
	s := &scSession{port: addr.Port, clientID: clientID, started: time.Now().UnixNano()}
	scSessionsMu.Lock()
	scXSessions[s.port] = s
	scSessionsMu.Unlock()
	return s
}

func scUntrackXrayStream(s *scSession) {
	if s == nil {
		return
	}
	scSessionsMu.Lock()
	if scXSessions[s.port] == s {
		delete(scXSessions, s.port)
	}
	scSessionsMu.Unlock()
}

// scHandleXrayStream meneruskan stream WebSocket Xray ke inbound lokal milik
// path-nya. Baris pertama dibaca dengan tenggat; byte permintaan diteruskan
// utuh (Xray sendiri yang menjawab upgrade WebSocket).
func scHandleXrayStream(stream *smux.Stream, conv uint32, clientID string) error {
	stream.SetReadDeadline(time.Now().Add(scXrayHeadTimeout))
	br := bufio.NewReaderSize(stream, scXrayHeadMax)
	line, err := br.ReadSlice('\n')
	if err != nil {
		return fmt.Errorf("stream %08x:%d xray request: %v", conv, stream.ID(), err)
	}
	target, ok := scXrayTarget(line)
	if !ok {
		return fmt.Errorf("stream %08x:%d xray path tidak dikenal", conv, stream.ID())
	}
	head := append([]byte(nil), line...)
	stream.SetReadDeadline(time.Time{})

	dialer := net.Dialer{Timeout: upstreamDialTimeout}
	upstreamConn, err := dialer.Dial("tcp", target)
	if err != nil {
		return fmt.Errorf("stream %08x:%d connect xray: %v", conv, stream.ID(), err)
	}
	defer upstreamConn.Close()
	upstreamTCPConn := upstreamConn.(*net.TCPConn)
	tracked := scTrackXrayStream(upstreamTCPConn, clientID)
	defer scUntrackXrayStream(tracked)

	up := scSessionWriter(upstreamTCPConn, tracked)
	if _, err := up.Write(head); err != nil {
		return fmt.Errorf("stream %08x:%d write xray: %v", conv, stream.ID(), err)
	}
	var wg sync.WaitGroup
	wg.Add(2)
	go func() {
		defer wg.Done()
		_, err := io.Copy(scStreamWriter(stream, tracked), upstreamTCPConn)
		if err != nil && err != io.EOF && !errors.Is(err, io.ErrClosedPipe) {
			log.Printf("stream %08x:%d copy stream←xray: %v", conv, stream.ID(), err)
		}
		upstreamTCPConn.CloseRead()
		stream.Close()
	}()
	go func() {
		defer wg.Done()
		_, err := io.Copy(up, br)
		if err != nil && err != io.EOF && !errors.Is(err, io.ErrClosedPipe) {
			log.Printf("stream %08x:%d copy xray←stream: %v", conv, stream.ID(), err)
		}
		upstreamTCPConn.CloseWrite()
	}()
	wg.Wait()
	return nil
}
''')


patch_xray_route(mod)

# sc-fast13 (V.QPJ.136): hemat CPU per query tanpa mengubah format DNS yang
# dilihat klien. (1) -udp boleh beberapa alamat (pisah koma): bind langsung
# IP:53 + port listen cadangan dalam satu proses; tiap query membawa soket
# asalnya dan dijawab dari soket yang sama, tetap satu sendLoop. (2) sendLoop
# memakai satu timer untuk semua query (dulu time.NewTimer per query) dan paket
# kedua dst. diambil tanpa blok (dulu timer.Reset(0) per respons). Semantik
# sama: satu jawaban per query, paket pertama ditunggu sampai maxResponseDelay
# atau sampai query baru datang. (3) Batch recvmmsg/sendmmsg (Linux,
# SLOWDNS_UDP_BATCH, default mati); batch dikirim sebelum sendLoop menunggu,
# jadi jawaban tidak tertahan. (4) Query yang dibuang karena antrean jawaban
# penuh dihitung dan diringkas per menit; log per query dibatasi 5 baris per
# menit per jenis. (5) Satu alokasi untuk nama+payload query, panjang paket
# ditulis tanpa binary.Write.
def patch_cpu_saver(mod):
    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('cpu anchor count %d: %r' % (src.count(old), old[:90]))
        src = src.replace(old, new)
    # (1) record membawa soket asal query.
    replace('\tClientID turbotunnel.ClientID\n\tSize     int\n}\n',
            '\tClientID turbotunnel.ClientID\n\tSize     int\n'
            '\tConn     net.PacketConn // soket asal query (nil = soket utama sendLoop)\n}\n')
    # recvLoop: pembaca paket (batch opsional), log dibatasi.
    replace('\tvar buf [4096]byte\n\tfor {\n\t\tn, addr, err := dnsConn.ReadFrom(buf[:])\n'
            '\t\tif err != nil {\n\t\t\treturn err\n\t\t}\n\n'
            '\t\t// Got a UDP packet. Try to parse it as a DNS message.\n'
            '\t\tquery, err := dns.MessageFromWireFormat(buf[:n])\n'
            '\t\tif err != nil {\n\t\t\tlog.Printf("cannot parse DNS query: %v", err)\n',
            '\trd := scNewPacketReader(dnsConn)\n\tfor {\n\t\tpkt, addr, err := rd.read()\n'
            '\t\tif err != nil {\n\t\t\treturn err\n\t\t}\n\n'
            '\t\t// Got a UDP packet. Try to parse it as a DNS message.\n'
            '\t\tquery, err := dns.MessageFromWireFormat(pkt)\n'
            '\t\tif err != nil {\n\t\t\tscLogf("cannot parse DNS query: %v", err)\n')
    replace('\t\tn = copy(clientID[:], payload)\n', '\t\tn := copy(clientID[:], payload)\n')
    replace('\t\t\tcase ch <- &record{resp, addr, clientID, size}:\n\t\t\tdefault:\n\t\t\t}\n',
            '\t\t\tcase ch <- &record{resp, addr, clientID, size, dnsConn}:\n\t\t\tdefault:\n'
            '\t\t\t\t// Antrean jawaban penuh: query tidak dijawab (dihitung).\n'
            '\t\t\t\tscRecordDropped()\n\t\t\t}\n')
    for old in ('log.Printf("FORMERR: more than one OPT RR")',
                'log.Printf("BADVERS: EDNS version %d != 0", version)',
                'log.Printf("FORMERR: too few or too many questions (%d)", len(query.Question))',
                'log.Printf("NXDOMAIN: not authoritative for %s", question.Name)',
                'log.Printf("NOTIMPL: unrecognized OPCODE %d", query.Opcode())',
                'log.Printf("NXDOMAIN: base32 decoding: %v", err)',
                'log.Printf("NXDOMAIN: %d bytes are too short to contain a ClientID", n)',
                'log.Printf("resp WireFormat: %v", err)',
                'log.Printf("truncating response of %d bytes to max of %d", len(buf), maxUDPPayload)'):
        replace(old, 'scLogf(' + old[len('log.Printf('):])
    # (5) Nama query: satu alokasi untuk gabungan label dan hasil decode.
    replace('\tencoded := bytes.ToUpper(bytes.Join(prefix, nil))\n'
            '\tpayload := make([]byte, base32Encoding.DecodedLen(len(encoded)))\n',
            '\tencoded, payload := scJoinUpperDecodeBuf(prefix)\n')
    replace('\t\t\t\tbinary.Write(&payload, binary.BigEndian, uint16(len(p)))\n',
            '\t\t\t\tpayload.WriteByte(byte(len(p) >> 8))\n\t\t\t\tpayload.WriteByte(byte(len(p)))\n')
    if 'binary.' not in src:
        replace('\t"encoding/binary"\n', '')
    # (2)+(3) sendLoop.
    replace('\tvar nextRec *record\n\tfor {\n\t\trec := nextRec\n\t\tnextRec = nil\n\n'
            '\t\tif rec == nil {\n\t\t\tvar ok bool\n\t\t\trec, ok = <-ch\n\t\t\tif !ok {\n\t\t\t\tbreak\n\t\t\t}\n\t\t}\n',
            '\tvar nextRec *record\n'
            '\t// Satu timer untuk semua query, dibuat berhenti.\n'
            '\ttimer := time.NewTimer(time.Hour)\n'
            '\ttimer.Stop()\n'
            '\tw := scNewPacketWriter()\n'
            '\tfor {\n\t\trec := nextRec\n\t\tnextRec = nil\n\n'
            '\t\tif rec == nil {\n\t\t\tvar ok bool\n'
            '\t\t\tselect {\n'
            '\t\t\tcase rec, ok = <-ch:\n'
            '\t\t\tdefault:\n'
            '\t\t\t\t// Tidak ada query menunggu: kirim batch tertunda dulu.\n'
            '\t\t\t\tif err := w.flush(); err != nil {\n\t\t\t\t\treturn err\n\t\t\t\t}\n'
            '\t\t\t\trec, ok = <-ch\n'
            '\t\t\t}\n'
            '\t\t\tif !ok {\n\t\t\t\tbreak\n\t\t\t}\n\t\t}\n')
    replace('\t\t\ttimer := time.NewTimer(maxResponseDelay)\n\t\t\ttimerExpired := false\n\t\t\tfor {\n',
            '\t\t\t// waiting = timer sedang jalan untuk query ini.\n'
            '\t\t\twaiting, first := false, true\n\t\t\tfor {\n')
    replace('\t\t\t\t\tdefault:\n'
            '\t\t\t\t\t\tselect {\n'
            '\t\t\t\t\t\tcase p = <-unstash:\n'
            '\t\t\t\t\t\tcase p = <-outgoing:\n'
            '\t\t\t\t\t\tcase <-timer.C:\n'
            '\t\t\t\t\t\t\ttimerExpired = true\n'
            '\t\t\t\t\t\tcase nextRec = <-ch:\n',
            '\t\t\t\t\tdefault:\n'
            '\t\t\t\t\t\tif !first {\n'
            '\t\t\t\t\t\t\t// Paket kedua dst. harus sudah tersedia\n'
            '\t\t\t\t\t\t\t// (p kosong = respons ini selesai).\n'
            '\t\t\t\t\t\t\tbreak\n'
            '\t\t\t\t\t\t}\n'
            '\t\t\t\t\t\tif !waiting {\n'
            '\t\t\t\t\t\t\t// Akan menunggu: kirim batch tertunda dulu.\n'
            '\t\t\t\t\t\t\tif err := w.flush(); err != nil {\n'
            '\t\t\t\t\t\t\t\treturn err\n'
            '\t\t\t\t\t\t\t}\n'
            '\t\t\t\t\t\t\ttimer.Reset(maxResponseDelay)\n'
            '\t\t\t\t\t\t\twaiting = true\n'
            '\t\t\t\t\t\t}\n'
            '\t\t\t\t\t\tselect {\n'
            '\t\t\t\t\t\tcase p = <-unstash:\n'
            '\t\t\t\t\t\tcase p = <-outgoing:\n'
            '\t\t\t\t\t\tcase <-timer.C:\n'
            '\t\t\t\t\t\t\twaiting = false\n'
            '\t\t\t\t\t\tcase nextRec = <-ch:\n')
    replace('\t\t\t\t// We wait for the first packet in a bundle\n'
            '\t\t\t\t// only. The second and later packets must be\n'
            '\t\t\t\t// immediately available or they will be omitted\n'
            '\t\t\t\t// from this bundle.\n'
            '\t\t\t\tif !timerExpired && !timer.Stop() {\n'
            '\t\t\t\t\t<-timer.C\n'
            '\t\t\t\t}\n'
            '\t\t\t\ttimer.Reset(0)\n'
            '\t\t\t\ttimerExpired = false\n\n'
            '\t\t\t\tif len(p) == 0 {\n'
            '\t\t\t\t\t// timer expired or receive on ch, we\n'
            '\t\t\t\t\t// are done with this response.\n'
            '\t\t\t\t\tbreak\n'
            '\t\t\t\t}\n',
            '\t\t\t\t// We wait for the first packet in a bundle\n'
            '\t\t\t\t// only. The second and later packets must be\n'
            '\t\t\t\t// immediately available or they will be omitted\n'
            '\t\t\t\t// from this bundle.\n'
            '\t\t\t\tif len(p) == 0 {\n'
            '\t\t\t\t\t// timer expired or receive on ch, we\n'
            '\t\t\t\t\t// are done with this response.\n'
            '\t\t\t\t\tbreak\n'
            '\t\t\t\t}\n'
            '\t\t\t\tfirst = false\n')
    replace('\t\t\t\tpayload.Write(p)\n\t\t\t}\n\t\t\tif !timerExpired && !timer.Stop() {\n\t\t\t\t<-timer.C\n\t\t\t}\n',
            '\t\t\t\tpayload.Write(p)\n\t\t\t}\n'
            '\t\t\t// Timer yang belum diterima dihentikan (Go >= 1.23: nilai\n'
            '\t\t\t// basi tidak pernah terkirim; sebelumnya dikuras di sini).\n'
            '\t\t\tif waiting && !timer.Stop() {\n\t\t\t\tselect {\n\t\t\t\tcase <-timer.C:\n\t\t\t\tdefault:\n\t\t\t\t}\n\t\t\t}\n')
    replace('\t\t// Now we actually send the message as a UDP packet.\n'
            '\t\t_, err = dnsConn.WriteTo(buf, rec.Addr)\n'
            '\t\tif err != nil {\n'
            '\t\t\t// net.ErrClosed means we\'ll never be able to send on\n'
            '\t\t\t// dnsConn, so terminate the loop. Treat all other\n'
            '\t\t\t// errors as temporary and simply log them.\n'
            '\t\t\tif errors.Is(err, net.ErrClosed) {\n'
            '\t\t\t\treturn err\n'
            '\t\t\t}\n'
            '\t\t\tlog.Printf("WriteTo error: %v", err)\n'
            '\t\t\tcontinue\n'
            '\t\t}\n'
            '\t}\n'
            '\treturn nil\n}\n',
            '\t\t// Now we actually send the message as a UDP packet, from the\n'
            '\t\t// socket that received the query (sc-fast13). Without batch\n'
            '\t\t// this is a plain WriteTo; errors other than a closed socket\n'
            '\t\t// are logged (rate-limited) and the packet is skipped.\n'
            '\t\tconn := rec.Conn\n'
            '\t\tif conn == nil {\n'
            '\t\t\tconn = dnsConn\n'
            '\t\t}\n'
            '\t\tif err := w.send(conn, buf, rec.Addr); err != nil {\n'
            '\t\t\treturn err\n'
            '\t\t}\n'
            '\t}\n'
            '\treturn w.flush()\n}\n')
    # run(): soket tambahan (-udp beberapa alamat) dan laporan per menit.
    replace('func run(privkey []byte, domain dns.Name, upstream string, dnsConn net.PacketConn) error {\n'
            '\tdefer dnsConn.Close()\n',
            'func run(privkey []byte, domain dns.Name, upstream string, dnsConn net.PacketConn, extraConns ...net.PacketConn) error {\n'
            '\tdefer dnsConn.Close()\n'
            '\tfor _, c := range extraConns {\n'
            '\t\tdefer c.Close()\n'
            '\t}\n')
    replace('\tch := make(chan *record, 100)\n\tdefer close(ch)\n',
            '\tch := make(chan *record, 100)\n\tdefer close(ch)\n'
            '\tstopReport := make(chan struct{})\n'
            '\tdefer close(stopReport)\n'
            '\tgo scCPUReport(cap(ch), stopReport)\n')
    replace('\t\terr := recvLoop(domain, dnsConn, ttConn, ch)\n'
            '\t\tif err != nil {\n'
            '\t\t\tlog.Printf("recvLoop: %v", err)\n'
            '\t\t}\n'
            '\t}()\n',
            '\t\terr := recvLoop(domain, dnsConn, ttConn, ch)\n'
            '\t\tif err != nil {\n'
            '\t\t\tlog.Printf("recvLoop: %v", err)\n'
            '\t\t}\n'
            '\t}()\n'
            '\tfor _, c := range extraConns {\n'
            '\t\tc := c\n'
            '\t\tgo func() {\n'
            '\t\t\tdefer done()\n'
            '\t\t\terr := recvLoop(domain, c, ttConn, ch)\n'
            '\t\t\tif err != nil {\n'
            '\t\t\t\tlog.Printf("recvLoop %v: %v", c.LocalAddr(), err)\n'
            '\t\t\t}\n'
            '\t\t}()\n'
            '\t}\n')
    # main(): -udp daftar alamat.
    replace('\tflag.StringVar(&udpAddr, "udp", "", "UDP address to listen on (required)")\n',
            '\tflag.StringVar(&udpAddr, "udp", "", "UDP address(es) to listen on, comma-separated (required)")\n')
    replace('\t\tdnsConn, err := net.ListenPacket("udp", udpAddr)\n'
            '\t\tif err != nil {\n'
            '\t\t\tfmt.Fprintf(os.Stderr, "opening UDP listener: %v\\n", err)\n'
            '\t\t\tos.Exit(1)\n'
            '\t\t}\n'
            '\t\tscSetUDPReadBuffer(dnsConn)\n',
            '\t\tdnsConn, scExtraConns, err := scListenUDP(udpAddr)\n'
            '\t\tif err != nil {\n'
            '\t\t\tfmt.Fprintf(os.Stderr, "opening UDP listener: %v\\n", err)\n'
            '\t\t\tos.Exit(1)\n'
            '\t\t}\n')
    replace('\t\terr = run(privkey, domain, upstream, dnsConn)\n',
            '\t\terr = run(privkey, domain, upstream, dnsConn, scExtraConns...)\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)
    io.open(os.path.join(mod, 'dnstt-server', 'sc_cpu.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"errors"
	"fmt"
	"log"
	"net"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// Hemat CPU per query (sc-fast13, V.QPJ.136).
//
// - Log per query dibatasi: tiap format log paling banyak scLogBurst baris per
//   menit, sisanya hanya dihitung lalu diringkas sekali per menit. Banjir
//   query scanner ke UDP 53 dulu menulis satu baris journal per query.
// - Query yang dibuang karena antrean jawaban (record) penuh dihitung dan
//   diringkas tiap menit, sebagai dasar sebelum kapasitasnya diubah.
// - -udp menerima beberapa alamat (pisah koma): bind langsung IP:53 plus port
//   listen cadangan dalam satu proses, jadi sesi dan kunci tetap satu.
// - Batch recvmmsg/sendmmsg (Linux, SLOWDNS_UDP_BATCH=2..64, default mati).
const (
	scLogBurst       = 5
	scUDPBatchMax    = 64
	scUDPReadBufSize = 4096
)

var (
	scLogMu      sync.Mutex
	scLogCounts  = map[string]*scLogCount{}
	scRecordDrop uint64
)

type scLogCount struct {
	minute     int64
	shown      int
	suppressed uint64
}

// scLogf menggantikan log.Printf untuk log yang bisa muncul per query/paket.
func scLogf(format string, args ...interface{}) {
	minute := time.Now().Unix() / 60
	scLogMu.Lock()
	c := scLogCounts[format]
	if c == nil {
		c = &scLogCount{minute: minute}
		scLogCounts[format] = c
	}
	if c.minute != minute {
		c.minute = minute
		c.shown = 0
	}
	show := c.shown < scLogBurst
	if show {
		c.shown++
	} else {
		c.suppressed++
	}
	scLogMu.Unlock()
	if show {
		log.Printf(format, args...)
	}
}

func scRecordDropped() { atomic.AddUint64(&scRecordDrop, 1) }

// scCPUReport menulis ringkasan tiap menit: query yang dibuang karena antrean
// jawaban penuh, dan log per query yang tidak ditampilkan.
func scCPUReport(queueCap int, stop <-chan struct{}) {
	t := time.NewTicker(time.Minute)
	defer t.Stop()
	for {
		select {
		case <-stop:
			return
		case <-t.C:
		}
		scCPUReportOnce(queueCap)
	}
}

func scCPUReportOnce(queueCap int) {
	if n := atomic.SwapUint64(&scRecordDrop, 0); n > 0 {
		log.Printf("antrean jawaban penuh: %d query dibuang dalam 1 menit terakhir (kapasitas %d)", n, queueCap)
	}
	scLogMu.Lock()
	var lines []string
	for format, c := range scLogCounts {
		if c.suppressed > 0 {
			lines = append(lines, fmt.Sprintf("%d x %q", c.suppressed, format))
			c.suppressed = 0
		}
	}
	scLogMu.Unlock()
	if len(lines) > 0 {
		log.Printf("log per query diringkas (1 menit): %s", strings.Join(lines, ", "))
	}
}

// scJoinUpperDecodeBuf menggabung label nama (huruf besar ASCII) dan
// menyiapkan buffer hasil decode base32 dalam satu alokasi. Dulu tiga alokasi
// per query (bytes.Join, bytes.ToUpper, make). Label DNS tunnel ASCII; byte
// non-ASCII tetap gagal decode base32 seperti sebelumnya.
func scJoinUpperDecodeBuf(labels [][]byte) (encoded, payload []byte) {
	n := 0
	for _, l := range labels {
		n += len(l)
	}
	buf := make([]byte, n+base32Encoding.DecodedLen(n))
	encoded = buf[:0:n]
	for _, l := range labels {
		encoded = append(encoded, l...)
	}
	for i, c := range encoded {
		if 'a' <= c && c <= 'z' {
			encoded[i] = c - ('a' - 'A')
		}
	}
	return encoded, buf[n:]
}

// scListenUDP membuka satu soket per alamat di daftar (pisah koma). Dengan
// beberapa alamat, alamat yang gagal (mis. IP:53 sudah dipakai program lain)
// dilewati dan dilog; gagal semua = error. Soket pertama yang berhasil menjadi
// soket utama.
func scListenUDP(list string) (net.PacketConn, []net.PacketConn, error) {
	var addrs []string
	for _, a := range strings.Split(list, ",") {
		if a = strings.TrimSpace(a); a != "" {
			addrs = append(addrs, a)
		}
	}
	if len(addrs) == 0 {
		return nil, nil, errors.New("alamat -udp kosong")
	}
	var conns []net.PacketConn
	var firstErr error
	for _, a := range addrs {
		c, err := net.ListenPacket("udp", a)
		if err != nil {
			if firstErr == nil {
				firstErr = err
			}
			if len(addrs) > 1 {
				log.Printf("UDP listener %s gagal: %v; dilewati", a, err)
			}
			continue
		}
		scSetUDPReadBuffer(c)
		if len(addrs) > 1 {
			log.Printf("UDP listener %s", c.LocalAddr())
		}
		conns = append(conns, c)
	}
	if len(conns) == 0 {
		return nil, nil, firstErr
	}
	return conns[0], conns[1:], nil
}

// ── Batch UDP ─────────────────────────────────────────────────────────────

// scMsg satu paket di batch baca/tulis.
type scMsg struct {
	buf  []byte
	n    int
	addr net.Addr
}

// scBatchIO: implementasi Linux memakai recvmmsg/sendmmsg (x/net). readBatch
// mengisi ms[i].n dan ms[i].addr; writeBatch mengirim ms[i].buf[:ms[i].n] ke
// ms[i].addr dan mengembalikan jumlah yang terkirim.
type scBatchIO interface {
	readBatch(ms []scMsg) (int, error)
	writeBatch(ms []scMsg) (int, error)
}

// scNewBatchIO diganti test; default = implementasi platform (nil di luar Linux).
var scNewBatchIO = scPlatformBatchIO

// scUDPBatchSize: SLOWDNS_UDP_BATCH 2..64 = paket per syscall, selain itu 0
// (mati, satu paket per syscall seperti dnstt resmi).
func scUDPBatchSize() int {
	raw := strings.TrimSpace(os.Getenv("SLOWDNS_UDP_BATCH"))
	if raw == "" || raw == "0" {
		return 0
	}
	n, err := strconv.Atoi(raw)
	if err != nil || n < 2 || n > scUDPBatchMax {
		log.Printf("SLOWDNS_UDP_BATCH=%q tidak valid (0 atau 2..%d); batch mati", raw, scUDPBatchMax)
		return 0
	}
	return n
}

var (
	scBatchOnce sync.Once
	scBatchN    int
)

func scBatchSize() int {
	scBatchOnce.Do(func() {
		scBatchN = scUDPBatchSize()
		if scBatchN > 0 {
			log.Printf("batch UDP %d paket per syscall", scBatchN)
		}
	})
	return scBatchN
}

// scBatchUnsupported: kernel/seccomp menolak recvmmsg/sendmmsg -> kembali ke
// satu paket per syscall (pola yang sama dengan kcp-go).
func scBatchUnsupported(err error) bool {
	var se *os.SyscallError
	return errors.As(err, &se) && (se.Syscall == "recvmmsg" || se.Syscall == "sendmmsg")
}

// scPacketReader membaca query satu per satu dari soket; dengan batch, satu
// recvmmsg mengisi beberapa query sekaligus lalu dikeluarkan berurutan.
// Buffer dipakai ulang: pemanggil wajib selesai memakai paket sebelum read
// berikutnya (parser DNS menyalin label/RDATA, nextPacket menyalin payload).
type scPacketReader struct {
	conn  net.PacketConn
	buf   [scUDPReadBufSize]byte
	batch scBatchIO
	msgs  []scMsg
	n, i  int
}

func scNewPacketReader(conn net.PacketConn) *scPacketReader {
	r := &scPacketReader{conn: conn}
	if size := scBatchSize(); size > 0 {
		if b := scNewBatchIO(conn); b != nil {
			r.batch = b
			r.msgs = make([]scMsg, size)
			for i := range r.msgs {
				r.msgs[i].buf = make([]byte, scUDPReadBufSize)
			}
		}
	}
	return r
}

func (r *scPacketReader) read() ([]byte, net.Addr, error) {
	if r.batch != nil {
		if r.i < r.n {
			m := &r.msgs[r.i]
			r.i++
			return m.buf[:m.n], m.addr, nil
		}
		n, err := r.batch.readBatch(r.msgs)
		if err == nil && n > 0 {
			r.n, r.i = n, 1
			return r.msgs[0].buf[:r.msgs[0].n], r.msgs[0].addr, nil
		}
		if err != nil && !scBatchUnsupported(err) {
			return nil, nil, err
		}
		if err != nil {
			log.Printf("batch UDP baca tidak didukung (%v); kembali ke satu paket per syscall", err)
		}
		r.batch = nil
	}
	n, addr, err := r.conn.ReadFrom(r.buf[:])
	if err != nil {
		return nil, nil, err
	}
	return r.buf[:n], addr, nil
}

// scPacketWriter mengirim jawaban DNS. Tanpa batch: WriteTo langsung (perilaku
// lama). Dengan batch: jawaban ditahan sampai batch penuh atau sampai sendLoop
// akan menunggu (flush), jadi tidak ada jawaban yang tertahan selama sendLoop
// menganggur. Error kirim selain soket tertutup hanya dilog (dibatasi) dan
// paket itu dilewati, sama seperti WriteTo dulu.
type scPacketWriter struct {
	size    int
	conn    net.PacketConn // soket tujuan batch yang tertunda
	pending []scMsg
	batches map[net.PacketConn]scBatchIO
}

func scNewPacketWriter() *scPacketWriter {
	return &scPacketWriter{size: scBatchSize(), batches: map[net.PacketConn]scBatchIO{}}
}

func scWriteOne(conn net.PacketConn, buf []byte, addr net.Addr) error {
	if _, err := conn.WriteTo(buf, addr); err != nil {
		// net.ErrClosed means we'll never be able to send on dnsConn, so
		// terminate the loop. Treat all other errors as temporary.
		if errors.Is(err, net.ErrClosed) {
			return err
		}
		scLogf("WriteTo error: %v", err)
	}
	return nil
}

func (w *scPacketWriter) send(conn net.PacketConn, buf []byte, addr net.Addr) error {
	if w.size == 0 {
		return scWriteOne(conn, buf, addr)
	}
	if len(w.pending) > 0 && w.conn != conn {
		// Satu batch = satu soket.
		if err := w.flush(); err != nil {
			return err
		}
	}
	w.conn = conn
	w.pending = append(w.pending, scMsg{buf: buf, n: len(buf), addr: addr})
	if len(w.pending) >= w.size {
		return w.flush()
	}
	return nil
}

func (w *scPacketWriter) flush() error {
	if len(w.pending) == 0 {
		return nil
	}
	all := w.pending
	w.pending = w.pending[:0]
	conn := w.conn
	// Jawaban yang sudah dikirim tidak ditahan GC lewat backing array.
	defer func() {
		for i := range all {
			all[i] = scMsg{}
		}
	}()
	b, ok := w.batches[conn]
	if !ok {
		b = scNewBatchIO(conn)
		w.batches[conn] = b
	}
	msgs := all
	for len(msgs) > 0 {
		if b == nil {
			if err := scWriteOne(conn, msgs[0].buf[:msgs[0].n], msgs[0].addr); err != nil {
				return err
			}
			msgs = msgs[1:]
			continue
		}
		n, err := b.writeBatch(msgs)
		if n > 0 {
			msgs = msgs[n:]
		}
		if err == nil {
			if n == 0 {
				// Tidak ada kemajuan tanpa error: kirim satu per satu.
				b = nil
			}
			continue
		}
		if errors.Is(err, net.ErrClosed) {
			return err
		}
		if scBatchUnsupported(err) {
			log.Printf("batch UDP kirim tidak didukung (%v); kembali ke satu paket per syscall", err)
			w.batches[conn] = nil
			b = nil
			continue
		}
		// sendmmsg gagal di paket pertama sisa batch (paket sebelumnya sudah
		// terkirim): lewati paket itu, sama seperti WriteTo error dulu.
		scLogf("WriteTo error: %v", err)
		if len(msgs) > 0 {
			msgs = msgs[1:]
		}
	}
	return nil
}
''')
    io.open(os.path.join(mod, 'dnstt-server', 'sc_batch_linux.go'), 'w', encoding='utf-8', newline='\n').write(r'''//go:build linux

package main

import (
	"net"

	"golang.org/x/net/ipv4"
	"golang.org/x/net/ipv6"
)

// Batch recvmmsg/sendmmsg lewat x/net (sudah dipakai kcp-go untuk hal yang
// sama, jadi tanpa dependensi baru). Soket IPv4 memakai ipv4.PacketConn,
// soket dual-stack/IPv6 memakai ipv6.PacketConn, seperti kcp-go.
type scXConn interface {
	ReadBatch(ms []ipv4.Message, flags int) (int, error)
	WriteBatch(ms []ipv4.Message, flags int) (int, error)
}

type scLinuxBatch struct {
	x  scXConn
	rd []ipv4.Message
	wr []ipv4.Message
}

func scPlatformBatchIO(c net.PacketConn) scBatchIO {
	uc, ok := c.(*net.UDPConn)
	if !ok {
		return nil
	}
	addr, ok := uc.LocalAddr().(*net.UDPAddr)
	if !ok {
		return nil
	}
	var x scXConn
	if addr.IP.To4() != nil {
		x = ipv4.NewPacketConn(uc)
	} else {
		x = ipv6.NewPacketConn(uc)
	}
	return &scLinuxBatch{x: x}
}

func (b *scLinuxBatch) readBatch(ms []scMsg) (int, error) {
	if len(b.rd) != len(ms) {
		b.rd = make([]ipv4.Message, len(ms))
		for i := range b.rd {
			b.rd[i].Buffers = make([][]byte, 1)
		}
	}
	for i := range ms {
		b.rd[i].Buffers[0] = ms[i].buf
		b.rd[i].Addr = nil
		b.rd[i].N = 0
	}
	n, err := b.x.ReadBatch(b.rd, 0)
	for i := 0; i < n; i++ {
		ms[i].n = b.rd[i].N
		ms[i].addr = b.rd[i].Addr
	}
	return n, err
}

func (b *scLinuxBatch) writeBatch(ms []scMsg) (int, error) {
	if cap(b.wr) < len(ms) {
		b.wr = make([]ipv4.Message, len(ms))
	}
	wr := b.wr[:len(ms)]
	for i := range ms {
		if len(wr[i].Buffers) != 1 {
			wr[i].Buffers = make([][]byte, 1)
		}
		wr[i].Buffers[0] = ms[i].buf[:ms[i].n]
		wr[i].Addr = ms[i].addr
	}
	n, err := b.x.WriteBatch(wr, 0)
	for i := range wr {
		wr[i].Buffers[0] = nil
		wr[i].Addr = nil
	}
	return n, err
}
''')
    io.open(os.path.join(mod, 'dnstt-server', 'sc_batch_other.go'), 'w', encoding='utf-8', newline='\n').write(r'''//go:build !linux

package main

import "net"

// Di luar Linux tidak ada recvmmsg/sendmmsg: selalu satu paket per syscall.
func scPlatformBatchIO(net.PacketConn) scBatchIO { return nil }
''')


patch_cpu_saver(mod)


# sc-fast14 (V.QPJ.139): kapasitas antrean jawaban lewat -record-queue.
def patch_record_queue(mod):
    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('queue anchor count %d: %r' % (src.count(old), old[:90]))
        src = src.replace(old, new)
    replace('\tch := make(chan *record, 100)\n', '\tch := make(chan *record, scRecordQueueCap())\n')
    replace('\tscRouteFlags()\n\tflag.Parse()\n', '\tscRouteFlags()\n\tscQueueFlags()\n\tflag.Parse()\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)
    io.open(os.path.join(mod, 'dnstt-server', 'sc_queue.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"flag"
	"fmt"
	"log"
)

// Antrean jawaban (sc-fast14). recvLoop menaruh tiap query valid di kanal
// record, lalu sendLoop (satu goroutine) menjawabnya berurutan. Upstream
// memakai kapasitas tetap 100: query yang datang saat antrean penuh dibuang
// (dihitung sejak sc-fast13), resolver mengulang, dan klien kehilangan paket.
// Di id2 (2 vCPU, ~4.000 query/detik) itu 700-3.700 query per menit.
//
// Isi antrean hanya query (beberapa ratus byte per entri), jadi batasnya
// latensi, bukan RAM: saat sendLoop tertinggal, query di ujung antrean
// menunggu panjang antrean dibagi laju jawab. Installer mengisi -record-queue
// per tier VPS; tanpa flag = scRecordQueueDefault.
const (
	scRecordQueueDefault = 512
	scRecordQueueMin     = 100
	scRecordQueueMax     = 8192
)

var scRecordQueueFlag int

func scQueueFlags() {
	flag.IntVar(&scRecordQueueFlag, "record-queue", 0,
		fmt.Sprintf("capacity of the DNS answer queue (%d..%d, 0 = %d)",
			scRecordQueueMin, scRecordQueueMax, scRecordQueueDefault))
}

// scClampRecordQueue: 0/negatif = bawaan, di luar batas = dijepit ke batas.
func scClampRecordQueue(n int) int {
	switch {
	case n <= 0:
		return scRecordQueueDefault
	case n < scRecordQueueMin:
		return scRecordQueueMin
	case n > scRecordQueueMax:
		return scRecordQueueMax
	}
	return n
}

// scRecordQueueCap dipanggil sekali di run().
func scRecordQueueCap() int {
	n := scClampRecordQueue(scRecordQueueFlag)
	if scRecordQueueFlag > 0 && n != scRecordQueueFlag {
		log.Printf("-record-queue %d di luar %d..%d; memakai %d",
			scRecordQueueFlag, scRecordQueueMin, scRecordQueueMax, n)
	}
	log.Printf("antrean jawaban: kapasitas %d query", n)
	return n
}
''')


patch_record_queue(mod)


def patch_hc_relay(mod):
    path = os.path.join(mod, 'dnstt-server', 'main.go')
    src = io.open(path, encoding='utf-8').read()
    def replace(old, new):
        nonlocal src
        if src.count(old) != 1:
            raise RuntimeError('HC relay anchor count %d: %r' % (src.count(old), old[:90]))
        src = src.replace(old, new)

    replace('\tscRouteFlags()\n', '\tscRouteFlags()\n\tscHCFlags()\n')
    replace('\t\terr = run(privkey, domain, upstream, dnsConn, scExtraConns...)\n',
            '\t\tif err := scHCSetup(domain); err != nil {\n'
            '\t\t\tfmt.Fprintln(os.Stderr, err)\n'
            '\t\t\tos.Exit(1)\n'
            '\t\t}\n'
            '\t\terr = run(privkey, domain, upstream, dnsConn, scExtraConns...)\n')
    replace('\t\tresp, payload := responseFor(&query, domain)\n',
            '\t\tif scHC != nil && scHC.forward(&query, pkt, dnsConn, addr) {\n'
            '\t\t\tcontinue\n'
            '\t\t}\n'
            '\t\tresp, payload := responseFor(&query, domain)\n')
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)

    io.open(os.path.join(mod, 'dnstt-server', 'sc_hc.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"encoding/binary"
	"errors"
	"flag"
	"fmt"
	"net"
	"net/netip"
	"sync"
	"time"

	"www.bamsoftware.com/git/dnstt.git/dns"
)

const scHCPendingLimit = 4096

var (
	scHCDomainFlag   string
	scHCUpstreamFlag string
	scHC             *scHCRelay
)

type scHCRequest struct {
	id       uint16
	original uint16
	question dns.Question
	socket   net.PacketConn
	peer     net.Addr
	expires  time.Time
}

type scHCRelay struct {
	domain   dns.Name
	upstream *net.UDPConn
	mu       sync.Mutex
	nextID   uint16
	pending  [scHCPendingLimit]scHCRequest
}

func scHCFlags() {
	flag.StringVar(&scHCDomainFlag, "hc-domain", "", "delegate this DNS suffix to an HTTP Custom SlowDNS server")
	flag.StringVar(&scHCUpstreamFlag, "hc-upstream", "", "HTTP Custom SlowDNS UDP listener (loopback IP and port)")
}

func scHCSetup(primary dns.Name) error {
	if scHCDomainFlag == "" && scHCUpstreamFlag == "" {
		return nil
	}
	domain, err := dns.ParseName(scHCDomainFlag)
	if err != nil || len(domain) == 0 || scHCOverlaps(domain, primary) || scHCOverlaps(domain, scXrayDomain) {
		return errors.New("HC domain must be valid and separate from the SSH and Xray domains")
	}
	endpoint, err := netip.ParseAddrPort(scHCUpstreamFlag)
	if err != nil || !endpoint.Addr().IsLoopback() || endpoint.Port() < 1024 {
		return errors.New("HC upstream must be an unprivileged UDP port on a loopback IP")
	}
	conn, err := net.DialUDP("udp", nil, net.UDPAddrFromAddrPort(endpoint))
	if err != nil {
		return fmt.Errorf("open HC relay: %w", err)
	}
	scHC = &scHCRelay{domain: domain, upstream: conn}
	go scHC.readReplies()
	return nil
}

func scHCOverlaps(a, b dns.Name) bool {
	if len(b) == 0 {
		return false
	}
	_, below := a.TrimSuffix(b)
	_, above := b.TrimSuffix(a)
	return below || above
}

func (r *scHCRelay) forward(query *dns.Message, wire []byte, socket net.PacketConn, peer net.Addr) bool {
	if len(query.Question) != 1 {
		return false
	}
	question := query.Question[0]
	if _, match := question.Name.TrimSuffix(r.domain); !match {
		return false
	}
	// The manager combines the HC and global SSH settings in ROUTE_HC.
	scRoutesMaybeReload(0)
	if scRouteHCOff.Load() || query.Flags&0x8000 != 0 || query.Opcode() != 0 || question.Class != 1 {
		return true
	}

	request := scHCRequest{
		original: binary.BigEndian.Uint16(wire),
		question: question,
		socket: socket,
		peer: peer,
		expires: time.Now().Add(4 * time.Second),
	}
	r.mu.Lock()
	request.id = r.nextID
	r.nextID++
	// Overwrite the oldest slot under load. Outstanding queries use bounded memory.
	r.pending[request.id%scHCPendingLimit] = request
	r.mu.Unlock()
	binary.BigEndian.PutUint16(wire, request.id)
	_, _ = r.upstream.Write(wire)
	return true
}

func (r *scHCRelay) readReplies() {
	defer r.upstream.Close()
	var wire [65535]byte
	for {
		n, err := r.upstream.Read(wire[:])
		if errors.Is(err, net.ErrClosed) {
			return
		}
		if err != nil || n < 12 {
			continue
		}
		reply, err := dns.MessageFromWireFormat(wire[:n])
		if err != nil || reply.Flags&0x8000 == 0 || len(reply.Question) != 1 {
			continue
		}
		id := binary.BigEndian.Uint16(wire[:n])
		question := reply.Question[0]
		r.mu.Lock()
		slot := &r.pending[id%scHCPendingLimit]
		request := *slot
		valid := request.peer != nil && request.id == id &&
			time.Now().Before(request.expires) && question.Type == request.question.Type &&
			question.Class == request.question.Class && scNameEqualFold(question.Name, request.question.Name)
		if valid {
			*slot = scHCRequest{}
		}
		r.mu.Unlock()
		if valid && !scRouteHCOff.Load() {
			binary.BigEndian.PutUint16(wire[:n], request.original)
			_, _ = request.socket.WriteTo(wire[:n], request.peer)
		}
	}
}
''')


patch_hc_relay(mod)


# sc-fast17..19 (V.QPJ.150-152): resolver operator (terukur XL, 29-11-2026) mengirim
# query yang sama ke server berkali-kali; salinan dijawab dengan byte yang sama
# (SLOWDNS_DUPQ). Sesi AAAA menaikkan MTU KCP setelah respons besar terbukti
# sampai, dengan window kirim diperkecil proporsional (SLOWDNS_AAAA_GROW).
# sc-fast19: record SVCB/HTTPS (format HTTP Custom: key65280) ikut MTU adaptif.
# Keduanya default nyala, env-only (0 = perilaku sc-fast16).
def _sc17_patch(path, pairs):
    src = io.open(path, encoding='utf-8').read()
    for old, new in pairs:
        if src.count(old) != 1:
            raise RuntimeError('sc-fast17 anchor count %d in %s: %r' % (src.count(old), path, old[:90]))
        src = src.replace(old, new)
    io.open(path, 'w', encoding='utf-8', newline='\n').write(src)


def patch_dup_query(mod):
    srv = os.path.join(mod, 'dnstt-server')
    _sc17_patch(os.path.join(srv, 'main.go'), [
        ('\tConn     net.PacketConn // soket asal query (nil = soket utama sendLoop)\n}\n',
         '\tConn     net.PacketConn // soket asal query (nil = soket utama sendLoop)\n'
         '\tDup      uint64         // kunci salinan query (sc-fast17), 0 = tidak dilacak\n}\n'),
        ('\t\tvar clientID turbotunnel.ClientID\n'
         '\t\tn := copy(clientID[:], payload)\n'
         '\t\tpayload = payload[n:]\n'
         '\t\tif n == len(clientID) {\n',
         '\t\tvar clientID turbotunnel.ClientID\n'
         '\t\tn := copy(clientID[:], payload)\n'
         '\t\tpayload = payload[n:]\n'
         '\t\tvar dupKey uint64\n'
         '\t\tif n == len(clientID) && resp != nil && resp.Rcode() == dns.RcodeNoError {\n'
         '\t\t\t// Salinan query dari resolver dijawab dengan byte yang sama (sc_dupq.go).\n'
         '\t\t\tvar handled bool\n'
         '\t\t\tif dupKey, handled = scDupCheck(pkt, &query, dnsConn, addr, size); handled {\n'
         '\t\t\t\tcontinue\n'
         '\t\t\t}\n'
         '\t\t}\n'
         '\t\tif n == len(clientID) {\n'),
        ('\t\t\tcase ch <- &record{resp, addr, clientID, size, dnsConn}:\n'
         '\t\t\tdefault:\n'
         '\t\t\t\t// Antrean jawaban penuh: query tidak dijawab (dihitung).\n'
         '\t\t\t\tscRecordDropped()\n',
         '\t\t\tcase ch <- &record{resp, addr, clientID, size, dnsConn, dupKey}:\n'
         '\t\t\tdefault:\n'
         '\t\t\t\t// Antrean jawaban penuh: query tidak dijawab (dihitung).\n'
         '\t\t\t\tscRecordDropped()\n'
         '\t\t\t\tscDupForget(dupKey)\n'),
        ('\t\tif scPayload != nil {\n'
         '\t\t\tscSizeSent(rec.ClientID, scPayload, len(buf), scProbe)\n'
         '\t\t}\n',
         '\t\tif scPayload != nil {\n'
         '\t\t\tscSizeSent(rec.ClientID, scPayload, len(buf), scProbe)\n'
         '\t\t}\n'
         '\t\t// Simpan jawaban ini untuk salinan query yang sama, lalu jawab\n'
         '\t\t// salinan yang sudah menunggu (sc_dupq.go).\n'
         '\t\tscDupAnswered(rec.Dup, buf)\n'),
        ('\tgo scCPUReport(cap(ch), stopReport)\n',
         '\tscDupLoad()\n'
         '\tgo scCPUReport(cap(ch), stopReport)\n'),
    ])

    _sc17_patch(os.path.join(srv, 'sc_cpu.go'), [
        ('func scCPUReportOnce(queueCap int) {\n',
         'func scCPUReportOnce(queueCap int) {\n'
         '\tscDupReport()\n'),
    ])

    io.open(os.path.join(srv, 'sc_dupq.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"bytes"
	"encoding/binary"
	"hash/maphash"
	"log"
	"net"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"www.bamsoftware.com/git/dnstt.git/dns"
)

// Salinan query dari resolver (sc-fast17, SLOWDNS_DUPQ, default nyala).
//
// Resolver operator mengirim query yang sama ke server lebih dari sekali.
// Terukur lewat DNS XL (29-11-2026, AAAA, 20 detik download): 13.516 qname
// unik datang sebagai 24.910 query. Sebagian salinan tiba hampir bersamaan
// (0-20 ms), sisanya retry tiap ±100 ms dengan ID dan port sumber baru selama
// jawaban belum sampai (loss jalur VPS<->resolver ±10%). Server lama
// menganggap tiap salinan poll baru dan mengisinya dengan paket KCP berbeda,
// padahal resolver hanya meneruskan satu jawaban ke klien. Paket di jawaban
// yang dibuang resolver hilang dan dikirim ulang KCP (65% segmen PUSH adalah
// retransmisi, unduhan 0,7 Mbps).
//
// Salinan dikenali dari qname (tanpa beda huruf) + qtype + ada/tidaknya OPT,
// selama scDupTTL. Query tunnel selalu unik (ClientID + padding acak), jadi
// qname sama berarti salinan. Kalau jawaban asli sudah dibuat, salinan
// langsung menerima byte jawaban yang sama, dengan ID dan ejaan huruf qname
// dari salinan itu (0x20). Kalau jawaban asli belum dibuat, salinan
// menunggu dan dikirimi byte yang sama begitu jawaban asli selesai. Payload
// upstream salinan tidak dimasukkan ke KCP lagi. Salinan yang buffer EDNS-nya
// lebih kecil dari jawaban tersimpan diproses seperti query baru.
//
// Memori dibatasi: paling banyak scDupMaxEntries entri (jawaban <= 1232 byte)
// dan scDupMaxWaiters penunggu per entri. Entri tertua dibuang lebih dulu.
const (
	scDupTTL        = int64(2500 * time.Millisecond)
	scDupMaxEntries = 8192
	scDupMaxWaiters = 4
	scDupMaxName    = 255
)

type scDupWaiter struct {
	conn net.PacketConn
	addr net.Addr
	id   uint16
	name []byte // qname wire salinan (ejaan huruf asli)
	size int
}

type scDupEntry struct {
	key     []byte // qname wire huruf kecil + qtype + flag OPT
	at      int64
	wire    []byte // nil = jawaban asli belum dibuat
	waiters []scDupWaiter
}

type scDupRing struct {
	key uint64
	at  int64
}

type scDupTable struct {
	mu       sync.Mutex
	seed     maphash.Seed
	m        map[uint64]*scDupEntry
	ring     []scDupRing
	head     int
	count    int
	replayed atomic.Uint64
	attached atomic.Uint64
	dropped  atomic.Uint64
}

var scDup *scDupTable

// scParseDupq: kosong/1/true/yes/on menyalakan; 0/false/no/off mematikan.
func scParseDupq(raw string) (bool, bool) {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "", "1", "true", "yes", "on":
		return true, true
	case "0", "false", "no", "off":
		return false, true
	}
	return true, false
}

// scDupLoad dipanggil sekali dari run() sebelum recvLoop/sendLoop mulai.
func scDupLoad() {
	raw := os.Getenv("SLOWDNS_DUPQ")
	on, ok := scParseDupq(raw)
	if !ok {
		log.Printf("SLOWDNS_DUPQ=%q tidak valid (0/1); salinan query tetap dijawab sama", raw)
	}
	log.Printf("salinan query dijawab sama: %t", on)
	if on {
		scDup = newSCDupTable(scDupMaxEntries)
	}
}

func newSCDupTable(max int) *scDupTable {
	return &scDupTable{
		seed: maphash.MakeSeed(),
		m:    make(map[uint64]*scDupEntry),
		ring: make([]scDupRing, max),
	}
}

// scDupReport dipanggil scCPUReportOnce tiap menit.
func scDupReport() {
	t := scDup
	if t == nil {
		return
	}
	r, a, d := t.replayed.Swap(0), t.attached.Swap(0), t.dropped.Swap(0)
	if r+a+d > 0 {
		log.Printf("salinan query 1 menit: %d dijawab ulang, %d menunggu jawaban asli, %d dibuang", r, a, d)
	}
}

// scDupName mengembalikan akhir qname di query mentah (offset sesudah label
// root), atau -1 kalau nama memakai kompresi/tidak utuh.
func scDupName(pkt []byte) int {
	off := 12
	for off < len(pkt) {
		l := int(pkt[off])
		if l == 0 {
			return off + 1
		}
		if l&0xc0 != 0 || off+1+l > len(pkt) || off+1+l-12 > scDupMaxName {
			return -1
		}
		off += 1 + l
	}
	return -1
}

func scDupHasOPT(query *dns.Message) bool {
	for _, rr := range query.Additional {
		if rr.Type == dns.RRTypeOPT {
			return true
		}
	}
	return false
}

// scDupPatch menyalin ID dan ejaan huruf qname salinan ke jawaban.
func scDupPatch(wire []byte, id uint16, name []byte) []byte {
	out := append([]byte(nil), wire...)
	binary.BigEndian.PutUint16(out, id)
	if 12+len(name) <= len(out) {
		copy(out[12:], name)
	}
	return out
}

// scDupCheck dipanggil recvLoop untuk query tunnel NOERROR dengan ClientID
// utuh. handled=true: query ini salinan dan sudah dijawab/menunggu, lewati.
// key != 0: query pertama; teruskan ke sendLoop di record.Dup.
func scDupCheck(pkt []byte, query *dns.Message, conn net.PacketConn, addr net.Addr, size int) (uint64, bool) {
	t := scDup
	if t == nil || len(pkt) < 12 {
		return 0, false
	}
	end := scDupName(pkt)
	if end < 0 || end+4 > len(pkt) {
		return 0, false
	}
	var buf [scDupMaxName + 4]byte
	n := end - 12
	for i, c := range pkt[12:end] {
		if 'A' <= c && c <= 'Z' {
			c += 'a' - 'A'
		}
		buf[i] = c
	}
	buf[n], buf[n+1] = pkt[end], pkt[end+1]
	buf[n+2] = 0
	if scDupHasOPT(query) {
		buf[n+2] = 1
	}
	k := buf[:n+3]
	key := maphash.Bytes(t.seed, k) | 1
	id := binary.BigEndian.Uint16(pkt)
	now := time.Now().UnixNano()

	t.mu.Lock()
	e := t.m[key]
	if e != nil && now-e.at <= scDupTTL && bytes.Equal(e.key, k) {
		if e.wire != nil {
			if len(e.wire) > size {
				// Buffer salinan lebih kecil: proses sebagai query baru.
				t.mu.Unlock()
				return 0, false
			}
			out := scDupPatch(e.wire, id, pkt[12:end])
			t.mu.Unlock()
			t.replayed.Add(1)
			_ = scWriteOne(conn, out, addr)
			return 0, true
		}
		if len(e.waiters) < scDupMaxWaiters {
			e.waiters = append(e.waiters, scDupWaiter{conn, addr, id, append([]byte(nil), pkt[12:end]...), size})
			t.mu.Unlock()
			t.attached.Add(1)
			return 0, true
		}
		t.mu.Unlock()
		t.dropped.Add(1)
		return 0, true
	}
	t.insertLocked(key, &scDupEntry{key: append([]byte(nil), k...), at: now}, now)
	t.mu.Unlock()
	return key, false
}

// insertLocked (t.mu terkunci) membuang entri kedaluwarsa/tertua lalu
// menyimpan e. Entri lama dengan kunci sama ditimpa.
func (t *scDupTable) insertLocked(key uint64, e *scDupEntry, now int64) {
	for t.count > 0 {
		old := t.ring[t.head]
		if t.count < len(t.ring) && now-old.at <= scDupTTL {
			break
		}
		if cur := t.m[old.key]; cur != nil && cur.at == old.at {
			delete(t.m, old.key)
		}
		t.head = (t.head + 1) % len(t.ring)
		t.count--
	}
	t.m[key] = e
	t.ring[(t.head+t.count)%len(t.ring)] = scDupRing{key, e.at}
	t.count++
}

// scDupForget: record query pertama tidak masuk antrean jawaban (penuh),
// jadi salinannya nanti diproses seperti query baru.
func scDupForget(key uint64) {
	t := scDup
	if t == nil || key == 0 {
		return
	}
	t.mu.Lock()
	if e := t.m[key]; e != nil && e.wire == nil {
		delete(t.m, key)
	}
	t.mu.Unlock()
}

// scDupAnswered dipanggil sendLoop dengan jawaban final query pertama.
func scDupAnswered(key uint64, wire []byte) {
	t := scDup
	if t == nil || key == 0 {
		return
	}
	t.mu.Lock()
	e := t.m[key]
	if e == nil || e.wire != nil {
		t.mu.Unlock()
		return
	}
	e.wire = append([]byte(nil), wire...)
	waiters := e.waiters
	e.waiters = nil
	t.mu.Unlock()
	for _, w := range waiters {
		if len(wire) > w.size {
			continue
		}
		_ = scWriteOne(w.conn, scDupPatch(wire, w.id, w.name), w.addr)
		t.replayed.Add(1)
	}
}
''')

    io.open(os.path.join(srv, 'slowdns_dupq_test.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"bytes"
	"encoding/binary"
	"net"
	"sync"
	"testing"

	"www.bamsoftware.com/git/dnstt.git/dns"
)

type scDupTestConn struct {
	net.PacketConn
	mu   sync.Mutex
	sent [][]byte
}

func (c *scDupTestConn) WriteTo(p []byte, addr net.Addr) (int, error) {
	c.mu.Lock()
	c.sent = append(c.sent, append([]byte(nil), p...))
	c.mu.Unlock()
	return len(p), nil
}

func scDupTestQuery(t *testing.T, id uint16, name string, opt bool) ([]byte, dns.Message) {
	t.Helper()
	n, err := dns.ParseName(name)
	if err != nil {
		t.Fatal(err)
	}
	q := dns.Message{ID: id, Flags: 0x0100, Question: []dns.Question{{Name: n, Type: 28, Class: 1}}}
	if opt {
		q.Additional = []dns.RR{{Name: dns.Name{}, Type: dns.RRTypeOPT, Class: 1232, TTL: 0, Data: []byte{}}}
	}
	wire, err := q.WireFormat()
	if err != nil {
		t.Fatal(err)
	}
	parsed, err := dns.MessageFromWireFormat(wire)
	if err != nil {
		t.Fatal(err)
	}
	return wire, parsed
}

func TestSCDupReplaysIdenticalAnswer(t *testing.T) {
	scDup = newSCDupTable(64)
	defer func() { scDup = nil }()
	conn := &scDupTestConn{}
	addr := &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 5353}

	first, fq := scDupTestQuery(t, 1, "abcdefgh.t.example.com", true)
	key, handled := scDupCheck(first, &fq, conn, addr, 1232)
	if handled || key == 0 {
		t.Fatalf("first query: key=%d handled=%v", key, handled)
	}
	// Copy arrives while the first is still being answered: it waits.
	waitCopy, wq := scDupTestQuery(t, 2, "ABCDEFGH.t.example.com", true)
	if k, h := scDupCheck(waitCopy, &wq, conn, addr, 1232); !h || k != 0 {
		t.Fatalf("waiting copy: key=%d handled=%v", k, h)
	}
	answer := append([]byte(nil), first...)
	answer[2] |= 0x80
	answer = append(answer, 0xde, 0xad, 0xbe, 0xef)
	scDupAnswered(key, answer)
	if len(conn.sent) != 1 {
		t.Fatalf("waiter answers = %d", len(conn.sent))
	}
	got := conn.sent[0]
	nameLen := len(waitCopy) - 12 - 4 - 11 // header, qtype+qclass, OPT
	if binary.BigEndian.Uint16(got) != 2 || len(got) != len(answer) {
		t.Fatalf("waiter answer id/len: %x", got)
	}
	if !bytes.Equal(got[12:12+nameLen], waitCopy[12:12+nameLen]) {
		t.Fatalf("waiter answer does not carry the copy's qname case")
	}
	if !bytes.Equal(got[2:12], answer[2:12]) || !bytes.Equal(got[12+nameLen:], answer[12+nameLen:]) {
		t.Fatalf("waiter answer body differs")
	}
	// A later retry is answered at once with the same bytes.
	retry, rq := scDupTestQuery(t, 3, "abcdefgh.t.example.com", true)
	if k, h := scDupCheck(retry, &rq, conn, addr, 1232); !h || k != 0 || len(conn.sent) != 2 {
		t.Fatalf("retry: key=%d handled=%v sent=%d", k, h, len(conn.sent))
	}
	if binary.BigEndian.Uint16(conn.sent[1]) != 3 || !bytes.Equal(conn.sent[1][2:], answer[2:]) {
		t.Fatalf("retry answer differs")
	}
	// The answer was stored once; the original answer bytes are not modified.
	if binary.BigEndian.Uint16(answer) != 1 {
		t.Fatalf("original answer modified")
	}
}

func TestSCDupDistinguishesQueries(t *testing.T) {
	scDup = newSCDupTable(64)
	defer func() { scDup = nil }()
	conn := &scDupTestConn{}
	addr := &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 5353}
	a, aq := scDupTestQuery(t, 1, "aaaaaaaa.t.example.com", true)
	b, bq := scDupTestQuery(t, 2, "aaaaaaab.t.example.com", true)
	noOpt, nq := scDupTestQuery(t, 3, "aaaaaaaa.t.example.com", false)
	ka, ha := scDupCheck(a, &aq, conn, addr, 1232)
	kb, hb := scDupCheck(b, &bq, conn, addr, 1232)
	kn, hn := scDupCheck(noOpt, &nq, conn, addr, 512)
	if ha || hb || hn || ka == 0 || kb == 0 || kn == 0 || ka == kb || ka == kn {
		t.Fatalf("distinct queries treated as copies: %d %d %d", ka, kb, kn)
	}
}

func TestSCDupSmallerBufferIsFresh(t *testing.T) {
	scDup = newSCDupTable(64)
	defer func() { scDup = nil }()
	conn := &scDupTestConn{}
	addr := &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 5353}
	q, qq := scDupTestQuery(t, 1, "cccccccc.t.example.com", true)
	key, _ := scDupCheck(q, &qq, conn, addr, 1232)
	scDupAnswered(key, make([]byte, 900))
	if k, h := scDupCheck(q, &qq, conn, addr, 512); h || k != 0 {
		t.Fatalf("copy with small buffer: key=%d handled=%v", k, h)
	}
	if len(conn.sent) != 0 {
		t.Fatalf("oversized replay sent")
	}
}

func TestSCDupForgetAndEviction(t *testing.T) {
	scDup = newSCDupTable(2)
	defer func() { scDup = nil }()
	conn := &scDupTestConn{}
	addr := &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 5353}
	q, qq := scDupTestQuery(t, 1, "dddddddd.t.example.com", true)
	key, _ := scDupCheck(q, &qq, conn, addr, 1232)
	scDupForget(key)
	if k, h := scDupCheck(q, &qq, conn, addr, 1232); h || k == 0 {
		t.Fatalf("forgotten query not fresh: key=%d handled=%v", k, h)
	}
	for _, name := range []string{"eeeeeeee.t.example.com", "ffffffff.t.example.com", "gggggggg.t.example.com"} {
		w, wq := scDupTestQuery(t, 9, name, true)
		scDupCheck(w, &wq, conn, addr, 1232)
	}
	if len(scDup.m) > 2 || scDup.count > 2 {
		t.Fatalf("table exceeds bound: map=%d ring=%d", len(scDup.m), scDup.count)
	}
}

func TestSCParseDupq(t *testing.T) {
	for raw, want := range map[string]bool{"": true, "1": true, "on": true, "0": false, "off": false} {
		if got, ok := scParseDupq(raw); !ok || got != want {
			t.Fatalf("%q -> %v %v", raw, got, ok)
		}
	}
	if got, ok := scParseDupq("maybe"); ok || !got {
		t.Fatalf("invalid value should default on and report invalid")
	}
}
''')


patch_dup_query(mod)


def patch_aaaa_grow(mod):
    srv = os.path.join(mod, 'dnstt-server')
    _sc17_patch(os.path.join(srv, 'sc_size.go'), [
        # Plan: AAAA responses keep their full size (unchanged), but are tracked until the
        # session MTU has grown.
        ('\tif t := rec.Resp.Question[0].Type; t != dns.RRTypeTXT && t != rrTypeNULL {\n'
         '\t\treturn scSizePlan{base: rec.Size}\n'
         '\t}\n',
         '\tif t := rec.Resp.Question[0].Type; t != dns.RRTypeTXT && t != rrTypeNULL {\n'
         '\t\tif scGrowKind(t) {\n'
         '\t\t\treturn scSizeCapsGrow(rec)\n'
         '\t\t}\n'
         '\t\treturn scSizePlan{base: rec.Size}\n'
         '\t}\n'),
        # Every tracked AAAA response larger than the proven size is its own probe.
        ('\tprobing := probe > 0 && size > st.proven\n',
         '\tprobing := (probe > 0 || scGrowKind(clientKinds[cid])) && size > st.proven\n'),
        # MTU from a proven size: AAAA uses its own record capacity.
        ('\tsess, cur, proven := st.sess, st.mtu, st.proven\n'
         '\tclientEdnsMu.Unlock()\n',
         '\tsess, cur, proven := st.sess, st.mtu, st.proven\n'
         '\tgrowKind := clientKinds[cid]\n'
         '\tclientEdnsMu.Unlock()\n'),
        ('\tm := computeMaxEncodedPayload(proven) - 2\n',
         '\tm := computeMaxEncodedPayload(proven) - 2\n'
         '\tif scGrowKind(growKind) {\n'
         '\t\tm = dns.TunnelCapacity(growKind, proven, 255) - 2\n'
         '\t}\n'),
        # Keep the bytes in flight of a grown AAAA session equal to its starting MTU.
        ('\tsess.SetMtu(m)\n',
         '\tsess.SetMtu(m)\n'
         '\tif scGrowKind(growKind) {\n'
         '\t\tscGrowWindow(sess, growKind, m)\n'
         '\t}\n'),
    ])

    _sc17_patch(os.path.join(srv, 'main.go'), [
        # A grown AAAA packet that does not fit this response (small EDNS buffer) waits for
        # the next response instead of producing an oversized answer.
        ('\t\t\t\tlimit -= 2 + len(p)\n'
         '\t\t\t\tif payload.Len() == 0 {\n',
         '\t\t\t\tlimit -= 2 + len(p)\n'
         '\t\t\t\tif payload.Len() == 0 && limit < 0 && scGrowKind(rec.Resp.Question[0].Type) {\n'
         '\t\t\t\t\t_ = ttConn.Stash(p, rec.ClientID)\n'
         '\t\t\t\t\tbreak\n'
         '\t\t\t\t}\n'
         '\t\t\t\tif payload.Len() == 0 {\n'),
    ])

    _sc17_patch(os.path.join(srv, 'sc_wire.go'), [
        # A/AAAA responses (up to 256 records) skip the generic encoder, whose name
        # compression formats the owner name once per record.
        ('func scResponseWireFormat(resp *dns.Message) ([]byte, error) {\n',
         'func scResponseWireFormat(resp *dns.Message) ([]byte, error) {\n'
         '    if out, ok := scMultiWire(resp); ok {\n'
         '        return out, nil\n'
         '    }\n'),
    ])

    io.open(os.path.join(srv, 'sc_multiwire.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"bytes"
	"encoding/binary"

	"www.bamsoftware.com/git/dnstt.git/dns"
)

// Encoder langsung untuk respons tunnel A/AAAA (sc-fast17). Respons ini berisi
// sampai 256 record bernama sama dengan question. Encoder upstream memanggil
// Name.String() per record untuk kompresi nama; terukur ±23% CPU dnstt saat
// unduhan AAAA. Hasilnya identik byte demi byte dengan WireFormat() (diuji):
// question tidak terkompresi di offset 12, tiap answer menunjuk ke 0xc00c,
// OPT memakai nama root satu byte. Bentuk lain memakai encoder biasa.
func scMultiWire(resp *dns.Message) ([]byte, bool) {
	if len(resp.Question) != 1 || len(resp.Answer) == 0 || len(resp.Answer) > 256 ||
		len(resp.Authority) != 0 || len(resp.Additional) > 1 {
		return nil, false
	}
	q := &resp.Question[0]
	if (q.Type != 1 && q.Type != scRRTypeAAAA) || len(q.Name) == 0 {
		return nil, false
	}
	nameLen := 1
	for _, label := range q.Name {
		if len(label) == 0 || len(label) > 63 {
			return nil, false
		}
		nameLen += 1 + len(label)
	}
	if nameLen > 255 {
		return nil, false
	}
	size := 12 + nameLen + 4
	for i := range resp.Answer {
		a := &resp.Answer[i]
		if a.Type != q.Type || len(a.Data) > 64 || len(a.Name) != len(q.Name) {
			return nil, false
		}
		for j, label := range a.Name {
			if !bytes.Equal(label, q.Name[j]) {
				return nil, false
			}
		}
		size += 2 + 10 + len(a.Data)
	}
	if len(resp.Additional) == 1 {
		opt := &resp.Additional[0]
		if opt.Type != dns.RRTypeOPT || len(opt.Name) != 0 || len(opt.Data) > 65535 {
			return nil, false
		}
		size += 11 + len(opt.Data)
	}
	buf := make([]byte, 12, size)
	binary.BigEndian.PutUint16(buf[0:2], resp.ID)
	binary.BigEndian.PutUint16(buf[2:4], resp.Flags)
	binary.BigEndian.PutUint16(buf[4:6], 1)
	binary.BigEndian.PutUint16(buf[6:8], uint16(len(resp.Answer)))
	binary.BigEndian.PutUint16(buf[10:12], uint16(len(resp.Additional)))
	for _, label := range q.Name {
		buf = append(buf, byte(len(label)))
		buf = append(buf, label...)
	}
	buf = append(buf, 0)
	buf = scAppend16(buf, q.Type)
	buf = scAppend16(buf, q.Class)
	for i := range resp.Answer {
		buf = append(buf, 0xc0, 0x0c)
		buf = scAppendRRBody(buf, &resp.Answer[i])
	}
	if len(resp.Additional) == 1 {
		buf = append(buf, 0)
		buf = scAppendRRBody(buf, &resp.Additional[0])
	}
	return buf, true
}
''')

    io.open(os.path.join(srv, 'slowdns_multiwire_test.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"bytes"
	"math/rand"
	"strings"
	"testing"

	"www.bamsoftware.com/git/dnstt.git/dns"
)

func TestSCMultiWireMatchesUpstream(t *testing.T) {
	r := rand.New(rand.NewSource(17))
	for iter := 0; iter < 3000; iter++ {
		labels := []string{}
		for n := 1 + r.Intn(4); n > 0; n-- {
			l := 1 + r.Intn(63)
			b := make([]byte, l)
			for i := range b {
				b[i] = "abcdefghijklmnopqrstuvwxyzABC234567"[r.Intn(35)]
			}
			labels = append(labels, string(b))
		}
		labels = append(labels, "t9", "ns-sg4-qproject", "zivpn", "site")
		name, err := dns.ParseName(strings.Join(labels, "."))
		if err != nil {
			continue
		}
		kind := uint16(scRRTypeAAAA)
		if iter%3 == 0 {
			kind = 1
		}
		q := dns.Question{Name: name, Type: kind, Class: 1}
		payload := make([]byte, r.Intn(400))
		r.Read(payload)
		answers, err := dns.TunnelAnswers(q, 60, payload)
		if err != nil {
			continue
		}
		resp := &dns.Message{ID: uint16(r.Intn(65536)), Flags: 0x8400, Question: []dns.Question{q}, Answer: answers}
		if iter%2 == 0 {
			resp.Additional = []dns.RR{{Name: dns.Name{}, Type: dns.RRTypeOPT, Class: 1232, TTL: 0, Data: []byte{}}}
		}
		want, err := resp.WireFormat()
		if err != nil {
			t.Fatal(err)
		}
		got, ok := scMultiWire(resp)
		if !ok || !bytes.Equal(got, want) {
			t.Fatalf("iter %d: fast encoder differs (ok=%v, %d vs %d bytes)", iter, ok, len(got), len(want))
		}
		if via, _ := scResponseWireFormat(resp); !bytes.Equal(via, want) {
			t.Fatalf("iter %d: scResponseWireFormat differs", iter)
		}
	}
}

func TestSCMultiWireLeavesOtherShapes(t *testing.T) {
	name, _ := dns.ParseName("abc.t9.example.com")
	other, _ := dns.ParseName("abd.t9.example.com")
	for _, resp := range []*dns.Message{
		{Question: []dns.Question{{Name: name, Type: 16, Class: 1}}, Answer: []dns.RR{{Name: name, Type: 16, Class: 1, Data: []byte{1, 'x'}}}},
		{Question: []dns.Question{{Name: name, Type: 28, Class: 1}}},
		{Question: []dns.Question{{Name: name, Type: 28, Class: 1}}, Answer: []dns.RR{{Name: other, Type: 28, Class: 1, Data: make([]byte, 16)}}},
	} {
		if _, ok := scMultiWire(resp); ok {
			t.Fatalf("unexpected fast path for %+v", resp.Question[0])
		}
	}
}
''')

    _sc17_patch(os.path.join(mod, 'dns', 'sc_records.go'), [
        # SVCB/HTTPS (sc-fast19): one record, SvcPriority 1, root target, one private-use
        # SvcParam key65280 holding the payload -- the layout HTTP Custom uses through
        # carrier resolvers that refuse TXT/NULL.
        ('var errTunnelRecord = errors.New("invalid tunnel DNS record")\n',
         'var errTunnelRecord = errors.New("invalid tunnel DNS record")\n'
         '\n'
         '// SVCB/HTTPS tunnel RDATA: SvcPriority(2) + root target(1) + key(2) + length(2).\n'
         'const (\n'
         '\tsvcbOverhead = 7\n'
         '\tsvcbKey      = 65280\n'
         ')\n'),
        ('\tcase 1, 2, 5, 10, 15, 16, 28, 33:\n\t\treturn true\n',
         '\tcase 1, 2, 5, 10, 15, 16, 28, 33, 64, 65:\n\t\treturn true\n'),
        ('\tcase 10:\n\t\treturn avail\n\tcase 16:\n',
         '\tcase 10:\n\t\treturn avail\n'
         '\tcase 64, 65:\n'
         '\t\tavail -= svcbOverhead\n'
         '\t\tif avail < 0 {\n'
         '\t\t\treturn 0\n'
         '\t\t}\n'
         '\t\tif avail > 65535-svcbOverhead {\n'
         '\t\t\tavail = 65535 - svcbOverhead\n'
         '\t\t}\n'
         '\t\treturn avail\n'
         '\tcase 16:\n'),
        ('\tcase 10:\n\t\trr.Data = append([]byte(nil), payload...)\n\tcase 2, 5, 15, 33:\n',
         '\tcase 10:\n\t\trr.Data = append([]byte(nil), payload...)\n'
         '\tcase 64, 65:\n'
         '\t\tif len(payload) > 65535-svcbOverhead {\n'
         '\t\t\treturn nil, errTunnelRecord\n'
         '\t\t}\n'
         '\t\trr.Data = make([]byte, svcbOverhead, svcbOverhead+len(payload))\n'
         '\t\tbinary.BigEndian.PutUint16(rr.Data[0:], 1)\n'
         '\t\tbinary.BigEndian.PutUint16(rr.Data[3:], svcbKey)\n'
         '\t\tbinary.BigEndian.PutUint16(rr.Data[5:], uint16(len(payload)))\n'
         '\t\trr.Data = append(rr.Data, payload...)\n'
         '\tcase 2, 5, 15, 33:\n'),
    ])

    io.open(os.path.join(mod, 'dns', 'sc_svcb_test.go'), 'w', encoding='utf-8', newline='\n').write(r'''package dns

import (
	"bytes"
	"testing"
)

// Layout must match HTTP Custom: priority 1, root target, key65280 = payload.
func TestSCSVCBAnswerLayout(t *testing.T) {
	name, _ := ParseName("abcd.t.example.com")
	for _, kind := range []uint16{64, 65} {
		if !TunnelType(kind) {
			t.Fatalf("type %d not accepted", kind)
		}
		answers, err := TunnelAnswers(Question{Name: name, Type: kind, Class: ClassIN}, 60, []byte{1, 2, 3})
		if err != nil || len(answers) != 1 {
			t.Fatal(kind, err)
		}
		if want := []byte{0, 1, 0, 0xff, 0, 0, 3, 1, 2, 3}; !bytes.Equal(answers[0].Data, want) {
			t.Fatalf("type %d rdata %x", kind, answers[0].Data)
		}
		resp := Message{Flags: 0x8400, Question: []Question{{Name: name, Type: kind, Class: ClassIN}}}
		resp.Answer, _ = TunnelAnswers(resp.Question[0], 60, bytes.Repeat([]byte{7}, TunnelCapacity(kind, 1232, 255)))
		resp.Additional = []RR{{Name: Name{}, Type: RRTypeOPT, Class: 4096}}
		wire, err := resp.WireFormat()
		if err != nil || len(wire) > 1232 {
			t.Fatalf("type %d full response %d bytes, %v", kind, len(wire), err)
		}
	}
}
''')

    io.open(os.path.join(srv, 'sc_aaaa.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"os"
	"strings"

	"github.com/xtaci/kcp-go/v5"
	"www.bamsoftware.com/git/dnstt.git/dns"
)

// MTU KCP sesi AAAA ikut ukuran respons yang terbukti sampai (sc-fast17,
// SLOWDNS_AAAA_GROW, default nyala).
//
// Sesi AAAA mulai dengan MTU 116 (kapasitas respons 512 byte untuk nama 255
// byte), jadi tiap segmen hanya membawa 92 byte data dan 24 byte header KCP,
// dan klien mengirim satu ACK per segmen. Resolver operator (XL) meneruskan
// respons AAAA sampai 1232 byte, sehingga satu respons berisi empat segmen
// kecil. Respons AAAA sudah memakai ukuran penuh, jadi tidak perlu paket
// padding: segmen PUSH transmisi pertama di respons yang lebih besar dari
// ukuran terbukti dicatat lewat scSizeSent, dan begitu klien membuktikannya
// (una/ACK, scSizeCheckClient) MTU sesi dinaikkan ke kapasitas AAAA ukuran itu
// (maksimal 491 di 1232 byte). Paket ber-MTU besar yang tidak muat di respons
// ber-EDNS kecil ditahan (stash) untuk respons berikutnya. Klien dnstt lama
// tetap kompatibel: kcp-go menerima segmen sebesar apa pun, MTU hanya
// membatasi pengirim.
const (
	scRRTypeAAAA  = 28
	scRRTypeSVCB  = 64
	scRRTypeHTTPS = 65
)

var scAAAAGrow = scParseAAAAGrow(os.Getenv("SLOWDNS_AAAA_GROW"))

func scParseAAAAGrow(raw string) bool {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "0", "false", "no", "off":
		return false
	}
	return true
}

// scGrowKind: tipe record yang MTU sesinya naik lewat bukti tanpa padding
// (AAAA, dan sejak sc-fast19 SVCB/HTTPS seperti HTTP Custom).
func scGrowKind(t uint16) bool {
	return scAAAAGrow && (t == scRRTypeAAAA || t == scRRTypeSVCB || t == scRRTypeHTTPS)
}

// scSizeCapsGrow: ukuran respons tidak berubah; respons dilacak selama MTU
// sesi masih bisa naik.
func scSizeCapsGrow(rec *record) scSizePlan {
	plan := scSizePlan{base: rec.Size}
	clientEdnsMu.Lock()
	if st := clientSize[rec.ClientID]; st != nil && rec.Size > st.proven &&
		st.mtu < scMinInt(scMTUCeil, scGrowMaxMTU(rec.Resp.Question[0].Type)) {
		plan.track = true
		plan.fresh = st.freshSn
	}
	clientEdnsMu.Unlock()
	return plan
}

// scGrowWindow: window KCP dihitung dalam segmen. Segmen yang 4x lebih besar
// tanpa window yang diperkecil berarti 4x lebih banyak byte menunggu query di
// antrean keluar (terukur di loopback: retransmisi 16% -> 63%, kecepatan
// turun), karena RTO habis sebelum salinan pertama keluar. Window kirim
// diperkecil supaya byte di perjalanan tetap sama dengan MTU awal; window
// terima tetap.
func scGrowWindow(sess *kcp.UDPSession, kind uint16, mtu int) {
	base := dns.TunnelCapacity(kind, 512, 255) - 2
	win := kcpWindow()
	snd := win * base / mtu
	if snd < 128 {
		snd = 128
	}
	sess.SetWindowSize(snd, win)
}

// scGrowMaxMTU: MTU terbesar = kapasitas respons -mtu untuk nama 255 byte,
// dibatasi batas MTU kcp-go (1500).
func scGrowMaxMTU(kind uint16) int {
	return scMinInt(dns.TunnelCapacity(kind, maxUDPPayload, 255)-2, 1400)
}
''')

    io.open(os.path.join(srv, 'slowdns_aaaa_test.go'), 'w', encoding='utf-8', newline='\n').write(r'''package main

import (
	"testing"

	"www.bamsoftware.com/git/dnstt.git/dns"
)

func TestSCAAAAGrowParse(t *testing.T) {
	for raw, want := range map[string]bool{"": true, "1": true, "on": true, "0": false, "off": false, " NO ": false} {
		if got := scParseAAAAGrow(raw); got != want {
			t.Fatalf("%q -> %v", raw, got)
		}
	}
}

func TestSCAAAAMTUFromProvenSize(t *testing.T) {
	// The starting MTU (512-byte response, 255-byte name) and the grown MTU at 1232.
	if got := dns.TunnelCapacity(scRRTypeAAAA, 512, 255) - 2; got != 116 {
		t.Fatalf("AAAA MTU at 512 = %d, want 116", got)
	}
	if got := dns.TunnelCapacity(scRRTypeAAAA, 1232, 255) - 2; got != 491 {
		t.Fatalf("AAAA MTU at 1232 = %d, want 491", got)
	}
	// SVCB/HTTPS (sc-fast19): 209 at 512 bytes, 929 at 1232 bytes.
	for _, kind := range []uint16{scRRTypeSVCB, scRRTypeHTTPS} {
		if got := dns.TunnelCapacity(kind, 512, 255) - 2; got != 209 {
			t.Fatalf("type %d MTU at 512 = %d, want 209", kind, got)
		}
		if got := dns.TunnelCapacity(kind, 1232, 255) - 2; got != 929 {
			t.Fatalf("type %d MTU at 1232 = %d, want 929", kind, got)
		}
		if !scGrowKind(kind) {
			t.Fatalf("type %d does not grow", kind)
		}
	}
	if scGrowKind(16) || scGrowKind(10) || scGrowKind(1) {
		t.Fatalf("TXT/NULL/A must keep their own sizing")
	}
	// Any packet of the grown MTU still fits a 1232-byte response for the longest name.
	if dns.TunnelCapacity(scRRTypeAAAA, 1232, 255) < 491+2 {
		t.Fatalf("grown MTU does not fit a 1232-byte response")
	}
}
''')



patch_aaaa_grow(mod)

SLOWDNS_PATCH_PY
  then
    rm -rf "${work}"
    echo "Patch dnstt gagal diterapkan (struktur source berubah?)." >&2
    return 1
  fi
  say "Build dnstt-server ${DNSTT_VERSION}+${DNSTT_PATCH_ID} (2-6 menit di VPS 1 vCPU)..."
  # -p=1 dan GOMAXPROCS=1 menahan RAM build; nice supaya tunnel tetap lancar.
  for proxy in "https://proxy.golang.org,direct" "https://goproxy.io,direct" "https://goproxy.cn,direct"; do
    if env HOME="${work}" GOTOOLCHAIN=local GOENV=off GOPATH="${work}/gopath" \
        GOMODCACHE="${work}/gopath/pkg/mod" GOCACHE="${work}/cache" \
        CGO_ENABLED=0 GOFLAGS="-modcacherw -p=1" GOMAXPROCS=1 GOPROXY="${proxy}" \
        GOSUMDB=sum.golang.org GONOSUMDB= GOPRIVATE= GOINSECURE= \
        bash -c 'cd "$1" && timeout 1800 nice -n 10 "$2" build -trimpath -ldflags="-s -w" -o "$3/bin/dnstt-server" ./dnstt-server' _ "${moddir}" "${go_bin}" "${work}" \
        > "${work}/build.log" 2>&1 && [[ -x "${work}/bin/dnstt-server" ]]; then
      rc=0
      break
    fi
    echo "Build lewat ${proxy%%,*} gagal: $(tail -n 2 "${work}/build.log" 2>/dev/null | tr '\n' ' ')" >&2
  done
  if (( rc == 0 )); then
    if ! binary_works "${work}/bin/dnstt-server" || ! install_binary "${work}/bin/dnstt-server" "${DNSTT_VERSION}+${DNSTT_PATCH_ID}"; then
      echo "Binary hasil build tidak bisa dijalankan." >&2
      rc=1
    fi
  fi
  rm -rf "${work}"
  return "${rc}"
}

# Binary versi lama tetap dipakai kalau build versi baru gagal (misalnya update
# saat go.dev tidak terjangkau), supaya SlowDNS yang sudah jalan tidak mati.
ensure_binary() {
  local url
  BINARY_CHANGED=0
  first_line "${BIN}.version" || true
  if [[ -x "${BIN}" && "${REPLY}" == "$(wanted_binary_id)" ]]; then
    return 0
  fi
  url="$(env_get SLOWDNS_BIN_URL)"
  if [[ -z "${url}" ]]; then
    url="https://github.com/QcomWrt/auto-installer/releases/download/v0.1/q-slows-linux-amd64.tar.gz"
  fi
  local sha
  sha="$(env_get SLOWDNS_BIN_SHA256 | tr '[:upper:]' '[:lower:]')"
  if [[ -z "${sha}" ]]; then
    sha="61f2fa0404bedc682fd3057ac8124a428d0896a006bfdde392304b7ff0d56861"
  fi
  fetch_binary_url "${url}" "${sha}" && return 0
  if [[ -x "${BIN}" ]] && binary_works "${BIN}"; then
    echo "Peringatan: binary dnstt baru gagal disiapkan; binary lama tetap dipakai." >&2
    return 0
  fi
  echo "Gagal: binary dnstt-server dari precompiled URL gagal dipasang." >&2
  return 1
}

ensure_user() {
  local nologin
  nologin="$(command -v nologin 2>/dev/null || echo /usr/sbin/nologin)"
  getent group "${SVC_USER}" >/dev/null 2>&1 || groupadd -r "${SVC_USER}" >/dev/null 2>&1 || return 1
  id -u "${SVC_USER}" >/dev/null 2>&1 || \
    useradd -r -g "${SVC_USER}" -M -d /nonexistent -s "${nologin}" "${SVC_USER}" >/dev/null 2>&1 || return 1
}

# Kunci dibuat sekali dan dipertahankan lintas update/install ulang: kunci baru
# berarti semua pengguna harus mengganti pubkey di aplikasinya.
# Pembuatan kunci: binary dnstt standar menulis ke file (-pubkey-file), binary
# q-slows menolak flag itu dan mencetak "privkey:"/"pubkey:" ke stdout. Kedua
# cara menghasilkan file kunci dengan format yang sama.
gen_key_files() {
  local bin="$1" priv="$2" pub="$3" out k p
  if "${bin}" -gen-key -privkey-file "${priv}" -pubkey-file "${pub}" >/dev/null 2>&1 &&
     read_key_file "${priv}" && read_key_file "${pub}"; then
    return 0
  fi
  out="$("${bin}" -gen-key 2>/dev/null)" || return 1
  k="$(printf '%s\n' "${out}" | awk -F': *' '/^privkey:/{print $2}' | tr -d '[:space:]')"
  p="$(printf '%s\n' "${out}" | awk -F': *' '/^pubkey:/{print $2}' | tr -d '[:space:]')"
  valid_hex_key "${k}" && valid_hex_key "${p}" || return 1
  ( umask 077; printf '%s\n' "${k}" > "${priv}" ) || return 1
  printf '%s\n' "${p}" > "${pub}" || return 1
}

ensure_key() {
  KEY_CHANGED=0
  mkdir -p "${KEY_DIR}" || return 1
  chown root:"${SVC_USER}" "${KEY_DIR}" 2>/dev/null || true
  chmod 750 "${KEY_DIR}" 2>/dev/null || true
  if ! key_ready; then
    rm -f "${KEY_DIR}/server.key.new" "${KEY_DIR}/server.pub.new"
    ( umask 077; gen_key_files "${BIN}" "${KEY_DIR}/server.key.new" "${KEY_DIR}/server.pub.new" >/dev/null 2>&1 ) || return 1
    read_key_file "${KEY_DIR}/server.key.new" || return 1
    read_key_file "${KEY_DIR}/server.pub.new" || return 1
    mv -f "${KEY_DIR}/server.key.new" "${KEY_DIR}/server.key" || return 1
    mv -f "${KEY_DIR}/server.pub.new" "${KEY_DIR}/server.pub" || return 1
    KEY_CHANGED=1
  fi
  chown root:"${SVC_USER}" "${KEY_DIR}/server.key" 2>/dev/null || true
  chmod 640 "${KEY_DIR}/server.key" 2>/dev/null || true
  chmod 644 "${KEY_DIR}/server.pub" 2>/dev/null || true
}

hc_domains_overlap() {
  [[ -n "${2}" && ( "${1}" == "${2}" || "${1}" == *."${2}" || "${2}" == *."${1}" ) ]]
}

hc_valid_domain() {
  [[ -n "${1}" && "${1}" != "${DOMAIN_MAIN}" ]] &&
    ! hc_domains_overlap "${1}" "${2}" && ! hc_domains_overlap "${1}" "${XRAY_NS}"
}

hc_check_primary_ns() {
  hc_valid_domain "$1" listener.slowdns.invalid || die "NS utama untuk HC bertumpang tindih dengan domain listener atau NS Xray"
}

check_ns_change_for_hc() {
  if (( HC_USE_PRIMARY )); then
    hc_check_primary_ns "$1"
  elif (( HC_ROUTE_ENABLED )) && hc_domains_overlap "$1" "${HC_NS}"; then
    die "domain NS SSH bertumpang tindih dengan NS HTTP Custom (${HC_NS})"
  fi
}

hc_bin_ok() {
  local sum
  [[ -x "${HC_BIN}" ]] || return 1
  sum="$(sha256sum "${HC_BIN}")" || return 1
  [[ "${sum%% *}" == "${HC_SHA256}" ]]
}

hc_import() {
  local work sum
  [[ "$(go_arch)" == "amd64" && -f "${1}" ]] || return 1
  sum="$(sha256sum < "${1}")" || return 1
  [[ "${sum%% *}" == "${HC_ARCHIVE_SHA256}" ]] || return 1
  work="$(mktemp "${HC_BIN}.new.XXXXXX")" || return 1
  if tar -xOzf "${1}" -- slowdns > "${work}" &&
      sum="$(sha256sum "${work}")" && [[ "${sum%% *}" == "${HC_SHA256}" ]] &&
      chmod 755 "${work}" && mv -f -- "${work}" "${HC_BIN}"; then
    return 0
  fi
  rm -f -- "${work}"
  return 1
}



hc_ensure_binary() {
  hc_bin_ok && return 0
  local local_pkg
  for local_pkg in "/etc/sc-qproject/slowdns-linux-amd64.tar.gz" "${HC_BIN%/*}/slowdns-linux-amd64.tar.gz" "/root/slowdns-linux-amd64.tar.gz"; do
    if [[ -f "${local_pkg}" ]]; then
      mkdir -p "${HC_BIN%/*}" || return 1
      hc_import "${local_pkg}" && return 0
    fi
  done
  local pkg_url="${SLOWDNS_HC_PACKAGE_URL:-}"
  if [[ -z "${pkg_url}" ]]; then
    env_val SLOWDNS_HC_PACKAGE_URL
    pkg_url="${REPLY}"
  fi
  [[ -n "${pkg_url}" ]] || return 1
  local archive rc=1
  mkdir -p "${HC_BIN%/*}" || return 1
  archive="$(mktemp "${HC_BIN%/*}/.slowdns-hc-pkg.XXXXXX")" || return 1
  if curl -fsSL --connect-timeout 10 --max-time 180 --max-filesize 5000000 \
      -o "${archive}" "${pkg_url}" && hc_import "${archive}"; then
    rc=0
  fi
  rm -f -- "${archive}"
  return "${rc}"
}

hc_prepare_keys() {
  local staged
  id -u "${HC_USER}" >/dev/null 2>&1 ||
    useradd -r -U -M -d /nonexistent -s /usr/sbin/nologin "${HC_USER}" || return 1
  install -d -o root -g "${HC_USER}" -m 750 "${HC_KEY_DIR}" || return 1
  if (( HC_USE_PRIMARY )); then
    key_ready || return 1
    if cmp -s -- "${KEY_DIR}/server.key" "${HC_KEY_DIR}/primary.key"; then
      chown root:"${HC_USER}" "${HC_KEY_DIR}/primary.key" && chmod 640 "${HC_KEY_DIR}/primary.key"
      return
    fi
    staged="$(mktemp "${HC_KEY_DIR}/.primary.XXXXXX")" || return 1
    if install -o root -g "${HC_USER}" -m 640 -- "${KEY_DIR}/server.key" "${staged}" &&
        mv -f -- "${staged}" "${HC_KEY_DIR}/primary.key"; then
      HC_KEY_CHANGED=1
      return 0
    fi
    rm -f -- "${staged}"
    return 1
  fi
  if [[ -e "${HC_KEY_DIR}/keys" ]]; then
    read_key_file "${HC_KEY_DIR}/keys/server.key" && read_key_file "${HC_KEY_DIR}/keys/server.pub"
    return
  fi
  staged="$(mktemp -d "${HC_KEY_DIR}/.keys.XXXXXX")" || return 1
  # Generate the standard X25519 files with SC's own dnstt, then pass only the
  # HC key to the separate service account.
  if (umask 077; gen_key_files "${BIN}" "${staged}/server.key" "${staged}/server.pub") &&
      read_key_file "${staged}/server.key" && read_key_file "${staged}/server.pub" &&
      chown root:"${HC_USER}" "${staged}" "${staged}/server.key" &&
      chmod 750 "${staged}" && chmod 640 "${staged}/server.key" && chmod 644 "${staged}/server.pub" &&
      mv -T -- "${staged}" "${HC_KEY_DIR}/keys"; then
    return 0
  fi
  rm -f -- "${staged}/server.key" "${staged}/server.pub"
  rmdir -- "${staged}"
  return 1
}

hc_remove_unit() {
  if [[ -f "${HC_UNIT_FILE}" ]]; then
    systemctl stop "${HC_SERVICE}" >/dev/null 2>&1 || return 1
    rm -f -- "${HC_UNIT_FILE}" && systemctl daemon-reload || return 1
  fi
  if [[ -e "${HC_KEY_DIR}/primary.key" ]]; then rm -f -- "${HC_KEY_DIR}/primary.key"; fi
}

hc_unit_content() {
  local key="${HC_KEY_DIR}/keys/server.key"
  if (( HC_USE_PRIMARY )); then key="${HC_KEY_DIR}/primary.key"; fi
  cat <<UNIT
[Unit]
Description=SC QPROJECT HTTP Custom SlowDNS
After=network.target dropbear.service
Before=${SERVICE}
PartOf=${SERVICE}

[Service]
User=${HC_USER}
Group=${HC_USER}
ExecStart=${HC_BIN} -udp 127.0.0.1:${HC_PORT} -privkey-file ${key} -record-type auto ${HC_NS} 127.0.0.1:${TARGET_PORT}
Restart=on-failure
RestartSec=3
NoNewPrivileges=yes
CapabilityBoundingSet=
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
RestrictAddressFamilies=AF_UNIX AF_INET
IPAddressDeny=any
IPAddressAllow=localhost
UMask=0077
MemoryMax=$(memory_max)
TasksMax=48
UNIT
}

hc_listening() {
  local pid
  pid="$(systemctl show -p MainPID --value "${HC_SERVICE}" 2>/dev/null)" || return 1
  [[ "${pid}" =~ ^[1-9][0-9]*$ ]] || return 1
  ss -H -lnup "sport = :${HC_PORT}" 2>/dev/null |
    awk -v addr="127.0.0.1:${HC_PORT}" -v owner="pid=${pid}," '$4 == addr && index($0, owner) { found=1 } END { exit !found }'
}

hc_wait_listening() {
  local i
  for (( i=0; i<8; i++ )); do
    hc_listening && return 0
    sleep 1
  done
  return 1
}

hc_setup() {
  local want HC_KEY_CHANGED=0
  (( HC_ROUTE_ENABLED )) || { hc_remove_unit; return; }
  hc_valid_domain "${HC_NS}" "${LISTENER_NS}" || return 1
  bin_help
  [[ "${REPLY}" == *"-hc-domain"* && "${REPLY}" == *"-routes-file"* ]] || return 1
  # sc-fast15 can run both endpoints, but its HC switch follows ROUTE_SSH.
  if (( ! SSH_ROUTE_ENABLED )) && [[ "${REPLY}" != *"ROUTE_HC"* ]]; then return 1; fi
  hc_ensure_binary && hc_prepare_keys || return 1
  want="$(hc_unit_content)"
  if [[ ! -f "${HC_UNIT_FILE}" || "$(< "${HC_UNIT_FILE}")" != "${want}" ]]; then
    printf '%s\n' "${want}" > "${HC_UNIT_FILE}.new" &&
      mv -f -- "${HC_UNIT_FILE}.new" "${HC_UNIT_FILE}" && systemctl daemon-reload &&
      systemctl restart "${HC_SERVICE}" || return 1
  elif (( HC_KEY_CHANGED )); then
    systemctl restart "${HC_SERVICE}" || return 1
  else
    systemctl is-active --quiet "${HC_SERVICE}" || systemctl start "${HC_SERVICE}" || return 1
  fi
  hc_wait_listening || return 1
  if (( ! HC_USE_PRIMARY )); then rm -f -- "${HC_KEY_DIR}/primary.key" || return 1; fi
  HC_READY=1
}

hc_xray_unit_content() {
  local key mem
  mem="$(memory_max)"
  # Pubkey HTTP Custom Xray = pubkey HTTP Custom SSH (kunci HC, bukan kunci server utama).
  if (( HC_USE_PRIMARY )); then key="${HC_KEY_DIR}/primary.key"; else key="${HC_KEY_DIR}/keys/server.key"; fi
  cat <<UNIT
[Unit]
Description=SC QPROJECT SlowDNS HTTP Custom Xray (dnstt-server)
After=network.target
PartOf=${SERVICE}
Before=${SERVICE}

[Service]
Type=simple
User=${HC_USER}
Group=${HC_USER}
ExecStart=${BIN} -udp 127.0.0.1:${HC_XRAY_PORT} -privkey-file ${key} -mtu ${MTU} -xray-domain ${HC_XRAY_NS} -xray-route ${XRAY_ROUTE} listener.slowdns.invalid 127.0.0.1:${TARGET_PORT}
Restart=always
RestartSec=3
Environment=GOMEMLIMIT=$(go_mem_limit "${mem}")
Environment=SLOWDNS_KCP_WINDOW=$(kcp_window)
Environment=GOMAXPROCS=$(go_maxprocs)
Environment=GOGC=$(go_gc)
MemoryMax=${mem}
TasksMax=64
LimitNOFILE=8192
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK

[Install]
WantedBy=multi-user.target
UNIT
}

hc_xray_wait_listening() {
  local i
  for (( i=0; i<8; i++ )); do
    ss -H -lnup "sport = :${HC_XRAY_PORT}" 2>/dev/null | grep -q "127.0.0.1:${HC_XRAY_PORT}" && return 0
    sleep 1
  done
  return 1
}

# Daemon Xray HTTP Custom: hanya jalan kalau NS-nya terisi dan binary mendukung
# -xray-domain dan -hc-xray-domain. Gagal = jalur HC Xray dilepas, SSH tetap jalan.
hc_xray_setup() {
  local want
  HC_XRAY_READY=0
  if (( ! HC_XRAY_ROUTE_ENABLED )); then
    systemctl stop "${HC_XRAY_SERVICE}" >/dev/null 2>&1 || true
    if [[ -f "${HC_XRAY_UNIT_FILE}" ]]; then
      rm -f -- "${HC_XRAY_UNIT_FILE}" && systemctl daemon-reload >/dev/null 2>&1 || true
    fi
    return 0
  fi
  bin_has_routes || return 1
  bin_help
  [[ "${REPLY}" == *"-hc-xray-domain"* ]] || return 1
  if (( ! HC_USE_PRIMARY )); then hc_prepare_keys || return 1; fi
  want="$(hc_xray_unit_content)"
  if [[ ! -f "${HC_XRAY_UNIT_FILE}" || "$(< "${HC_XRAY_UNIT_FILE}")" != "${want}" ]]; then
    printf '%s\n' "${want}" > "${HC_XRAY_UNIT_FILE}.new" &&
      mv -f -- "${HC_XRAY_UNIT_FILE}.new" "${HC_XRAY_UNIT_FILE}" && systemctl daemon-reload &&
      systemctl restart "${HC_XRAY_SERVICE}" || return 1
  else
    systemctl is-active --quiet "${HC_XRAY_SERVICE}" || systemctl start "${HC_XRAY_SERVICE}" || return 1
  fi
  hc_xray_wait_listening || return 1
  HC_XRAY_READY=1
}

unit_content() {
  local mem args udp=":${LISTEN}" extra="" dependencies=""
  mem="$(memory_max)"
  route_args
  args="${REPLY}"
  if (( ${HC_READY:-0} )); then
    args+=" -hc-domain ${HC_NS} -hc-upstream 127.0.0.1:${HC_PORT}"
    dependencies=$'\n'"Wants=${HC_SERVICE}"
  fi
  if (( ${HC_XRAY_READY:-0} )); then
    args+=" -hc-xray-domain ${HC_XRAY_NS} -hc-xray-upstream 127.0.0.1:${HC_XRAY_PORT}"
    dependencies+=$'\n'"Wants=${HC_XRAY_SERVICE}"
  fi
  # Binary lama tidak mengenal -record-queue: flag hanya dipasang kalau -h
  # memuatnya (build gagal saat update = unit dan binary lama tetap).
  if bin_has_record_queue; then args+=" -record-queue $(record_queue)"; fi
  # Baris tambahan hanya muncul kalau fiturnya dipakai, jadi unit default sama
  # persis dengan versi sebelumnya (tanpa restart karena unit berubah).
  if bin_has_multi_listen; then
    if (( DIRECT_WANT )); then
      direct_candidates
      if [[ -n "${REPLY}" ]]; then
        # IP:53 untuk bind langsung, port listen tetap sebagai jalur cadangan
        # (IPv6, IP lain, dan saat soket IP:53 belum ada).
        udp="${REPLY//,/:${PUBLIC_PORT},}:${PUBLIC_PORT},:${LISTEN}"
        extra+=$'\nAmbientCapabilities=CAP_NET_BIND_SERVICE\nCapabilityBoundingSet=CAP_NET_BIND_SERVICE'
      fi
    fi
    udp_batch_val
    if (( REPLY > 0 )); then extra+=$'\n'"Environment=SLOWDNS_UDP_BATCH=${REPLY}"; fi
  fi
  cat <<UNIT
[Unit]
Description=SC QPROJECT SlowDNS (dnstt-server)
After=network-online.target dropbear.service
Wants=network-online.target${dependencies}

[Service]
Type=simple
User=${SVC_USER}
Group=${SVC_USER}
ExecStart=${BIN} -udp ${udp} -privkey-file ${KEY_DIR}/server.key -mtu ${MTU}${args} ${LISTENER_NS} 127.0.0.1:${TARGET_PORT}
Restart=always
RestartSec=3
Environment=GOMEMLIMIT=$(go_mem_limit "${mem}")
Environment=SLOWDNS_KCP_WINDOW=$(kcp_window)
Environment=SLOWDNS_KCP_INTERVAL=$(kcp_interval)
Environment=SLOWDNS_KCP_ACK_NODELAY=$(kcp_ack_nodelay)
Environment=GOMAXPROCS=$(go_maxprocs)
Environment=GOGC=$(go_gc)
Environment=SLOWDNS_SESSION_SOCKET=/run/sc-qproject-slowdns/sessions.sock${extra}
RuntimeDirectory=sc-qproject-slowdns
RuntimeDirectoryMode=0700
MemoryMax=${mem}
TasksMax=64
LimitNOFILE=8192
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK
LogRateLimitIntervalSec=60
LogRateLimitBurst=120

[Install]
WantedBy=multi-user.target
UNIT
}

udp_port_rows() {
  ss -H -lnup 2>/dev/null || ss -H -lnu 2>/dev/null || true
}

udp_listening() {
  awk -v want="${LISTEN}" '{ a=$4; sub(/^.*:/, "", a); if (a == want) f=1 } END { exit(f ? 0 : 1) }' <<< "$(udp_port_rows)"
}

# Port listen dipakai program selain dnstt-server?
listen_port_busy() {
  awk -v want="${LISTEN}" '
    { a=$4; sub(/^.*:/, "", a); if (a == want && $0 !~ /"dnstt-server"/) f=1 }
    END { exit(f ? 0 : 1) }' <<< "$(udp_port_rows)"
}

wait_listening() {
  local i
  for (( i = 0; i < WAIT_SECONDS; i++ )); do
    udp_listening && return 0
    sleep 1
  done
  return 1
}

detect_public_ip() {
  local ip url
  ip="$(env_get VPS_PUBLIC_IP)"
  if valid_ipv4 "${ip}"; then printf '%s' "${ip}"; return 0; fi
  command -v curl >/dev/null 2>&1 || return 1
  for url in https://api.ipify.org https://ifconfig.me/ip https://ipinfo.io/ip; do
    ip="$(curl -4fsS --connect-timeout 4 --max-time 6 "${url}" 2>/dev/null | tr -d '[:space:]' || true)"
    if valid_ipv4 "${ip}"; then printf '%s' "${ip}"; return 0; fi
  done
  return 1
}

# ── iptables ─────────────────────────────────────────────────────────────────
# Chain nat SCQPROJECT_SLOWDNS: UDP 53 -> REDIRECT ke port listen dnstt. Jump-nya
# harus mendahului semua rule non-TCP di PREROUTING, karena UDP Custom memasang
# DNAT --dport 1:65535 yang juga menelan port 53. Hanya paket ke alamat VPS ini
# (dst-type LOCAL) yang dialihkan; DNS milik docker/VPN pemilik tidak ikut.
#
# Bind langsung (V.QPJ.136, SLOWDNS_DIRECT_BIND=1): dnstt juga mendengar IP:53
# sendiri (CAP_NET_BIND_SERVICE, tetap non-root). Query ke IP itu dikecualikan
# dari conntrack di tabel raw (CT --notrack), jadi tidak ada entri conntrack,
# NAT, dan pembersihan per query. "-m socket" membuat NOTRACK hanya berlaku
# selama soket IP:53 memang ada; tanpa soket (dnstt restart, bind gagal) paket
# tetap ditangkap REDIRECT ke port listen seperti biasa. IPv6 tetap REDIRECT.
RAW_PRE="SCQPROJECT_SDNS_PRE"
RAW_OUT="SCQPROJECT_SDNS_OUT"
GATE_OUT="SCQPROJECT_SVC_OUT"
DIRECT_IPS=""
RAW_CHECK=0

nat_rules_ok() {
  local tool="$1" rules
  rules="$("${tool}" -w 10 -t nat -S "${CHAIN}" 2>/dev/null | grep '^-A ' || true)"
  [[ -n "${rules}" && "${rules}" != *$'\n'* ]] || return 1
  [[ "${rules}" == *"-p udp"* && "${rules}" == *"--dport ${PUBLIC_PORT} "* && "${rules}" == *"--to-ports ${LISTEN}" ]]
}

jump_ok() {
  local tool="$1" line
  while IFS= read -r line; do
    [[ "${line}" == "-A PREROUTING "* ]] || continue
    if [[ "${line}" == *"-j ${CHAIN}" ]]; then return 0; fi
    [[ " ${line} " == *" -p tcp "* ]] || return 1
  done < <("${tool}" -w 10 -t nat -S PREROUTING 2>/dev/null)
  return 1
}

remove_jumps() {
  local tool="$1" line
  while IFS= read -r line; do
    [[ "${line}" == "-A PREROUTING "*"-j ${CHAIN}" ]] || continue
    # shellcheck disable=SC2086
    if "${tool}" -w 10 -t nat -D ${line#-A } >/dev/null 2>&1; then RULES_CHANGED=1; fi
  done < <("${tool}" -w 10 -t nat -S PREROUTING 2>/dev/null)
}

input_spec() {
  printf -- '-p udp -m udp --dport %s -m comment --comment %s -j ACCEPT' "${1:-${LISTEN}}" "${TAG}"
}

# Balasan dnstt keluar dari port listen (dan port 53 saat bind langsung).
# Service jalan non-root, jadi balasannya bisa kena chain OUTPUT lain
# (penghitung kuota SC_QPROJECT_QUOTA_OUT, rule owner, atau DROP non-SC) ->
# "sendto: operation not permitted" -> jawaban DNS hilang -> throughput anjlok.
# Rule ini meloloskannya lebih dulu. PotatoNC tidak kena ini karena jalan
# sebagai root; SC sengaja non-root demi keamanan.
output_spec() {
  printf -- '-p udp -m udp --sport %s -m comment --comment %s -j ACCEPT' "${1:-${LISTEN}}" "${TAG}"
}

# Hapus rule bertanda TAG di chain filter kecuali spec yang disebut.
remove_tagged_rules() {
  local tool="$1" chain="$2" line k keep
  shift 2
  while IFS= read -r line; do
    [[ "${line}" == "-A ${chain} "*" ${TAG} "* ]] || continue
    keep=0
    for k in "$@"; do
      if [[ "${line}" == "-A ${chain} ${k}" ]]; then keep=1; fi
    done
    (( keep )) && continue
    # shellcheck disable=SC2086
    if "${tool}" -w 10 -D ${line#-A } >/dev/null 2>&1; then RULES_CHANGED=1; fi
  done < <("${tool}" -w 10 -S "${chain}" 2>/dev/null)
}

# Rule ACCEPT balasan dnstt wajib di puncak OUTPUT. Dulu hanya dicek ada atau
# tidaknya (-C), padahal jump kuota (id2, V.QPJ.135: 92 rule owner) yang
# disisipkan belakangan di posisi 1 membuat setiap jawaban DNS menelusuri
# semua rule itu dulu. Hanya jump gerbang ON/OFF yang boleh di atasnya, karena
# gerbang memaksa dirinya pertama. Dicek berdasarkan TAG + -C, bukan teks
# persis, supaya beda format cetak iptables tidak membuat rule ditulis ulang
# tiap siklus. 0 = posisi dan isi benar. OUTPUT_TOP = posisi sisip.
output_rules_ok() {
  local tool="$1" line i lead=0 n=0 spec
  local -a lines=()
  shift
  while IFS= read -r line; do
    [[ "${line}" == "-A OUTPUT "* ]] && lines+=("${line}")
  done < <("${tool}" -w 10 -S OUTPUT 2>/dev/null)
  OUTPUT_TOP=1
  if [[ "${lines[0]:-}" == "-A OUTPUT -j ${GATE_OUT}" ]]; then
    lead=1
    OUTPUT_TOP=2
  fi
  for (( i = 0; i < ${#lines[@]}; i++ )); do
    [[ "${lines[i]}" == *" --comment ${TAG} "* ]] || continue
    (( i >= lead && i < lead + $# )) || return 1
    n=$(( n + 1 ))
  done
  (( n == $# )) || return 1
  for spec in "$@"; do
    # shellcheck disable=SC2086
    "${tool}" -w 10 -C OUTPUT ${spec} >/dev/null 2>&1 || return 1
  done
  return 0
}

place_output_rules() {
  local tool="$1" j
  shift
  output_rules_ok "${tool}" "$@" && return 0
  remove_tagged_rules "${tool}" OUTPUT
  local -a specs=("$@")
  for (( j = ${#specs[@]} - 1; j >= 0; j-- )); do
    # shellcheck disable=SC2086
    "${tool}" -w 10 -I OUTPUT "${OUTPUT_TOP}" ${specs[j]} >/dev/null 2>&1 || return 1
  done
  RULES_CHANGED=1
  return 0
}

place_input_rules() {
  local tool="$1" spec
  shift
  remove_tagged_rules "${tool}" INPUT "$@"
  for spec in "$@"; do
    # shellcheck disable=SC2086
    if ! "${tool}" -w 10 -C INPUT ${spec} >/dev/null 2>&1; then
      # shellcheck disable=SC2086
      "${tool}" -w 10 -I INPUT ${spec} >/dev/null 2>&1 || return 1
      RULES_CHANGED=1
    fi
  done
  return 0
}

# Alamat IPv4 untuk bind langsung -> REPLY (pisah koma). Hanya alamat global
# di interface rute default (maks 4), dilewati kalau port 53 di alamat itu
# atau wildcard (0.0.0.0, ::, *) sudah dipakai program lain. Resolver lokal
# systemd-resolved (127.0.0.53) tidak bentrok karena alamatnya berbeda.
# Hanya dipanggil saat menyusun unit (setup), bukan tiap siklus watchdog.
direct_candidates() {
  local devs dev addr rows
  local -a out=()
  REPLY=""
  command -v ip >/dev/null 2>&1 || return 0
  devs="$(ip -4 -o route show default 2>/dev/null | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") print $(i + 1) }' | sort -u)"
  [[ -n "${devs}" ]] || return 0
  rows="$(udp_port_rows)"
  if awk -v p="${PUBLIC_PORT}" '
    $0 !~ /"dnstt-server"/ {
      a = $4; port = a; sub(/^.*:/, "", port); host = a; sub(/:[0-9]+$/, "", host)
      if (port == p && (host == "0.0.0.0" || host == "*" || host == "[::]" || host == "[::ffff:0.0.0.0]")) f = 1
    }
    END { exit(f ? 0 : 1) }' <<< "${rows}"; then
    return 0
  fi
  for dev in ${devs}; do
    while read -r addr; do
      addr="${addr%%/*}"
      valid_ipv4 "${addr}" || continue
      [[ " ${out[*]} " == *" ${addr} "* ]] && continue
      if awk -v want="${addr}:${PUBLIC_PORT}" '$4 == want && $0 !~ /"dnstt-server"/ { f = 1 } END { exit(f ? 0 : 1) }' <<< "${rows}"; then
        continue
      fi
      out+=("${addr}")
      (( ${#out[@]} >= 4 )) && break 2
    done < <(ip -4 -o addr show dev "${dev}" scope global 2>/dev/null | awk '{ print $4 }')
  done
  local IFS=,
  REPLY="${out[*]}"
}

# IP bind langsung di unit terpasang -> REPLY (pisah koma). Builtin bash saja.
unit_direct_ips() {
  local u item
  local -a items=() out=()
  REPLY=""
  [[ -r "${UNIT_FILE}" ]] || return 0
  u="$(< "${UNIT_FILE}")"
  [[ "${u}" =~ [[:space:]]-udp[[:space:]]([^[:space:]]+) ]] || return 0
  IFS=, read -r -a items <<< "${BASH_REMATCH[1]}"
  for item in "${items[@]}"; do
    [[ "${item}" == *":${PUBLIC_PORT}" ]] || continue
    item="${item%:*}"
    valid_ipv4 "${item}" && out+=("${item}")
  done
  local IFS=,
  REPLY="${out[*]}"
}

# IP dari unit yang soket IP:53-nya benar-benar milik dnstt -> REPLY. Program
# lain yang merebut IP:53 tidak pernah mendapat NOTRACK.
direct_live_ips() {
  local want rows ip
  local -a out=()
  unit_direct_ips
  want="${REPLY}"
  REPLY=""
  [[ -n "${want}" ]] || return 0
  rows="$(ss -H -lnup 2>/dev/null || true)"
  for ip in ${want//,/ }; do
    if awk -v want="${ip}:${PUBLIC_PORT}" '$4 == want && /"dnstt-server"/ { f = 1 } END { exit(f ? 0 : 1) }' <<< "${rows}"; then
      out+=("${ip}")
    fi
  done
  local IFS=,
  REPLY="${out[*]}"
}

# Chain raw dibangun ulang hanya kalau tanda tangan isinya berubah (pola sama
# dengan gerbang ON/OFF), jadi siklus watchdog tanpa perubahan tidak menulis.
raw_chain_sync() {
  local tool="$1" chain="$2" parent="$3" sig="$4" current spec
  shift 4
  current="$("${tool}" -w 10 -t raw -S "${chain}" 2>/dev/null || true)"
  if [[ "${current}" != *"${sig}"* ]]; then
    if [[ -z "${current}" ]]; then
      "${tool}" -w 10 -t raw -N "${chain}" >/dev/null 2>&1 || return 1
    fi
    "${tool}" -w 10 -t raw -F "${chain}" >/dev/null 2>&1 || return 1
    RULES_CHANGED=1
    for spec in "$@"; do
      # shellcheck disable=SC2086
      "${tool}" -w 10 -t raw -A "${chain}" ${spec} >/dev/null 2>&1 || return 1
    done
    "${tool}" -w 10 -t raw -A "${chain}" -m comment --comment "${sig}" -j RETURN >/dev/null 2>&1 || return 1
  fi
  if ! "${tool}" -w 10 -t raw -C "${parent}" -p udp -j "${chain}" >/dev/null 2>&1; then
    "${tool}" -w 10 -t raw -I "${parent}" 1 -p udp -j "${chain}" >/dev/null 2>&1 || return 1
    RULES_CHANGED=1
  fi
  return 0
}

raw_clear() {
  local tool="$1" pair chain parent
  command -v "${tool}" >/dev/null 2>&1 || return 0
  for pair in "${RAW_PRE}:PREROUTING" "${RAW_OUT}:OUTPUT"; do
    chain="${pair%%:*}"
    parent="${pair#*:}"
    "${tool}" -w 10 -t raw -S "${chain}" >/dev/null 2>&1 || continue
    while "${tool}" -w 10 -t raw -D "${parent}" -p udp -j "${chain}" >/dev/null 2>&1; do :; done
    "${tool}" -w 10 -t raw -F "${chain}" >/dev/null 2>&1 || true
    "${tool}" -w 10 -t raw -X "${chain}" >/dev/null 2>&1 || true
    RULES_CHANGED=1
  done
}

# NOTRACK untuk IP bind langsung ($2, pisah koma). Gagal (modul socket/CT tidak
# ada di kernel) = chain raw dibuang, semua query tetap lewat REDIRECT.
raw_sync() {
  local tool="$1" ips="$2" sig ip
  local -a pre=() out=()
  for ip in ${ips//,/ }; do
    pre+=("-d ${ip}/32 -p udp -m udp --dport ${PUBLIC_PORT} -m socket -m comment --comment ${TAG} -j CT --notrack")
    out+=("-s ${ip}/32 -p udp -m udp --sport ${PUBLIC_PORT} -m comment --comment ${TAG} -j CT --notrack")
  done
  sig="sc-slowdns-raw-$(printf '%s\n' "${pre[@]}" | cksum | awk '{ print $1 }')"
  if raw_chain_sync "${tool}" "${RAW_PRE}" PREROUTING "${sig}" "${pre[@]}" && \
     raw_chain_sync "${tool}" "${RAW_OUT}" OUTPUT "${sig}" "${out[@]}"; then
    return 0
  fi
  raw_clear "${tool}"
  return 1
}

# 0 = aturan lengkap terpasang, 1 = gagal. RULES_CHANGED=1 kalau ada yang
# ditulis. $2 = IP bind langsung (iptables saja); DIRECT_IPS dikosongkan kalau
# NOTRACK gagal dipasang.
apply_tool() {
  local tool="$1" direct="${2:-}"
  local -a in_specs out_specs
  command -v "${tool}" >/dev/null 2>&1 || return 1
  "${tool}" -w 10 -t nat -S PREROUTING >/dev/null 2>&1 || return 1
  in_specs=("$(input_spec "${LISTEN}")")
  out_specs=("$(output_spec "${LISTEN}")")
  # Rule filter untuk port 53 dipasang sebelum NOTRACK, supaya query yang
  # tidak lagi lewat REDIRECT langsung diterima INPUT.
  if [[ -n "${direct}" ]]; then
    in_specs+=("$(input_spec "${PUBLIC_PORT}")")
    out_specs+=("$(output_spec "${PUBLIC_PORT}")")
  fi
  place_input_rules "${tool}" "${in_specs[@]}" || return 1
  # Loloskan balasan dnstt di puncak OUTPUT, sebelum penghitung kuota / drop lain.
  place_output_rules "${tool}" "${out_specs[@]}" || return 1
  if [[ -n "${direct}" ]]; then
    if ! raw_sync "${tool}" "${direct}"; then
      DIRECT_IPS=""
      direct=""
      place_input_rules "${tool}" "${in_specs[0]}" || return 1
      place_output_rules "${tool}" "${out_specs[0]}" || return 1
    fi
  elif (( RAW_CHECK )); then
    raw_clear "${tool}"
  fi
  if ! "${tool}" -w 10 -t nat -S "${CHAIN}" >/dev/null 2>&1; then
    "${tool}" -w 10 -t nat -N "${CHAIN}" >/dev/null 2>&1 || return 1
    RULES_CHANGED=1
  fi
  if ! nat_rules_ok "${tool}"; then
    "${tool}" -w 10 -t nat -F "${CHAIN}" >/dev/null 2>&1 || return 1
    "${tool}" -w 10 -t nat -A "${CHAIN}" -p udp -m udp --dport "${PUBLIC_PORT}" \
      -m comment --comment "${TAG}" -j REDIRECT --to-ports "${LISTEN}" >/dev/null 2>&1 || return 1
    RULES_CHANGED=1
  fi
  if ! jump_ok "${tool}"; then
    remove_jumps "${tool}"
    if ! "${tool}" -w 10 -t nat -I PREROUTING 1 -p udp -m addrtype --dst-type LOCAL -j "${CHAIN}" >/dev/null 2>&1; then
      # Modul addrtype tidak ada: alihkan tanpa filter tujuan.
      "${tool}" -w 10 -t nat -I PREROUTING 1 -p udp -j "${CHAIN}" >/dev/null 2>&1 || return 1
    fi
    RULES_CHANGED=1
  fi
  return 0
}

clear_tool() {
  local tool="$1"
  command -v "${tool}" >/dev/null 2>&1 || return 0
  # NOTRACK dilepas dulu: query kembali ke REDIRECT sebelum rule lain dibuang.
  raw_clear "${tool}"
  remove_jumps "${tool}"
  if "${tool}" -w 10 -t nat -S "${CHAIN}" >/dev/null 2>&1; then
    "${tool}" -w 10 -t nat -F "${CHAIN}" >/dev/null 2>&1 || true
    "${tool}" -w 10 -t nat -X "${CHAIN}" >/dev/null 2>&1 || true
    RULES_CHANGED=1
  fi
  remove_tagged_rules "${tool}" INPUT
  remove_tagged_rules "${tool}" OUTPUT
}

ip6_nat_usable() {
  command -v ip6tables >/dev/null 2>&1 || return 1
  ip6tables -w 10 -t nat -S PREROUTING >/dev/null 2>&1 || return 1
  ip -6 addr show scope global 2>/dev/null | grep -q 'inet6'
}

persist_rules() {
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
  fi
}

rules_sync() {
  RULES_CHANGED=0
  RULES_OK=0
  DIRECT_IPS=""
  if (( ENABLED == 1 )) && [[ -n "${NS}" && -x "${BIN}" ]] && key_ready; then
    # Bind langsung hanya untuk IP yang ada di unit dan soket IP:53-nya milik
    # dnstt. Raw hanya diperiksa kalau dipakai, sedang dilepas (state lama),
    # atau diminta setup, supaya watchdog default tidak bertambah kerja.
    if (( DIRECT_WANT )); then
      direct_live_ips
      DIRECT_IPS="${REPLY}"
      RAW_CHECK=1
    else
      state_val DIRECT
      if [[ -n "${REPLY}" ]]; then RAW_CHECK=1; fi
    fi
    if apply_tool iptables "${DIRECT_IPS}"; then RULES_OK=1; else DIRECT_IPS=""; fi
    # dnstt listen dual-stack; IPv6 hanya kalau VPS punya alamat global.
    if ip6_nat_usable; then apply_tool ip6tables || true; fi
  else
    clear_tool iptables
    clear_tool ip6tables
  fi
  if (( RULES_CHANGED )); then persist_rules; fi
  return 0
}

write_state() {
  local active=0 pub="" ip version body tmp xray_route=0 hc_route=0 hc_ns="" hc_pub=""
  if (( ENABLED == 1 )) && systemctl is-active --quiet "${SERVICE}" 2>/dev/null; then active=1; fi
  # ROUTE_XRAY=1 hanya kalau unit benar-benar melayani domain Xray (binary
  # lama tanpa sc-fast12 = 0), supaya API tidak mengiklankan jalur yang mati.
  if (( ROUTE_XRAY == 1 )) && unit_has_xray; then xray_route=1; fi
  if (( active && ROUTE_HC )) && hc_unit_matches; then hc_route=1; fi
  # Publish the distinct HC identity in dual mode once the sidecar is listening.
  if (( ROUTE_SSH && hc_route )) && hc_listening && read_key_file "${HC_PUB_FILE}"; then
    hc_ns="${HC_NS}"
    hc_pub="${REPLY}"
  fi
  if key_ready; then pubkey_val; pub="${REPLY}"; fi
  state_val PUBLIC_IP
  ip="${PUBLIC_IP_NEW:-${REPLY}}"
  valid_ipv4 "${ip}" || ip=""
  first_line "${BIN}.version" || true
  version="${REPLY}"
  body="ENABLED=${ENABLED}
ACTIVE=${active}
RULES=${RULES_OK}
NS=${NS}
PUBKEY=${pub}
PORT=${PUBLIC_PORT}
LISTEN=${LISTEN}
TARGET=127.0.0.1:${TARGET_PORT}
MTU=${MTU}
PUBLIC_IP=${ip}
VERSION=${version}
XRAY_ENABLED=${XRAY_ENABLED}
XRAY_NS=${XRAY_NS}
HC_NS=${hc_ns}
HC_PUBKEY=${hc_pub}
ROUTE_SSH=${ROUTE_SSH}
ROUTE_XRAY=${xray_route}
ROUTE_HC=${hc_route}
DIRECT=${DIRECT_IPS}"
  STATE_LOADED=0
  if [[ -f "${STATE_FILE}" && "$(< "${STATE_FILE}")" == "${body}" ]]; then
    return 0
  fi
  mkdir -p "$(dirname "${STATE_FILE}")" >/dev/null 2>&1 || true
  tmp="${STATE_FILE}.tmp.$$"
  printf '%s\n' "${body}" > "${tmp}" && chmod 644 "${tmp}" && mv -f "${tmp}" "${STATE_FILE}"
}

# Aturan INPUT baru disisipkan di puncak chain; gerbang ON/OFF layanan harus
# kembali menjadi aturan pertama (SSH OFF juga menutup SlowDNS).
service_gate_apply() {
  if [[ -x "${SERVICE_GATE_BIN}" ]]; then
    "${SERVICE_GATE_BIN}" apply >/dev/null 2>&1 || true
  fi
}

# ── Perintah ─────────────────────────────────────────────────────────────────

cmd_setup() {
  local want unit_changed=0 listening=0 HC_READY=0 HC_XRAY_READY=0
  load_config
  # Setup selalu memeriksa chain raw bind langsung (dilepas kalau tidak dipakai).
  RAW_CHECK=1
  if (( ENABLED == 0 )); then
    if [[ -f "${UNIT_FILE}" ]] && { systemctl is-active --quiet "${SERVICE}" 2>/dev/null || \
         systemctl is-enabled --quiet "${SERVICE}" 2>/dev/null; }; then
      systemctl disable --no-reload --now "${SERVICE}" >/dev/null 2>&1 || true
    fi
    hc_remove_unit || die "service HTTP Custom gagal dilepas"
    hc_xray_setup || true
    rules_sync
    write_state || die "state SlowDNS gagal ditulis"
    return 0
  fi
  if [[ -z "${NS}" ]] && { (( SSH_ROUTE_ENABLED )) || { (( ! HC_ROUTE_ENABLED )) && [[ -z "${XRAY_NS}" ]]; }; }; then
    die "SLOWDNS_NS_DOMAIN belum diisi atau tidak valid"
  fi
  ensure_user || die "user ${SVC_USER} gagal dibuat"
  ensure_binary || die "binary dnstt-server belum tersedia"
  ensure_key || die "kunci server SlowDNS gagal dibuat"
  if listen_port_busy; then
    die "port UDP ${LISTEN} sudah dipakai program lain (ubah SLOWDNS_LISTEN_PORT)"
  fi
  if { (( HC_ROUTE_ENABLED )) && [[ "${LISTEN}" == "${HC_PORT}" ]]; } || ! hc_setup; then
    echo "Peringatan: SlowDNS HC belum siap; cek hc-status. Jalur dnstt tetap dipasang." >&2
    systemctl stop "${HC_SERVICE}" >/dev/null 2>&1 || true
    [[ -n "${NS}${XRAY_NS}" ]] || die "SlowDNS HTTP Custom belum siap"
  fi
  if ! hc_xray_setup; then
    echo "Peringatan: SlowDNS HTTP Custom Xray belum siap; cek journalctl -u ${HC_XRAY_SERVICE} -n 30" >&2
    systemctl stop "${HC_XRAY_SERVICE}" >/dev/null 2>&1 || true
    HC_XRAY_READY=0
  fi
  PUBLIC_IP_NEW="$(detect_public_ip || state_get PUBLIC_IP)"
  want="$(unit_content)"
  if [[ ! -f "${UNIT_FILE}" || "$(cat "${UNIT_FILE}" 2>/dev/null)" != "${want}" ]]; then
    printf '%s\n' "${want}" > "${UNIT_FILE}" || die "unit ${UNIT_FILE} gagal ditulis"
    systemctl daemon-reload >/dev/null 2>&1 || true
    unit_changed=1
    # IP bind langsung yang tidak ada lagi di unit baru dilepas dari NOTRACK
    # sebelum restart, supaya query-nya langsung kembali lewat REDIRECT.
    state_val DIRECT
    if [[ -n "${REPLY}" ]]; then
      rules_sync
    fi
  fi
  systemctl is-enabled --quiet "${SERVICE}" 2>/dev/null || \
    systemctl enable --no-reload "${SERVICE}" >/dev/null 2>&1 || true
  if (( unit_changed || BINARY_CHANGED || KEY_CHANGED || FORCE_RESTART )) || ! systemctl is-active --quiet "${SERVICE}" 2>/dev/null; then
    systemctl restart "${SERVICE}" >/dev/null 2>&1 || true
  fi
  if wait_listening; then listening=1; fi
  if (( HC_READY )); then hc_wait_listening || HC_READY=0; fi
  if (( HC_XRAY_READY )) && ! hc_xray_wait_listening; then HC_XRAY_READY=0; fi
  rules_sync
  write_state || die "state SlowDNS gagal ditulis"
  systemctl is-active --quiet "${SERVICE}" 2>/dev/null || \
    die "service ${SERVICE} tidak berjalan; cek: journalctl -u ${SERVICE} -n 30"
  (( RULES_OK == 1 )) || die "aturan iptables UDP ${PUBLIC_PORT} -> ${LISTEN} gagal dipasang"
  if (( HC_ROUTE_ENABLED && ! SSH_ROUTE_ENABLED && (! HC_READY || ! listening) )); then
    die "SlowDNS HTTP Custom belum siap"
  fi
  return 0
}

# SlowDNS mati dan state sudah mencatat aturan terlepas: tidak ada yang perlu
# dikerjakan. Murni builtin bash, jadi watchdog di VPS default nyaris gratis.
apply_noop() {
  local st_enabled
  load_config
  (( ENABLED == 0 )) || return 1
  state_val ENABLED
  st_enabled="${REPLY}"
  state_val RULES
  [[ "${st_enabled}" == "0" && "${REPLY}" == "0" ]]
}

cmd_apply() {
  load_config
  rules_sync
  write_state || return 1
  if (( ENABLED == 1 && RULES_OK == 0 )); then return 1; fi
  return 0
}

cmd_records() {
  local ip host
  load_config
  state_val PUBLIC_IP
  ip="${REPLY:-IP_VPS}"
  host="${DOMAIN_MAIN:-domain-utama}"
  say "Buat record ini di DNS domain Anda:"
  if (( SSH_ROUTE_ENABLED )); then
    say "  NS  ${NS:-$(suggest_ns "${DOMAIN_MAIN}")}  ->  ${host}   (SlowDNS q-slows(QTUN))"
  fi
  if [[ -n "${XRAY_NS}" ]]; then
    say "  NS  ${XRAY_NS}  ->  ${host}   (SlowDNS Xray)"
  fi
  if (( HC_ROUTE_ENABLED )); then
    say "  NS  ${HC_NS}  ->  ${host}   (SlowDNS HTTP Custom)"
  fi
  if [[ -n "${HC_XRAY_NS}" ]]; then
    say "  NS  ${HC_XRAY_NS}  ->  ${host}   (SlowDNS HTTP Custom Xray)"
  fi
  say "Syarat: ${host} punya A record ke ${ip} TANPA proxy Cloudflare (awan abu-abu)."
  say "Kalau domain utama memakai proxy, buat A record baru tanpa proxy"
  say "(misalnya dns-${host} -> ${ip}) lalu arahkan record NS ke sana."
  say "Record baru bisa butuh beberapa menit sampai beberapa jam untuk aktif."
}

hc_write_domain() {
  local tmp
  tmp="$(mktemp "${HC_KEY_DIR}/.domain.XXXXXX")" || return 1
  if printf '%s\n' "${1}" > "${tmp}" && mv -f -- "${tmp}" "${HC_KEY_DIR}/domain"; then return 0; fi
  rm -f -- "${tmp}"
  return 1
}

hc_unit_matches() {
  local unit
  [[ -n "${HC_NS}" && -r "${UNIT_FILE}" ]] || return 1
  unit="$(< "${UNIT_FILE}")"
  [[ "${unit}" == *" -hc-domain ${HC_NS} -hc-upstream 127.0.0.1:${HC_PORT} "* ]]
}

cmd_hcx_enable() {
  local ns prev_ns
  env_val SLOWDNS_HC_XRAY_NS; prev_ns="${REPLY}"
  normalize_ns "${1:-}" || die "isi domain NS HTTP Custom Xray yang valid (contoh: hc-nsx.qproject.web.id)"
  ns="${REPLY}"
  load_config
  [[ "${ns}" != "${DOMAIN_MAIN}" ]] || die "domain NS HC Xray tidak boleh sama dengan domain utama"
  if [[ "${ns}" == "${NS}" || "${ns}" == "${XRAY_NS}" ]] || hc_domains_overlap "${ns}" "${HC_NS}"; then
    die "domain NS HC Xray bertumpang tindih dengan NS lain"
  fi
  set_env_value SLOWDNS_HC_XRAY_NS "${ns}" || die "env ${SC_ENV} gagal ditulis"
  if ! ( cmd_setup ); then
    set_env_value SLOWDNS_HC_XRAY_NS "${prev_ns}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "SlowDNS HTTP Custom Xray belum bisa diaktifkan; pengaturan dikembalikan"
  fi
  service_gate_apply
  say "Berhasil: HTTP Custom Xray aktif di ${ns} (daemon ${HC_XRAY_SERVICE})."
  say "Record DNS: NS ${ns} -> ${DOMAIN_MAIN}"
}

cmd_hcx_disable() {
  set_env_value SLOWDNS_HC_XRAY_NS "" || die "env ${SC_ENV} gagal ditulis"
  ( cmd_setup ) || true
  service_gate_apply
  say "SlowDNS HTTP Custom Xray: OFF"
}

cmd_hc_status() {
  local hcx_pub=""
  load_config
  if [[ -n "${HC_XRAY_NS}" ]]; then
    if read_key_file "${HC_KEY_DIR}/keys/server.pub"; then hcx_pub="${REPLY}"; fi
    if systemctl is-active --quiet "${HC_XRAY_SERVICE}" 2>/dev/null; then
      say "NS HTTP Custom Xray: ${HC_XRAY_NS} (daemon aktif)"
      say "Pubkey HTTP Custom Xray: ${hcx_pub:-?} (sama dengan HTTP Custom SSH)"
    else
      say "NS HTTP Custom Xray: ${HC_XRAY_NS} (daemon BELUM AKTIF; cek journalctl -u ${HC_XRAY_SERVICE})"
    fi
  fi
  if [[ -z "${HC_NS}" ]]; then say "SlowDNS HTTP Custom: OFF"; return 0; fi
  say "NS HTTP Custom: ${HC_NS}"
  if read_key_file "${HC_PUB_FILE}"; then say "Pubkey: ${REPLY}"; fi
  if (( ! ENABLED || ! HC_ROUTE_ENABLED )); then
    say "SlowDNS HTTP Custom: OFF"
  elif (( ! ROUTE_HC )); then
    say "SlowDNS HTTP Custom: OFF (layanan SSH global sedang OFF)"
  elif hc_unit_matches && systemctl is-active --quiet "${SERVICE}" && hc_listening; then
    say "SlowDNS HTTP Custom: ON (TXT, NULL, ST, FT, RX, VX)"
  else
    say "SlowDNS HTTP Custom: BELUM AKTIF. Cek: journalctl -u ${HC_SERVICE} -n 30"
  fi
}

hc_prepare_archive() {
  local archive="${1:-}"
  if [[ -n "${archive}" ]]; then
    mkdir -p "${HC_BIN%/*}" && hc_import "${archive}" || \
      die "paket HC ditolak: gunakan slowdns-linux-amd64.tar.gz yang sesuai pada VPS x86_64"
  elif ! hc_ensure_binary; then
    die "paket HC tidak dapat dipasang: set SLOWDNS_HC_PACKAGE_URL atau sertakan path arsip slowdns-linux-amd64.tar.gz"
  fi
}

cmd_set_mode() {
  local dnstt=0 hc=0 primary=0 mode="${1:-}" ns hc_ns old_hc_ns changed_hc_ns=0
  local old_enable old_ssh old_hc old_primary old_ns ready=0 restored=1 enabled="${5:-1}"
  case "${mode}" in
    dnstt) dnstt=1 ;;
    hc) hc=1; primary=1 ;;
    both) dnstt=1; hc=1 ;;
    *) die "Gunakan set-mode dnstt|hc|both [NS_DNSTT] [NS_HC] [ARCHIVE]" ;;
  esac

  env_val SLOWDNS_ENABLE; old_enable="${REPLY}"
  env_val SLOWDNS_SSH_ENABLE; old_ssh="${REPLY}"
  env_val SLOWDNS_HC_ENABLE; old_hc="${REPLY}"
  env_val SLOWDNS_HC_USE_PRIMARY; old_primary="${REPLY}"
  env_val SLOWDNS_NS_DOMAIN; old_ns="${REPLY}"
  load_config
  old_hc_ns="${HC_NS_SAVED}"
  ns="${2:-${NS}}"
  if (( primary )) && [[ -z "${ns}" ]]; then ns="${3:-${old_hc_ns}}"; fi
  normalize_ns "${ns}" || die "isi domain NS utama SlowDNS yang valid"
  ns="${REPLY}"
  [[ "${ns}" != "${DOMAIN_MAIN}" ]] || die "domain NS utama tidak boleh sama dengan domain utama VPS"
  same_as_xray_ns "${ns}" && die "domain NS utama SlowDNS harus berbeda dari NS Xray"
  if (( hc )); then
    [[ "${LISTEN}" != "${HC_PORT}" ]] || die "port UDP ${HC_PORT} dipakai listener utama; ubah SLOWDNS_LISTEN_PORT"
    if (( primary )); then
      normalize_ns "${3:-${ns}}" && [[ "${REPLY}" == "${ns}" ]] || die "mode HC saja memakai NS utama (${ns})"
      hc_check_primary_ns "${ns}"
    else
      normalize_ns "${3:-${old_hc_ns}}" || die "isi NS HTTP Custom terpisah untuk mode Keduanya (menu 15)"
      hc_ns="${REPLY}"
      hc_valid_domain "${hc_ns}" "${ns}" || die "gunakan domain NS HTTP Custom tersendiri, di luar NS q-slows(QTUN) dan Xray"
    fi
    if (( enabled )); then hc_prepare_archive "${4:-}"; fi
    if (( ! primary )) && [[ "${hc_ns}" != "${old_hc_ns}" ]]; then
      mkdir -p "${HC_KEY_DIR}" && hc_write_domain "${hc_ns}" || die "domain HC gagal disimpan"
      changed_hc_ns=1
    fi
  fi

  if set_env_value SLOWDNS_ENABLE "${enabled}" SLOWDNS_SSH_ENABLE "${dnstt}" SLOWDNS_HC_ENABLE "${hc}" SLOWDNS_HC_USE_PRIMARY "${primary}" \
      SLOWDNS_NS_DOMAIN "${ns}" && ( cmd_setup ); then
    load_config
    if (( enabled && hc )); then
      if hc_unit_matches && wait_listening && hc_wait_listening; then ready=1; fi
    elif [[ ! -f "${HC_UNIT_FILE}" ]]; then
      ready=1
    fi
  fi
  if (( ! ready )); then
    if (( changed_hc_ns )); then
      if [[ -n "${old_hc_ns}" ]]; then
        hc_write_domain "${old_hc_ns}" || restored=0
      else
        rm -f -- "${HC_KEY_DIR}/domain" || restored=0
      fi
    fi
    if set_env_value SLOWDNS_ENABLE "${old_enable:-0}" SLOWDNS_SSH_ENABLE "${old_ssh:-1}" \
        SLOWDNS_HC_ENABLE "${old_hc}" SLOWDNS_HC_USE_PRIMARY "${old_primary}" SLOWDNS_NS_DOMAIN "${old_ns}" &&
        ( cmd_setup ) >/dev/null 2>&1 && (( restored )); then
      die "mode SlowDNS gagal diterapkan; pengaturan sebelumnya dipulihkan"
    fi
    die "mode SlowDNS gagal diterapkan dan pemulihan belum berhasil; cek status SlowDNS"
  fi
  service_gate_apply
  say "Berhasil: mode SlowDNS = ${mode}"
  if (( dnstt )); then
    pubkey_val
    say "Pubkey q-slows(QTUN): ${REPLY}"
  fi
  if (( hc )); then cmd_hc_status; fi
  cmd_records
}

cmd_hc_enable() {
  local mode=hc
  load_config
  if (( SSH_ROUTE_ENABLED )) && [[ -n "${NS}" ]]; then mode=both; fi
  cmd_set_mode "${mode}" "${NS}" "${1:-}" "${2:-}"
}

cmd_hc_disable() {
  local prev_hc prev_enable enabled
  env_val SLOWDNS_HC_ENABLE; prev_hc="${REPLY}"
  env_val SLOWDNS_ENABLE; prev_enable="${REPLY}"
  load_config
  if (( ! HC_ROUTE_ENABLED )) && [[ ! -f "${HC_UNIT_FILE}" ]]; then say "SlowDNS HTTP Custom: OFF"; return 0; fi
  enabled="${ENABLED}"
  if { (( ! SSH_ROUTE_ENABLED )) || [[ -z "${NS}" ]]; } &&
     { (( ! XRAY_ENABLED )) || [[ -z "${XRAY_NS}" ]]; }; then enabled=0; fi
  set_env_value SLOWDNS_ENABLE "${enabled}" SLOWDNS_HC_ENABLE 0 || die "env ${SC_ENV} gagal ditulis"
  if ! ( cmd_setup ) || [[ -f "${HC_UNIT_FILE}" ]]; then
    set_env_value SLOWDNS_ENABLE "${prev_enable:-0}" SLOWDNS_HC_ENABLE "${prev_hc}" && ( cmd_setup ) >/dev/null 2>&1 || true
    die "SlowDNS HTTP Custom gagal dimatikan"
  fi
  service_gate_apply
  say "SlowDNS HTTP Custom: OFF. NS dan kunci HC tersimpan."
}

cmd_enable() {
  local ns prev_enable prev_ns
  env_val SLOWDNS_ENABLE
  prev_enable="${REPLY}"
  env_val SLOWDNS_NS_DOMAIN
  prev_ns="${REPLY}"
  load_config
  if (( HC_ROUTE_ENABLED && ! SSH_ROUTE_ENABLED )) && [[ -z "${1:-}" ]]; then
    set_env_value SLOWDNS_ENABLE 1 || die "env ${SC_ENV} gagal ditulis"
    if ! ( cmd_setup ); then
      set_env_value SLOWDNS_ENABLE "${prev_enable:-0}" && ( cmd_setup ) >/dev/null 2>&1 || true
      die "SlowDNS HTTP Custom gagal diaktifkan"
    fi
    service_gate_apply
    cmd_hc_status
    return
  fi
  normalize_ns "${1:-${prev_ns}}" || \
    die "domain NS tidak valid: ${1:-kosong} (contoh: $(suggest_ns "${DOMAIN_MAIN:-sg.domainanda.com}"))"
  ns="${REPLY}"
  if [[ -n "${DOMAIN_MAIN}" && "${ns}" == "${DOMAIN_MAIN}" ]]; then
    die "domain NS tidak boleh sama dengan domain utama; pakai subdomain lain, misalnya $(suggest_ns "${DOMAIN_MAIN}")"
  fi
  same_as_xray_ns "${ns}" && die "domain NS SSH tidak boleh sama dengan domain NS Xray (${ns})"
  check_ns_change_for_hc "${ns}"
  set_env_value SLOWDNS_NS_DOMAIN "${ns}" || die "env ${SC_ENV} gagal ditulis"
  set_env_value SLOWDNS_ENABLE 1 || die "env ${SC_ENV} gagal ditulis"
  if ! ( cmd_setup ); then
    set_env_value SLOWDNS_ENABLE "${prev_enable:-0}" || true
    set_env_value SLOWDNS_NS_DOMAIN "${prev_ns}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "SlowDNS belum bisa diaktifkan; pengaturan dikembalikan"
  fi
  service_gate_apply
  load_config
  STATE_LOADED=0
  pubkey_val
  say "Berhasil: SlowDNS aktif."
  say "Pubkey: ${REPLY}"
  cmd_records
}

cmd_disable() {
  set_env_value SLOWDNS_ENABLE 0 || die "env ${SC_ENV} gagal ditulis"
  ( cmd_setup ) || true
  service_gate_apply
  say "Berhasil: SlowDNS dimatikan. Aturan UDP ${PUBLIC_PORT} dilepas; kunci server tetap disimpan."
}

cmd_set_ns() {
  local prev_ns ns
  env_val SLOWDNS_NS_DOMAIN
  prev_ns="${REPLY}"
  load_config
  normalize_ns "${1:-}" || die "domain NS SSH tidak valid: ${1:-kosong}"
  ns="${REPLY}"
  if [[ -n "${DOMAIN_MAIN}" && "${ns}" == "${DOMAIN_MAIN}" ]]; then
    die "domain NS SSH tidak boleh sama dengan domain utama"
  fi
  same_as_xray_ns "${ns}" && die "domain NS SSH tidak boleh sama dengan domain NS Xray (${ns})"
  check_ns_change_for_hc "${ns}"
  set_env_value SLOWDNS_NS_DOMAIN "${ns}" || die "env ${SC_ENV} gagal ditulis"
  if (( ENABLED == 1 )) && ! ( cmd_setup ); then
    set_env_value SLOWDNS_NS_DOMAIN "${prev_ns}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "domain NS SSH baru gagal diterapkan; pengaturan dikembalikan"
  fi
  load_config
  STATE_LOADED=0
  say "Berhasil: domain NS SSH = ${ns}"
  cmd_records
}

# Domain sama dengan domain NS Xray yang tersimpan? (dibaca dari env, bukan
# XRAY_NS hasil load_config yang sudah membuang nilai bentrok).
same_as_xray_ns() {
  local want="$1"
  env_val SLOWDNS_XRAY_NS_DOMAIN
  normalize_ns "${REPLY}" && [[ "${REPLY}" == "${want}" ]]
}

# Usulan domain NS Xray: sg.contoh.net -> nsx-sg.contoh.net.
suggest_xray_ns() {
  local d="${1:-}"
  [[ -n "${d}" ]] || return 0
  if [[ "${d}" == *.*.* ]]; then printf 'nsx-%s' "${d}"; else printf 'nsx.%s' "${d}"; fi
}

# Jalur Xray: domain NS kedua, kunci dan service yang sama. Domain baru/beda
# mengubah unit (service di-restart sekali); menyalakan ulang domain yang sama
# hanya menulis file state (tanpa restart).
cmd_xray_enable() {
  local ns prev_enable prev_ns
  env_val SLOWDNS_XRAY_ENABLE
  prev_enable="${REPLY}"
  env_val SLOWDNS_XRAY_NS_DOMAIN
  prev_ns="${REPLY}"
  load_config
  (( ENABLED == 1 )) || die "aktifkan SlowDNS dulu (menu 1); jalur Xray memakai service dan kunci yang sama"
  normalize_ns "${1:-${prev_ns}}" || \
    die "domain NS Xray tidak valid: ${1:-kosong} (contoh: $(suggest_xray_ns "${DOMAIN_MAIN:-sg.domainanda.com}"))"
  ns="${REPLY}"
  [[ "${ns}" != "${NS}" ]] || die "domain NS Xray harus berbeda dari domain NS SSH (${NS})"
  hc_domains_overlap "${ns}" "${HC_NS}" && die "domain NS Xray bertumpang tindih dengan NS HTTP Custom (${HC_NS})"
  if [[ -n "${DOMAIN_MAIN}" && "${ns}" == "${DOMAIN_MAIN}" ]]; then
    die "domain NS Xray tidak boleh sama dengan domain utama"
  fi
  set_env_value SLOWDNS_XRAY_NS_DOMAIN "${ns}" || die "env ${SC_ENV} gagal ditulis"
  set_env_value SLOWDNS_XRAY_ENABLE 1 || die "env ${SC_ENV} gagal ditulis"
  if ! ( cmd_setup ) || ! { load_config; unit_has_xray; }; then
    set_env_value SLOWDNS_XRAY_ENABLE "${prev_enable:-0}" || true
    set_env_value SLOWDNS_XRAY_NS_DOMAIN "${prev_ns}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "SlowDNS Xray belum bisa diaktifkan (binary dnstt ${DNSTT_PATCH_ID} belum terpasang?); pengaturan dikembalikan"
  fi
  service_gate_apply
  load_config
  STATE_LOADED=0
  pubkey_val
  say "Berhasil: SlowDNS Xray aktif (domain NS ${ns})."
  say "Pubkey: ${REPLY} (sama dengan SlowDNS SSH)"
  if (( ROUTE_XRAY == 0 )); then
    say "Peringatan: VMess, VLESS, dan Trojan sedang OFF; jalur Xray baru melayani saat salah satunya ON."
  fi
  cmd_records
}

cmd_xray_disable() {
  set_env_value SLOWDNS_XRAY_ENABLE 0 || die "env ${SC_ENV} gagal ditulis"
  load_config
  rules_sync
  write_state
  service_gate_apply
  say "Berhasil: SlowDNS Xray dimatikan tanpa restart; SlowDNS SSH tidak terganggu."
}

cmd_set_xray_ns() {
  local prev_ns ns
  env_val SLOWDNS_XRAY_NS_DOMAIN
  prev_ns="${REPLY}"
  load_config
  normalize_ns "${1:-}" || die "domain NS Xray tidak valid: ${1:-kosong}"
  ns="${REPLY}"
  [[ "${ns}" != "${NS}" ]] || die "domain NS Xray harus berbeda dari domain NS SSH (${NS})"
  hc_domains_overlap "${ns}" "${HC_NS}" && die "domain NS Xray bertumpang tindih dengan NS HTTP Custom (${HC_NS})"
  if [[ -n "${DOMAIN_MAIN}" && "${ns}" == "${DOMAIN_MAIN}" ]]; then
    die "domain NS Xray tidak boleh sama dengan domain utama"
  fi
  set_env_value SLOWDNS_XRAY_NS_DOMAIN "${ns}" || die "env ${SC_ENV} gagal ditulis"
  if (( ENABLED == 1 )) && ! ( cmd_setup ); then
    set_env_value SLOWDNS_XRAY_NS_DOMAIN "${prev_ns}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "domain NS Xray baru gagal diterapkan; pengaturan dikembalikan"
  fi
  load_config
  STATE_LOADED=0
  say "Berhasil: domain NS Xray = ${ns}"
  cmd_records
}

# ON/OFF jalur SSH SlowDNS tanpa restart (jalur Xray tidak terganggu).
cmd_ssh_route() {
  local value
  case "${1:-}" in
    on|1) value=1 ;;
    off|0) value=0 ;;
    *) die "Gunakan ssh-route on atau ssh-route off" ;;
  esac
  load_config
  if (( value )) && [[ -z "${NS}" ]]; then die "isi NS q-slows(QTUN) di menu SlowDNS"; fi
  if (( HC_ROUTE_ENABLED )); then
    if (( value != SSH_ROUTE_ENABLED )); then
      if (( value )); then cmd_set_mode both "${NS}" "" "" "${ENABLED}"
      else cmd_set_mode hc "${NS}" "" "" "${ENABLED}"; fi
    fi
    return 0
  fi
  # Preserve the effective HC setting when migrating an older shared switch.
  set_env_value SLOWDNS_SSH_ENABLE "${value}" SLOWDNS_HC_ENABLE "${HC_ROUTE_ENABLED}" || die "env ${SC_ENV} gagal ditulis"
  load_config
  rules_sync
  write_state || die "state SlowDNS gagal ditulis"
  service_gate_apply
  if (( value )); then
    say "Berhasil: SlowDNS SSH ON."
  else
    say "Berhasil: SlowDNS SSH OFF tanpa restart; query domain NS SSH ditolak."
  fi
}

cmd_regen_key() {
  load_config
  [[ -x "${BIN}" ]] || die "binary dnstt-server belum terpasang; aktifkan SlowDNS dulu"
  rm -f "${KEY_DIR}/server.key.bak" "${KEY_DIR}/server.pub.bak"
  [[ -f "${KEY_DIR}/server.key" ]] && mv -f "${KEY_DIR}/server.key" "${KEY_DIR}/server.key.bak"
  [[ -f "${KEY_DIR}/server.pub" ]] && mv -f "${KEY_DIR}/server.pub" "${KEY_DIR}/server.pub.bak"
  if (( ENABLED == 1 )); then
    if ! ( cmd_setup ); then
      mv -f "${KEY_DIR}/server.key.bak" "${KEY_DIR}/server.key" 2>/dev/null || true
      mv -f "${KEY_DIR}/server.pub.bak" "${KEY_DIR}/server.pub" 2>/dev/null || true
      ( cmd_setup ) >/dev/null 2>&1 || true
      die "kunci baru gagal diterapkan; kunci lama dikembalikan"
    fi
  else
    ensure_user && ensure_key || die "kunci baru gagal dibuat"
    write_state
  fi
  pubkey_val
  say "Berhasil: kunci baru dibuat. Pubkey lama tidak berlaku; kirim pubkey baru ke pengguna."
  say "Pubkey: ${REPLY}"
}

# Hex -> byte mentah (byte NUL ikut), tanpa xxd yang belum tentu terpasang.
hex_bytes() {
  local hex="$1" out="" i
  for ((i = 0; i < ${#hex}; i += 2)); do out+="\\x${hex:i:2}"; done
  printf '%b' "${out}"
}

# Pubkey X25519 dari private key (sama dengan dnstt -gen-key) -> REPLY.
# DER PKCS#8 X25519 = awalan 16 byte + 32 byte private key; SPKI hasil openssl
# = 12 byte awalan + 32 byte pubkey.
derive_pubkey() {
  local hex
  REPLY=""
  command -v openssl >/dev/null 2>&1 || return 1
  hex="$(hex_bytes "302e020100300506032b656e04220420${1}" | \
    openssl pkey -inform DER -pubout -outform DER 2>/dev/null | od -An -v -tx1 | tr -d ' \n')" || return 1
  [[ ${#hex} -eq 88 && "${hex:0:24}" == "302a300506032b656e032100" ]] || return 1
  REPLY="${hex:24}"
  valid_hex_key "${REPLY}"
}

cmd_set_key() {
  local priv="" pub="" derived
  load_config
  IFS= read -r priv || true
  IFS= read -r pub || true
  priv="${priv//[[:space:]]/}"
  priv="${priv,,}"
  pub="${pub//[[:space:]]/}"
  pub="${pub,,}"
  valid_hex_key "${priv}" || die "private key harus 64 karakter hex (isi file server.key)"
  derive_pubkey "${priv}" || die "pubkey tidak bisa dihitung dari private key (openssl)"
  derived="${REPLY}"
  if [[ -n "${pub}" ]]; then
    valid_hex_key "${pub}" || die "pubkey harus 64 karakter hex"
    [[ "${pub}" == "${derived}" ]] || die "private key dan pubkey tidak cocok. Pubkey dari private key ini: ${derived}"
  fi
  if pubkey_val && [[ "${REPLY}" == "${derived}" ]] && read_key_file "${KEY_DIR}/server.key" && [[ "${REPLY}" == "${priv}" ]]; then
    say "Kunci ini sudah dipakai VPS ini; tidak ada yang diubah."
    say "Pubkey: ${derived}"
    return 0
  fi
  ensure_user || die "user ${SVC_USER} gagal dibuat"
  mkdir -p "${KEY_DIR}" || die "folder kunci gagal dibuat"
  rm -f "${KEY_DIR}/server.key.bak" "${KEY_DIR}/server.pub.bak" "${KEY_DIR}/server.key.new" "${KEY_DIR}/server.pub.new"
  ( umask 077; printf '%s\n' "${priv}" > "${KEY_DIR}/server.key.new" ) || die "kunci gagal ditulis"
  printf '%s\n' "${derived}" > "${KEY_DIR}/server.pub.new" || die "pubkey gagal ditulis"
  [[ -f "${KEY_DIR}/server.key" ]] && mv -f "${KEY_DIR}/server.key" "${KEY_DIR}/server.key.bak"
  [[ -f "${KEY_DIR}/server.pub" ]] && mv -f "${KEY_DIR}/server.pub" "${KEY_DIR}/server.pub.bak"
  mv -f "${KEY_DIR}/server.key.new" "${KEY_DIR}/server.key" || die "kunci gagal dipasang"
  mv -f "${KEY_DIR}/server.pub.new" "${KEY_DIR}/server.pub" || die "pubkey gagal dipasang"
  if (( ENABLED == 1 )); then
    FORCE_RESTART=1
    if ! ( cmd_setup ); then
      mv -f "${KEY_DIR}/server.key.bak" "${KEY_DIR}/server.key" 2>/dev/null || true
      mv -f "${KEY_DIR}/server.pub.bak" "${KEY_DIR}/server.pub" 2>/dev/null || true
      ( cmd_setup ) >/dev/null 2>&1 || true
      die "kunci gagal diterapkan; kunci lama dikembalikan"
    fi
  else
    # Izin file kunci untuk user service; kunci yang ada tidak dibuat ulang.
    ensure_key || die "izin file kunci gagal diatur"
    write_state
  fi
  say "Berhasil: kunci SlowDNS dipasang."
  say "Pubkey: ${derived}"
}

# Diambil hanya saat status/layar online dibuka, bukan di watchdog. PID pemilik
# socket membedakan SlowDNS dari SSHWS yang masuk ke port Dropbear yang sama.
# Username wajib cocok dengan port DAN PID Dropbear pada snapshot saat ini;
# state/log lama tidak boleh menghidupkan kembali akun yang sudah disconnect.
collect_online() {
  local pid sockets map data native cutoff kind a b c d e xmap=/dev/null xmapts=0 xports=""
  ONLINE_X_ENABLED=0
  ONLINE_X_CONNECTIONS=0
  ONLINE_X_USERS=0
  ONLINE_X_VERIFIED=0
  ONLINE_X_UNKNOWN=0
  ONLINE_X_TUNNELS=0
  ONLINE_X_ROWS=""
  ONLINE_X_SESSION_ROWS=""
  ONLINE_AVAILABLE=0
  ONLINE_CONNECTIONS=0
  ONLINE_USERS=0
  ONLINE_AUTHENTICATED=0
  ONLINE_UNKNOWN=0
  ONLINE_ROWS=""
  ONLINE_NOTE=""
  ONLINE_TUNNELS_AVAILABLE=0
  ONLINE_TUNNELS=0
  ONLINE_INSTANCE=""
  ONLINE_SESSION_ROWS=""
  ONLINE_SESSION_ROWS2=""
  ONLINE_GONE_ROWS=""
  ONLINE_NATIVE_VERSION=1
  load_config
  if (( ENABLED == 0 )); then
    ONLINE_AVAILABLE=1
    ONLINE_NOTE="SlowDNS nonaktif"
    return 0
  fi
  if ! pid="$(systemctl show "${SERVICE}" -p MainPID --value 2>/dev/null)" ||
     [[ ! "${pid}" =~ ^[0-9]+$ ]]; then
    ONLINE_NOTE="Status proses belum tersedia"
    return 0
  fi
  if (( pid == 0 )); then
    ONLINE_AVAILABLE=1
    ONLINE_NOTE="Service tidak berjalan"
    return 0
  fi
  cutoff="$(date +%s)"
  if ! sockets="$(ss -Htnp state established 2>/dev/null)"; then
    ONLINE_NOTE="Snapshot koneksi belum tersedia"
    return 0
  fi
  # Satu snapshot segar dipakai tracker SSH dan pencocokan DNSTT. Tracker tetap
  # membaca autentikasi baru, tetapi tidak menjalankan ss kedua dalam siklus ini.
  if [[ -x "${SSH_LIVE_BIN}" ]]; then
    printf '%s\n' "${sockets}" | "${SSH_LIVE_BIN}" refresh-snapshot >/dev/null 2>&1 || true
  fi
  map="${SSH_LIVE_MAP}"
  [[ -r "${map}" ]] || map=/dev/null
  native=""
  if [[ -x "${BIN}" ]]; then native="$(timeout 3 "${BIN}" -sc-online "${SESSION_SOCKET}" 2>/dev/null)" || native=""; fi
  # Jalur Xray: tracker xray-live memetakan port sumber dnstt -> akun dari log
  # akses Xray. Dijalankan setelah snapshot ss; stream hanya dipetakan kalau
  # lahir sebelum peta itu ditulis (port bekas akun lain tidak terpinjam).
  if (( XRAY_ENABLED )) && [[ -n "${XRAY_NS}" ]]; then
    ONLINE_X_ENABLED=1
    xports="10001:vmess,10002:vless,10003:trojan"
    if [[ -x "${XRAY_LIVE_BIN}" ]]; then "${XRAY_LIVE_BIN}" raw >/dev/null 2>&1 || true; fi
    if [[ -r "${XRAY_LIVE_MAP}" ]]; then
      xmap="${XRAY_LIVE_MAP}"
      xmapts="$(stat -c %Y "${XRAY_LIVE_MAP}" 2>/dev/null || echo 0)"
    fi
  fi
  if ! data="$(awk -F'|' -v owner="${pid}" -v target="${TARGET_PORT}" -v cutoff="${cutoff}" \
      -v xports="${xports}" -v xmapts="${xmapts}" '
    BEGIN {
      n=split(xports, xp, ",");
      for (i=1; i<=n; i++) { split(xp[i], kv, ":"); if (kv[1] ~ /^[0-9]+$/) xproto[kv[1]]=kv[2]; }
    }
    FILENAME==ARGV[1] {
      if ($1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[a-z0-9._-]+$/ &&
          $3!="root" && $3!="priv" && $3!="net" && $3!="unknown") {
        auth_pid[$1]=$2; auth_user[$1]=$3;
      }
      next;
    }
    FILENAME==ARGV[2] {
      # V1: port|cid|up|started. V2 (sc-fast10): + |down, dan baris
      # E|port|cid|up|started|down|ended untuk stream yang sudah putus.
      # sc-fast12: X|port|cid|up|started|down = stream jalur Xray yang hidup.
      if (($1=="SC_SLOWDNS_SESSIONS_V1" || $1=="SC_SLOWDNS_SESSIONS_V2") && $2==owner && $3 ~ /^[0-9]+$/) {
        native=1; nver=($1=="SC_SLOWDNS_SESSIONS_V2" ? 2 : 1); instance=$2 "." $3; next;
      }
      if ($0=="END") { ended=1; next; }
      if (nver==2 && $1=="E" && NF==7 && $2 ~ /^[0-9]+$/ && $2+0>0 && $2+0<=65535 &&
          $3 ~ /^[0-9a-f]+$/ && length($3)==16 && $4 ~ /^[0-9]+$/ &&
          $5 ~ /^[0-9]+$/ && length($5)>=10 && length($5)<=20 && $6 ~ /^[0-9]+$/ &&
          $7 ~ /^[0-9]+$/ && length($7)>=10 && length($7)<=20) {
        gone[++gone_n]=$3 "|" $4 "|" $2 "|" $5 "|" $6 "|" $7;
        next;
      }
      if (nver==2 && $1=="X" && NF==6 && $2 ~ /^[0-9]+$/ && $2+0>0 && $2+0<=65535 &&
          $3 ~ /^[0-9a-f]+$/ && length($3)==16 && $4 ~ /^[0-9]+$/ &&
          $5 ~ /^[0-9]+$/ && length($5)>=10 && length($5)<=20 && $6 ~ /^[0-9]+$/ && !($2 in xcid)) {
        xcid[$2]=$3; xup[$2]=$4; xstarted[$2]=$5; xdown[$2]=$6;
        next;
      }
      if ($1 ~ /^[0-9]+$/ && $1+0>0 && $1+0<=65535 && $2 ~ /^[0-9a-f]+$/ && length($2)==16 &&
          $3 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ && length($4)>=10 && length($4)<=20 && !($1 in cid) &&
          ((nver==2 && NF==5 && $5 ~ /^[0-9]+$/) || (nver!=2 && NF==4))) {
        cid[$1]=$2; up[$1]=$3; started[$1]=$4; down[$1]=(nver==2 ? $5 : "-");
        next;
      }
      bad=1; next;
    }
    FILENAME==ARGV[3] {
      # Peta xray-live: port_sumber|pid_xray|protokol|akun|ip.
      if ($1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^(vmess|vless|trojan)$/ && $4 ~ /^[a-z0-9._-]+$/) {
        xauth_pid[$1 SUBSEP $3]=$2; xauth_user[$1 SUBSEP $3]=$4;
      }
      next;
    }
    function port_of(v, p) {
      p=v; sub(/^.*:/, "", p);
      return (p ~ /^[0-9]+$/ && p+0>0 && p+0<=65535 ? p : "");
    }
    function loopback(v) {
      sub(/:[0-9]+$/, "", v); gsub(/[\[\]]/, "", v);
      sub(/^::ffff:/, "", v);
      return v=="::1" || v ~ /^127\./;
    }
    function endpoint(v, p) {
      p=port_of(v); sub(/:[0-9]+$/, "", v); gsub(/[\[\]]/, "", v);
      sub(/^::ffff:/, "", v);
      return v ":" p;
    }
    function first_pid(line, p) {
      if (match(line, /pid=[0-9]+/)) {
        p=substr(line, RSTART+4, RLENGTH-4); return p;
      }
      return "";
    }
    {
      line=$0; sub(/^[[:space:]]+/, "", line);
      n=split(line, col, /[[:space:]]+/);
      l=col[3]; r=col[4];
      if (port_of(l)=="" || port_of(r)=="") { l=col[4]; r=col[5]; }
      if (!loopback(l) || !loopback(r)) next;
      lp=port_of(l); rp=port_of(r);
      if (lp=="" || rp=="") next;
      if (rp==target) {
        if ($0 ~ ("pid=" owner "([^0-9]|$)")) client[endpoint(l) SUBSEP endpoint(r)]=lp;
        else if (first_pid($0)=="") hidden=1;
      }
      if (lp==target) server_pid[endpoint(r) SUBSEP endpoint(l)]=first_pid($0);
      # Jalur Xray: socket dnstt -> inbound WS, dan socket Xray di seberangnya.
      if ((rp in xproto) && $0 ~ ("pid=" owner "([^0-9]|$)")) xclient[endpoint(l) SUBSEP endpoint(r)]=lp SUBSEP xproto[rp];
      if (lp in xproto) xserver_pid[endpoint(r) SUBSEP endpoint(l)]=first_pid($0);
    }
    END {
      total=0; verified=0; users=0; tunnelCount=0;
      ready=native && ended && !bad;
      xtotal=0; xverified=0; xusers=0; xtunnels=0;
      for (key in xclient) {
        split(xclient[key], xc, SUBSEP); p=xc[1]; pr=xc[2]; ak=p SUBSEP pr;
        xtotal++;
        if (xserver_pid[key]=="" || xauth_pid[ak]!=xserver_pid[key] || xauth_user[ak]=="") continue;
        xu=pr SUBSEP xauth_user[ak]; xper_user[xu]++; xverified++;
        # Stream harus lahir sebelum snapshot ss dan sebelum peta xray-live
        # ditulis, supaya port bekas koneksi akun lain tidak terpinjam.
        st=(p in xcid) ? substr(xstarted[p],1,length(xstarted[p])-9)+0 : 0;
        if (ready && (p in xcid) && st < cutoff+0 && st < xmapts+0) {
          tk=xu SUBSEP xcid[p];
          if (!(tk in xtunnel)) { xtunnel[tk]=1; xuser_tunnels[xu]++; }
          if (!(xcid[p] in xall)) { xall[xcid[p]]=1; xtunnels++; }
          print "xstream|" pr "|" xauth_user[ak] "|" xcid[p] "|" xup[p] "|" p "|" xstarted[p] "|" xdown[p];
        }
      }
      for (xu in xper_user) xusers++;
      if (length(xports) > 0) print "xsummary|" xtotal "|" xusers "|" xverified "|" (xtotal-xverified) "|" xtunnels;
      for (xu in xper_user) {
        split(xu, xk, SUBSEP);
        print "xuser|" xk[1] "|" xk[2] "|" xper_user[xu] "|" (ready ? xuser_tunnels[xu]+0 : "-");
      }
      for (key in client) {
        p=client[key];
        total++;
        if (server_pid[key]!="" && auth_pid[p]==server_pid[key] && auth_user[p]!="") {
          u=auth_user[p]; per_user[u]++; verified++;
          # Sesi baru setelah awal snapshot ss tidak boleh meminjam username
          # koneksi sebelumnya yang kebetulan memakai port sumber yang sama.
          if (ready && (p in cid) && substr(started[p],1,length(started[p])-9)+0 < cutoff+0) {
            tunnelKey=u SUBSEP cid[p];
            if (!(tunnelKey in tunnel)) { tunnel[tunnelKey]=1; user_tunnels[u]++; }
            if (!(cid[p] in all_tunnels)) { all_tunnels[cid[p]]=1; tunnelCount++; }
            print "stream|" u "|" cid[p] "|" up[p] "|" p "|" started[p] "|" down[p];
          }
        }
      }
      for (u in per_user) users++;
      print "summary|" total "|" users "|" verified "|" (total-verified);
      if (ready) print "native|1|" instance "|" tunnelCount "|" nver;
      if (ready && nver==2) for (i=1; i<=gone_n; i++) print "gone|" gone[i];
      if (hidden) print "hidden|1";
      for (u in per_user) print "user|" u "|" per_user[u] "|" (ready ? user_tunnels[u]+0 : "-");
    }
  ' "${map}" <(printf '%s\n' "${native}") "${xmap}" - <<< "${sockets}" | LC_ALL=C sort)"; then
    ONLINE_NOTE="Data koneksi belum dapat dibaca"
    return 0
  fi
  ONLINE_AVAILABLE=1
  while IFS='|' read -r kind a b c d e f g; do
    case "${kind}" in
      xsummary)
        ONLINE_X_CONNECTIONS="${a}"; ONLINE_X_USERS="${b}"
        ONLINE_X_VERIFIED="${c}"; ONLINE_X_UNKNOWN="${d}"; ONLINE_X_TUNNELS="${e}"
        ;;
      xstream) ONLINE_X_SESSION_ROWS+="X|${a}|${b}|${c}|${d}|${e}|${f}|${g}"$'\n' ;;
      xuser) ONLINE_X_ROWS+="${a}|${b}|${c}|${d}"$'\n' ;;
      summary)
        ONLINE_CONNECTIONS="${a}"; ONLINE_USERS="${b}"
        ONLINE_AUTHENTICATED="${c}"; ONLINE_UNKNOWN="${d}"
        ;;
      hidden) ONLINE_NOTE="Sebagian pemilik koneksi tidak terbaca; angka dapat kurang" ;;
      native)
        ONLINE_TUNNELS_AVAILABLE=1; ONLINE_INSTANCE="${b}"; ONLINE_TUNNELS="${c}"
        ONLINE_NATIVE_VERSION="${d:-1}"
        ;;
      stream)
        ONLINE_SESSION_ROWS+="${a}|${b}|${c}|${d}|${e}"$'\n'
        ONLINE_SESSION_ROWS2+="${a}|${b}|${c}|${d}|${e}|${f}"$'\n'
        ;;
      gone) ONLINE_GONE_ROWS+="E|${a}|${b}|${c}|${d}|${e}|${f}"$'\n' ;;
      user) ONLINE_ROWS+="${a}|${b}|${c}"$'\n' ;;
    esac
  done <<< "${data}"
  return 0
}

print_online_summary() {
  if (( ONLINE_AVAILABLE == 0 )); then
    printf '%-14s: %s\n' "Akun online" "BELUM TERSEDIA (${ONLINE_NOTE})"
    return 0
  fi
  printf '%-14s: %s\n' "Akun online" "${ONLINE_USERS} akun unik terverifikasi"
  printf '%-14s: %s\n' "Koneksi SSH" "${ONLINE_CONNECTIONS} melalui SlowDNS"
  printf '%-14s: %s\n' "Belum dikenali" "${ONLINE_UNKNOWN} koneksi (belum login / belum terpetakan)"
  if (( ONLINE_TUNNELS_AVAILABLE )); then
    printf '%-14s: %s\n' "Tunnel aktif" "${ONLINE_TUNNELS} identitas tunnel terverifikasi"
  elif (( ENABLED )); then
    printf '%-14s: %s\n' "Tunnel aktif" "BELUM TERSEDIA (butuh binary dengan monitor sesi)"
  fi
  env_val SLOWDNS_AUTO_LOCK_ENABLE
  if flag_on "${REPLY:-1}"; then
    env_val IPLIMIT_AUTO_LOCK_ENABLE
    if ! flag_on "${REPLY:-1}"; then
      printf '%-14s: %s\n' "Auto-lock" "OFF (saklar auto-lock global mati)"
    elif (( ONLINE_TUNNELS_AVAILABLE )); then
      printf '%-14s: %s\n' "Auto-lock" "ON; ikut limit akun SSH, lock 15 menit setelah 2 cek aktif"
    else
      printf '%-14s: %s\n' "Auto-lock" "MENUNGGU DATA TUNNEL; akun tidak dikunci dari jumlah socket"
    fi
  else
    printf '%-14s: %s\n' "Auto-lock" "OFF"
  fi
  if (( ONLINE_X_ENABLED )); then
    printf '%-14s: %s\n' "Akun Xray" "${ONLINE_X_USERS} akun unik terverifikasi"
    printf '%-14s: %s\n' "Koneksi Xray" "${ONLINE_X_CONNECTIONS} melalui SlowDNS (${ONLINE_X_UNKNOWN} belum terpetakan)"
    if (( ONLINE_TUNNELS_AVAILABLE )); then
      printf '%-14s: %s\n' "Tunnel Xray" "${ONLINE_X_TUNNELS} identitas tunnel terverifikasi"
    fi
  fi
  if [[ -n "${ONLINE_NOTE}" ]]; then printf '%-14s: %s\n' "Keterangan" "${ONLINE_NOTE}"; fi
  return 0
}

cmd_online() {
  local user connections tunnels
  collect_online
  print_online_summary
  if [[ -n "${ONLINE_ROWS}" ]]; then
    printf '\n%-24s %-14s %s\n' "AKUN SSH" "KONEKSI SSH" "TUNNEL"
    while IFS='|' read -r user connections tunnels; do
      [[ -n "${user}" ]] || continue
      printf '%-24s %-14s %s\n' "${user}" "${connections}" "${tunnels}"
    done <<< "${ONLINE_ROWS}"
  fi
  if [[ -n "${ONLINE_X_ROWS}" ]]; then
    local proto
    printf '\n%-24s %-8s %-14s %s\n' "AKUN XRAY" "PROTOKOL" "KONEKSI" "TUNNEL"
    while IFS='|' read -r proto user connections tunnels; do
      [[ -n "${user}" ]] || continue
      printf '%-24s %-8s %-14s %s\n' "${user}" "${proto}" "${connections}" "${tunnels}"
    done <<< "${ONLINE_X_ROWS}"
  fi
  say ""
  say "Akun dihitung unik; satu akun bisa dipakai beberapa perangkat."
  say "Koneksi adalah snapshot SSH melalui SlowDNS, bukan jumlah orang/IP resolver."
  return 0
}

# sessions   : V1 untuk limit tunnel (user|cid|up|port|started).
# sessions 2 : V2 untuk limit tunnel + kuota SSH. Header membawa versi monitor
#              DNSTT (1 = binary lama tanpa byte download). Baris hidup
#              user|cid|up|port|started|down ("-" di binary lama), baris
#              E|cid|up|port|started|down|ended = stream yang sudah putus
#              (tanpa username; pemeriksa kuota memetakannya dari sampel lalu).
cmd_sessions() {
  collect_online
  (( ONLINE_AVAILABLE && ONLINE_TUNNELS_AVAILABLE )) || return 1
  if [[ "${1:-1}" == "3" ]]; then
    # V3 = V2 + baris X|protokol|akun|cid|up|port|started|down (jalur Xray).
    printf 'SC_SLOWDNS_USERS_V3|%s|%s\n' "${ONLINE_INSTANCE}" "${ONLINE_NATIVE_VERSION}"
    printf '%s' "${ONLINE_SESSION_ROWS2}" "${ONLINE_GONE_ROWS}" "${ONLINE_X_SESSION_ROWS}"
  elif [[ "${1:-1}" == "2" ]]; then
    printf 'SC_SLOWDNS_USERS_V2|%s|%s\n' "${ONLINE_INSTANCE}" "${ONLINE_NATIVE_VERSION}"
    printf '%s' "${ONLINE_SESSION_ROWS2}" "${ONLINE_GONE_ROWS}"
  else
    printf 'SC_SLOWDNS_USERS_V1|%s\n' "${ONLINE_INSTANCE}"
    printf '%s' "${ONLINE_SESSION_ROWS}"
  fi
  printf 'END\n'
}

cmd_set_lock() {
  case "${1:-}" in 0|1) ;; *) die "Gunakan set-lock 0 atau set-lock 1" ;; esac
  set_env_value SLOWDNS_AUTO_LOCK_ENABLE "$1" || die "pengaturan auto-lock gagal disimpan"
  say "Berhasil: auto-lock SlowDNS=$1. Batas mengikuti limit akun SSH; lock sementara 15 menit."
}

# Uji CPU KCP: set-kcp INTERVAL(10-50) ACK(0/1) atau set-kcp default (10 0).
# Window, MTU, kunci, dan record tidak berubah. Saat SlowDNS aktif service
# di-restart lewat setup (pengguna SlowDNS tersambung ulang otomatis); gagal =
# nilai lama dikembalikan.
cmd_set_kcp() {
  local interval ack prev_interval prev_ack version
  case "${1:-}" in
    default|reset) interval=10; ack=0 ;;
    *)
      interval="${1:-}"
      ack="${2:-}"
      if [[ ! "${interval}" =~ ^[0-9]{1,3}$ ]] || (( 10#${interval} < 10 || 10#${interval} > 50 )); then
        die "Gunakan set-kcp INTERVAL ACK (interval 10-50 ms, ACK 0/1), contoh: set-kcp 20 0, atau set-kcp default"
      fi
      interval="$((10#${interval}))"
      case "${ack}" in 0|1) ;; *) die "ACK langsung harus 0 atau 1 (contoh: set-kcp ${interval} 0)" ;; esac
      ;;
  esac
  env_val SLOWDNS_KCP_INTERVAL
  prev_interval="${REPLY}"
  env_val SLOWDNS_KCP_ACK_NODELAY
  prev_ack="${REPLY}"
  set_env_value SLOWDNS_KCP_INTERVAL "${interval}" || die "env ${SC_ENV} gagal ditulis"
  set_env_value SLOWDNS_KCP_ACK_NODELAY "${ack}" || die "env ${SC_ENV} gagal ditulis"
  load_config
  if (( ENABLED == 1 )) && ! ( cmd_setup ); then
    set_env_value SLOWDNS_KCP_INTERVAL "${prev_interval:-10}" || true
    set_env_value SLOWDNS_KCP_ACK_NODELAY "${prev_ack:-0}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "pengaturan KCP gagal diterapkan; pengaturan dikembalikan"
  fi
  say "Berhasil: KCP interval ${interval} ms, ACK langsung ${ack}. Window tetap $(kcp_window)."
  if (( ENABLED == 1 )); then
    first_line "${BIN}.version" || true
    version="${REPLY}"
    if [[ "${version}" != "$(wanted_binary_id)" ]]; then
      say "Peringatan: binary ${version:-?} belum ${DNSTT_PATCH_ID}; nilai ini baru berlaku setelah binary diperbarui."
    fi
  else
    say "SlowDNS nonaktif; nilai dipakai saat SlowDNS diaktifkan."
  fi
}

# Bind langsung UDP 53 (V.QPJ.136): set-direct on|off. Opt-in sampai terukur
# di VPS. Saat SlowDNS aktif service di-restart lewat setup (pengguna SlowDNS
# tersambung ulang otomatis); gagal = pengaturan lama dikembalikan. "off" adalah
# jalur rollback: NOTRACK dilepas dulu, lalu unit kembali persis seperti lama.
cmd_set_direct() {
  local want prev
  case "${1:-}" in
    on|1) want=1 ;;
    off|0) want=0 ;;
    *) die "Gunakan set-direct on atau set-direct off" ;;
  esac
  env_val SLOWDNS_DIRECT_BIND
  prev="${REPLY}"
  set_env_value SLOWDNS_DIRECT_BIND "${want}" || die "env ${SC_ENV} gagal ditulis"
  load_config
  if (( ENABLED == 1 )) && ! ( cmd_setup ); then
    set_env_value SLOWDNS_DIRECT_BIND "${prev:-0}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "mode bind langsung gagal diterapkan; pengaturan dikembalikan"
  fi
  service_gate_apply
  STATE_LOADED=0
  state_val DIRECT
  if (( want == 0 )); then
    say "Berhasil: bind langsung OFF. Query UDP 53 kembali lewat REDIRECT ke port ${LISTEN}."
  elif [[ -n "${REPLY}" ]]; then
    say "Berhasil: bind langsung AKTIF di ${REPLY//,/ } port ${PUBLIC_PORT} (tanpa conntrack/NAT per query)."
    say "Rollback: sc-qproject-slowdns set-direct off"
  elif (( ENABLED == 1 )); then
    say "Peringatan: disimpan, tapi belum aktif (binary belum ${DNSTT_PATCH_ID}, port 53 dipakai program lain, atau modul socket/CT tidak ada). Query tetap lewat REDIRECT."
  else
    say "SlowDNS nonaktif; mode ini dipakai saat SlowDNS diaktifkan."
  fi
}

# Batch recvmmsg/sendmmsg: set-batch on|off|N (2..64). Linux saja, opt-in.
cmd_set_batch() {
  local want prev
  case "${1:-}" in
    on|1) want=16 ;;
    off|0) want=0 ;;
    *)
      if [[ "${1:-}" =~ ^[0-9]{1,2}$ ]] && (( 10#$1 >= 2 && 10#$1 <= 64 )); then
        want="$((10#$1))"
      else
        die "Gunakan set-batch on, set-batch off, atau set-batch N (2-64)"
      fi
      ;;
  esac
  env_val SLOWDNS_UDP_BATCH
  prev="${REPLY}"
  set_env_value SLOWDNS_UDP_BATCH "${want}" || die "env ${SC_ENV} gagal ditulis"
  load_config
  if (( ENABLED == 1 )) && ! ( cmd_setup ); then
    set_env_value SLOWDNS_UDP_BATCH "${prev:-0}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "batch UDP gagal diterapkan; pengaturan dikembalikan"
  fi
  if (( want == 0 )); then
    say "Berhasil: batch UDP OFF (satu paket per syscall)."
  else
    say "Berhasil: batch UDP ${want} paket per syscall. Rollback: sc-qproject-slowdns set-batch off"
    if ! bin_has_multi_listen; then
      say "Peringatan: binary belum ${DNSTT_PATCH_ID}; nilai ini baru berlaku setelah binary diperbarui."
    fi
  fi
}

# Kapasitas antrean jawaban: set-queue N (100..8192) atau auto (per tier).
# Service di-restart lewat setup kalau unit berubah; gagal = nilai lama.
cmd_set_queue() {
  local want prev
  case "${1:-}" in
    auto|default|reset) want=auto ;;
    *)
      if [[ "${1:-}" =~ ^[0-9]{3,4}$ ]] && (( 10#$1 >= 100 && 10#$1 <= 8192 )); then
        want="$((10#$1))"
      else
        die "Gunakan set-queue N (100-8192) atau set-queue auto"
      fi
      ;;
  esac
  env_val SLOWDNS_RECORD_QUEUE
  prev="${REPLY}"
  set_env_value SLOWDNS_RECORD_QUEUE "${want}" || die "env ${SC_ENV} gagal ditulis"
  load_config
  if (( ENABLED == 1 )) && ! ( cmd_setup ); then
    set_env_value SLOWDNS_RECORD_QUEUE "${prev:-auto}" || true
    ( cmd_setup ) >/dev/null 2>&1 || true
    die "antrean jawaban gagal diterapkan; pengaturan dikembalikan"
  fi
  if [[ "${want}" == "auto" ]]; then
    say "Berhasil: antrean jawaban auto ($(record_queue) untuk VPS ini)."
  else
    say "Berhasil: antrean jawaban ${want}. Kembali ke bawaan: sc-qproject-slowdns set-queue auto"
  fi
  if (( ENABLED == 1 )) && ! bin_has_record_queue; then
    say "Peringatan: binary belum ${DNSTT_PATCH_ID}; nilai ini baru berlaku setelah binary diperbarui."
  fi
}

# Ukur CPU dnstt per jendela waktu (read-only): cpu-stat [DETIK] [JENDELA].
# CPU user/sys proses dari /proc/PID/stat, query (INPUT) dan jawaban (OUTPUT)
# dari counter rule sc-slowdns, Udp di /proc/net/snmp, conntrack, softirq dan
# steal dari /proc/stat. us/q = CPU per jawaban.
cpu_stat_sample() {
  local pid="$1" st rest u s qin qout snmp ct cpu rss
  local -a f=()
  st="$(< "/proc/${pid}/stat")" || return 1
  rest="${st##*) }"
  read -r -a f <<< "${rest}"
  u="${f[11]}"
  s="${f[12]}"
  qin="$(iptables -w 10 -L INPUT -vxn 2>/dev/null | awk -v t="/* ${TAG} */" 'index($0, t) { n += $1 } END { print n + 0 }')"
  qout="$(iptables -w 10 -L OUTPUT -vxn 2>/dev/null | awk -v t="/* ${TAG} */" 'index($0, t) { n += $1 } END { print n + 0 }')"
  snmp="$(awk '/^Udp:/ { if (!h) { for (i = 2; i <= NF; i++) k[i] = $i; h = 1 } else { for (i = 2; i <= NF; i++) v[k[i]] = $i } } END { print v["InDatagrams"] + 0, v["OutDatagrams"] + 0, v["RcvbufErrors"] + 0 }' /proc/net/snmp 2>/dev/null)"
  ct="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
  cpu="$(awk '/^cpu / { t = 0; for (i = 2; i <= NF; i++) t += $i; print t, $8, $9 }' /proc/stat)"
  rss="$(awk '/^VmRSS:/ { print $2 }' "/proc/${pid}/status" 2>/dev/null)"
  printf '%s %s %s %s %s %s %s %s %s\n' "$(date +%s.%N)" "${u}" "${s}" "${qin}" "${qout}" "${snmp:-0 0 0}" "${ct:-0}" "${cpu}" "${rss:-0}"
}

cmd_cpu_stat() {
  local total="${1:-60}" win="${2:-10}" pid clk prev cur i jam
  [[ "${total}" =~ ^[0-9]{1,5}$ && "${win}" =~ ^[0-9]{1,4}$ ]] && (( win >= 1 && total >= win )) || \
    die "Gunakan cpu-stat [DETIK] [JENDELA], contoh: cpu-stat 120 10"
  pid="$(systemctl show -p MainPID --value "${SERVICE}" 2>/dev/null)"
  [[ "${pid}" =~ ^[1-9][0-9]*$ && -r "/proc/${pid}/stat" ]] || die "dnstt-server tidak berjalan"
  clk="$(getconf CLK_TCK 2>/dev/null || echo 100)"
  printf '%-8s %6s %6s %7s %7s %7s %7s %8s %8s %6s %7s %6s %6s %6s\n' \
    jam usr% sys% q/s jwb/s us/q_u us/q_s udpIn/s udpOut/s rcvErr ct sirq% steal% rssMB
  prev="$(cpu_stat_sample "${pid}")" || die "data proses tidak terbaca"
  for (( i = 0; i < total / win; i++ )); do
    sleep "${win}"
    cur="$(cpu_stat_sample "${pid}")" || die "dnstt-server berhenti saat diukur"
    printf -v jam '%(%H:%M:%S)T' -1
    # Satu sampel = 13 kolom: waktu, utime, stime, query, jawaban, UdpIn,
    # UdpOut, RcvbufErrors, conntrack, cpu total, softirq, steal, RSS KB.
    awk -v clk="${clk}" -v jam="${jam}" '{
      dt = $14 - $1; if (dt <= 0) dt = 1
      du = ($15 - $2) / clk; ds = ($16 - $3) / clk; dq = $17 - $4; dr = $18 - $5
      q = (dr > 0 ? dr : dq); dtot = $23 - $10
      printf "%-8s %6.1f %6.1f %7.0f %7.0f %7.1f %7.1f %8.0f %8.0f %6d %7d %6.1f %6.1f %6.1f\n",
        jam, 100 * du / dt, 100 * ds / dt, dq / dt, dr / dt,
        (q > 0 ? 1e6 * du / q : 0), (q > 0 ? 1e6 * ds / q : 0), ($19 - $6) / dt, ($20 - $7) / dt, $21 - $8, $22,
        (dtot > 0 ? 100 * ($24 - $11) / dtot : 0), (dtot > 0 ? 100 * ($25 - $12) / dtot : 0), $26 / 1024
    }' <<< "${prev} ${cur}"
    prev="${cur}"
  done
}

# Ringkasan untuk layar menu SlowDNS (KEY=VALUE, satu per baris). Isinya sama
# dengan status, hanya yang perlu dipindai cepat; detail tetap di status.
cmd_brief() {
  load_config
  printf 'ENABLED=%s\n' "${ENABLED}"
  if systemctl is-active --quiet "${SERVICE}" 2>/dev/null; then echo "SERVICE=active"; else echo "SERVICE=inactive"; fi
  printf 'NS=%s\n' "${NS}"
  printf 'HC_NS=%s\n' "${HC_NS}"
  printf 'HC_NS_SAVED=%s\n' "${HC_NS_SAVED}"
  if hc_bin_ok; then echo "HC_BINARY=1"; else echo "HC_BINARY=0"; fi
  case "${SSH_ROUTE_ENABLED}${HC_ROUTE_ENABLED}" in
    10) echo "MODE=dnstt" ;;
    01) echo "MODE=hc" ;;
    11) echo "MODE=both" ;;
    *) echo "MODE=off" ;;
  esac
  if (( ENABLED && ROUTE_SSH )); then
    echo "SSH_STATE=ON"
  elif (( ENABLED && SSH_ROUTE_ENABLED )); then
    echo "SSH_STATE=OFF_SVC"
  else
    echo "SSH_STATE=OFF"
  fi
  printf 'XRAY_NS=%s\n' "${XRAY_NS}"
  if (( XRAY_ENABLED )) && [[ -n "${XRAY_NS}" ]]; then
    state_val ROUTE_XRAY
    if [[ "${REPLY}" == "1" ]]; then
      echo "XRAY_STATE=ON"
    elif (( ROUTE_XRAY == 0 )); then
      echo "XRAY_STATE=OFF_SVC"
    else
      echo "XRAY_STATE=WAIT_BIN"
    fi
  else
    echo "XRAY_STATE=OFF"
  fi
  printf 'HCX_NS=%s\n' "${HC_XRAY_NS}"
  if (( HC_XRAY_ROUTE_ENABLED )) && systemctl is-active --quiet "${HC_XRAY_SERVICE}" 2>/dev/null; then
    echo "HCX_STATE=ON"
  elif (( HC_XRAY_ROUTE_ENABLED )); then
    echo "HCX_STATE=WAIT_BIN"
  else
    echo "HCX_STATE=OFF"
  fi
  printf 'DNS=%s\n' "${PUBLIC_DNS_HINT}"
  pubkey_val
  printf 'PUBKEY=%s\n' "${REPLY}"
  state_val DIRECT
  if [[ -n "${REPLY}" ]]; then
    echo "DIRECT=ON"
  elif (( DIRECT_WANT )); then
    echo "DIRECT=WAIT"
  else
    echo "DIRECT=OFF"
  fi
  udp_batch_val
  printf 'BATCH=%s\n' "${REPLY}"
  if bin_has_record_queue; then printf 'QUEUE=%s\n' "$(record_queue)"; else echo "QUEUE=100"; fi
  first_line "${BIN}.version" || true
  printf 'BINARY=%s\n' "${REPLY}"
  env_val SLOWDNS_AUTO_LOCK_ENABLE
  if ! flag_on "${REPLY:-1}"; then
    echo "AUTOLOCK=OFF"
  else
    env_val IPLIMIT_AUTO_LOCK_ENABLE
    if flag_on "${REPLY:-1}"; then echo "AUTOLOCK=ON"; else echo "AUTOLOCK=OFF_GLOBAL"; fi
  fi
  # Data online hanya diambil saat SlowDNS aktif (butuh ss + tracker).
  if (( ENABLED == 1 )); then
    collect_online
    if (( ONLINE_AVAILABLE )); then
      printf 'ONLINE_SSH=%s\nONLINE_SSH_CONN=%s\n' "${ONLINE_USERS}" "${ONLINE_CONNECTIONS}"
      if (( ONLINE_X_ENABLED )); then printf 'ONLINE_XRAY=%s\n' "${ONLINE_X_USERS}"; fi
    fi
  fi
  return 0
}

cmd_status() {
  local svc="tidak jalan" rules="BELUM" ip version pub ack
  load_config
  if systemctl is-active --quiet "${SERVICE}" 2>/dev/null; then svc="berjalan"; fi
  state_val RULES
  if [[ "${REPLY}" == "1" ]]; then rules="TERPASANG"; fi
  state_val PUBLIC_IP
  ip="${REPLY}"
  first_line "${BIN}.version" || true
  version="${REPLY}"
  pubkey_val
  pub="${REPLY:--}"
  if (( ENABLED == 1 )); then
    printf '%-14s: %s\n' "SlowDNS" "AKTIF (service ${svc})"
  else
    printf '%-14s: %s\n' "SlowDNS" "NONAKTIF"
  fi
  printf '%-14s: %s\n' "NS SSH" "${NS:--}"
  printf '%-14s: %s\n' "Pubkey" "${pub}"
  if [[ -n "${ip}" ]]; then ip="${ip}:${PUBLIC_PORT}"; else ip="-"; fi
  printf '%-14s: %s\n' "DNS (app)" "${PUBLIC_DNS_HINT}"
  printf '%-14s: %s\n' "IP server" "${ip}"
  printf '%-14s: %s\n' "Jalur" "UDP ${PUBLIC_PORT} -> ${LISTEN} -> Dropbear 127.0.0.1:${TARGET_PORT}"
  state_val DIRECT
  if [[ -n "${REPLY}" ]]; then
    printf '%-14s: %s\n' "Bind langsung" "AKTIF ${REPLY//,/ }:${PUBLIC_PORT} tanpa conntrack (IPv6/IP lain tetap REDIRECT)"
  elif (( DIRECT_WANT )); then
    if bin_has_multi_listen; then
      printf '%-14s: %s\n' "Bind langsung" "BELUM AKTIF (port 53 dipakai program lain, atau modul socket/CT tidak ada)"
    else
      printf '%-14s: %s\n' "Bind langsung" "BELUM AKTIF (binary dnstt ${DNSTT_PATCH_ID} belum terpasang)"
    fi
  else
    printf '%-14s: %s\n' "Bind langsung" "OFF (REDIRECT ${PUBLIC_PORT} -> ${LISTEN})"
  fi
  udp_batch_val
  if (( REPLY > 0 )); then
    printf '%-14s: %s\n' "Batch UDP" "ON (${REPLY} paket per syscall)"
  else
    printf '%-14s: %s\n' "Batch UDP" "OFF"
  fi
  env_val SLOWDNS_RECORD_QUEUE
  # bin_has_record_queue menimpa REPLY, jadi mode disimpan dulu.
  if [[ "${REPLY}" =~ ^[0-9]+$ ]]; then ack="manual"; else ack="auto"; fi
  if bin_has_record_queue; then
    printf '%-14s: %s\n' "Antrean jawab" "$(record_queue) query (${ack})"
  else
    printf '%-14s: %s\n' "Antrean jawab" "100 (binary dnstt ${DNSTT_PATCH_ID} belum terpasang)"
  fi
  if (( ROUTE_SSH )); then
    printf '%-14s: %s\n' "SlowDNS SSH" "ON"
  elif (( SSH_ROUTE_ENABLED )); then
    printf '%-14s: %s\n' "SlowDNS SSH" "OFF (layanan SSH OFF di menu ON/OFF)"
  else
    printf '%-14s: %s\n' "SlowDNS SSH" "OFF"
  fi
  if (( XRAY_ENABLED )) && [[ -n "${XRAY_NS}" ]]; then
    state_val ROUTE_XRAY
    if [[ "${REPLY}" == "1" ]]; then
      printf '%-14s: %s\n' "SlowDNS Xray" "ON (NS ${XRAY_NS} -> WS VMess/VLESS/Trojan)"
    elif (( ROUTE_XRAY == 0 )); then
      printf '%-14s: %s\n' "SlowDNS Xray" "OFF (VMess/VLESS/Trojan OFF; NS ${XRAY_NS})"
    else
      printf '%-14s: %s\n' "SlowDNS Xray" "BELUM AKTIF (binary dnstt ${DNSTT_PATCH_ID} belum terpasang)"
    fi
  else
    printf '%-14s: %s\n' "SlowDNS Xray" "OFF${XRAY_NS:+ (NS ${XRAY_NS})}"
  fi
  cmd_hc_status
  printf '%-14s: %s\n' "Aturan UDP 53" "${rules}"
  printf '%-14s: %s\n' "MTU / RAM" "${MTU} / $(memory_max)"
  kcp_ack_nodelay_val
  if [[ "${REPLY}" == "1" ]]; then ack="langsung"; else ack="biasa"; fi
  kcp_interval_val
  printf '%-14s: %s\n' "KCP" "interval ${REPLY} ms, ACK ${ack}, window $(kcp_window)"
  printf '%-14s: %s\n' "Binary" "${version:-belum terpasang}"
  collect_online
  print_online_summary
}

# Query dari luar yang sampai ke dnstt: REDIRECT (entri conntrack baru) +
# NOTRACK bind langsung. Dipakai "check" untuk melihat delegasi NS.
nat_counter() {
  local nat raw
  nat="$(iptables -w 10 -t nat -L "${CHAIN}" -n -v -x 2>/dev/null | awk '/REDIRECT/ { s += $1 } END { print s + 0 }')"
  raw="$(iptables -w 10 -t raw -L "${RAW_PRE}" -n -v -x 2>/dev/null | awk '/CT/ { s += $1 } END { print s + 0 }')"
  printf '%s\n' "$(( ${nat:-0} + ${raw:-0} ))"
}

# Query TXT acak lewat DoH Google dan Cloudflare. Kalau delegasi NS benar,
# resolver publik mengirim query itu ke VPS ini dan penghitung rule naik.
cmd_check() {
  local rc=0 ns
  local -a domains=()
  load_config
  if (( SSH_ROUTE_ENABLED )) && [[ -n "${NS}" ]]; then domains+=("${NS}"); fi
  if [[ -n "${XRAY_NS}" ]]; then domains+=("${XRAY_NS}"); fi
  if (( HC_ROUTE_ENABLED )); then domains+=("${HC_NS}"); fi
  (( ENABLED && ${#domains[@]} )) || die "SlowDNS belum aktif"
  command -v curl >/dev/null 2>&1 || die "curl tidak tersedia"
  for ns in "${domains[@]}"; do
    check_delegation "${ns}" || rc=1
  done
  if (( rc )); then
    say "Cek record NS dan A record tujuannya (tanpa proxy Cloudflare), dan firewall"
    say "panel provider untuk UDP 53. Record baru bisa butuh beberapa menit sampai beberapa jam."
  fi
  return "${rc}"
}

check_delegation() {
  local ns="$1" before after label url
  before="$(nat_counter)"
  label="cek$(date +%s)$(( RANDOM % 1000 ))"
  for url in "https://dns.google/resolve?name=${label}a.${ns}&type=TXT" \
             "https://cloudflare-dns.com/dns-query?name=${label}b.${ns}&type=TXT"; do
    curl -fsS --connect-timeout 5 --max-time 12 -H 'accept: application/dns-json' "${url}" >/dev/null 2>&1 || true
  done
  sleep 1
  after="$(nat_counter)"
  if (( after > before )); then
    say "Berhasil: query DNS untuk ${ns} dari resolver publik sampai ke VPS ini. Delegasi NS sudah benar."
    return 0
  fi
  say "Gagal: query untuk ${ns} belum sampai ke VPS ini."
  return 1
}

cmd_clear() {
  ENABLED=0
  load_config
  ENABLED=0
  systemctl disable --now "${SERVICE}" >/dev/null 2>&1 || true
  hc_remove_unit || true
  rm -f "${UNIT_FILE}"
  systemctl daemon-reload >/dev/null 2>&1 || true
  RULES_CHANGED=0
  clear_tool iptables
  clear_tool ip6tables
  if (( RULES_CHANGED )); then persist_rules; fi
  rm -f "${STATE_FILE}" "${BIN}" "${BIN}.version" "${BIN}.new" "${HC_BIN}" "${HC_KEY_DIR}/domain"
  userdel "${SVC_USER}" >/dev/null 2>&1 || true
  groupdel "${SVC_USER}" >/dev/null 2>&1 || true
  # Kunci di ${KEY_DIR} disimpan supaya install ulang memakai pubkey yang sama.
}

acquire_lock() {
  command -v flock >/dev/null 2>&1 || return 0
  { exec 9>"${LOCK_FILE}"; } 2>/dev/null || return 0
  if [[ "${1:-}" == "try" ]]; then
    # Watchdog tidak menunggu build/setup yang sedang jalan.
    flock -n 9 || exit 0
  else
    flock -w 60 9 || die "proses SlowDNS lain sedang berjalan"
  fi
}

case "${1:-status}" in
  setup) acquire_lock; cmd_setup ;;
  apply)
    if apply_noop; then exit 0; fi
    acquire_lock try
    cmd_apply
    ;;
  enable) acquire_lock; cmd_enable "${2:-}" ;;
  disable) acquire_lock; cmd_disable ;;
  set-ns) acquire_lock; cmd_set_ns "${2:-}" ;;
  regen-key) acquire_lock; cmd_regen_key ;;
  set-key) acquire_lock; cmd_set_key ;;
  status) cmd_status ;;
  brief) cmd_brief ;;
  online) cmd_online ;;
  sessions) cmd_sessions "${2:-1}" ;;
  set-lock) acquire_lock; cmd_set_lock "${2:-}" ;;
  set-kcp) acquire_lock; cmd_set_kcp "${2:-}" "${3:-}" ;;
  set-direct) acquire_lock; cmd_set_direct "${2:-}" ;;
  set-batch) acquire_lock; cmd_set_batch "${2:-}" ;;
  set-queue) acquire_lock; cmd_set_queue "${2:-}" ;;
  cpu-stat) load_config; cmd_cpu_stat "${2:-60}" "${3:-10}" ;;
  xray-enable) acquire_lock; cmd_xray_enable "${2:-}" ;;
  xray-disable) acquire_lock; cmd_xray_disable ;;
  set-xray-ns) acquire_lock; cmd_set_xray_ns "${2:-}" ;;
  set-mode) acquire_lock; cmd_set_mode "${2:-}" "${3:-}" "${4:-}" "${5:-}" ;;
  hc-enable) acquire_lock; cmd_hc_enable "${2:-}" "${3:-}" ;;
  hc-disable) acquire_lock; cmd_hc_disable ;;
  hcx-enable) acquire_lock; cmd_hcx_enable "${2:-}" ;;
  hcx-disable) acquire_lock; cmd_hcx_disable ;;
  hc-status) cmd_hc_status ;;
  ssh-route) acquire_lock; cmd_ssh_route "${2:-}" ;;
  records) load_config; cmd_records ;;
  suggest)
    load_config
    if [[ "${2:-}" == "xray" ]]; then suggest_xray_ns "${DOMAIN_MAIN}"; else suggest_ns "${DOMAIN_MAIN}"; fi
    echo
    ;;
  check) cmd_check ;;
  info) cat "${STATE_FILE}" 2>/dev/null || true ;;
  clear) acquire_lock; cmd_clear ;;
  *)
    echo "Usage: sc-qproject-slowdns {setup|apply|enable [NS]|disable|set-ns NS|regen-key|set-key|status|brief|online|sessions [2|3]|set-lock 0/1|set-kcp INTERVAL ACK|set-direct on/off|set-batch on/off/N|set-queue N/auto|cpu-stat [DETIK] [JENDELA]|xray-enable [NS]|xray-disable|set-xray-ns NS|ssh-route on/off|set-mode dnstt|hc|both [NS_DNSTT] [NS_HC] [ARCHIVE]|hc-enable NS [ARCHIVE]|hc-disable|hc-status|records|suggest [xray]|check|info|clear}"
    exit 1
    ;;
esac
SLOWDNS_EOF
  bash -n /usr/local/sbin/sc-qproject-slowdns
  chmod 700 /usr/local/sbin/sc-qproject-slowdns
}

setup_slowdns() {
  install_slowdns_manager || return 0
  if ! /usr/local/sbin/sc-qproject-slowdns setup; then
    log "PERINGATAN: SlowDNS belum bisa diterapkan; cek menu Tools > SlowDNS."
  fi
  return 0
}
