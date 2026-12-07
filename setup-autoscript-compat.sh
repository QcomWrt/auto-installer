#!/usr/bin/env bash
# SC_ENDPOINT_FALLBACKS=1
set -euo pipefail
# @@LOADER_BEGIN@@
# ------------------------------------------------------------------------------
# Pemuatan bagian skrip (lib/*.sh). Semua fungsi didefinisikan dulu, sebelum
# kode top-level berjalan. Urutan ini sama dengan skrip asli.
SC_BUNDLE_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
for _sc_part in "${SC_BUNDLE_DIR}"/lib/*.sh; do
  if [[ ! -f "${_sc_part}" ]]; then
    echo "Bagian skrip tidak ditemukan di ${SC_BUNDLE_DIR}/lib. Pastikan folder lib/ ikut disalin." >&2
    exit 1
  fi
  # shellcheck source=/dev/null
  source "${_sc_part}"
done
unset _sc_part
# ------------------------------------------------------------------------------
# @@LOADER_END@@

# AutoScript kompatibel BotVPN/Potato
# Target OS: Debian 12+ / Ubuntu 20.04+ (22.04 / 24.04 / 26.04 kompatibel)
#
# Fitur:
# - SSH
# - VMess / VLESS / Trojan (Xray + Nginx + Let's Encrypt)
# - Payload injector HTTPUpgrade /upvmess, /upvless, /uptrojan (shim Go)
# - UDP/ZIVPN (jika binary zivpn tersedia)
# - HTTP API kompatibel endpoint /vps/* yang dipakai bot
# - Database kompatibel potato.db untuk summary API
#
# Env opsional:
#   DOMAIN=example.com
#   EMAIL=admin@example.com
#   API_AUTH_TOKEN=token-rahasia
#   WILDCARD_ENABLE=0                           (opsional, 1=aktif wildcard cert DNS-01)
#   WILDCARD_BASE_DOMAIN=example.com            (opsional, wajib saat wildcard aktif)
#   WILDCARD_CF_EMAIL=                          (opsional, email Cloudflare untuk Global API Key)
#   WILDCARD_CF_API_KEY=                        (opsional, Global API Key Cloudflare)
#   WILDCARD_BUG_PREFIX=support.zoom.us         (opsional legacy, hasil: support.zoom.us.DOMAIN)
#   WILDCARD_BUG_PREFIXES=support.zoom.us,ava.game
#   WILDCARD_XRAY_HOST=                         (opsional legacy, exact alias host Xray)
#   WILDCARD_XRAY_HOSTS=                        (opsional, exact alias host Xray dipisah koma)
#   XRAY_PUBLIC_HOST=                           (opsional legacy, alias host pertama)
#   XRAY_FRONT_DOMAIN=support.zoom.us           (opsional, server address bug/front domain)
#   XRAY_FRONT_DOMAINS=support.zoom.us          (opsional, bug dipisah koma; TLS pakai SNI bug + Host alias)
#   UPDATE_SCRIPT_URL=https://<domain-bot>/scqproject/payload/scripts/setup-autoscript-compat.sh
#   AUTO_INSTALL_SUMMARY_API=1                   (opsional, 1=auto install summary API saat install SC)
#   API_DOCS_ENABLE=0                           (opsional, 1=aktifkan web dokumentasi API)
#   BACKUP_WEB_ENABLE=0                         (opsional, 1=aktifkan web backup/restore di /vps/backup-ui)
#   SUMMARY_API_SETUP_URL=https://<domain-bot>/scqproject/payload/scripts/setup-summary-api.sh
#   ZIVPN_BIN_URL=https://.../zivpn-linux-amd64   (opsional)
#   ZIVPN_RELEASE_TAG=udp-zivpn_1.4.9             (opsional, default dari repo zahidbd2/udp-zivpn)
#   ZIVPN_SERVICE_NAME=zivpn
#   ZIVPN_RELOAD_ON_AUTH_CHANGE=0                (opsional, legacy: 1=restart, 0=tanpa restart)
#   ZIVPN_AUTH_APPLY_MODE=reload-restart         (opsional: none|reload|restart|reload-restart)
#   ZIVPN_AUTH_MODE=http                         (opsional: http|passwords)
#   ZIVPN_HTTP_AUTH_URL=                         (opsional, default: http://127.0.0.1:${API_PORT}/internal/zivpn-auth?token=...)
#   ZIVPN_HTTP_AUTH_TOKEN=                       (opsional, default mengikuti API_AUTH_TOKEN)
#   ZIVPN_LIVE_TTL_SECONDS=300                   (opsional, TTL session live ZIVPN di API)
#   ZIVPN_ACTIVE_WINDOW_SECONDS=90               (opsional, jendela aktif ZIVPN di checker)
#   ZIVPN_HANDOFF_GRACE_SECONDS=90               (opsional, toleransi perpindahan IP seluler)
#   ZIVPN_LISTEN_PORT=5667
#   ZIVPN_DNAT_RANGE=6000:19999
#   ZIVPN_EXTRA_UDP_PORTS=553                  (opsional, port UDP tambahan yang di-DNAT ke ZIVPN)
#   ZIVPN_DNAT_IFACE=eth0                          (opsional, default auto-detect)
#   UDPCUSTOM_BIN_URL=https://raw.github.com/http-custom/udp-custom/main/bin/udp-custom-linux-amd64
#   UDPCUSTOM_SERVICE_NAME=sc-qproject-udpcustom
#   UDPCUSTOM_LISTEN_PORT=5667
#   UDPCUSTOM_DNAT_RANGE=                        (legacy, tidak dipakai; port range UDP Custom selalu 1:65535)
#   UDPCUSTOM_DNAT_AUTO_RANGE=                  (opsional legacy, default kosong/tidak dipakai)
#   UDPCUSTOM_DEFAULT_USER=freeudphc
#   SSHWS_UDPGW_PORTS=7300,7200                (opsional, port TCP badvpn-udpgw untuk SSH/SSHWS)
#   SSHWS_UDPGW_SINGLE_PROCESS=1               (opsional, satu proses + alias port; fallback otomatis)
#   SSHWS_UDPGW_MAX_CLIENTS=auto               (opsional, hemat RAM; auto by RAM/vCPU)
#   SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT=auto (opsional, koneksi UDP per client badvpn)
#   SSHWS_UDPGW_MEMORY_MAX=auto                (opsional, batas RAM per service badvpn)
#   SSHWS_UDPGW_BIND_ADDR=127.0.0.1             (opsional, jangan buka protokol UDPGW mentah ke publik)
#   SSHWS_UDPGW_CLIENT_SNDBUF=262144            (opsional, buffer TCP per client untuk kurangi backpressure)
#   SSHWS_ACCOUNT_SESSION_HARD_LIMIT=auto       (opsional, batas sesi SSHWS per akun termasuk limitip=0)
#   SSH_TUNNEL_SHELL=/usr/local/sbin/sc-qproject-tunnel-shell (tunnel-only, tahan sesi HTTP Custom tanpa shell VPS)
#   SSH_TUNNEL_BLOCK_OUTBOUND_SSH=0            (0=default, akun tunnel BOLEH konek ke port SSH.
#                                               Kalau 1, hanya pengguna Xray yang terblokir karena
#                                               Xray jalan sebagai user nobody, sedangkan forwarding
#                                               dropbear jalan sebagai root sehingga lolos.)
#   SSH_TUNNEL_BLOCK_OUTBOUND_PORTS=22,2222     (port keluar yang diblok untuk UID non-root)
#   TUNNEL_ABUSE_GUARD_ENABLE=1                (blok port abuse untuk UID non-root: RDP/VNC/SMB/SMTP)
#   TUNNEL_ABUSE_BLOCK_TCP_PORTS=3389,5900,5901,5902,445,135,139,25,465,587
#   ACTIVE_UDP_BACKEND=zivpn                       (pilihan: zivpn|udpcustom)
#   DROPBEAR_PORT=109
#   DROPBEAR_ALT_PORT=143
#   DROPBEAR_VERSION=2019.78
#   DROPBEAR_KEEPALIVE_SECONDS=30               (opsional, keepalive server SSH agar NAT HP tidak idle)
#   DROPBEAR_IDLE_TIMEOUT_SECONDS=0             (opsional, 0=tidak putus karena idle)
#   SERVICE_HEALTH_INTERVAL_MINUTES=5           (opsional, interval watchdog service inti; 0=sekali saat boot saja)
#   SERVICE_HEALTH_REPAIR_COOLDOWN_MINUTES=15   (opsional, jeda minimal restart ulang unit yang sama oleh watchdog)
#   TELEGRAM_BOT_TOKEN=123456:ABC...            (opsional, notif aksi menu ke Telegram)
#   TELEGRAM_CHAT_ID=-1001234567890             (opsional)
#   BOT_PANEL_ENABLE=0                          (opsional, 1=bot Telegram jualan akun aktif)
#   BOT_PANEL_TOKEN=                            (opsional, token bot jualan; terpisah dari TELEGRAM_BOT_TOKEN notif)
#   BOT_PANEL_ADMIN_IDS=                        (opsional, ID Telegram admin bot jualan, pisah koma)
#   BOT_PANEL_MEMORY_MAX=128M                   (opsional, batas RAM service Bot Panel)
#   SLOWDNS_ENABLE=0                            (opsional, 1=SlowDNS/DNSTT aktif; butuh record NS, atur di menu Tools)
#   SLOWDNS_NS_DOMAIN=                          (domain tunnel yang didelegasikan ke VPS, contoh ns-sg.domain.com)
#   SLOWDNS_LISTEN_PORT=5300                    (opsional, port UDP lokal dnstt; UDP 53 publik dialihkan ke sini)
#   SLOWDNS_MTU=1232                            (opsional, batas ATAS ukuran respons DNS; app ber-buffer kecil tetap diterima)
#   SLOWDNS_MEMORY_MAX=auto                     (opsional, batas RAM service SlowDNS; auto 128M di VPS 1 GB)
#   SLOWDNS_KCP_INTERVAL=10                     (opsional, interval KCP 10-50 ms untuk uji CPU; default 10)
#   SLOWDNS_KCP_ACK_NODELAY=0                   (opsional, 1=ACK KCP dikirim langsung; default 0)
#   SLOWDNS_DIRECT_BIND=0                       (opsional, 1=dnstt bind langsung UDP 53 tanpa conntrack/NAT)
#   SLOWDNS_UDP_BATCH=0                         (opsional, batch recvmmsg/sendmmsg: 0=mati, 2-64 paket)
#   SLOWDNS_RECORD_QUEUE=auto                   (opsional, antrean jawaban DNS 100-8192; auto 512/1024/2048 per tier VPS)
#   SLOWDNS_AUTO_LOCK_ENABLE=1                  (batas tunnel aktif mengikuti limit akun SSH; lock sementara 15 menit)
#   SLOWDNS_SSH_ENABLE=1                        (jalur DNSTT/q-slows(QTUN))
#   SLOWDNS_HC_ENABLE=                          (jalur HTTP Custom; kosong mengikuti setelan lama)
#   SLOWDNS_HC_USE_PRIMARY=0                    (mode HC saja memakai NS dan kunci utama)
#   SLOWDNS_HC_PACKAGE_URL=https://raw.githubusercontent.com/<user>/<repo>/main/slowdns-linux-amd64.tar.gz
#                                               (paket HC dari GitHub; hash diverifikasi)
#   SLOWDNS_XRAY_ENABLE=0                       (1 = SlowDNS Xray lewat domain NS kedua, atur di menu Tools)
#   SLOWDNS_XRAY_NS_DOMAIN=                     (domain NS kedua untuk VMess/VLESS/Trojan, beda dengan NS SSH)
#   SLOWDNS_BIN_URL= / SLOWDNS_BIN_SHA256=      (opsional, binary dnstt-server siap pakai; default build dari source)
#   BOT_ACCOUNT_EVENT_WEBHOOK_URL=              (opsional, endpoint bot pembuat akun untuk event multi-login)
#   BOT_ACCOUNT_EVENT_WEBHOOK_TOKEN=            (opsional, default otomatis pakai AUTH_TOKEN/API_AUTH_TOKEN server)
#   AUTO_BACKUP_ENABLE=1                         (opsional, 1=aktif timer backup harian)
#   AUTO_REBOOT_ENABLE=0                         (opsional, 1=aktif reboot berkala; default nonaktif)
#   AUTO_REBOOT_INTERVAL_MINUTES=1440            (opsional, interval auto reboot jika diaktifkan)
#   AUTO_REBOOT_SCHEDULE_MODE=interval           (opsional: interval|daily_wib)
#   AUTO_REBOOT_WIB_HOUR=3                       (opsional, jam reboot harian WIB 0-23)
#   UPDATE_SCRIPT_URLS=https://api1/.../setup-autoscript-compat.sh,https://api2/... (auto fallback)
#   SUMMARY_API_SETUP_URLS=https://api1/.../setup-summary-api.sh,https://api2/... (auto fallback)
#   GOD_UPDATE_CHECK_INTERVAL_MINUTES=5          (jalur update wajib admin; tidak ikut sakelar auto-update user)
#   GOD_UPDATE_RETRY_COOLDOWN_MINUTES=15         (jeda retry jika update wajib gagal/ACK terputus)
#   AUTO_BACKUP_DIR=/root/backup-sc-qproject      (opsional)
#   AUTO_BACKUP_KEEP_DAYS=7                      (opsional)
#   ONLINE_NOTIFY_ENABLE=1                       (opsional, 1=kirim notifikasi akun online berkala)
#   ONLINE_NOTIFY_INTERVAL_HOURS=3               (opsional, interval notifikasi online dalam jam)
#   ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS=300      (opsional, jendela realtime XRAY dalam detik)
#   SSH_HC_AUTH_LOOKBACK_HOURS=24                 (opsional, recovery mapping sesi SSH setelah reboot/update)
#   XRAY_LIVE_RECOVERY_HOURS=72                   (opsional, recovery mapping socket Xray setelah reboot/update)
#   XRAY_LIVE_NATIVE_POLL_SECONDS=15              (opsional, cache query native online Xray agar tetap ringan)
#   RESOURCE_AUTOTUNE_ENABLE=1                   (opsional, 1=auto tune RAM/CPU service dan capacity analyzer)
#   RESOURCE_TARGET_USAGE_PERCENT=85             (opsional, target maksimum RAM/CPU sebelum dianggap penuh)
#   RESOURCE_AUTOTUNE_INTERVAL_MINUTES=15        (opsional, interval analyzer kapasitas)
#   RESOURCE_CAPACITY_STATE_FILE=/var/lib/sc-qproject/capacity.env
#   EXPIRED_ACCOUNT_RETENTION_DAYS=30            (akun expired dihapus permanen setelah masa recovery)
#   IPLIMIT_CHECK_INTERVAL_MINUTES=3             (opsional, interval checker iplimit dalam menit)
#   IPLIMIT_LOCK_MINUTES=15                      (opsional, durasi lock sementara dalam menit)
#   IPLIMIT_LOCK_HISTORY_RETENTION_DAYS=90       (opsional, retensi riwayat lock permanen)
#   IPLIMIT_AUTO_LOCK_ENABLE=1                   (opsional, 1=auto lock aktif, 0=monitor only)
#   QUOTA_LOCK_ENABLE=1                          (opsional, 1=lock akun saat quota habis)
#   IPLIMIT_AUTO_TUNE=1                          (opsional, 1=otomatis tuning berbasis RAM/vCPU)
#   IPLIMIT_DEBUG=0                              (opsional, 0=hemat log, 1=debug detail)
#   DROPBEAR_LOG_MAX_LINES=auto                  (opsional, auto by specs jika IPLIMIT_AUTO_TUNE=1)
#   DROPBEAR_RECENT_LOG_MAX_LINES=auto           (opsional, auto by specs jika IPLIMIT_AUTO_TUNE=1)
#   UDPHC_LOG_LINES_HISTORY=auto                 (opsional, auto by specs jika IPLIMIT_AUTO_TUNE=1)
#   UDPHC_LOG_LINES_REALTIME=auto                (opsional, auto by specs jika IPLIMIT_AUTO_TUNE=1)
#   UDPHC_LOG_LINES_CHECKER=auto                 (opsional, auto by specs jika IPLIMIT_AUTO_TUNE=1)
#   XRAY_BLOCK_TCP_PORTS=80,443                  (opsional, port TCP yang diblok saat lock tmp xray)
#   XRAY_RECENT_WINDOW_MINUTES=5                 (opsional, jendela menit log xray untuk kandidat multi-login)
#   XRAY_ACTIVE_WINDOW_SECONDS=60                (opsional, jendela detik untuk kandidat IP aktif xray)
#   XRAY_MIN_HITS_PER_IP=2                       (opsional, minimal hit/log per IP pada jendela aktif)
#   XRAY_REAL_IP_ENABLE=0                        (canary: 1=teruskan IP asli HAProxy->Nginx->Xray)
#   XRAY_XHTTP_ENABLE=0                          (opsional: 1=aktifkan inbound XHTTP VLESS di /xhvless)
#   XRAY_MULTIPATH_ENABLE=1                      (path WS bebas untuk VMess/VLESS/Trojan; 0=hanya path standar)
#   EXTRA_TLS_PORTS=8443,2053,2083,2087,2096     (port TLS tambahan -> 443; off=mati, port yang dipakai program lain dilewati)
#   EXTRA_NTLS_PORTS=8080,8880,2052,2082,2086,2095 (port NTLS tambahan -> 80; off=mati)
#   TUNNEL_LOCAL_GUARD_ENABLE=1                  (akun VPN tidak bisa menjangkau layanan lokal VPS, jaringan privat, dan metadata provider)
#   TUNNEL_ADMIN_SSH_ALLOW=1                     (pemilik VPS tetap bisa SSH ke VPS ini sambil konek VPN lewat VPS yang sama; dibatasi 4 koneksi/menit; 0=tolak)
#   SSH_BRUTE_GUARD_ENABLE=1                     (batas koneksi baru ke sshd per IP: 15/menit, burst 30)
#   SSHD_HARDEN_ENABLE=1                         (sshd: forwarding hanya lokal, tanpa X11/tun, LoginGraceTime 30)
#   SERVICE_SSH_ENABLE=1                         (menu ON/OFF LAYANAN: 0=tolak SSH-WS/SSL/Dropbear; sshd 22 tetap buka)
#   SERVICE_VMESS_ENABLE=1                       (0=tolak trafik VMess tanpa restart Xray)
#   SERVICE_VLESS_ENABLE=1                       (0=tolak trafik VLESS termasuk XHTTP)
#   SERVICE_TROJAN_ENABLE=1                      (0=tolak trafik Trojan)
#   SERVICE_UDP_ENABLE=1                         (0=tolak ZIVPN/UDP Custom)
#   XRAY_MIRROR_BASE=                            (opsional, base URL mirror binary Xray, mis. https://installer.domain/xray)
#   XRAY_VERSION=                                (opsional, pin versi Xray, mis. v26.3.27)
#   XRAY_LIVE_IP_TTL_SECONDS=90                  (retensi histori IP monitor; bukan jumlah socket/perangkat)
#   Catatan monitor Xray: socket aktif bukan jumlah perangkat. IP loopback proxy
#   tidak pernah dihitung sebagai IP pengguna.
#   XRAY_PATHS_VMESS=/vmess                      (opsional, multi path dipisah koma)
#   XRAY_PATHS_VLESS=/vless                      (opsional, multi path dipisah koma)
#   XRAY_PATHS_TROJAN=/trojan                    (opsional, multi path dipisah koma)
#   NETWORK_COMPAT_ENABLE=0                      (opsional, 1=prefer IPv4 + mitigasi MTU black-hole)
#   NETWORK_TCP_MSS=1360                         (opsional, MSS maksimum koneksi TCP tunnel)
#   DNS_GUARD_ENABLE=1                           (opsional, perbaiki resolver hanya setelah tes DNS gagal 2x)
#   DNS_GUARD_INTERVAL_MINUTES=10                (opsional, interval health-check DNS ringan)
#   XRAY_OUTBOUND_DOMAIN_STRATEGY=UseIPv4        (opsional: AsIs|UseIP|UseIPv4|UseIPv6)
#   SSHWS_READER_BUFFER_KB=16                    (opsional, buffer per koneksi SSHWS; 16 hemat RAM, max 64)
#   SSHWS_TCP_KEEPALIVE_SECONDS=30               (opsional, keepalive TCP mux SSHWS)
#   SC_API_MEMORY_MAX=auto                       (opsional, batas RAM service API; auto by RAM/vCPU)
#   SSHWS_SERVICE_MEMORY_MAX=auto                (opsional, batas RAM service SSHWS mux; auto by RAM/vCPU)
#   HAPROXY_TCPLOG_ENABLE=0                      (opsional, 1=log TCP detail; 0=hemat CPU/disk)
#   HAPROXY_SERVICE_LIMIT_NOFILE=auto            (opsional, limit FD HAProxy auto by RAM/vCPU)
#   HAPROXY_MAXCONN=auto                         (opsional, batas koneksi HAProxy auto by RAM/vCPU)
#   HAPROXY_NBTHREAD=auto                        (opsional, thread HAProxy auto by RAM/vCPU)
#   VMESS_BUG_PROFILE_ADDRESS=                   (opsional, contoh: nusa-stb1.retrivip.xyz)
#   VMESS_BUG_PROFILE_SNI=                       (opsional, contoh: dfsuporte.garena.com)
#   VMESS_BUG_PROFILE_HOST=                      (opsional, default mengikuti ADDRESS)
#   VMESS_BUG_PROFILE_ALLOW_INSECURE=1           (opsional, 1=true 0=false)
#   DB_PATH=/usr/sbin/potatonc/potato.db
#   APP_DIR=/opt/sc-qproject

DOMAIN="${DOMAIN:-}"
EMAIL="${EMAIL:-}"
API_AUTH_TOKEN="${API_AUTH_TOKEN:-}"
AUTH_TOKEN="${AUTH_TOKEN:-}"
INSTALL_AUTH_TOKEN="${INSTALL_AUTH_TOKEN:-}"
WILDCARD_ENABLE="${WILDCARD_ENABLE:-0}"
WILDCARD_BASE_DOMAIN="${WILDCARD_BASE_DOMAIN:-}"
WILDCARD_CF_API_TOKEN="${WILDCARD_CF_API_TOKEN:-}"
WILDCARD_CF_EMAIL="${WILDCARD_CF_EMAIL:-}"
WILDCARD_CF_API_KEY="${WILDCARD_CF_API_KEY:-}"
WILDCARD_BUG_PREFIX="${WILDCARD_BUG_PREFIX:-}"
WILDCARD_BUG_PREFIXES="${WILDCARD_BUG_PREFIXES:-}"
WILDCARD_XRAY_HOST="${WILDCARD_XRAY_HOST:-}"
WILDCARD_XRAY_HOSTS="${WILDCARD_XRAY_HOSTS:-}"
XRAY_PUBLIC_HOST="${XRAY_PUBLIC_HOST:-}"
XRAY_FRONT_DOMAIN="${XRAY_FRONT_DOMAIN:-}"
XRAY_FRONT_DOMAINS="${XRAY_FRONT_DOMAINS:-}"
SCRIPT_VERSION="${SC_SCRIPT_VERSION_OVERRIDE:-V.QPJ.152}"
UPDATE_SCRIPT_URL="${UPDATE_SCRIPT_URL:-https://github.com/QcomWrt/auto-installer/releases/download/latest/setup-autoscript-compat.sh}"
UPDATE_SCRIPT_URLS="${UPDATE_SCRIPT_URLS:-${UPDATE_SCRIPT_URL:-}}"
AUTO_INSTALL_SUMMARY_API="${AUTO_INSTALL_SUMMARY_API:-1}"
API_DOCS_ENABLE="${API_DOCS_ENABLE:-0}"
BACKUP_WEB_ENABLE="${BACKUP_WEB_ENABLE:-0}"
SUMMARY_API_SETUP_URL="${SUMMARY_API_SETUP_URL:-}"
SUMMARY_API_SETUP_URLS="${SUMMARY_API_SETUP_URLS:-${SUMMARY_API_SETUP_URL:-}}"
DB_PATH="${DB_PATH:-/usr/sbin/potatonc/potato.db}"
APP_DIR="${APP_DIR:-/opt/sc-qproject}"
API_PORT="${API_PORT:-8088}"
ZIVPN_BIN_URL="${ZIVPN_BIN_URL:-}"
ZIVPN_RELEASE_TAG="${ZIVPN_RELEASE_TAG:-udp-zivpn_1.4.9}"
ZIVPN_SERVICE_NAME="${ZIVPN_SERVICE_NAME:-zivpn}"
ZIVPN_RELOAD_ON_AUTH_CHANGE="${ZIVPN_RELOAD_ON_AUTH_CHANGE:-0}"
ZIVPN_AUTH_APPLY_MODE="${ZIVPN_AUTH_APPLY_MODE:-reload-restart}"
ZIVPN_AUTH_MODE="${ZIVPN_AUTH_MODE:-http}"
ZIVPN_HTTP_AUTH_URL="${ZIVPN_HTTP_AUTH_URL:-}"
ZIVPN_HTTP_AUTH_TOKEN="${ZIVPN_HTTP_AUTH_TOKEN:-}"
ZIVPN_LIVE_TTL_SECONDS="${ZIVPN_LIVE_TTL_SECONDS:-300}"
ZIVPN_ACTIVE_WINDOW_SECONDS="${ZIVPN_ACTIVE_WINDOW_SECONDS:-90}"
ZIVPN_HANDOFF_GRACE_SECONDS="${ZIVPN_HANDOFF_GRACE_SECONDS:-90}"
ZIVPN_LISTEN_PORT="${ZIVPN_LISTEN_PORT:-5667}"
ZIVPN_DNAT_RANGE="${ZIVPN_DNAT_RANGE:-6000:19999}"
ZIVPN_EXTRA_UDP_PORTS="${ZIVPN_EXTRA_UDP_PORTS:-553}"
ZIVPN_DNAT_IFACE="${ZIVPN_DNAT_IFACE:-}"
UDPCUSTOM_BIN_URL="${UDPCUSTOM_BIN_URL:-https://raw.github.com/http-custom/udp-custom/main/bin/udp-custom-linux-amd64}"
UDPCUSTOM_SERVICE_NAME="${UDPCUSTOM_SERVICE_NAME:-sc-qproject-udpcustom}"
UDPCUSTOM_LISTEN_PORT="${UDPCUSTOM_LISTEN_PORT:-5667}"
UDPCUSTOM_DNAT_RANGE="${UDPCUSTOM_DNAT_RANGE:-}"
UDPCUSTOM_DNAT_AUTO_RANGE="${UDPCUSTOM_DNAT_AUTO_RANGE:-}"
UDPCUSTOM_DEFAULT_USER="${UDPCUSTOM_DEFAULT_USER:-freeudphc}"
SSHWS_UDPGW_PORTS="${SSHWS_UDPGW_PORTS:-7300,7200}"
SSHWS_UDPGW_SINGLE_PROCESS="${SSHWS_UDPGW_SINGLE_PROCESS:-1}"
SSHWS_UDPGW_MAX_CLIENTS="${SSHWS_UDPGW_MAX_CLIENTS:-auto}"
SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT="${SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT:-auto}"
SSHWS_UDPGW_MEMORY_MAX="${SSHWS_UDPGW_MEMORY_MAX:-auto}"
SSHWS_UDPGW_BIND_ADDR="${SSHWS_UDPGW_BIND_ADDR:-127.0.0.1}"
SSHWS_UDPGW_CLIENT_SNDBUF="${SSHWS_UDPGW_CLIENT_SNDBUF:-262144}"
SSHWS_ACCOUNT_SESSION_HARD_LIMIT="${SSHWS_ACCOUNT_SESSION_HARD_LIMIT:-auto}"
SSH_TUNNEL_SHELL="${SSH_TUNNEL_SHELL:-/usr/local/sbin/sc-qproject-tunnel-shell}"
SSH_TUNNEL_BLOCK_OUTBOUND_SSH="${SSH_TUNNEL_BLOCK_OUTBOUND_SSH:-0}"
SSH_TUNNEL_BLOCK_OUTBOUND_PORTS="${SSH_TUNNEL_BLOCK_OUTBOUND_PORTS:-22,2222}"
TUNNEL_ABUSE_GUARD_ENABLE="${TUNNEL_ABUSE_GUARD_ENABLE:-1}"
TUNNEL_ABUSE_BLOCK_TCP_PORTS="${TUNNEL_ABUSE_BLOCK_TCP_PORTS:-3389,5900,5901,5902,445,135,139,25,465,587}"
ACTIVE_UDP_BACKEND="${ACTIVE_UDP_BACKEND:-zivpn}"
DROPBEAR_PORT="${DROPBEAR_PORT:-109}"
DROPBEAR_ALT_PORT="${DROPBEAR_ALT_PORT:-143}"
DROPBEAR_VERSION="${DROPBEAR_VERSION:-2019.78}"
TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-}"
# Mode Bot Panel: bot Telegram jualan akun (buat, trial, perpanjang, top up,
# multi server) dengan token sendiri. Terpisah dari bot notifikasi di atas,
# yang tetap mengirim notif seperti biasa. Mati secara default.
BOT_PANEL_ENABLE="${BOT_PANEL_ENABLE:-0}"
BOT_PANEL_TOKEN="${BOT_PANEL_TOKEN:-}"
BOT_PANEL_ADMIN_IDS="${BOT_PANEL_ADMIN_IDS:-}"
BOT_PANEL_MEMORY_MAX="${BOT_PANEL_MEMORY_MAX:-128M}"
# SlowDNS (dnstt): mati secara default karena butuh record NS di DNS domain.
# Dikelola /usr/local/sbin/sc-qproject-slowdns (menu Tools > SlowDNS).
SLOWDNS_ENABLE="${SLOWDNS_ENABLE:-0}"
SLOWDNS_NS_DOMAIN="${SLOWDNS_NS_DOMAIN:-}"
SLOWDNS_LISTEN_PORT="${SLOWDNS_LISTEN_PORT:-5300}"
SLOWDNS_MTU="${SLOWDNS_MTU:-1232}"
SLOWDNS_MEMORY_MAX="${SLOWDNS_MEMORY_MAX:-auto}"
SLOWDNS_KCP_WINDOW="${SLOWDNS_KCP_WINDOW:-auto}"
SLOWDNS_KCP_INTERVAL="${SLOWDNS_KCP_INTERVAL:-10}"
SLOWDNS_KCP_ACK_NODELAY="${SLOWDNS_KCP_ACK_NODELAY:-0}"
SLOWDNS_DIRECT_BIND="${SLOWDNS_DIRECT_BIND:-0}"
SLOWDNS_UDP_BATCH="${SLOWDNS_UDP_BATCH:-0}"
SLOWDNS_RECORD_QUEUE="${SLOWDNS_RECORD_QUEUE:-auto}"
SLOWDNS_GOMAXPROCS="${SLOWDNS_GOMAXPROCS:-auto}"
SLOWDNS_GOGC="${SLOWDNS_GOGC:-300}"
SLOWDNS_AUTO_LOCK_ENABLE="${SLOWDNS_AUTO_LOCK_ENABLE:-1}"
SLOWDNS_SSH_ENABLE="${SLOWDNS_SSH_ENABLE:-1}"
SLOWDNS_HC_ENABLE="${SLOWDNS_HC_ENABLE:-}"
SLOWDNS_HC_USE_PRIMARY="${SLOWDNS_HC_USE_PRIMARY:-0}"
SLOWDNS_HC_PACKAGE_URL="${SLOWDNS_HC_PACKAGE_URL:-https://github.com/QcomWrt/auto-installer/releases/download/v0.1/slowdns-linux-amd64.tar.gz}"
SLOWDNS_XRAY_ENABLE="${SLOWDNS_XRAY_ENABLE:-0}"
SLOWDNS_XRAY_NS_DOMAIN="${SLOWDNS_XRAY_NS_DOMAIN:-}"
SLOWDNS_BIN_URL="${SLOWDNS_BIN_URL:-https://github.com/QcomWrt/auto-installer/releases/download/v0.1/q-slows-linux-amd64.tar.gz}"
SLOWDNS_BIN_SHA256="${SLOWDNS_BIN_SHA256:-61f2fa0404bedc682fd3057ac8124a428d0896a006bfdde392304b7ff0d56861}"
BOT_ACCOUNT_EVENT_WEBHOOK_URL="${BOT_ACCOUNT_EVENT_WEBHOOK_URL:-}"
BOT_ACCOUNT_EVENT_WEBHOOK_TOKEN="${BOT_ACCOUNT_EVENT_WEBHOOK_TOKEN:-}"
AUTO_BACKUP_ENABLE="${AUTO_BACKUP_ENABLE:-1}"
AUTO_BACKUP_DIR="${AUTO_BACKUP_DIR:-/root/backup-sc-qproject}"
AUTO_BACKUP_KEEP_DAYS="${AUTO_BACKUP_KEEP_DAYS:-7}"
AUTO_BACKUP_INTERVAL_MINUTES="${AUTO_BACKUP_INTERVAL_MINUTES:-1440}"
AUTO_BACKUP_SCHEDULE_MODE="${AUTO_BACKUP_SCHEDULE_MODE:-interval}"
AUTO_BACKUP_WIB_HOUR="${AUTO_BACKUP_WIB_HOUR:-2}"
AUTO_REBOOT_ENABLE="${AUTO_REBOOT_ENABLE:-0}"
AUTO_REBOOT_INTERVAL_MINUTES="${AUTO_REBOOT_INTERVAL_MINUTES:-1440}"
AUTO_REBOOT_SCHEDULE_MODE="${AUTO_REBOOT_SCHEDULE_MODE:-interval}"
AUTO_REBOOT_WIB_HOUR="${AUTO_REBOOT_WIB_HOUR:-3}"
ONLINE_NOTIFY_ENABLE="${ONLINE_NOTIFY_ENABLE:-1}"
ONLINE_NOTIFY_INTERVAL_HOURS="${ONLINE_NOTIFY_INTERVAL_HOURS:-3}"
ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS="${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS:-300}"
RESOURCE_AUTOTUNE_ENABLE="${RESOURCE_AUTOTUNE_ENABLE:-1}"
RESOURCE_TARGET_USAGE_PERCENT="${RESOURCE_TARGET_USAGE_PERCENT:-85}"
RESOURCE_AUTOTUNE_INTERVAL_MINUTES="${RESOURCE_AUTOTUNE_INTERVAL_MINUTES:-15}"
RESOURCE_CAPACITY_STATE_FILE="${RESOURCE_CAPACITY_STATE_FILE:-/var/lib/sc-qproject/capacity.env}"
EXPIRED_ACCOUNT_RETENTION_DAYS="${EXPIRED_ACCOUNT_RETENTION_DAYS:-30}"
GOD_UPDATE_CHECK_INTERVAL_MINUTES="${GOD_UPDATE_CHECK_INTERVAL_MINUTES:-5}"
GOD_UPDATE_RETRY_COOLDOWN_MINUTES="${GOD_UPDATE_RETRY_COOLDOWN_MINUTES:-15}"
IPLIMIT_CHECK_INTERVAL_MINUTES="${IPLIMIT_CHECK_INTERVAL_MINUTES:-5}"
IPLIMIT_LOCK_MINUTES="${IPLIMIT_LOCK_MINUTES:-15}"
IPLIMIT_LOCK_HISTORY_RETENTION_DAYS="${IPLIMIT_LOCK_HISTORY_RETENTION_DAYS:-90}"
IPLIMIT_AUTO_LOCK_ENABLE="${IPLIMIT_AUTO_LOCK_ENABLE:-1}"
QUOTA_LOCK_ENABLE="${QUOTA_LOCK_ENABLE:-1}"
IPLIMIT_AUTO_TUNE="${IPLIMIT_AUTO_TUNE:-1}"
IPLIMIT_DEBUG="${IPLIMIT_DEBUG:-0}"
SSHWS_LOOP_GUARD_ENABLE="${SSHWS_LOOP_GUARD_ENABLE:-0}"
SSHWS_LOOP_GUARD_PORTS="${SSHWS_LOOP_GUARD_PORTS:-109,143}"
SSHWS_LOOP_GUARD_NEW_ABOVE="${SSHWS_LOOP_GUARD_NEW_ABOVE:-80/second}"
SSHWS_LOOP_GUARD_BURST="${SSHWS_LOOP_GUARD_BURST:-200}"
SSHWS_LOOP_GUARD_CONNLIMIT_ABOVE="${SSHWS_LOOP_GUARD_CONNLIMIT_ABOVE:-200}"
SSHWS_NGINX_LIMIT_ENABLE="${SSHWS_NGINX_LIMIT_ENABLE:-1}"
SSHWS_NGINX_LIMIT_RATE="${SSHWS_NGINX_LIMIT_RATE:-20r/s}"
SSHWS_NGINX_LIMIT_BURST="${SSHWS_NGINX_LIMIT_BURST:-40}"
SSHWS_NGINX_LIMIT_CONN="${SSHWS_NGINX_LIMIT_CONN:-auto}"
NGINX_WORKER_CONNECTIONS="${NGINX_WORKER_CONNECTIONS:-auto}"
NGINX_WORKER_RLIMIT_NOFILE="${NGINX_WORKER_RLIMIT_NOFILE:-auto}"
NGINX_SERVICE_LIMIT_NOFILE="${NGINX_SERVICE_LIMIT_NOFILE:-auto}"
DROPBEAR_LOG_MAX_LINES="${DROPBEAR_LOG_MAX_LINES:-}"
DROPBEAR_RECENT_LOG_MAX_LINES="${DROPBEAR_RECENT_LOG_MAX_LINES:-}"
UDPHC_LOG_LINES_HISTORY="${UDPHC_LOG_LINES_HISTORY:-}"
UDPHC_LOG_LINES_REALTIME="${UDPHC_LOG_LINES_REALTIME:-}"
UDPHC_LOG_LINES_CHECKER="${UDPHC_LOG_LINES_CHECKER:-}"
XRAY_BLOCK_TCP_PORTS="${XRAY_BLOCK_TCP_PORTS:-80,443}"
XRAY_RECENT_WINDOW_MINUTES="${XRAY_RECENT_WINDOW_MINUTES:-5}"
XRAY_ACTIVE_WINDOW_SECONDS="${XRAY_ACTIVE_WINDOW_SECONDS:-60}"
XRAY_MIN_HITS_PER_IP="${XRAY_MIN_HITS_PER_IP:-2}"
XRAY_IP_GROUP_MASK="${XRAY_IP_GROUP_MASK:-16}"
XRAY_MIRROR_BASE="${XRAY_MIRROR_BASE:-}"
XRAY_VERSION="${XRAY_VERSION:-}"
XRAY_REAL_IP_ENABLE="${XRAY_REAL_IP_ENABLE:-0}"
XRAY_XHTTP_ENABLE="${XRAY_XHTTP_ENABLE:-0}"
XRAY_MULTIPATH_ENABLE="${XRAY_MULTIPATH_ENABLE:-1}"
EXTRA_TLS_PORTS="${EXTRA_TLS_PORTS:-8443,2053,2083,2087,2096}"
EXTRA_NTLS_PORTS="${EXTRA_NTLS_PORTS:-8080,8880,2052,2082,2086,2095}"
TUNNEL_LOCAL_GUARD_ENABLE="${TUNNEL_LOCAL_GUARD_ENABLE:-1}"
TUNNEL_ADMIN_SSH_ALLOW="${TUNNEL_ADMIN_SSH_ALLOW:-1}"
SSH_BRUTE_GUARD_ENABLE="${SSH_BRUTE_GUARD_ENABLE:-1}"
SSHD_HARDEN_ENABLE="${SSHD_HARDEN_ENABLE:-1}"
SERVICE_SSH_ENABLE="${SERVICE_SSH_ENABLE:-1}"
SERVICE_VMESS_ENABLE="${SERVICE_VMESS_ENABLE:-1}"
SERVICE_VLESS_ENABLE="${SERVICE_VLESS_ENABLE:-1}"
SERVICE_TROJAN_ENABLE="${SERVICE_TROJAN_ENABLE:-1}"
SERVICE_UDP_ENABLE="${SERVICE_UDP_ENABLE:-1}"
XRAY_LIVE_IP_TTL_SECONDS="${XRAY_LIVE_IP_TTL_SECONDS:-90}"
XRAY_PATHS_VMESS="${XRAY_PATHS_VMESS:-/vmess}"
XRAY_PATHS_VLESS="${XRAY_PATHS_VLESS:-/vless}"
XRAY_PATHS_TROJAN="${XRAY_PATHS_TROJAN:-/trojan}"
NETWORK_COMPAT_ENABLE="${NETWORK_COMPAT_ENABLE:-0}"
NETWORK_TCP_MSS="${NETWORK_TCP_MSS:-1360}"
DNS_GUARD_ENABLE="${DNS_GUARD_ENABLE:-1}"
DNS_GUARD_INTERVAL_MINUTES="${DNS_GUARD_INTERVAL_MINUTES:-10}"
XRAY_OUTBOUND_DOMAIN_STRATEGY="${XRAY_OUTBOUND_DOMAIN_STRATEGY:-}"
SSHWS_READER_BUFFER_KB="${SSHWS_READER_BUFFER_KB:-auto}"
SSHWS_TCP_KEEPALIVE_SECONDS="${SSHWS_TCP_KEEPALIVE_SECONDS:-30}"
DROPBEAR_KEEPALIVE_SECONDS="${DROPBEAR_KEEPALIVE_SECONDS:-30}"
DROPBEAR_IDLE_TIMEOUT_SECONDS="${DROPBEAR_IDLE_TIMEOUT_SECONDS:-300}"
SERVICE_HEALTH_INTERVAL_MINUTES="${SERVICE_HEALTH_INTERVAL_MINUTES:-5}"
SERVICE_HEALTH_REPAIR_COOLDOWN_MINUTES="${SERVICE_HEALTH_REPAIR_COOLDOWN_MINUTES:-15}"
SC_API_MEMORY_MAX="${SC_API_MEMORY_MAX:-auto}"
SSHWS_SERVICE_MEMORY_MAX="${SSHWS_SERVICE_MEMORY_MAX:-auto}"
HAPROXY_TCPLOG_ENABLE="${HAPROXY_TCPLOG_ENABLE:-0}"
HAPROXY_SERVICE_LIMIT_NOFILE="${HAPROXY_SERVICE_LIMIT_NOFILE:-auto}"
HAPROXY_MAXCONN="${HAPROXY_MAXCONN:-auto}"
HAPROXY_NBTHREAD="${HAPROXY_NBTHREAD:-auto}"
VMESS_BUG_PROFILE_ADDRESS="${VMESS_BUG_PROFILE_ADDRESS:-}"
VMESS_BUG_PROFILE_SNI="${VMESS_BUG_PROFILE_SNI:-}"
VMESS_BUG_PROFILE_HOST="${VMESS_BUG_PROFILE_HOST:-}"
VMESS_BUG_PROFILE_ALLOW_INSECURE="${VMESS_BUG_PROFILE_ALLOW_INSECURE:-1}"
SSH_HC_AUTH_LOOKBACK_HOURS="${SSH_HC_AUTH_LOOKBACK_HOURS:-24}"
# 0 = install tanpa animasi: keluaran rinci tampil di terminal seperti dulu.
INSTALL_ANIMATION="${INSTALL_ANIMATION:-1}"

# Migrasi default Xray lama. Kombinasi ini adalah nilai bawaan versi sebelum
# V.QPJ.28; nilai custom lain tetap dipertahankan.
if [[ "${XRAY_RECENT_WINDOW_MINUTES}" == "60" &&
      "${XRAY_ACTIVE_WINDOW_SECONDS}" == "600" &&
      "${XRAY_MIN_HITS_PER_IP}" == "1" ]]; then
  XRAY_RECENT_WINDOW_MINUTES="5"
  XRAY_ACTIVE_WINDOW_SECONDS="60"
  XRAY_MIN_HITS_PER_IP="2"
fi
if [[ "${XRAY_LIVE_IP_TTL_SECONDS}" == "900" ]]; then
  XRAY_LIVE_IP_TTL_SECONDS="90"
fi

if [[ "${1:-}" == "--version" || "${1:-}" == "-v" ]]; then
  echo "setup-autoscript-compat ${SCRIPT_VERSION}"
  exit 0
fi

if [[ "${EUID}" -ne 0 ]]; then
  echo "Jalankan sebagai root."
  exit 1
fi

# Input domain ada di bawah, setelah sanitize_domain_host dan mesin tampilan
# installer (blok installer-ui) didefinisikan.

# EMAIL opsional: jika kosong/invalid, certbot dijalankan tanpa email
# dengan --register-unsafely-without-email.

if [[ -n "${INSTALL_AUTH_TOKEN}" ]]; then
  # Token dari endpoint installer/bot selalu menjadi sumber utama.
  API_AUTH_TOKEN="${INSTALL_AUTH_TOKEN}"
  AUTH_TOKEN="${INSTALL_AUTH_TOKEN}"
elif [[ -n "${API_AUTH_TOKEN}" ]]; then
  AUTH_TOKEN="${API_AUTH_TOKEN}"
elif [[ -n "${AUTH_TOKEN}" ]]; then
  API_AUTH_TOKEN="${AUTH_TOKEN}"
else
  API_AUTH_TOKEN="$(openssl rand -hex 24)"
  AUTH_TOKEN="${API_AUTH_TOKEN}"
fi
if [[ -z "${ZIVPN_HTTP_AUTH_TOKEN}" ]]; then
  ZIVPN_HTTP_AUTH_TOKEN="${AUTH_TOKEN}"
fi
if [[ -z "${ZIVPN_HTTP_AUTH_URL}" ]]; then
  ZIVPN_HTTP_AUTH_URL="http://127.0.0.1:${API_PORT}/internal/zivpn-auth?token=${ZIVPN_HTTP_AUTH_TOKEN}"
fi
















# >>> installer-ui
# Tampilan installer: layar input domain di awal dan layar ringkasan di akhir
# install. Menu CLI punya mesin ui_* sendiri, tapi mesin itu hidup di dalam
# script menu hasil generate dan belum ada saat installer jalan, jadi di sini
# ada versi ringkas dengan palet dan bingkai yang sama. Fungsi layar menulis
# ke stdout; pemanggil yang menentukan tujuannya (/dev/tty atau file log).
IUI_MODE=""
IUI_NC=""; IUI_BOLD=""; IUI_C=""
IUI_LABEL=""; IUI_VAL=""; IUI_MUTED=""; IUI_OK=""; IUI_WARN=""; IUI_BAD=""; IUI_ACC=""; IUI_ACC2=""; IUI_INK=""
IUI_BW=0; IUI_IW=0; IUI_W=0
IUI_GRAD=(); IUI_GRAD_BG=(); IUI_LINES=(); IUI_SVC=()
IUI_PUBLIC_IP=""; IUI_DNS_STATE=""; IUI_DNS_IP=""; IUI_SSL=""
IUI_ROW=""; IUI_CLIP=""; IUI_WARNINGS=0
IUI_ANIM_PID=""; IUI_ANIM_LOG=""; IUI_ANIM_STATE=""; IUI_ANIM_SIZE=""
IUI_ANIM_ROW1=1; IUI_ANIM_PARK=1; IUI_ANIM_FRAME=(); IUI_ANIM_HINTS=()
IUI_TTY_ROWS=0; IUI_TTY_COLS=0
IUI_BAR_ON=(); IUI_BAR_OFF=""


# iui_color r g b [38=teks|48=latar] -> IUI_C (hanya mode truecolor dan 256).

# iui_init [auto|truecolor|256|16|none]. Mode auto mengikuti aturan menu:
# pilihan tersimpan di /etc/sc-qproject/menu-color menang, konsol teks lama ke
# 16 warna, GNU screen ke 256, sisanya truecolor.

# Lebar kotak mengikuti terminal (40-78 kolom) dan gradasi neon
# cyan -> biru -> ungu -> magenta disiapkan per kolom. IUI_COLS memaksa lebar.

# Lebar tampak -> IUI_W: kode warna dibuang, byte lanjutan UTF-8 tidak dihitung,
# jadi tidak bergantung locale VPS.

# Pecah teks polos per kata ke baris selebar maksimal $2 -> IUI_LINES. Kata
# yang lebih panjang dari baris (domain, path) dipotong supaya bingkai utuh.

# Garis bingkai: kiri kanan [judul]

# Satu baris kotak tanpa newline -> IUI_ROW (dipakai juga oleh animasi).


# Baris teks di dalam kotak, dilipat per kata: iui_text teks [warna]

# Label (maks 8 huruf) + nilai yang dilipat: iui_kv label nilai [warna nilai]

# Banner judul: latar gradasi penuh dengan tepi setengah blok atas-bawah.

# Baris tanpa bingkai, di tengah kotak.

# Status layanan "NAMA|ON" atau "NAMA|OFF", disusun sebanyak yang muat per baris.

# Pesan di luar kotak, dilipat mengikuti lebar kotak: iui_say warna teks

# IP publik VPS -> IUI_PUBLIC_IP. Batas waktunya pendek karena dipanggil
# sebelum layar pertama tampil; kosong berarti tidak terdeteksi.

# Bandingkan A record domain dengan IP publik VPS -> IUI_DNS_STATE:
# match, mismatch, unresolved, atau unknown. Kalau IP publik tidak terdeteksi
# (jaringan/resolver VPS bermasalah) hasilnya unknown, supaya tidak memberi
# peringatan palsu sebelum installer sempat memperbaiki resolver.


# Layar input domain. Mengisi DOMAIN dengan host yang formatnya valid; DOMAIN
# tetap kosong kalau terminal ditutup atau input salah berulang kali.

# Status layanan dan sertifikat untuk layar akhir, diambil sekali lalu dipakai
# untuk layar terminal dan salinan di log.

# iui_screen_finished TOKEN: TOKEN adalah teks token yang ditampilkan (asli
# untuk terminal, sudah disamarkan untuk salinan di log).

# --- Animasi progres install -------------------------------------------------
# Selama install, keluaran rinci (apt, certbot, build) hanya masuk ke log dan
# terminal menampilkan satu kotak: spinner, langkah yang sedang jalan, bar
# progres, dan baris log terakhir. Yang menggambar adalah satu proses latar
# yang membaca file status; installer cukup menulis "persen|pesan" ke file itu
# dan tidak pernah menulis ke terminal, jadi terminal yang macet (Ctrl+S,
# koneksi lambat) tidak bisa menahan proses install.
# Hemat resource untuk VPS 1 vCPU: di tiap tick hanya baris yang berubah yang
# digambar, log dibaca kira-kira sedetik sekali, dan seluruh layar digambar
# ulang kira-kira 5 detik sekali.
# Semua baris digambar di posisi layar yang tetap. Terminal bisa ditulisi pihak
# lain kapan saja (journald menyiarkan pesan level emerg ke semua terminal),
# dan tulisan itu tidak boleh menggeser kotak.


# Teks bebas -> IUI_CLIP: hanya ASCII tercetak, dipotong ke $2 kolom.

# Ukuran terminal -> IUI_TTY_ROWS IUI_TTY_COLS (0 kalau tidak diketahui).
# IUI_ROWS dan IUI_COLS memaksa nilainya.

# Susun kerangka layar untuk ukuran terminal saat ini:
#   IUI_ANIM_FRAME[n] = isi baris layar ke-n yang statis (banner, garis, petunjuk)
#   IUI_ANIM_ROW1     = baris layar untuk isi kotak pertama (tiga baris isi)
#   IUI_ANIM_PARK     = baris tempat kursor diparkir, tepat di bawah petunjuk
# Gagal (1) tanpa mengubah apa pun kalau terminal terlalu pendek untuk kotaknya.

# Gambar semua baris statis di posisi tetapnya, lalu hapus apa pun di bawah
# kotak. Tiap baris diakhiri "hapus sampai ujung baris", jadi tulisan dari luar
# (siaran wall, pesan kernel) tidak meninggalkan sisa.

# Gambar satu baris isi kotak ($1 = 0, 1, atau 2) di posisi tetapnya, lalu
# parkir kursor di bawah kotak. Posisi mutlak, bukan "sekian baris di atas
# kursor": tulisan dari luar yang menggeser kursor tidak boleh ikut menggeser
# kotak. Tanpa newline, jadi animasi sendiri tidak pernah menggulung layar.

# Baris log terakhir -> IUI_CLIP. Gagal (1) kalau baris itu tidak layak
# ditampilkan: baris progres installer sendiri (isinya sudah ada di kotak) dan
# meteran unduhan curl (hanya deretan angka).

# Proses latar animasi. Berhenti sendiri kalau installer mati, kalau terminal
# hilang, atau kalau file status berisi "stop".

# iui_anim_start FILE_LOG: siapkan kerangka layar lalu jalankan proses animasi.
# Gagal (1) berarti animasi tidak jalan dan pemanggil memakai tampilan biasa.


# Minta proses animasi berhenti sendiri; kalau tidak menjawab (mis. tulisannya
# tertahan terminal) baru dihentikan paksa. Kursor selalu dimunculkan lagi.

# Dipanggil dari trap EXIT saat installer berhenti sebelum selesai. Keluaran
# rinci selama ini hanya masuk ke log, jadi ujung log diperlihatkan di sini.
# Layar dibersihkan dulu: posisi kursor tidak bisa dipercaya kalau proses
# animasi dihentikan paksa di tengah menggambar.
# <<< installer-ui

# >>> os-support
# OS yang diterima untuk install BARU: Debian 12 ke atas dan Ubuntu 20.04 ke
# atas. Debian 10 sudah dicabut dari mirror utama dan Debian 11 habis masa
# dukungnya 31 Agustus 2026, jadi keduanya tidak lagi diterima.
# VPS yang sudah terpasang di OS lama tetap boleh update: lihat sc_is_installed.

# SC sudah terpasang di VPS ini: sedang update, atau installer dijalankan ulang.

# Cetak alasan OS ini tidak diterima untuk install baru; kosong kalau diterima.

# Install baru di OS yang tidak didukung ditolak di sini, sebelum pembeli
# diminta mengisi domain.
if ! sc_is_installed; then
  SC_OS_REJECT_REASON="$(unsupported_os_reason)"
  if [[ -n "${SC_OS_REJECT_REASON}" ]]; then
    echo "${SC_OS_REJECT_REASON}"
    exit 1
  fi
fi
# <<< os-support

if [[ -z "${DOMAIN}" ]]; then
  if iui_tty_ok; then
    iui_prompt_domain || true
  else
    read -r -p "Masukkan domain server: " DOMAIN || true
  fi
fi

if [[ -z "${DOMAIN}" ]]; then
  echo "DOMAIN wajib diisi. Jalankan installer dari terminal interaktif atau isi env DOMAIN."
  exit 1
fi

DOMAIN="$(sanitize_domain_host "${DOMAIN}")"
WILDCARD_BASE_DOMAIN="$(sanitize_domain_host "${WILDCARD_BASE_DOMAIN}")"
WILDCARD_BUG_PREFIX="$(csv_first_item "$(normalize_domain_host_list "${WILDCARD_BUG_PREFIX}")")"
WILDCARD_BUG_PREFIXES="$(normalize_domain_host_list "${WILDCARD_BUG_PREFIXES}")"
WILDCARD_XRAY_HOST="$(csv_first_item "$(normalize_domain_host_list "${WILDCARD_XRAY_HOST}")")"
WILDCARD_XRAY_HOSTS="$(normalize_domain_host_list "${WILDCARD_XRAY_HOSTS}")"
XRAY_PUBLIC_HOST="$(build_xray_public_host)"
XRAY_FRONT_DOMAIN="$(csv_first_item "$(normalize_domain_host_list "${XRAY_FRONT_DOMAIN}")")"
XRAY_FRONT_DOMAINS="$(normalize_domain_host_list "${XRAY_FRONT_DOMAINS}")"

if [[ -z "${DOMAIN}" ]]; then
  echo "DOMAIN tidak valid."
  exit 1
fi



XRAY_PATHS_VMESS="$(normalize_xray_paths_csv "${XRAY_PATHS_VMESS}" "/vmess")"
XRAY_PATHS_VLESS="$(normalize_xray_paths_csv "${XRAY_PATHS_VLESS}" "/vless")"
XRAY_PATHS_TROJAN="$(normalize_xray_paths_csv "${XRAY_PATHS_TROJAN}" "/trojan")"

# Jaga kompatibilitas HC/potato style:
# path inbound Xray dikunci ke path standar agar selalu sinkron dengan route nginx.
XRAY_PATHS_VMESS="/vmess"
XRAY_PATHS_VLESS="/vless"
XRAY_PATHS_TROJAN="/trojan"

NETWORK_TCP_MSS="$(echo "${NETWORK_TCP_MSS}" | tr -cd '0-9')"
if [[ -z "${NETWORK_TCP_MSS}" || "${NETWORK_TCP_MSS}" -lt 536 || "${NETWORK_TCP_MSS}" -gt 1460 ]]; then
  NETWORK_TCP_MSS="1360"
fi
DNS_GUARD_INTERVAL_MINUTES="$(echo "${DNS_GUARD_INTERVAL_MINUTES}" | tr -cd '0-9')"
if [[ -z "${DNS_GUARD_INTERVAL_MINUTES}" || "${DNS_GUARD_INTERVAL_MINUTES}" -lt 5 ]]; then
  DNS_GUARD_INTERVAL_MINUTES="10"
fi
case "${XRAY_OUTBOUND_DOMAIN_STRATEGY,,}" in
  asis) XRAY_OUTBOUND_DOMAIN_STRATEGY="AsIs" ;;
  useip) XRAY_OUTBOUND_DOMAIN_STRATEGY="UseIP" ;;
  useipv4) XRAY_OUTBOUND_DOMAIN_STRATEGY="UseIPv4" ;;
  useipv6) XRAY_OUTBOUND_DOMAIN_STRATEGY="UseIPv6" ;;
  *)
    if flag_enabled "${NETWORK_COMPAT_ENABLE:-0}"; then
      XRAY_OUTBOUND_DOMAIN_STRATEGY="UseIPv4"
    else
      XRAY_OUTBOUND_DOMAIN_STRATEGY="AsIs"
    fi
    ;;
esac


# Daftar layanan cek IP. Lebih dari dua karena sebagian provider VPS tidak bisa
# menjangkau CDN tertentu (pernah terjadi: api.ipify.org dan ifconfig.me timeout,
# icanhazip.com jalan), dan install ditolak kalau IP publik tidak terdeteksi.
PUBLIC_IPV4_CHECK_URLS=(
  "https://api.ipify.org"
  "https://ifconfig.me/ip"
  "https://ipv4.icanhazip.com"
  "https://checkip.amazonaws.com"
  "https://ipinfo.io/ip"
)

# IPv4 global pertama di kartu jaringan, hanya kalau alamatnya publik (bukan
# NAT/private), supaya VPS di balik NAT tidak terdaftar dengan IP internal.














auto_tune_iplimit_vars
auto_tune_resource_vars




# SubState timer systemd yang dianggap sehat. "elapsed" = timer sudah trigger
# dan unit target masih berjalan (kondisi transient yang normal untuk timer oneshot).








# >>> bullseye-security-repo
# Blok ini ada di setup-autoscript-compat.sh dan setup-summary-api.sh, dan
# isinya harus sama persis di keduanya.
#
# Debian 11 (bullseye) habis masa dukungnya 31 Agustus 2026. Beberapa hari
# kemudian file .deb di repo keamanannya dihapus dari mirror, tapi indeksnya
# dibiarkan ada. apt jadi meminta file yang sudah tidak ada ("404 Not Found"),
# dan apt-get update tidak menolong karena indeksnya memang tidak berubah.
# archive.debian.org belum memuat bullseye-security, jadi repo itu diarahkan
# ke snapshot.debian.org pada titik terakhir sebelum filenya dihapus. Indeks
# di snapshot itu sama persis dengan indeks terakhir di mirror, jadi versi
# paket tidak berubah; yang berubah hanya tempat mengunduhnya.
BULLSEYE_SECURITY_SNAPSHOT="${BULLSEYE_SECURITY_SNAPSHOT:-20260831T211327Z}"
BULLSEYE_APT_DIR="${BULLSEYE_APT_DIR:-/etc/apt}"
BULLSEYE_OS_RELEASE="${BULLSEYE_OS_RELEASE:-/etc/os-release}"
BULLSEYE_SECURITY_REPO_OK=0


# Cetak kode HTTP sebuah URL tanpa mengunduh isinya. Kosong/000 berarti tidak
# ada jawaban, dan itu TIDAK dianggap 404.

# Cetak "URI<TAB>komponen" untuk tiap baris "deb ... bullseye-security" yang
# masih aktif dan belum menunjuk ke snapshot.

# Berhasil (0) hanya kalau ada file paket yang memang akan diunduh dari repo
# security dan mirror menjawab 404 untuk file itu. Mirror yang masih menyimpan
# filenya (misalnya mirror milik provider) dibiarkan apa adanya.


# Pemakaian:
#   ensure_bullseye_security_repo probe install -y paket...
#       pindah hanya kalau file paket yang akan diunduh terbukti 404.
#   ensure_bullseye_security_repo force
#       pindah tanpa memeriksa, dipakai setelah apt-get install sungguhan gagal.
# Aman dipanggil berulang: setelah pindah tidak ada lagi baris aktif yang
# perlu diurus, dan di luar Debian 11 fungsi ini langsung selesai.
# <<< bullseye-security-repo


# apt-get update keluar dengan kode error kalau ADA SATU saja repo yang rusak,
# misalnya repo pihak ketiga bawaan image VPS yang Release file-nya hilang.
# Karena script memakai set -e, kegagalan itu dulu mematikan seluruh instalasi
# padahal repo resmi Debian/Ubuntu-nya sendiri baik-baik saja dan paket yang
# dibutuhkan tetap bisa dipasang. Jadi kegagalan update dicatat sebagai
# peringatan, bukan dijadikan alasan berhenti.

# Kalau apt-get update gagal, apt tetap memakai daftar paket LAMA. Daftar lama
# itu menunjuk ke versi .deb yang sudah digantikan dan dihapus dari mirror,
# sehingga apt-get install berujung "404 Not Found" untuk paket yang jelas ada.
# Obatnya membuang cache dan daftar lama, lalu mengambil ulang dari awal.

# Pasang paket dengan pemulihan otomatis kalau kegagalannya karena daftar basi.



# Unit systemd (sc-qproject-api, iplimit, summary-api) memanggil
# /usr/bin/node secara langsung. Fallback binary resmi dan sebagian image VPS
# menaruh node di /usr/local/bin, sehingga service gagal start dengan
# "/usr/bin/node: No such file or directory" walau `node -v` jalan. Buat symlink
# supaya kedua jalur sama. Aman dipanggil berulang.


# Fallback kalau mirror Debian/Ubuntu tidak bisa diunduh (pernah terjadi:
# koneksi VPS ke CDN deb.debian.org/Fastly putus di tengah install, sehingga
# apt-get install golang-go gagal "Could not connect ... :443"). Pasang binary
# resmi dari go.dev ke /usr/local/go. Hanya dipakai kalau apt gagal dua kali.



# Xray dari installer resmi jalan sebagai User=nobody, sedangkan folder log
# dibuat script ini sebagai root. Tanpa chown, xray gagal start dengan
# "failed to initialize access logger > open /var/log/xray/access.log:
# permission denied" dan berulang tiap restart (exit code 23).






# Dropbear menolak start kalau file banner lebih dari 2000 byte ("Early exit:
# Banner file too large, max is 2000 bytes"), lalu systemd menyerah setelah 5
# percobaan dan port 109/143 mati. Ini pernah terjadi sungguhan setelah banner
# HTML diganti dengan versi berwarna per huruf. OpenSSH tidak punya batas itu,
# jadi hanya Dropbear yang diberi salinan yang dipadatkan (komentar HTML dibuang,
# spasi/baris baru dirapatkan; tampilan HTML sama). Kalau masih kebesaran,
# Dropbear jalan tanpa banner: koneksi lebih penting daripada banner.
DROPBEAR_BANNER_MAX_BYTES=1990



# VPS yang sudah terpasang dengan banner > 2000 byte: Dropbear terus gagal start.
# Dipanggil di jalur update; hanya bertindak kalau override menunjuk banner yang
# kebesaran, dan hanya me-restart Dropbear yang memang sedang tidak jalan.












# Conntrack dan buffer UDP untuk SlowDNS (V.QPJ.127). Terbukti di id3 (2 GB,
# 11-11-2026): tabel conntrack 65536 penuh 94% waktu jam ramai, 3,8 juta paket
# UDP dibuang dalam 3 jam, dan dnstt mencatat "sendto: operation not permitted".
# Uji 12-11-2026 dengan max 262144 + nf_conntrack_udp_timeout 10 + buffer 4 MiB:
# drop ~0 dan error itu hilang. Batas hanya dinaikkan (nilai lebih besar milik
# OS/pemilik dipertahankan). udp_timeout_stream tidak disentuh karena dipakai
# NAT UDP Custom/ZIVPN. Memori conntrack hanya terpakai per entri yang ada.







# HAProxy membaca satu pem gabungan (fullchain + privkey) di /etc/haproxy/certs,
# sedangkan certbot hanya memperbarui /etc/letsencrypt/live. Dulu pem itu hanya
# dibangun saat install penuh (update aman tidak memanggil setup_haproxy_tls_mux),
# jadi dua hal pernah terjadi sungguhan: HAProxy menyajikan cert lama sampai
# kedaluwarsa walau certbot sudah renew, dan cert self-signed sementara (3 hari)
# saat Let's Encrypt gagal tidak pernah diganti. sc-qproject-cert-sync menutup
# keduanya lewat deploy hook certbot dan timer tiap 12 jam.

# Simpan permintaan cert terakhir supaya sc-qproject-cert-sync bisa mencoba lagi
# dengan domain dan cara yang sama kalau Let's Encrypt gagal sekarang.

# VPS bekas autoscript lain sering menyisakan config nginx (conf.d atau
# sites-enabled) yang menunjuk sertifikat yang sudah dihapus. Satu file itu
# membuat `nginx -t` gagal ("cannot load certificate") dan install SC berhenti
# di langkah nginx. File seperti itu memang tidak bisa jalan, jadi dipindah ke
# folder backup. Config milik SC dan file dengan sertifikat yang ada tidak disentuh.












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














# ZIVPN dan UDP Custom berbagi port. Menyalakan satu unit saat lawannya aktif
# hanya berujung gagal bind lalu restart tiap 2-3 detik tanpa henti, dan tiap
# percobaan ikut menjalankan cek Node. ExecCondition yang gagal membuat
# unit dilewati tanpa dianggap gagal, sehingga Restart=always tidak mengulangnya.
# Syaratnya "lawan tidak aktif", bukan isi env: menu menyalakan backend baru
# sebelum menulis ACTIVE_UDP_BACKEND, tapi selalu mematikan backend lama dulu.

























# Status ON/OFF layanan disimpan di env, gerbangnya di iptables. Dipanggil di
# akhir install/update (setelah guard lain menyisipkan rule di puncak INPUT)
# dan tiap siklus watchdog. Gagal di sini tidak memutus layanan, jadi hanya
# dicatat; watchdog mencoba lagi.

# Port TLS/NTLS tambahan selain 443/80. Koneksi dari luar ke port tambahan
# dialihkan kernel (iptables nat REDIRECT) ke 443 (HAProxy TLS) atau 80 (nginx
# NTLS), jadi tidak ada service baru dan config HAProxy/nginx tidak berubah.
# Semua aturan path, multi path, real IP, limit, dan ON/OFF layanan otomatis
# sama dengan port 443/80.

# ── Keamanan trafik tunnel ──────────────────────────────────────────────────
# Dropbear versi lama tidak menurunkan hak akses setelah login, jadi koneksi
# forwarding pengguna SSH-WS/Dropbear dibuka oleh proses root. ZIVPN dan UDP
# Custom juga jalan sebagai root. Aturan iptables per-UID (! --uid-owner 0)
# tidak berlaku untuk mereka, termasuk penjaga API Xray 10085. Ketiganya diberi
# Group= khusus (user tetap root, akses file tidak berubah) supaya soketnya
# bisa dikenali lewat -m owner --gid-owner. Akun SSH memakai grup yang sama
# sebagai grup utama. Group= berlaku saat service itu restart berikutnya;
# update aman sengaja tidak me-restart supaya pengguna tidak putus.
TUNNEL_GROUP_NAME="sc-qproject-tunnel"
SYSTEMD_UNIT_DIR="${SYSTEMD_UNIT_DIR:-/etc/systemd/system}"

# Dropbear: tolak login root (-w; admin tetap lewat sshd port 22) dan remote
# port forwarding (-k; aplikasi tunnel hanya memakai forwarding lokal). VPS
# lama punya override tanpa flag ini. Flag disisipkan tanpa me-restart
# Dropbear yang sedang jalan, jadi berlaku saat Dropbear restart berikutnya.

# sshd: forwarding hanya lokal (-L/-D; -R dipakai untuk menduduki port lokal
# saat service restart lalu menyadap token API), tanpa forwarding socket
# unix, X11, dan tun, plus batas waktu login. PasswordAuthentication dan
# PermitRootLogin sengaja tidak disentuh supaya pemilik VPS tidak terkunci.
# Divalidasi sshd -t sebelum reload; reload tidak memutus sesi yang ada.
SSHD_CONFIG_FILE="${SSHD_CONFIG_FILE:-/etc/ssh/sshd_config}"
SSHD_CONFIG_DIR="${SSHD_CONFIG_DIR:-/etc/ssh/sshd_config.d}"


# Sisipkan atau buang blok bertanda di awal sshd_config (dipakai kalau
# sshd_config tidak memuat Include sshd_config.d). Nilai pertama yang menang
# di sshd, jadi blok harus di paling atas.



# Dipanggil di akhir install/update, sebelum apply_service_gates (gerbang
# ON/OFF harus tetap jadi aturan pertama). Kegagalan tidak memutus layanan,
# jadi hanya dicatat; watchdog menerapkan ulang pembatas iptables tiap siklus.

# Gagal di sini tidak memutus port 443/80, jadi hanya dicatat; watchdog
# menerapkan ulang tiap siklus.

# ── SlowDNS (DNS tunnel) ────────────────────────────────────────────────────
# dnstt-server membawa sesi SSH lewat query DNS untuk domain tunnel yang
# didelegasikan (record NS) ke VPS ini. UDP 53 publik dialihkan kernel ke port
# listen dnstt, lalu dnstt meneruskan ke Dropbear lokal. Opsional dan mati
# secara default: helper selalu ditulis supaya menu bisa menyalakannya tanpa
# update, tapi binary, service, dan aturan UDP 53 hanya ada saat
# SLOWDNS_ENABLE=1.

# Gagal di sini tidak boleh menggagalkan install atau memicu rollback update:
# SlowDNS opsional, dan layanan lain tidak bergantung padanya. Saat mati
# (default) tidak ada build, service, maupun aturan iptables.

# ── Mode Bot Panel ──────────────────────────────────────────────────────────
# Bot Telegram jualan akun dengan token sendiri (BOT_PANEL_TOKEN), terpisah
# dari bot notifikasi (TELEGRAM_BOT_TOKEN) yang tidak disentuh sama sekali.
# File dan unit selalu ditulis (supaya menu bisa menyalakannya tanpa update),
# tapi service hanya jalan saat BOT_PANEL_ENABLE=1 dan token bot jualan ada;
# saat mati tidak ada proses tambahan sama sekali. Service memakai DynamicUser: bot menerima input dari
# publik, jadi tidak dijalankan sebagai root, dan database saldo di
# /var/lib/sc-qproject-botpanel hanya bisa dibaca user dinamis itu dan root.
# Gagal di sini tidak boleh menggagalkan install atau memicu rollback update.

# Menyalakan atau mematikan service sesuai BOT_PANEL_ENABLE. Restart saat
# aktif supaya kode baru langsung dipakai; ini tidak menyentuh layanan tunnel.















SSHWS_REALIP_RUNTIME_RESTARTED="0"






INSTALL_LOG_START_BYTES=0

# Mulai tampilan progres install. Di terminal interaktif: animasi, dan sejak
# itu stdout/stderr hanya menuju log. Selain itu (tanpa terminal, log
# dimatikan, atau INSTALL_ANIMATION=0): baris progres biasa seperti dulu.



# Ringkasan akhir install. Di terminal interaktif layar berwarna ditulis
# langsung ke /dev/tty dan salinan polosnya (token disamarkan) ditambahkan ke
# log, supaya log tidak berisi kode warna maupun token asli. Tanpa terminal,
# ringkasan polos dicetak ke stdout seperti sebelumnya.


PENDING_OP_FILE="/var/lib/sc-qproject/pending-op.env"
SCRIPT_SELF_PATH="$(readlink -f "$0" 2>/dev/null || echo "$0")"
PENDING_INSTALL_SCRIPT="/var/lib/sc-qproject/pending-install.sh"
PENDING_INSTALL_ENV="/var/lib/sc-qproject/pending-install.env"
INSTALL_STEP_FILE="/var/lib/sc-qproject/install-steps.done"
INSTALL_CURRENT_FILE="/var/lib/sc-qproject/install-current.env"
PENDING_INSTALL_PROFILE="/etc/profile.d/sc-qproject-pending-install.sh"














UPDATE_TRANSACTION_SNAPSHOT="${UPDATE_TRANSACTION_SNAPSHOT:-}"
UPDATE_TRANSACTION_COMMITTED="0"


# ------------------------------------------------------------------------------
# STRUKTUR BUNDLE
#   setup-autoscript-compat.sh : skrip utama. Berisi konfigurasi, kode top-level,
#                                dan main() yang memanggil langkah install berurutan.
#   lib/*.sh                   : bagian fungsi, dikelompokkan per domain.
#   build.sh                   : menggabungkan bundle menjadi satu file (dist/) untuk
#                                distribusi dan endpoint update (UPDATE_SCRIPT_URL).
# ------------------------------------------------------------------------------
main() {
  mkdir -p /var/lib/sc-qproject >/dev/null 2>&1 || true
  # Rekam status tty ASLI sebelum stdout/stderr dialihkan ke `tee` di bawah.
  # exec > >(tee ...) mengganti fd 1 dengan pipe, jadi -t 1 akan SELALU
  # gagal setelahnya walau sesi ini sebenarnya interaktif (mis. dijalankan
  # via `screen -S qproject-sc ...`). Simpan hasil tes sekarang, dipakai lagi
  # nanti oleh open_menu_after_install() dan guard re-run di bawah.
  [[ -t 0 ]] && SC_ORIG_STDIN_IS_TTY=1 || SC_ORIG_STDIN_IS_TTY=0
  [[ -t 1 ]] && SC_ORIG_STDOUT_IS_TTY=1 || SC_ORIG_STDOUT_IS_TTY=0
  if [[ "${INSTALL_LOG_DISABLE:-0}" != "1" ]]; then
    exec > >(tee -a "/var/lib/sc-qproject/install.log") 2>&1
  fi
  if [[ "${UPDATE_SAFE_MODE:-0}" == "1" ]]; then
    install_update_manager
    if [[ -n "${UPDATE_TRANSACTION_SNAPSHOT}" ]]; then
      UPDATE_TRANSACTION_SNAPSHOT="$(/usr/local/sbin/sc-qproject-update-manager verify "${UPDATE_TRANSACTION_SNAPSHOT}")"
    else
      UPDATE_TRANSACTION_SNAPSHOT="$(/usr/local/sbin/sc-qproject-update-manager snapshot "safe-update-${SCRIPT_VERSION}")"
    fi
    trap rollback_update_transaction_on_exit EXIT
    log "Mode update aman aktif: layanan inti dipertahankan; migrasi real-IP SSHWS dapat restart bridge/HAProxy satu kali."
    # Migrasi XRAY_IP_GROUP_MASK 24->16 (hanya jika masih default lama)
    if [[ "${XRAY_IP_GROUP_MASK:-24}" == "24" ]]; then
      XRAY_IP_GROUP_MASK="16"
      update_sc_env_var "XRAY_IP_GROUP_MASK" "16"
      update_app_env_var "XRAY_IP_GROUP_MASK" "16" 2>/dev/null || true
      log "Migrasi: XRAY_IP_GROUP_MASK 24 -> 16 (toleransi CGNAT)"
    fi
    install_legacy_runtime_command_shims
    check_supported_os
    ensure_dns_resolver_if_needed
    setup_dns_resolver_guard
    install_node_if_missing
    install_go_if_missing
    init_db
    # Xray jalan sebagai nobody; pastikan log bisa ditulis agar update tidak
    # meninggalkan xray crash-loop "permission denied" di access.log.
    ensure_xray_log_permissions
    setup_udpgw_service_if_possible
    setup_nginx_and_cert
    write_api_files
    write_go_mux_files
    build_go_files
    write_iplimit_checker
    setup_services
    activate_sshws_realip_runtime_if_needed
    activate_haproxy_connection_hardening_if_needed
    setup_cert_sync
    setup_auto_reboot_timer
    if ! setup_auto_backup_timer; then
      log "Setup/arm ulang timer auto-backup gagal pasca-update. Rollback otomatis akan dijalankan."
      return 1
    fi
    setup_online_notify_timer
    setup_resource_autotune_timer
    setup_logrotate_optimizations
    write_cli_menu
    reapply_api_docs_site_runtime
    setup_auto_menu_login
    write_version_marker
    sync_zivpn_auth_token_with_api_runtime
    enforce_single_udp_backend
    apply_tunnel_outbound_guard_rules
    install_tunnel_group_dropins
    ensure_dropbear_hardening_flags
    apply_tunnel_security
    restart_update_safe_services
    heal_dropbear_banner_override || true
    # Update aman tidak memanggil apply_system_optimizations; conntrack dan
    # rmem_max untuk SlowDNS tetap harus ikut (tidak me-restart apa pun).
    apply_conntrack_tuning || true
    # Sebelum gerbang ON/OFF: aturan INPUT SlowDNS disisipkan di puncak chain.
    setup_slowdns
    apply_service_gates
    apply_extra_ports
    install_bot_panel || true
    ensure_dns_resolver_if_needed
    if ! sync_xray_runtime_after_update; then
      log "Rekonsiliasi monitor Xray pasca-update gagal. Rollback otomatis akan dijalankan."
      return 1
    fi
    post_install_preflight || true
    if ! /usr/local/sbin/sc-qproject-update-manager health; then
      log "Health-check pasca-update gagal. Rollback otomatis akan dijalankan."
      return 1
    fi
    /usr/local/sbin/sc-qproject-update-manager commit "${UPDATE_TRANSACTION_SNAPSHOT}" "${SCRIPT_VERSION}"
    UPDATE_TRANSACTION_COMMITTED="1"
    trap - EXIT
    if [[ "${SSHWS_REALIP_RUNTIME_RESTARTED:-0}" == "1" ]]; then
      log "Update aman selesai. Migrasi real-IP SSHWS aktif; bridge/HAProxy tadi direstart satu kali."
    else
      log "Update aman selesai. Xray/SSH/SSHWS/HAProxy aktif tidak direstart."
    fi
    return 0
  fi
  # Re-run guard: jika SC sudah terpasang dan tidak ada pending/checkpoint,
  # jangan jalankan instalasi penuh lagi (mencegah downtime dan terminate tak terduga).
  if [[ "${SC_FORCE_REINSTALL:-0}" != "1" ]] && \
     { { systemctl list-unit-files 2>/dev/null | grep -q '^sc-qproject-api\.service'; } || \
       { [[ -x /usr/local/sbin/menu-sc-qproject ]] && [[ -f /etc/sc-qproject.env ]]; }; } && \
     [[ ! -f "${PENDING_OP_FILE}" ]] && [[ ! -f "${INSTALL_STEP_FILE}" ]]; then
    echo "SC QPROJECT sudah terpasang. Instalasi penuh dilewati."
    if [[ -x /usr/local/sbin/menu-sc-qproject && "${SC_ORIG_STDIN_IS_TTY:-0}" == "1" && "${SC_ORIG_STDOUT_IS_TTY:-0}" == "1" ]]; then
      /usr/local/sbin/menu-sc-qproject </dev/tty >/dev/tty 2>&1 || true
    else
      echo "Jalankan perintah: menu"
    fi
    return 0
  fi
  if [[ -f "${SCRIPT_SELF_PATH}" ]]; then
    cp -f "${SCRIPT_SELF_PATH}" "${PENDING_INSTALL_SCRIPT}" >/dev/null 2>&1 || true
    chmod 700 "${PENDING_INSTALL_SCRIPT}" >/dev/null 2>&1 || true
  fi
  # Mode bundle: lib/ ikut disalin ke folder yang sama dengan pending-install.sh
  # agar resume bisa memuat bagian-bagiannya (mode file tunggal: lib/ tidak ada, dilewati).
  if [[ -n "${SC_BUNDLE_DIR:-}" && -d "${SC_BUNDLE_DIR}/lib" ]]; then
    mkdir -p "$(dirname "${PENDING_INSTALL_SCRIPT}")/lib" >/dev/null 2>&1 || true
    cp -f "${SC_BUNDLE_DIR}"/lib/*.sh "$(dirname "${PENDING_INSTALL_SCRIPT}")/lib/" >/dev/null 2>&1 || true
  fi
  persist_pending_install_env
  install_pending_resume_helper
  install_pending_login_prompt
  set_pending_operation "install" "/usr/local/sbin/lanjut-install" "Install SC QPROJECT terputus sebelum selesai"
  install_display_start
  show_install_progress 0 "Tunggu dulu mas, proses baru mulai..."

  show_install_progress 1 "Cek DNS resolver"
  ensure_dns_resolver_if_needed
  run_install_step "01_check_os" 4 "Cek OS server" check_supported_os
  run_install_step "02_base_packages" 8 "Install paket dasar" install_base_packages
  run_install_step "02b_dns_guard" 10 "Setup DNS resolver guard" setup_dns_resolver_guard
  run_install_step "03_vnstat" 12 "Setup vnStat" setup_vnstat
  run_install_step "04_system_optimizations" 16 "Optimasi sistem" apply_system_optimizations
  run_install_step "05_logrotate" 20 "Setup logrotate" setup_logrotate_optimizations

  run_install_step "06_node" 24 "Install Node.js" install_node_if_missing
  # Tetap jalan walau step 06 di-skip (lanjut-install setelah node terpasang
  # di /usr/local/bin oleh versi lama).
  ensure_node_system_path
  run_install_step "07_go" 28 "Install Go" install_go_if_missing
  run_install_step "08_xray" 33 "Install Xray" install_xray
  run_install_step "09_banner_assets" 36 "Setup banner default" setup_default_banner_assets
  run_install_step "09b_tunnel_group" 38 "Siapkan grup trafik tunnel" install_tunnel_group_dropins
  run_install_step "10_dropbear" 40 "Setup Dropbear" setup_dropbear
  run_install_step "11_database" 44 "Inisialisasi database" init_db
  run_install_step "12_harden_shells" 47 "Harden shell akun tunnel" harden_ssh_tunnel_shells
  # Checkpoint baru: lanjut-install dari versi lama tetap memasang shim DAN
  # route Nginx baru, walau langkah 13_nginx_cert lama sudah selesai.
  run_install_step "13_nginx_upgrade_headers" 52 "Setup Nginx, header WS/HTTPUpgrade dan sertifikat" setup_nginx_and_cert
  run_install_step "14_haproxy_upgrade_paths" 56 "Setup HAProxy TLS mux" setup_haproxy_tls_mux
  run_install_step "14b_cert_sync" 57 "Setup sinkron sertifikat TLS" setup_cert_sync
  run_install_step "15_zivpn_service" 60 "Setup ZIVPN" setup_zivpn_service_if_possible
  run_install_step "16_zivpn_nat" 62 "Setup NAT ZIVPN" setup_zivpn_udp_nat_rules
  run_install_step "17_udpcustom_service" 64 "Setup UDP Custom" setup_udpcustom_service_if_possible
  run_install_step "18_udpcustom_nat" 66 "Setup NAT UDP Custom" setup_udpcustom_udp_nat_rules
  run_install_step "19_udpgw" 68 "Setup UDPGW" setup_udpgw_service_if_possible
  run_install_step "20_udp_backend" 70 "Aktifkan backend UDP utama" enforce_single_udp_backend

  run_install_step "21_api_files" 73 "Tulis file API runtime" write_api_files
  run_install_step "22_go_mux_files" 76 "Tulis file Go mux" write_go_mux_files
  run_install_step "23_build_go" 79 "Build Go mux" build_go_files
  run_install_step "24_iplimit_checker" 82 "Tulis checker limit IP" write_iplimit_checker
  run_install_step "25_services" 85 "Setup service systemd" setup_services
  run_install_step "26_udp_bootfix" 87 "Setup UDP bootfix" setup_udp_bootfix_service
  run_install_step "27_auto_reboot" 88 "Setup auto reboot" setup_auto_reboot_timer
  run_install_step "28_auto_backup" 89 "Setup auto backup" setup_auto_backup_timer
  run_install_step "29_online_notify" 90 "Setup notifikasi online" setup_online_notify_timer
  run_install_step "30b_resource_autotune" 92 "Setup resource auto tune" setup_resource_autotune_timer
  run_install_step "30c_update_manager" 92 "Setup snapshot dan rollback update" install_update_manager
  run_install_step "31_summary_api" 93 "Install Summary API QPROJECT" install_summary_api_optional

  run_install_step "32_cli_menu" 95 "Tulis menu CLI" write_cli_menu
  reapply_api_docs_site_runtime
  run_install_step "33_auto_menu" 96 "Setup auto menu login" setup_auto_menu_login
  run_install_step "34_version_marker" 97 "Tulis marker versi" write_version_marker
  run_install_step "35_sync_token" 98 "Sinkron token ZIVPN dan API" sync_zivpn_auth_token_with_api_runtime
  # Selalu rekonsiliasi ulang walau checkpoint step 35 berasal dari instalasi lama.
  sync_zivpn_auth_token_with_api_runtime
  run_install_step "36_sshws_guard" 98 "Terapkan guard SSHWS" apply_sshws_loop_guard_rules
  run_install_step "37_tunnel_guard" 99 "Terapkan guard outbound tunnel" apply_tunnel_outbound_guard_rules
  run_install_step "37b_tunnel_security" 99 "Terapkan keamanan sshd dan trafik tunnel" apply_tunnel_security
  run_install_step "38_restart_chain" 99 "Restart layanan inti" apply_final_service_restart_chain
  # Opsional dan mati secara default; dipasang sebelum gerbang ON/OFF supaya
  # gerbang tetap menjadi aturan pertama di INPUT.
  run_install_step "38a_slowdns" 99 "Setup SlowDNS (opsional)" setup_slowdns
  run_install_step "38b_service_gate" 99 "Terapkan status ON/OFF layanan" apply_service_gates
  run_install_step "38c_extra_ports" 99 "Terapkan port TLS/NTLS tambahan" apply_extra_ports
  # Opsional dan mati secara default; masalah Bot Panel tidak boleh membuat install gagal.
  install_bot_panel || true
  ensure_dns_resolver_if_needed
  run_install_step "39_preflight" 100 "Preflight akhir" post_install_preflight
  show_install_progress 100 "Berhasil keinstall semua. Selamat, SC anda sudah selesai terinstall. GASSS LANGSUNG TESTTT BANGGG."
  install_display_finish

  clear_pending_operation
  clear_install_resume_state
  rm -f "${PENDING_INSTALL_SCRIPT}" >/dev/null 2>&1 || true
  # Setelah status pending dibersihkan, dan dengan '|| true': masalah tampilan
  # tidak boleh membuat install yang sudah selesai dianggap terputus.
  show_install_finished || true
  open_menu_after_install
}

main "$@"
