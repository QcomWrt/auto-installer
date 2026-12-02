# ==============================================================================
# lib/15_api_files.sh
# Penulisan file API runtime (endpoint /vps/*).
# Langkah install yang memanggil fungsi di bagian ini: 21_api_files
# Fungsi: write_api_files
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

write_api_files() {
  local ssh_ws_target_port
  ssh_ws_target_port="$(echo "${DROPBEAR_PORT}" | tr -cd '0-9')"
  [[ -z "${ssh_ws_target_port}" ]] && ssh_ws_target_port="109"
  if [[ "${ssh_ws_target_port}" -lt 1 || "${ssh_ws_target_port}" -gt 65535 ]]; then
    ssh_ws_target_port="109"
  fi

  log "Menulis API kompatibilitas..."
  mkdir -p "${APP_DIR}"

  cat > "${APP_DIR}/package.json" <<'EOF'
{
  "name": "sc-qproject-api",
  "version": "1.0.0",
  "private": true,
  "main": "api.js",
  "dependencies": {
    "dotenv": "^16.4.7",
    "express": "^4.21.2",
    "sqlite3": "^5.1.7",
    "ws": "^8.18.1"
  }
}
EOF

  cat > "${APP_DIR}/.env" <<EOF
PORT=${API_PORT}
DB_PATH=${DB_PATH}
DOMAIN=${DOMAIN}
API_DOCS_ENABLE=${API_DOCS_ENABLE}
BACKUP_WEB_ENABLE=${BACKUP_WEB_ENABLE}
WILDCARD_BUG_PREFIX=${WILDCARD_BUG_PREFIX}
WILDCARD_BUG_PREFIXES=${WILDCARD_BUG_PREFIXES}
WILDCARD_XRAY_HOST=${WILDCARD_XRAY_HOST}
WILDCARD_XRAY_HOSTS=${WILDCARD_XRAY_HOSTS}
XRAY_PUBLIC_HOST=${XRAY_PUBLIC_HOST}
XRAY_FRONT_DOMAIN=${XRAY_FRONT_DOMAIN}
XRAY_FRONT_DOMAINS=${XRAY_FRONT_DOMAINS}
AUTH_TOKEN=${API_AUTH_TOKEN}
API_AUTH_TOKEN=${API_AUTH_TOKEN}
ZIVPN_CONFIG=/etc/zivpn/config.json
ZIVPN_SERVICE=${ZIVPN_SERVICE_NAME}
ZIVPN_RELOAD_ON_AUTH_CHANGE=${ZIVPN_RELOAD_ON_AUTH_CHANGE}
ZIVPN_AUTH_APPLY_MODE=${ZIVPN_AUTH_APPLY_MODE}
ZIVPN_AUTH_MODE=${ZIVPN_AUTH_MODE}
ZIVPN_HTTP_AUTH_TOKEN=${ZIVPN_HTTP_AUTH_TOKEN}
ZIVPN_LIVE_TTL_SECONDS=${ZIVPN_LIVE_TTL_SECONDS}
ZIVPN_ACTIVE_WINDOW_SECONDS=${ZIVPN_ACTIVE_WINDOW_SECONDS}
ZIVPN_HANDOFF_GRACE_SECONDS=${ZIVPN_HANDOFF_GRACE_SECONDS}
SSH_WS_PORT=2082
SSH_WS_TARGET_PORT=${ssh_ws_target_port}
SSH_HTTP_BACKEND_HOST=127.0.0.1
SSH_HTTP_BACKEND_PORT=80
SSHWS_READER_BUFFER_KB=${SSHWS_READER_BUFFER_KB}
SSHWS_TCP_KEEPALIVE_SECONDS=${SSHWS_TCP_KEEPALIVE_SECONDS}
SSHWS_QUOTA_STATE_FILE=/var/lib/sc-qproject/sshws-quota.tsv
DROPBEAR_PORT=${DROPBEAR_PORT}
DROPBEAR_ALT_PORT=${DROPBEAR_ALT_PORT}
DROPBEAR_KEEPALIVE_SECONDS=${DROPBEAR_KEEPALIVE_SECONDS}
DROPBEAR_IDLE_TIMEOUT_SECONDS=${DROPBEAR_IDLE_TIMEOUT_SECONDS}
UDPCUSTOM_CONFIG=/root/udp/config.json
UDPCUSTOM_LISTEN_PORT=${UDPCUSTOM_LISTEN_PORT}
UDPCUSTOM_SERVICE=${UDPCUSTOM_SERVICE_NAME}
ACTIVE_UDP_BACKEND=${ACTIVE_UDP_BACKEND}
IPLIMIT_CHECK_INTERVAL_MINUTES=${IPLIMIT_CHECK_INTERVAL_MINUTES}
IPLIMIT_LOCK_MINUTES=${IPLIMIT_LOCK_MINUTES}
IPLIMIT_LOCK_HISTORY_RETENTION_DAYS=${IPLIMIT_LOCK_HISTORY_RETENTION_DAYS}
IPLIMIT_AUTO_LOCK_ENABLE=${IPLIMIT_AUTO_LOCK_ENABLE}
SLOWDNS_AUTO_LOCK_ENABLE=${SLOWDNS_AUTO_LOCK_ENABLE}
QUOTA_LOCK_ENABLE=${QUOTA_LOCK_ENABLE}
IPLIMIT_AUTO_TUNE=${IPLIMIT_AUTO_TUNE}
IPLIMIT_DEBUG=${IPLIMIT_DEBUG}
DROPBEAR_LOG_MAX_LINES=${DROPBEAR_LOG_MAX_LINES}
DROPBEAR_RECENT_LOG_MAX_LINES=${DROPBEAR_RECENT_LOG_MAX_LINES}
UDPHC_LOG_LINES_HISTORY=${UDPHC_LOG_LINES_HISTORY}
UDPHC_LOG_LINES_REALTIME=${UDPHC_LOG_LINES_REALTIME}
UDPHC_LOG_LINES_CHECKER=${UDPHC_LOG_LINES_CHECKER}
XRAY_BLOCK_TCP_PORTS=${XRAY_BLOCK_TCP_PORTS}
XRAY_RECENT_WINDOW_MINUTES=${XRAY_RECENT_WINDOW_MINUTES}
XRAY_ACTIVE_WINDOW_SECONDS=${XRAY_ACTIVE_WINDOW_SECONDS}
XRAY_MIN_HITS_PER_IP=${XRAY_MIN_HITS_PER_IP}
XRAY_IP_GROUP_MASK=${XRAY_IP_GROUP_MASK}
XRAY_REAL_IP_ENABLE=${XRAY_REAL_IP_ENABLE}
XRAY_XHTTP_ENABLE=${XRAY_XHTTP_ENABLE}
XRAY_MULTIPATH_ENABLE=${XRAY_MULTIPATH_ENABLE}
EXTRA_TLS_PORTS=${EXTRA_TLS_PORTS}
EXTRA_NTLS_PORTS=${EXTRA_NTLS_PORTS}
TUNNEL_LOCAL_GUARD_ENABLE=${TUNNEL_LOCAL_GUARD_ENABLE}
TUNNEL_ADMIN_SSH_ALLOW=${TUNNEL_ADMIN_SSH_ALLOW}
SSH_BRUTE_GUARD_ENABLE=${SSH_BRUTE_GUARD_ENABLE}
SSHD_HARDEN_ENABLE=${SSHD_HARDEN_ENABLE}
SERVICE_SSH_ENABLE=${SERVICE_SSH_ENABLE}
SERVICE_VMESS_ENABLE=${SERVICE_VMESS_ENABLE}
SERVICE_VLESS_ENABLE=${SERVICE_VLESS_ENABLE}
SERVICE_TROJAN_ENABLE=${SERVICE_TROJAN_ENABLE}
SERVICE_UDP_ENABLE=${SERVICE_UDP_ENABLE}
XRAY_LIVE_IP_TTL_SECONDS=${XRAY_LIVE_IP_TTL_SECONDS}
XRAY_PATHS_VMESS=${XRAY_PATHS_VMESS}
XRAY_PATHS_VLESS=${XRAY_PATHS_VLESS}
XRAY_PATHS_TROJAN=${XRAY_PATHS_TROJAN}
NETWORK_COMPAT_ENABLE=${NETWORK_COMPAT_ENABLE}
NETWORK_TCP_MSS=${NETWORK_TCP_MSS}
DNS_GUARD_ENABLE=${DNS_GUARD_ENABLE}
DNS_GUARD_INTERVAL_MINUTES=${DNS_GUARD_INTERVAL_MINUTES}
XRAY_OUTBOUND_DOMAIN_STRATEGY=${XRAY_OUTBOUND_DOMAIN_STRATEGY}
VMESS_BUG_PROFILE_ADDRESS=${VMESS_BUG_PROFILE_ADDRESS}
VMESS_BUG_PROFILE_SNI=${VMESS_BUG_PROFILE_SNI}
VMESS_BUG_PROFILE_HOST=${VMESS_BUG_PROFILE_HOST}
VMESS_BUG_PROFILE_ALLOW_INSECURE=${VMESS_BUG_PROFILE_ALLOW_INSECURE}
SSH_HC_AUTH_LOOKBACK_HOURS=${SSH_HC_AUTH_LOOKBACK_HOURS}
SSHWS_UDPGW_PORTS=${SSHWS_UDPGW_PORTS}
SSHWS_UDPGW_SINGLE_PROCESS=${SSHWS_UDPGW_SINGLE_PROCESS}
SSHWS_UDPGW_MAX_CLIENTS=${SSHWS_UDPGW_MAX_CLIENTS}
SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT=${SSHWS_UDPGW_MAX_CONNECTIONS_PER_CLIENT}
SSHWS_UDPGW_MEMORY_MAX=${SSHWS_UDPGW_MEMORY_MAX}
SSHWS_UDPGW_BIND_ADDR=${SSHWS_UDPGW_BIND_ADDR}
SSHWS_UDPGW_CLIENT_SNDBUF=${SSHWS_UDPGW_CLIENT_SNDBUF}
SSHWS_ACCOUNT_SESSION_HARD_LIMIT=${SSHWS_ACCOUNT_SESSION_HARD_LIMIT}
SSH_TUNNEL_SHELL=${SSH_TUNNEL_SHELL}
SSH_TUNNEL_BLOCK_OUTBOUND_SSH=${SSH_TUNNEL_BLOCK_OUTBOUND_SSH}
SSH_TUNNEL_BLOCK_OUTBOUND_PORTS=${SSH_TUNNEL_BLOCK_OUTBOUND_PORTS}
TUNNEL_ABUSE_GUARD_ENABLE=${TUNNEL_ABUSE_GUARD_ENABLE}
TUNNEL_ABUSE_BLOCK_TCP_PORTS=${TUNNEL_ABUSE_BLOCK_TCP_PORTS}
TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}
TELEGRAM_CHAT_ID=${TELEGRAM_CHAT_ID}
BOT_PANEL_ENABLE=${BOT_PANEL_ENABLE}
BOT_PANEL_TOKEN=${BOT_PANEL_TOKEN}
BOT_PANEL_ADMIN_IDS=${BOT_PANEL_ADMIN_IDS}
BOT_ACCOUNT_EVENT_WEBHOOK_URL=${BOT_ACCOUNT_EVENT_WEBHOOK_URL}
BOT_ACCOUNT_EVENT_WEBHOOK_TOKEN=${BOT_ACCOUNT_EVENT_WEBHOOK_TOKEN}
AUTO_REBOOT_ENABLE=${AUTO_REBOOT_ENABLE}
AUTO_REBOOT_INTERVAL_MINUTES=${AUTO_REBOOT_INTERVAL_MINUTES}
AUTO_REBOOT_SCHEDULE_MODE=${AUTO_REBOOT_SCHEDULE_MODE}
AUTO_REBOOT_WIB_HOUR=${AUTO_REBOOT_WIB_HOUR}
ONLINE_NOTIFY_ENABLE=${ONLINE_NOTIFY_ENABLE}
ONLINE_NOTIFY_INTERVAL_HOURS=${ONLINE_NOTIFY_INTERVAL_HOURS}
ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS=${ONLINE_NOTIFY_ACTIVE_WINDOW_SECONDS}
RESOURCE_AUTOTUNE_ENABLE=${RESOURCE_AUTOTUNE_ENABLE}
RESOURCE_TARGET_USAGE_PERCENT=${RESOURCE_TARGET_USAGE_PERCENT}
RESOURCE_AUTOTUNE_INTERVAL_MINUTES=${RESOURCE_AUTOTUNE_INTERVAL_MINUTES}
RESOURCE_CAPACITY_STATE_FILE=${RESOURCE_CAPACITY_STATE_FILE}
EXPIRED_ACCOUNT_RETENTION_DAYS=${EXPIRED_ACCOUNT_RETENTION_DAYS}
HAPROXY_TCPLOG_ENABLE=${HAPROXY_TCPLOG_ENABLE}
HAPROXY_SERVICE_LIMIT_NOFILE=${HAPROXY_SERVICE_LIMIT_NOFILE}
HAPROXY_MAXCONN=${HAPROXY_MAXCONN}
HAPROXY_NBTHREAD=${HAPROXY_NBTHREAD}
SC_API_MEMORY_MAX=${SC_API_MEMORY_MAX}
SSHWS_SERVICE_MEMORY_MAX=${SSHWS_SERVICE_MEMORY_MAX}
EOF
  chmod 600 "${APP_DIR}/.env"

  cat > "${APP_DIR}/api.js" <<'EOF'
const express = require('express');
const fs = require('fs');
const https = require('https');
const sqlite3 = require('sqlite3').verbose();
const { execFileSync, execFile } = require('child_process');
const crypto = require('crypto');
try { require('dotenv').config(); } catch (_) {}

const app = express();
const jsonBodyParser = express.json({ limit: '1mb' });
// Endpoint restore backup memakai parser sendiri (teks mentah, batas lebih
// besar). Parser global harus melewatinya, sebab kalau body sudah dibaca di
// sini maka parser milik route tidak pernah berlaku dan unggahan di atas 1mb
// selalu ditolak 413.
app.use((req, res, next) => {
  if (['/vps/backup/restore', '/vps/backup/import'].includes(req.path)) return next();
  return jsonBodyParser(req, res, next);
});

process.on('unhandledRejection', (reason) => {
  console.error('[runtime] unhandledRejection:', reason?.stack || reason?.message || reason);
});
process.on('uncaughtException', (err) => {
  console.error('[runtime] uncaughtException:', err?.stack || err?.message || err);
});

const PORT = Number(process.env.PORT || 8088);
const DB_PATH = process.env.DB_PATH || '/usr/sbin/potatonc/potato.db';
const DOMAIN = String(process.env.DOMAIN || '').trim();
function normalizeHost(raw) {
  let host = String(raw || '').trim().toLowerCase();
  host = host.replace(/^https?:\/\//, '').split('/')[0].split(':')[0];
  host = host.replace(/[^a-z0-9.-]/g, '').replace(/^\.+|\.+$/g, '').replace(/\.+/g, '.');
  return host;
}
function parseHostList(raw) {
  return String(raw || '')
    .split(/[,\s;|]+/)
    .map((v) => normalizeHost(v))
    .filter(Boolean)
    .filter((v, i, arr) => arr.indexOf(v) === i);
}
function pushUniqueHost(list, host) {
  const clean = normalizeHost(host);
  if (clean && !list.includes(clean)) list.push(clean);
}
function buildXrayAliasHosts() {
  const domain = normalizeHost(DOMAIN);
  const aliases = [];
  const hasExplicitAliasSource = Boolean(
    String(process.env.WILDCARD_XRAY_HOSTS || process.env.WILDCARD_XRAY_HOST || process.env.WILDCARD_BUG_PREFIXES || process.env.WILDCARD_BUG_PREFIX || '').trim()
  );
  const exacts = hasExplicitAliasSource
    ? [
        ...parseHostList(process.env.WILDCARD_XRAY_HOSTS || ''),
        ...parseHostList(process.env.WILDCARD_XRAY_HOST || '')
      ]
    : parseHostList(process.env.XRAY_PUBLIC_HOST || '');
  for (const host of exacts) {
    if (host && host !== domain) pushUniqueHost(aliases, host);
  }
  const prefixes = [
    ...parseHostList(process.env.WILDCARD_BUG_PREFIXES || ''),
    ...parseHostList(process.env.WILDCARD_BUG_PREFIX || '')
  ];
  for (const prefix of prefixes) {
    if (!prefix || !domain) continue;
    const host = prefix === domain || prefix.endsWith(`.${domain}`) ? prefix : `${prefix}.${domain}`;
    if (host !== domain) pushUniqueHost(aliases, host);
  }
  return aliases;
}
function buildXrayPublicHost() {
  return buildXrayAliasHosts()[0] || normalizeHost(DOMAIN);
}
const XRAY_ALIAS_HOSTS = buildXrayAliasHosts();
const XRAY_PUBLIC_HOST = buildXrayPublicHost();
const XRAY_LINK_HOST = normalizeHost(DOMAIN) || XRAY_PUBLIC_HOST;
const XRAY_FRONT_HOSTS = [
  ...parseHostList(process.env.XRAY_FRONT_DOMAINS || ''),
  ...parseHostList(process.env.XRAY_FRONT_DOMAIN || '')
].filter((v, i, arr) => arr.indexOf(v) === i);
function buildXrayFrontTargets() {
  const hosts = [];
  pushUniqueHost(hosts, XRAY_LINK_HOST || XRAY_PUBLIC_HOST || DOMAIN);
  for (const aliasHost of XRAY_ALIAS_HOSTS) pushUniqueHost(hosts, aliasHost);
  if (hosts.length < 1) return [];
  const targets = [];
  for (const address of XRAY_FRONT_HOSTS) {
    for (const host of hosts) {
      targets.push({
        address,
        host,
        host_type: host === (XRAY_LINK_HOST || XRAY_PUBLIC_HOST || DOMAIN) ? 'base' : 'wildcard'
      });
    }
  }
  return targets;
}
const XRAY_FRONT_TARGETS = buildXrayFrontTargets();
const XRAY_OUTBOUND_DOMAIN_STRATEGY = (() => {
  const value = String(process.env.XRAY_OUTBOUND_DOMAIN_STRATEGY || 'AsIs').trim().toLowerCase();
  if (value === 'asis') return 'AsIs';
  if (value === 'useip') return 'UseIP';
  if (value === 'useipv6') return 'UseIPv6';
  return 'UseIPv4';
})();
const AUTH_TOKEN = String(process.env.AUTH_TOKEN || '').trim();
const BACKUP_WEB_ENABLE = String(process.env.BACKUP_WEB_ENABLE || '0').trim() === '1';
const BACKUP_DIR = String(process.env.AUTO_BACKUP_DIR || '/root/backup-sc-qproject').trim() || '/root/backup-sc-qproject';
const ZIVPN_CONFIG = process.env.ZIVPN_CONFIG || '/etc/zivpn/config.json';
const ZIVPN_SERVICE = process.env.ZIVPN_SERVICE || 'zivpn';
const ZIVPN_AUTH_MODE = String(process.env.ZIVPN_AUTH_MODE || 'http').trim().toLowerCase();
const ZIVPN_HTTP_AUTH_TOKEN = String(process.env.ZIVPN_HTTP_AUTH_TOKEN || AUTH_TOKEN).trim();
const ZIVPN_LIVE_TTL_SECONDS_RAW = Number(process.env.ZIVPN_LIVE_TTL_SECONDS || 300);
const ZIVPN_LIVE_TTL_SECONDS = Number.isFinite(ZIVPN_LIVE_TTL_SECONDS_RAW) && ZIVPN_LIVE_TTL_SECONDS_RAW >= 20
  ? Math.min(Math.floor(ZIVPN_LIVE_TTL_SECONDS_RAW), 1800)
  : 90;
const DEFAULT_TUNNEL_SHELL = '/usr/local/sbin/sc-qproject-tunnel-shell';
const SSH_TUNNEL_SHELL = String(process.env.SSH_TUNNEL_SHELL || DEFAULT_TUNNEL_SHELL).trim() || DEFAULT_TUNNEL_SHELL;
const ZIVPN_RELOAD_ON_AUTH_CHANGE = String(process.env.ZIVPN_RELOAD_ON_AUTH_CHANGE || '0').trim() === '1';
const ZIVPN_AUTH_APPLY_MODE_RAW = String(process.env.ZIVPN_AUTH_APPLY_MODE || '').trim().toLowerCase();
const ZIVPN_AUTH_APPLY_MODE = ZIVPN_AUTH_APPLY_MODE_RAW || (ZIVPN_RELOAD_ON_AUTH_CHANGE ? 'restart' : 'reload-restart');
const UDPCUSTOM_CONFIG = process.env.UDPCUSTOM_CONFIG || '/root/udp/config.json';
const UDPCUSTOM_SERVICE = process.env.UDPCUSTOM_SERVICE || 'sc-qproject-udpcustom';
const DROPBEAR_PORT = String(process.env.DROPBEAR_PORT || '109').trim();
const DROPBEAR_ALT_PORT = String(process.env.DROPBEAR_ALT_PORT || '143').trim();
const SSHWS_UDPGW_PORTS = String(process.env.SSHWS_UDPGW_PORTS || '7300,7200')
  .split(',')
  .map((v) => String(v || '').trim())
  .filter((v) => /^[0-9]{1,5}$/.test(v))
  .filter((v, i, arr) => arr.indexOf(v) === i);
const SSHWS_UDPGW_SINGLE_PROCESS = /^(1|true|yes|on)$/i.test(
  String(process.env.SSHWS_UDPGW_SINGLE_PROCESS || '1').trim()
);
function sshUdpgwServiceUnits(allConfigured = false) {
  const ports = SSHWS_UDPGW_PORTS.length > 0 ? SSHWS_UDPGW_PORTS : ['7300', '7200'];
  const selected = SSHWS_UDPGW_SINGLE_PROCESS && !allConfigured ? ports.slice(0, 1) : ports;
  return selected.map((port) => `sc-qproject-udpgw@${port}.service`);
}
function sshUdpgwAliasServiceUnits(singleOnly = false) {
  if (!fs.existsSync('/etc/systemd/system/sc-qproject-udpgw-alias.service')) return [];
  if (singleOnly && !SSHWS_UDPGW_SINGLE_PROCESS) return [];
  return ['sc-qproject-udpgw-alias.service'];
}
const TELEGRAM_BOT_TOKEN = String(process.env.TELEGRAM_BOT_TOKEN || '').trim();
const TELEGRAM_CHAT_ID = String(process.env.TELEGRAM_CHAT_ID || '').trim();
const QUOTA_BYTES_PER_GB = 1024 * 1024 * 1024;
const RESOURCE_CAPACITY_STATE_FILE = String(process.env.RESOURCE_CAPACITY_STATE_FILE || '/var/lib/sc-qproject/capacity.env').trim();
const EXPIRED_ACCOUNT_RETENTION_DAYS = Math.min(
  3650,
  Math.max(1, Number(process.env.EXPIRED_ACCOUNT_RETENTION_DAYS || 30) || 30)
);
const EXPIRED_ACCOUNT_PURGE_INTERVAL_MS = 24 * 60 * 60 * 1000;

const db = new sqlite3.Database(DB_PATH);
db.on('error', (err) => {
  console.error('[sqlite] error:', err?.message || err);
});
function readKeyValueFile(filePath) {
  try {
    if (!filePath || !fs.existsSync(filePath)) return {};
    const raw = String(fs.readFileSync(filePath, 'utf8') || '');
    const out = {};
    for (const line of raw.split(/\r?\n/)) {
      if (!line || /^\s*#/.test(line)) continue;
      const i = line.indexOf('=');
      if (i <= 0) continue;
      const key = line.slice(0, i).trim();
      let value = line.slice(i + 1).trim();
      if ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'"))) {
        value = value.slice(1, -1);
      }
      if (key) out[key] = value;
    }
    return out;
  } catch (_) {
    return {};
  }
}
function readCapacityState() {
  const kv = readKeyValueFile(RESOURCE_CAPACITY_STATE_FILE);
  const numKeys = new Set([
    'RESOURCE_TARGET_PERCENT',
    'RAM_TOTAL_MIB',
    'RAM_USED_MIB',
    'RAM_USED_PERCENT',
    'CPU_USED_PERCENT',
    'CPU_CORES',
    'ACTIVE_CONNECTION_COUNT',
    'ACTIVE_UNIQUE_IP_COUNT',
    'ACTIVE_SSH_USER_COUNT',
    'ACTIVE_XRAY_USER_COUNT',
    'ACTIVE_UDPHC_USER_COUNT',
    'ACTIVE_ZIVPN_USER_COUNT',
    'ACTIVE_USER_ESTIMATE',
    'ACTIVE_ACCOUNT_TOTAL',
    'CAPACITY_ACTIVE_USER_TARGET',
    'USER_RAM_ESTIMATE_MIB',
    'USER_CPU_ESTIMATE_PERCENT',
    'CAN_ADD_USERS',
    'RECOMMENDED_ADD_BATCH'
  ]);
  const out = {};
  for (const [key, value] of Object.entries(kv)) {
    if (numKeys.has(key)) {
      const n = Number(value);
      out[key.toLowerCase()] = Number.isFinite(n) ? n : value;
    } else {
      out[key.toLowerCase()] = value;
    }
  }
  return {
    state_file: RESOURCE_CAPACITY_STATE_FILE,
    ready: Object.keys(kv).length > 0,
    ...out
  };
}

function normalizeXrayPath(raw, fallback = '/') {
  const source = String(raw || '').trim();
  const base = source || String(fallback || '/').trim() || '/';
  let path = base.startsWith('/') ? base : `/${base}`;
  path = path.replace(/\/+/g, '/');
  return path || '/';
}
function parseXrayPathList(raw, fallback) {
  const list = String(raw || '')
    .split(',')
    .map((v) => normalizeXrayPath(v, ''))
    .filter((v) => v && v !== '/')
    .filter((v, i, arr) => arr.indexOf(v) === i);
  if (list.length > 0) return list;
  return [normalizeXrayPath(fallback, '/')];
}
const XRAY_PATHS_VMESS = parseXrayPathList(process.env.XRAY_PATHS_VMESS, '/vmess');
const XRAY_PATHS_VLESS = parseXrayPathList(process.env.XRAY_PATHS_VLESS, '/vless');
const XRAY_PATHS_TROJAN = parseXrayPathList(process.env.XRAY_PATHS_TROJAN, '/trojan');
const XRAY_PATH_VMESS = XRAY_PATHS_VMESS[0];
const XRAY_PATH_VLESS = XRAY_PATHS_VLESS[0];
const XRAY_PATH_TROJAN = XRAY_PATHS_TROJAN[0];
const XRAY_REAL_IP_ENABLE = /^(1|true|yes|on)$/i.test(String(process.env.XRAY_REAL_IP_ENABLE || '0').trim());
const XRAY_TRUSTED_PROXY_HEADER = 'X-SC-Real-IP-Proxy';
function withXrayRealIp(streamSettings) {
  if (!XRAY_REAL_IP_ENABLE) return streamSettings;
  return {
    ...streamSettings,
    sockopt: {
      ...(streamSettings?.sockopt || {}),
      trustedXForwardedFor: [XRAY_TRUSTED_PROXY_HEADER]
    }
  };
}
const XRAY_PUBLIC_HOST_IS_CUSTOM = Boolean(XRAY_PUBLIC_HOST && normalizeHost(DOMAIN) && XRAY_PUBLIC_HOST !== normalizeHost(DOMAIN));
const VMESS_BUG_PROFILE_ADDRESS = normalizeHost(process.env.VMESS_BUG_PROFILE_ADDRESS || '') || (XRAY_PUBLIC_HOST_IS_CUSTOM ? XRAY_PUBLIC_HOST : '');
const VMESS_BUG_PROFILE_SNI = normalizeHost(process.env.VMESS_BUG_PROFILE_SNI || '') || (XRAY_PUBLIC_HOST_IS_CUSTOM ? XRAY_PUBLIC_HOST : '');
const VMESS_BUG_PROFILE_HOST = normalizeHost(process.env.VMESS_BUG_PROFILE_HOST || '') || VMESS_BUG_PROFILE_ADDRESS;
const VMESS_BUG_PROFILE_ALLOW_INSECURE = String(process.env.VMESS_BUG_PROFILE_ALLOW_INSECURE || '1').trim() === '1';
const XRAY_BLOCK_TCP_PORTS = String(process.env.XRAY_BLOCK_TCP_PORTS || '80,443')
  .split(',')
  .map((v) => Number(String(v || '').trim()))
  .filter((n) => Number.isInteger(n) && n > 0 && n <= 65535);
const CHECK_INTERVAL_MINUTES_RAW = Number(process.env.IPLIMIT_CHECK_INTERVAL_MINUTES || 10);
const CHECK_INTERVAL_MINUTES = Number.isFinite(CHECK_INTERVAL_MINUTES_RAW) && CHECK_INTERVAL_MINUTES_RAW > 0
  ? Math.floor(CHECK_INTERVAL_MINUTES_RAW)
  : 10;
const LOCK_RECHECK_GRACE_SECONDS = Math.max(180, CHECK_INTERVAL_MINUTES * 120);
const SAFE_EXEC_TIMEOUT_MS = Math.max(3000, Number(process.env.SC_SAFE_EXEC_TIMEOUT_MS || 15000) || 15000);

function ok(res, data, message = 'success') {
  return res.json({ meta: { code: 200, message }, data });
}
function fail(res, code, message) {
  return res.status(code).json({ meta: { code, message }, message });
}
function auth(req, res, next) {
  const rawAuth = String(req.headers.authorization || '').trim();
  const bearer = rawAuth.toLowerCase().startsWith('bearer ') ? rawAuth.slice(7).trim() : '';
  const token = bearer ||
    String(req.headers['x-sc-event-token'] || '').trim() ||
    String(req.headers['x-webhook-token'] || '').trim() ||
    rawAuth;
  if (!token || token !== AUTH_TOKEN) return fail(res, 401, 'unauthorized');
  next();
}
function atomicWriteControlFile(filePath, content, mode = 0o600) {
  const dir = require('path').dirname(filePath);
  fs.mkdirSync(dir, { recursive: true });
  const tmp = `${filePath}.${process.pid}.${crypto.randomBytes(5).toString('hex')}.tmp`;
  try {
    fs.writeFileSync(tmp, content, { encoding: 'utf8', mode });
    fs.renameSync(tmp, filePath);
    try { fs.chmodSync(filePath, mode); } catch (_) {}
  } finally {
    try { if (fs.existsSync(tmp)) fs.unlinkSync(tmp); } catch (_) {}
  }
}
function safeControlValue(raw, maxLen = 180) {
  return String(raw ?? '').replace(/[\r\n=]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, maxLen);
}
function systemctlControl(action, units) {
  try {
    execFileSync('/bin/systemctl', [action, ...units], { stdio: 'ignore', timeout: 30000 });
    return true;
  } catch (_) { return false; }
}
let vpsLocationCache = { at: 0, data: { city: '-', isp: '-' } };
function sanitizeInfoText(raw, maxLen = 96) {
  return String(raw || '')
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLen) || '-';
}
function fetchJsonHttps(url, timeoutMs = 2500) {
  return new Promise((resolve) => {
    try {
      const req = https.get(url, { timeout: timeoutMs, headers: { Accept: 'application/json' } }, (res) => {
        let body = '';
        res.setEncoding('utf8');
        res.on('data', (chunk) => {
          body += chunk;
          if (body.length > 65536) {
            try { req.destroy(); } catch (_) {}
          }
        });
        res.on('end', () => {
          try {
            resolve(JSON.parse(body || '{}'));
          } catch (_) {
            resolve(null);
          }
        });
      });
      req.on('timeout', () => {
        try { req.destroy(); } catch (_) {}
        resolve(null);
      });
      req.on('error', () => resolve(null));
    } catch (_) {
      resolve(null);
    }
  });
}
async function getVpsLocationInfo() {
  const now = Date.now();
  if (vpsLocationCache.at > 0 && now - vpsLocationCache.at < 10 * 60 * 1000) {
    return vpsLocationCache.data;
  }
  const info = await fetchJsonHttps('https://ipinfo.io/json');
  const data = {
    city: sanitizeInfoText(info?.city || info?.region || '-'),
    isp: sanitizeInfoText(info?.org || info?.isp || info?.as || '-')
  };
  vpsLocationCache = { at: now, data };
  return data;
}
function parseIntId(raw) {
  const s = String(raw ?? '').trim();
  if (!s) return null;
  const n = Number(s);
  return Number.isInteger(n) ? n : null;
}
function parseZivpnAuthString(raw) {
  const authRaw = String(raw || '').trim();
  if (!authRaw) return { username: '', password: '' };
  const sep = authRaw.indexOf(':');
  if (sep <= 0) return { username: '', password: '' };
  const username = authRaw.slice(0, sep).trim().toLowerCase();
  const password = authRaw.slice(sep + 1);
  return { username, password };
}
function isExpiredDate(dateExp) {
  const raw = String(dateExp || '').trim();
  if (!raw) return false;
  const iso = raw.length <= 10 ? `${raw}T23:59:59` : raw;
  const dt = new Date(iso);
  if (Number.isNaN(dt.getTime())) return false;
  return dt.getTime() <= Date.now();
}
function getRequestIp(req) {
  const direct = String(req?.socket?.remoteAddress || '').trim();
  const real = String(req?.headers?.['x-real-ip'] || '').trim();
  const fwd = String(req?.headers?.['x-forwarded-for'] || '').split(',')[0].trim();
  const ip = real || fwd || direct || '-';
  return ip.replace(/^::ffff:/, '');
}
function isLoopbackIp(ip) {
  const v = String(ip || '').trim().toLowerCase();
  return v === '127.0.0.1' || v === '::1' || v === 'localhost';
}
function parseIpFromAddr(raw) {
  const v = String(raw || '').trim();
  if (!v) return '';
  if (v.startsWith('[')) {
    const m = v.match(/^\[([^\]]+)\](?::\d+)?$/);
    if (m) return String(m[1] || '').trim();
  }
  if (v.includes(':') && !v.includes('.')) {
    const colonCount = (v.match(/:/g) || []).length;
    if (colonCount > 1) return v;
  }
  const mPort = v.match(/^(.+):(\d{1,5})$/);
  if (mPort) return String(mPort[1] || '').trim();
  return v;
}
function resolveZivpnAuthIp(req) {
  const bodyAddr = String(req?.body?.addr || req?.body?.source || '').trim();
  const fromBody = parseIpFromAddr(bodyAddr).replace(/^::ffff:/, '');
  if (fromBody && !isLoopbackIp(fromBody)) return fromBody;
  return getRequestIp(req);
}
function logZivpnAuth(result, reason, ip, user = '') {
  const r = String(result || '').trim().toLowerCase() || 'unknown';
  const rs = String(reason || '').trim().toLowerCase() || 'n/a';
  const src = String(ip || '-').trim() || '-';
  const u = String(user || '').trim() || '-';
  console.log(`[zivpn-auth] result=${r} reason=${rs} ip=${src} user=${u}`);
}
async function touchZivpnLiveSession(username, ip) {
  try {
    const u = String(username || '').trim().toLowerCase();
    const src = String(ip || '').trim();
    if (!u || !src || src === '-' || isLoopbackIp(src)) return;
    const nowTs = Math.floor(Date.now() / 1000);
    await run(
      `INSERT INTO zivpn_live_sessions(username, ip, first_seen, last_seen, hits)
       VALUES(?, ?, ?, ?, 1)
       ON CONFLICT(username, ip)
       DO UPDATE SET last_seen=excluded.last_seen, hits=zivpn_live_sessions.hits + 1`,
      [u, src, nowTs, nowTs]
    ).catch(() => {});
  } catch (_) {}
}
async function cleanupZivpnLiveSessions() {
  try {
    const nowTs = Math.floor(Date.now() / 1000);
    const ttl = Math.max(20, Number(ZIVPN_LIVE_TTL_SECONDS || 300));
    await run("DELETE FROM zivpn_live_sessions WHERE last_seen < ?", [nowTs - ttl]).catch(() => {});
  } catch (_) {}
}
async function ensureApiRuntimeTables() {
  await run(`CREATE TABLE IF NOT EXISTS zivpn_live_sessions (
    username TEXT NOT NULL,
    ip TEXT NOT NULL,
    first_seen INTEGER NOT NULL,
    last_seen INTEGER NOT NULL,
    hits INTEGER DEFAULT 1,
    PRIMARY KEY (username, ip)
  )`).catch(() => {});
  await run(`CREATE TABLE IF NOT EXISTS account_trial_flags (
    account_type TEXT NOT NULL,
    username TEXT NOT NULL,
    created_at INTEGER DEFAULT (strftime('%s','now')),
    PRIMARY KEY (account_type, username)
  )`).catch(() => {});
  const accountIndexes = [
    'CREATE INDEX IF NOT EXISTS idx_account_sshs_status_exp ON account_sshs(status, date_exp)',
    'CREATE INDEX IF NOT EXISTS idx_account_vmesses_status_exp ON account_vmesses(status, date_exp)',
    'CREATE INDEX IF NOT EXISTS idx_account_vlesses_status_exp ON account_vlesses(status, date_exp)',
    'CREATE INDEX IF NOT EXISTS idx_account_trojans_status_exp ON account_trojans(status, date_exp)'
  ];
  for (const sql of accountIndexes) await run(sql).catch(() => {});
  await cleanupZivpnLiveSessions().catch(() => {});
}
function getOwnerInfo(req, body = {}) {
  const ownerTelegramId = parseIntId(
    req?.headers?.['x-telegram-user-id'] ??
    body?.telegram_user_id ??
    body?.owner_telegram_id ??
    body?.user_id
  );
  const ownerTelegramChatId = parseIntId(
    req?.headers?.['x-telegram-chat-id'] ??
    body?.telegram_chat_id ??
    body?.owner_telegram_chat_id ??
    body?.chat_id
  );
  return { ownerTelegramId, ownerTelegramChatId };
}
app.post('/internal/zivpn-auth', async (req, res) => {
  const reqIp = resolveZivpnAuthIp(req);
  try {
    const queryToken = String(req.query?.token || '').trim();
    const headerToken = String(req.headers?.['x-auth-token'] || '').trim();
    if (ZIVPN_HTTP_AUTH_TOKEN && queryToken !== ZIVPN_HTTP_AUTH_TOKEN && headerToken !== ZIVPN_HTTP_AUTH_TOKEN) {
      logZivpnAuth('deny', 'bad-token', reqIp);
      return res.status(401).json({ ok: false, id: '' });
    }
    const authRaw = String(req.body?.auth || '').trim();
    if (!authRaw) {
      logZivpnAuth('deny', 'empty-auth', reqIp);
      return res.json({ ok: false, id: '' });
    }
    let row = null;
    const userPass = parseZivpnAuthString(authRaw);
    if (userPass.username && userPass.password) {
      row = await get(
        "SELECT username, password, status, date_exp FROM account_sshs WHERE LOWER(username)=LOWER(?) LIMIT 1",
        [userPass.username]
      ).catch(() => null);
      if (!row) {
        logZivpnAuth('deny', 'user-not-found', reqIp, userPass.username);
        return res.json({ ok: false, id: '' });
      }
      if (String(row?.password || '') !== userPass.password) {
        logZivpnAuth('deny', 'bad-password', reqIp, userPass.username);
        return res.json({ ok: false, id: '' });
      }
    } else {
      row = await get(
        "SELECT username, password, status, date_exp FROM account_sshs WHERE LOWER(username)=LOWER(?) LIMIT 1",
        [authRaw]
      ).catch(() => null);
      if (!row) {
        row = await get(
          "SELECT username, password, status, date_exp FROM account_sshs WHERE password=? ORDER BY LOWER(username) LIMIT 1",
          [authRaw]
        ).catch(() => null);
      }
    }
    if (!row) {
      logZivpnAuth('deny', 'user-not-found', reqIp, authRaw);
      return res.json({ ok: false, id: '' });
    }
    const status = String(row?.status || '').trim().toUpperCase();
    const resolvedUser = String(row?.username || authRaw).trim() || authRaw;
    if (status !== 'AKTIF') {
      logZivpnAuth('deny', `status-${status || 'unknown'}`, reqIp, resolvedUser);
      return res.json({ ok: false, id: '' });
    }
    if (isExpiredDate(row?.date_exp)) {
      logZivpnAuth('deny', 'expired', reqIp, resolvedUser);
      return res.json({ ok: false, id: '' });
    }
    await touchZivpnLiveSession(resolvedUser, reqIp);
    logZivpnAuth('allow', 'ok', reqIp, resolvedUser);
    return res.json({ ok: true, id: resolvedUser });
  } catch (_) {
    logZivpnAuth('deny', 'internal-error', reqIp);
    return res.json({ ok: false, id: '' });
  }
});
// Notifikasi Telegram dikirim sebagai plain text (tanpa parse_mode), jadi
// karakter apa pun di username atau domain tidak bisa membuat Telegram menolak
// pesan. Pesan di atas batas 4096 karakter dipecah per baris.
const TELEGRAM_TEXT_LIMIT = 3800;
const NOTIFY_RULE = '━━━━━━━━━━━━━━━━━━━━━━';
const NOTIFY_SUBRULE = '──────────────────────';
// Penanda bagian yang bisa disalin sekali sentuh (username, password, format
// HTTP Custom, link). Saat dikirim, penanda dibuang dan diganti entity "code"
// Telegram (offset UTF-16, sama dengan panjang string JS). Teks tetap polos,
// jadi tidak perlu escape HTML dan tidak ada karakter yang bisa ditolak.
const NOTIFY_CODE_OPEN = '\u0001';
const NOTIFY_CODE_CLOSE = '\u0002';

function notifyCode(value) {
  const text = String(value ?? '').replace(/[\u0001\u0002]/g, '');
  return text ? `${NOTIFY_CODE_OPEN}${text}${NOTIFY_CODE_CLOSE}` : '';
}

function telegramCodeEntities(markedText) {
  const entities = [];
  let text = '';
  let openAt = -1;
  for (const ch of String(markedText || '')) {
    if (ch === NOTIFY_CODE_OPEN) {
      openAt = text.length;
    } else if (ch === NOTIFY_CODE_CLOSE) {
      if (openAt >= 0 && text.length > openAt) entities.push({ type: 'code', offset: openAt, length: text.length - openAt });
      openAt = -1;
    } else {
      text += ch;
    }
  }
  // Penanda yang terpotong saat pesan dipecah: tutup di ujung bagian ini.
  if (openAt >= 0 && text.length > openAt) entities.push({ type: 'code', offset: openAt, length: text.length - openAt });
  return { text, entities };
}

function splitTelegramText(text, limit = TELEGRAM_TEXT_LIMIT) {
  const chunks = [];
  let current = '';
  for (const rawLine of String(text || '').split('\n')) {
    const line = rawLine.length > limit ? rawLine.slice(0, limit) : rawLine;
    if (current && current.length + line.length + 1 > limit) {
      chunks.push(current);
      current = '';
    }
    current = current ? `${current}\n${line}` : line;
  }
  if (current.trim()) chunks.push(current);
  return chunks;
}

function telegramSendText(markedText) {
  return new Promise((resolve) => {
    const { text, entities } = telegramCodeEntities(markedText);
    const entityParam = entities.length ? `&entities=${encodeURIComponent(JSON.stringify(entities))}` : '';
    // A lone UTF-16 surrogate may arrive in JSON or be left by a display truncation.
    // Replacing it preserves Telegram offsets and keeps encodeURIComponent from throwing.
    const encodedText = encodeURIComponent(text.replace(/[\uD800-\uDFFF]/gu, '\uFFFD'));
    const payload = `chat_id=${encodeURIComponent(TELEGRAM_CHAT_ID)}&disable_web_page_preview=true&text=${encodedText}${entityParam}`;
    const req = https.request({
      hostname: 'api.telegram.org',
      path: `/bot${TELEGRAM_BOT_TOKEN}/sendMessage`,
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Content-Length': Buffer.byteLength(payload)
      }
    }, (res) => {
      res.on('data', () => {});
      res.on('end', () => resolve(Number(res.statusCode || 0) < 300));
    });
    req.on('error', () => resolve(false));
    req.setTimeout(4500, () => {
      try { req.destroy(); } catch (_) {}
      resolve(false);
    });
    req.write(payload);
    req.end();
  });
}

async function telegramNotify(text) {
  if (!TELEGRAM_BOT_TOKEN || !TELEGRAM_CHAT_ID || !text) return false;
  let ok = true;
  for (const chunk of splitTelegramText(text)) {
    if (!(await telegramSendText(chunk))) ok = false;
  }
  return ok;
}

function notifyValue(value, fallback = '-') {
  const s = sanitizeInfoText(value ?? '').trim();
  return s || fallback;
}

// WIB = UTC+7 tanpa DST; dihitung manual supaya tidak bergantung data ICU Node.
function notifyTimeWib(ms = Date.now()) {
  const d = new Date(Number(ms) + 7 * 3600 * 1000);
  const pad = (n) => String(n).padStart(2, '0');
  return `${pad(d.getUTCDate())}-${pad(d.getUTCMonth() + 1)}-${d.getUTCFullYear()} ${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())} WIB`;
}

// Baris "Label    : nilai". Nilai kosong atau "-" menghasilkan null, jadi
// barisnya tidak ikut dan notifikasi tidak berisi baris yang tidak informatif.
function notifyRow(label, value) {
  const text = value === null || value === undefined ? '' : notifyValue(String(value), '');
  if (!text || text === '-') return null;
  return `${String(label).padEnd(9, ' ')}: ${text}`;
}

// Sama dengan notifyRow, tapi nilainya bisa disalin sekali sentuh di Telegram.
function notifyCopyRow(label, value) {
  const text = value === null || value === undefined ? '' : notifyValue(String(value), '');
  if (!text || text === '-') return null;
  return `${String(label).padEnd(9, ' ')}: ${notifyCode(text)}`;
}

// Susunan semua notifikasi: judul, garis tebal, bagian-bagian yang dipisah
// garis tipis, lalu penutup berisi domain VPS dan waktu WIB.
function notifyMessage(title, sections = [], note = '') {
  const lines = [String(title || 'SC QPROJECT'), NOTIFY_RULE];
  let count = 0;
  for (const section of sections) {
    const body = (section?.lines || []).filter((line) => line !== null && line !== undefined && line !== false);
    if (!body.some((line) => String(line).trim())) continue;
    if (count > 0) lines.push(NOTIFY_SUBRULE);
    if (section.title) lines.push(section.title);
    lines.push(...body);
    count += 1;
  }
  lines.push(NOTIFY_RULE);
  if (note) lines.push(note);
  lines.push(`SC QPROJECT • ${notifyValue(DOMAIN)}`, notifyTimeWib());
  return lines.join('\n');
}

function notifyPortValue(port, keys, fallback = '-') {
  const p = port && typeof port === 'object' ? port : {};
  const list = Array.isArray(keys) ? keys : [keys];
  for (const key of list) {
    const v = notifyValue(p[key], '');
    if (v && v !== '-') return v;
  }
  return fallback;
}

function notifyOwnerId(owner = {}) {
  const o = owner || {};
  for (const value of [o.ownerTelegramId, o.owner_telegram_id, o.ownerTelegramChatId, o.owner_telegram_chat_id]) {
    const n = Number(value || 0);
    if (Number.isInteger(n) && n !== 0) return `ID ${n}`;
  }
  return '';
}

function notifyLimitIp(value) {
  const n = Math.floor(Number(value || 0));
  return Number.isFinite(n) && n > 0 ? String(n) : 'Tanpa batas';
}

function notifyQuota(value) {
  const n = Number(value || 0);
  return Number.isFinite(n) && n > 0 ? `${n} GB` : 'Tanpa batas';
}

function notifyLocation(account = {}, location = {}) {
  return [account.city || location.city, account.isp || location.isp]
    .map((v) => notifyValue(v, ''))
    .filter((v) => v && v !== '-')
    .join(' • ');
}

function notifyParseLocalDate(value) {
  const m = /^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?/.exec(String(value || '').trim());
  if (!m) return null;
  const d = new Date(
    Number(m[1]), Number(m[2]) - 1, Number(m[3]),
    m[4] === undefined ? 23 : Number(m[4]),
    m[5] === undefined ? 59 : Number(m[5]),
    m[6] === undefined ? 59 : Number(m[6])
  );
  return Number.isFinite(d.getTime()) ? d : null;
}

// "2026-10-26 23:59", opsional dengan sisa waktu "(30 hari lagi)".
function notifyExpiry(value, withRemaining = false) {
  const raw = notifyValue(value, '');
  if (!raw || raw === '-') return '';
  const m = /^(\d{4}-\d{2}-\d{2})(?:[ T](\d{2}:\d{2}))?/.exec(raw);
  const shown = m ? (m[2] ? `${m[1]} ${m[2]}` : m[1]) : raw;
  if (!withRemaining) return shown;
  const date = notifyParseLocalDate(raw);
  if (!date) return shown;
  const minutes = Math.round((date.getTime() - Date.now()) / 60000);
  if (minutes <= 0) return `${shown} (sudah lewat)`;
  if (minutes < 60) return `${shown} (${minutes} menit lagi)`;
  const hours = Math.round(minutes / 60);
  if (hours < 48) return `${shown} (${hours} jam lagi)`;
  return `${shown} (${Math.floor(hours / 24)} hari lagi)`;
}

function notifyStatusLabel(status) {
  const s = String(status || '').trim().toUpperCase();
  if (s === 'LOCK_QUOTA') return 'Terkunci (quota habis)';
  if (s === 'LOCK_TMP') return 'Terkunci sementara';
  if (s === 'LOCK' || s === 'LOCKED') return 'Terkunci';
  if (s === 'EXPIRED' || s === 'RECOVERY') return 'Expired';
  return s || '-';
}

function accountEventLabel(action) {
  const a = String(action || '').trim().toLowerCase();
  if (a === 'delete' || a === 'deleted') return 'AKUN DIHAPUS';
  if (a === 'trial') return 'AKUN TRIAL';
  if (a === 'create' || a === 'created') return 'AKUN BARU';
  if (a === 'renew' || a === 'renewed') return 'AKUN DIPERPANJANG';
  if (a === 'recover' || a === 'recovered') return 'AKUN DIPULIHKAN';
  return `AKUN ${notifyValue(action).toUpperCase()}`;
}

function serviceLabel(service) {
  const s = String(service || '').trim().toLowerCase();
  if (normalizedSshService(s)) return 'SSH';
  if (s === 'vmess') return 'VMESS';
  if (s === 'vless') return 'VLESS';
  if (s === 'trojan') return 'TROJAN';
  return notifyValue(service).toUpperCase();
}

function accountLinkValue(value) {
  const s = String(value || '')
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  return s ? s.slice(0, 1800) : '';
}

function accountFirstLinkValue(...values) {
  for (const value of values) {
    if (Array.isArray(value)) {
      const nested = accountFirstLinkValue(...value);
      if (nested) return nested;
      continue;
    }
    if (value && typeof value === 'object') {
      const nested = accountFirstLinkValue(value.link, value.url, value.value);
      if (nested) return nested;
      continue;
    }
    const text = accountLinkValue(value);
    if (text) return text;
  }
  return '';
}

function normalizedXrayService(service) {
  const serviceText = String(service || '').trim().toLowerCase();
  return ['vmess', 'vless', 'trojan'].includes(serviceText) ? serviceText : '';
}

function normalizedSshService(service) {
  const serviceText = String(service || '').trim().toLowerCase();
  return ['ssh', 'zivpn', 'ssh/zivpn', 'ssh/zivpn/udphc', 'sshvpn'].includes(serviceText) ? 'ssh' : '';
}

function isCreateLikeAction(action) {
  return ['create', 'created', 'trial'].includes(String(action || '').trim().toLowerCase());
}

function isTrialAction(action, username = '') {
  return String(action || '').trim().toLowerCase() === 'trial' || /^trial/i.test(String(username || ''));
}

function isRenewLikeAction(action) {
  const a = String(action || '').trim().toLowerCase();
  return a === 'renew' || a === 'renewed' || a === 'recover' || a === 'recovered';
}

function accountXrayLinkBundle(service, account = {}) {
  const serviceText = normalizedXrayService(service);
  if (!serviceText) return { tls: '', ntls: '', grpc: '', uptls: '', upntls: '', xhttptls: '', xhttpntls: '', onering: '', slowdns: '' };
  const links = account.link && typeof account.link === 'object' ? account.link : {};
  let tls = accountFirstLinkValue(links.tls, links.ws_tls, links.uptls, links.bugtls, links.front_tls, links.bugtls_all, links.front_tls_all);
  let ntls = accountFirstLinkValue(links.none, links.ntls, links.ws_ntls, links.upntls, links.bugntls, links.front_none, links.bugntls_all, links.front_none_all);
  let grpc = accountFirstLinkValue(links.grpc, links.grpc_tls, links.grpcs);
  let uptls = accountFirstLinkValue(links.uptls, links.up_tls, links.tls);
  let upntls = accountFirstLinkValue(links.upntls, links.up_ntls, links.none, links.ntls);
  if (!tls || !ntls || !grpc) {
    const host = String(account.hostname || account.host || XRAY_LINK_HOST || DOMAIN || '').trim();
    const username = String(account.username || '').trim();
    const secret = String(account.uuid || account.password || account.secret || account.id || '').trim();
    if (host && secret) {
      if (serviceText === 'vmess') {
        if (!tls) tls = accountLinkValue(vmessLink(host, secret, true, username));
        if (!ntls) ntls = accountLinkValue(vmessLink(host, secret, false, username));
        if (!grpc) grpc = accountLinkValue(vmessGrpcLink(host, secret, username));
      } else if (serviceText === 'vless') {
        if (!tls) tls = accountLinkValue(vlessLink(host, secret, true, username));
        if (!ntls) ntls = accountLinkValue(vlessLink(host, secret, false, username));
        if (!grpc) grpc = accountLinkValue(vlessGrpcLink(host, secret, username));
      } else if (serviceText === 'trojan') {
        if (!tls) tls = accountLinkValue(trojanLink(host, secret, true, username));
        if (!ntls) ntls = accountLinkValue(trojanLink(host, secret, false, username));
        if (!grpc) grpc = accountLinkValue(trojanGrpcLink(host, secret, username));
      }
    }
  }
  return {
    tls,
    ntls,
    grpc,
    uptls: uptls || tls,
    upntls: upntls || ntls,
    xhttptls: accountFirstLinkValue(links.xhttptls, links.xhttp_tls),
    xhttpntls: accountFirstLinkValue(links.xhttpntls, links.xhttp_ntls),
    onering: accountFirstLinkValue(links.onering),
    slowdns: accountFirstLinkValue(links.slowdns)
  };
}

// SlowDNS hanya ada kalau VPS mengaktifkannya (API mengirim account.slowdns):
// jalur SSH untuk akun SSH, jalur Xray (NS kedua) untuk VMess/VLESS/Trojan.
function accountSlowdnsInfo(account = {}, field = 'slowdns') {
  const info = account[field];
  return info && notifyValue(info.ns, '') && notifyValue(info.pubkey, '') ? info : null;
}

function accountPathPart(account = {}, key = 'ws', fallback = '-') {
  const path = account.path;
  if (path && typeof path === 'object') {
    if (path[key]) return notifyValue(path[key]);
    if (key === 'ws') return notifyValue(path.ws || path.stn || path.multi || fallback);
  }
  if (typeof path === 'string' && key === 'ws') return notifyValue(path);
  return notifyValue(account[`${key}_path`] || fallback);
}

function accountExpiryValue(account = {}) {
  return account.exp || account.expired || account.date_exp || account.to;
}

function sshSlowdnsImportLink(account, slowdns) {
  if (!slowdns) return null;
  const host = String(account.hostname || account.host || DOMAIN || '').trim();
  const username = String(account.username || '');
  const password = String(account.password || account.secret || '');
  const ns = String(slowdns.ns || '').trim();
  const pubkey = String(slowdns.pubkey || '').trim();
  if (!host || !username || !password || !ns || !/^[0-9a-f]{64}$/i.test(pubkey)) return null;
  if (/[\s/@?#]/.test(host)) return null;
  const authority = host.includes(':') && !host.startsWith('[') ? `[${host}]` : host;
  try {
    const endpoint = new URL(`ssh://${authority}:22`);
    return `ssh://${encodeURIComponent(username)}:${encodeURIComponent(password)}@${endpoint.host}` +
      `?slowdns=${encodeURIComponent(ns)}&slowdnskey=${pubkey}#${encodeURIComponent(username)}`;
  } catch (_) {
    return null;
  }
}

function notifySshSlowdnsLinkRow(account, slowdns) {
  const link = sshSlowdnsImportLink(account, slowdns);
  // URI credentials and the full key are needed for import. Display rows truncate at 96 chars.
  return link ? `SSH q-slows(QTUN): ${notifyCode(link)}` : null;
}

function formatSshCreateNotification(action, service, account = {}, owner = {}, location = {}) {
  if (!isCreateLikeAction(action) || !normalizedSshService(service)) return '';
  const port = account.port || {};
  const host = notifyValue(account.hostname || account.host || DOMAIN);
  const username = notifyValue(account.username);
  const password = notifyValue(account.password || account.secret);
  const tlsPort = notifyPortValue(port, ['tls', 'ssl', 'any'], '443');
  const ntlsPort = notifyPortValue(port, ['none', 'ntls', 'ws'], '80');
  const udpgw = notifyPortValue(port, ['udpgw'], Array.isArray(account.udpgw?.ports) ? account.udpgw.ports.join(',') : '');
  const udpCustom = notifyPortValue(port, ['udpcustom', 'udp_custom', 'udphc'], notifyValue(account.udpcustom_port || account.udp_custom_port, ''));
  const slowdns = accountSlowdnsInfo(account);
  const slowdnsHc = accountSlowdnsInfo(account, 'slowdns_hc');

  return notifyMessage(isTrialAction(action, username) ? 'AKUN TRIAL SSH' : 'AKUN SSH BARU', [
    {
      lines: [
        notifyCopyRow('Username', username),
        notifyCopyRow('Password', password),
        notifyRow('Expired', notifyExpiry(accountExpiryValue(account), true)),
        notifyRow('Limit IP', notifyLimitIp(account.limitip ?? account.iplimit)),
        notifyRow('Quota', notifyQuota(account.quota)),
        notifyRow('Pembeli', notifyOwnerId(owner))
      ]
    },
    {
      title: 'KONEKSI',
      lines: [
        notifyCopyRow('Host', host),
        notifyRow('SSH WS', notifyPortValue(port, ['none_all'], ntlsPort)),
        notifyRow('SSH SSL', notifyPortValue(port, ['tls_all'], tlsPort)),
        notifyRow('UDP Custom', udpCustom),
        notifyRow('UDPGW', udpgw),
        slowdns ? notifyCopyRow('SlowDNS NS', notifyValue(slowdns.ns)) : null,
        slowdns ? notifyCopyRow('SlowDNS Key', notifyValue(slowdns.pubkey)) : null,
        slowdns ? notifyRow('SlowDNS DNS', notifyValue(slowdns.dns)) : null,
        notifySshSlowdnsLinkRow(account, slowdns),
        slowdnsHc ? `NS HC    : ${notifyCode(sanitizeInfoText(slowdnsHc.ns, 100))}` : null,
        slowdnsHc ? notifyCopyRow('Pubkey HC', slowdnsHc.pubkey) : null,
        notifyRow('Lokasi', notifyLocation(account, location))
      ]
    },
    {
      title: 'FORMAT HTTP CUSTOM',
      lines: [
        notifyCode(`${host}:${ntlsPort}@${username}:${password}`),
        notifyCode(`${host}:${tlsPort}@${username}:${password}`)
      ]
    },
    {
      title: 'PAYLOAD WS',
      lines: [notifyCode('GET wss://[host_port]/ HTTP/1.1[crlf]Host: [host_port][crlf]Upgrade: Websocket[crlf]Connection: Keep-Alive[crlf][crlf]')]
    }
  ]);
}

function formatXrayCreateNotification(action, service, account = {}, owner = {}, location = {}) {
  if (!isCreateLikeAction(action)) return '';
  const serviceText = normalizedXrayService(service);
  if (!serviceText) return '';

  const title = serviceLabel(serviceText);
  const username = notifyValue(account.username);
  const port = account.port || {};
  const host = notifyValue(account.hostname || account.host || XRAY_LINK_HOST || DOMAIN);
  const sni = notifyValue(account.sni || account.server_name, '');
  const secret = notifyValue(account.uuid || account.password || account.secret || account.id);
  const links = accountXrayLinkBundle(serviceText, account);
  // Link upgrade dari versi lama sama persis dengan TLS/Non-TLS (bukan httpupgrade);
  // hanya ditampilkan kalau berbeda. XHTTP hanya ada kalau inbound-nya aktif.
  const linkLines = [];
  const pushLink = (label, value) => {
    if (!value) return;
    if (linkLines.length) linkLines.push('');
    linkLines.push(`${label}:`, notifyCode(value));
  };
  pushLink('TLS', links.tls);
  pushLink('Non-TLS', links.ntls);
  pushLink('gRPC', links.grpc);
  if (links.uptls && links.uptls !== links.tls) pushLink('Upgrade TLS', links.uptls);
  if (links.upntls && links.upntls !== links.ntls) pushLink('Upgrade Non-TLS', links.upntls);
  pushLink('XHTTP TLS', links.xhttptls);
  pushLink('XHTTP Non-TLS', links.xhttpntls);
  pushLink('OneRing (q-slows / QTUN)', links.onering);
  pushLink('SlowDNS (q-slows / QTUN)', links.slowdns);
  const slowdns = accountSlowdnsInfo(account);

  return notifyMessage(isTrialAction(action, username) ? `AKUN TRIAL ${title}` : `AKUN ${title} BARU`, [
    {
      lines: [
        notifyCopyRow('Username', username),
        notifyRow('Expired', notifyExpiry(accountExpiryValue(account), true)),
        notifyRow('Limit IP', notifyLimitIp(account.limitip ?? account.iplimit)),
        notifyRow('Quota', notifyQuota(account.quota)),
        notifyRow('Pembeli', notifyOwnerId(owner))
      ]
    },
    {
      title: 'KONEKSI',
      lines: [
        notifyCopyRow('Host', host),
        sni && sni !== host ? notifyCopyRow('SNI', sni) : null,
        notifyRow('Port TLS', notifyPortValue(port, ['tls_all', 'tls', 'any'], '443')),
        notifyRow('Non-TLS', notifyPortValue(port, ['none_all', 'none', 'ntls'], '80')),
        notifyRow('gRPC', notifyPortValue(port, ['grpc'], '443')),
        notifyCopyRow(serviceText === 'trojan' ? 'Password' : 'UUID', secret),
        notifyRow('Path WS', `${accountPathPart(account, 'ws', `/${serviceText}`)}${account.path?.any ? ' atau path bebas' : ''}`),
        notifyRow('Upgrade', accountPathPart(account, 'upgrade', `/up${serviceText}`)),
        links.xhttptls || links.xhttpntls ? notifyRow('XHTTP', accountPathPart(account, 'xhttp', '/xhvless')) : null,
        notifyRow('Service', notifyValue(account.serviceName || `${serviceText}-grpc`)),
        slowdns ? notifyCopyRow('SlowDNS NS', notifyValue(slowdns.ns)) : null,
        slowdns ? notifyCopyRow('SlowDNS Key', notifyValue(slowdns.pubkey)) : null,
        slowdns ? notifyRow('SlowDNS DNS', notifyValue(slowdns.dns)) : null,
        notifyRow('Lokasi', notifyLocation(account, location))
      ]
    },
    { title: 'LINK', lines: linkLines }
  ]);
}

// Renew/recover sengaja ringkas: yang penting bagi penjual adalah masa aktif
// sebelum dan sesudah, bukan ulangan detail koneksi seperti saat akun dibuat.
function formatRenewNotification(action, service, account = {}, owner = {}) {
  if (!isRenewLikeAction(action)) return '';
  const username = notifyValue(account.username);
  const addedDays = Number(account.added_days || 0);
  const quotaAdded = Number(account.quota_added || 0);
  const status = notifyValue(account.status || 'AKTIF').toUpperCase();
  const quotaText = `${notifyQuota(account.quota)}${quotaAdded > 0 ? ` (+${quotaAdded} GB)` : ''}`;

  return notifyMessage(accountEventLabel(action), [
    {
      lines: [
        notifyRow('Layanan', serviceLabel(service)),
        notifyRow('Username', username),
        isTrialAction('', username) ? notifyRow('Kategori', 'Trial') : null,
        notifyRow('Pembeli', notifyOwnerId(owner))
      ]
    },
    {
      title: 'MASA AKTIF',
      lines: [
        notifyRow('Dari', notifyExpiry(account.from)),
        notifyRow('Sampai', notifyExpiry(account.to || accountExpiryValue(account), true)),
        addedDays > 0 ? notifyRow('Tambah', `${addedDays} hari`) : null
      ]
    },
    {
      title: 'PAKET',
      lines: [
        notifyRow('Quota', quotaText),
        notifyRow('Limit IP', notifyLimitIp(account.limitip ?? account.iplimit)),
        status !== 'AKTIF' ? notifyRow('Status', notifyStatusLabel(status)) : null
      ]
    }
  ], status === 'LOCK_QUOTA' ? 'Akun masih terkunci: pemakaian sudah melewati quota baru.' : '');
}

// Akun yang dihapus cukup identitasnya; password, port, dan link tidak dikirim lagi.
function formatDeleteNotification(action, service, account = {}, owner = {}) {
  const a = String(action || '').trim().toLowerCase();
  if (a !== 'delete' && a !== 'deleted') return '';
  return notifyMessage('AKUN DIHAPUS', [
    {
      lines: [
        notifyRow('Layanan', serviceLabel(service)),
        notifyRow('Username', account.username),
        notifyRow('Expired', notifyExpiry(accountExpiryValue(account))),
        notifyRow('Pembeli', notifyOwnerId(owner))
      ]
    }
  ]);
}

function formatAccountNotification(action, service, account = {}, owner = {}, location = {}) {
  return formatRenewNotification(action, service, account, owner)
    || formatDeleteNotification(action, service, account, owner)
    || formatSshCreateNotification(action, service, account, owner, location)
    || formatXrayCreateNotification(action, service, account, owner, location)
    || notifyMessage(accountEventLabel(action), [
      {
        lines: [
          notifyRow('Layanan', serviceLabel(service)),
          notifyRow('Username', account.username),
          notifyRow('Expired', notifyExpiry(accountExpiryValue(account), true)),
          notifyRow('Limit IP', notifyLimitIp(account.limitip ?? account.iplimit)),
          notifyRow('Quota', notifyQuota(account.quota)),
          notifyRow('Pembeli', notifyOwnerId(owner))
        ]
      }
    ]);
}

async function notifyAccountEvent(action, service, account, owner) {
  try {
    if (!TELEGRAM_BOT_TOKEN || !TELEGRAM_CHAT_ID) return;
    const location = await getVpsLocationInfo().catch(() => ({ city: '-', isp: '-' }));
    await telegramNotify(formatAccountNotification(action, service, account || {}, owner || {}, location));
  } catch (_) {}
}

function formatExpiredAccountNotification(service, account = {}, owner = {}) {
  const username = notifyValue(account?.username);
  return notifyMessage('AKUN EXPIRED', [
    {
      lines: [
        notifyRow('Layanan', serviceLabel(service)),
        notifyRow('Username', username),
        isTrialAction('', username) ? notifyRow('Kategori', 'Trial') : null,
        notifyRow('Expired', notifyExpiry(accountExpiryValue(account || {}))),
        notifyRow('Pembeli', notifyOwnerId(owner))
      ]
    }
  ]);
}

function formatExpiredAccountsBatchNotification(service, list = []) {
  const rows = list.slice(0, 30).map((acc, idx) => {
    const user = notifyValue(acc?.username);
    const exp = notifyExpiry(acc?.date_exp || acc?.exp || acc?.expired);
    return `${idx + 1}. ${user}${exp ? ` • ${exp}` : ''}`;
  });
  return notifyMessage(`AKUN EXPIRED (${list.length})`, [
    { lines: [notifyRow('Layanan', serviceLabel(service))] },
    { title: 'DAFTAR AKUN', lines: [...rows, list.length > 30 ? `+${list.length - 30} akun lainnya` : null] }
  ]);
}

async function notifyExpiredAccountEvent(service, account = {}, owner = {}) {
  try {
    if (!TELEGRAM_BOT_TOKEN || !TELEGRAM_CHAT_ID) return;
    await telegramNotify(formatExpiredAccountNotification(service, account, owner));
  } catch (_) {}
}
async function notifyExpiredAccountsBatchEvent(service, accounts = []) {
  try {
    if (!TELEGRAM_BOT_TOKEN || !TELEGRAM_CHAT_ID) return;
    const list = await filterStillExpiredBatchForNotify(service, accounts);
    if (list.length === 0) return;
    await telegramNotify(formatExpiredAccountsBatchNotification(service, list));
  } catch (_) {}
}

function expiredNotifyTableForService(service) {
  const s = String(service || '').trim().toLowerCase();
  if (s.includes('ssh') || s.includes('zivpn') || s.includes('udphc')) return 'account_sshs';
  if (s === 'vmess') return 'account_vmesses';
  if (s === 'vless') return 'account_vlesses';
  if (s === 'trojan') return 'account_trojans';
  return '';
}
async function filterStillExpiredBatchForNotify(service, accounts = []) {
  const list = Array.isArray(accounts) ? accounts : [];
  if (list.length === 0) return [];
  const table = expiredNotifyTableForService(service);
  if (!table) return list;
  const out = [];
  for (const acc of list) {
    const username = String(acc?.username || '').trim();
    const expectedExp = String(acc?.date_exp || acc?.exp || acc?.expired || '').trim();
    if (!username || !expectedExp) continue;
    const row = await get(
      `SELECT status, date_exp FROM ${table} WHERE LOWER(username)=LOWER(?) LIMIT 1`,
      [username]
    ).catch(() => null);
    const status = String(row?.status || '').trim().toUpperCase();
    const currentExp = String(row?.date_exp || '').trim();
    if (!row || currentExp !== expectedExp) continue;
    if (!['EXPIRED', 'RECOVERY', 'KADALUARSA'].includes(status)) continue;
    if (!isExpiredDateValue(currentExp)) continue;
    out.push(acc);
  }
  return out;
}
function ymdLocal(d) {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}
function ymdPlusDays(days, baseYmd = '') {
  let d;
  if (/^\d{4}-\d{2}-\d{2}$/.test(String(baseYmd || ''))) {
    d = new Date(`${baseYmd}T00:00:00`);
  } else {
    d = new Date();
  }
  d.setHours(0, 0, 0, 0);
  d.setDate(d.getDate() + Number(days || 0));
  return ymdLocal(d);
}
function parseDateExpToDate(v) {
  const s = String(v || '').trim();
  if (!s) return null;
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) {
    const d = new Date(`${s}T00:00:00`);
    return Number.isFinite(d.getTime()) ? d : null;
  }
  if (/^\d{4}-\d{2}-\d{2}[ T][0-9]{2}:[0-9]{2}(:[0-9]{2})?$/.test(s)) {
    const iso = s.includes('T') ? s : s.replace(' ', 'T');
    const d = new Date(iso);
    return Number.isFinite(d.getTime()) ? d : null;
  }
  if (/^\d{4}-\d{2}-\d{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?(\.[0-9]{1,3})?(Z|[+-][0-9]{2}:[0-9]{2})$/.test(s)) {
    const d = new Date(s);
    return Number.isFinite(d.getTime()) ? d : null;
  }
  return null;
}
function ymdFromDateExp(v) {
  const s = String(v || '').trim();
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) return s;
  const d = parseDateExpToDate(s);
  return d ? ymdLocal(d) : '';
}
function datetimeLocal(d) {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  const hh = String(d.getHours()).padStart(2, '0');
  const mm = String(d.getMinutes()).padStart(2, '0');
  const ss = String(d.getSeconds()).padStart(2, '0');
  return `${y}-${m}-${day} ${hh}:${mm}:${ss}`;
}
function dateExpPlusMinutes(minutes) {
  const m = Number(minutes || 0);
  const d = new Date(Date.now() + Math.max(1, m) * 60 * 1000);
  return datetimeLocal(d);
}
function dateExpPlusDays(days, baseExp = '') {
  const addDays = Math.max(0, Number(days || 0));
  const now = Date.now();
  const baseParsed = parseDateExpToDate(baseExp);
  const base = (baseParsed && baseParsed.getTime() > now) ? baseParsed : new Date(now);
  const d = new Date(base.getTime() + (addDays * 24 * 60 * 60 * 1000));
  return datetimeLocal(d);
}
function nowTime() {
  return new Date().toTimeString().slice(0, 8);
}
function reloadXrayServiceSafe() {
  if (safeExec('systemctl', ['reload', 'xray'])) return true;
  if (safeExec('systemctl', ['restart', 'xray'])) return true;
  safeExec('systemctl', ['kill', '-s', 'HUP', 'xray']);
  return safeExec('systemctl', ['start', 'xray']);
}
let xrayOnlineStatsSupportCache = null;
function xraySupportsUserOnlineStats() {
  if (xrayOnlineStatsSupportCache !== null) return xrayOnlineStatsSupportCache;
  xrayOnlineStatsSupportCache = false;
  for (const bin of ['/usr/local/bin/xray', '/usr/bin/xray', 'xray']) {
    try {
      const out = execFileSync(bin, ['version'], {
        encoding: 'utf8',
        timeout: 5000,
        maxBuffer: 256 * 1024,
        stdio: ['ignore', 'pipe', 'ignore']
      });
      const m = String(out || '').match(/\bXray\s+v?(\d+)\.(\d+)(?:\.(\d+))?/i);
      if (!m) continue;
      const major = Number(m[1] || 0);
      const minor = Number(m[2] || 0);
      const patch = Number(m[3] || 0);
      xrayOnlineStatsSupportCache = major > 24 ||
        (major === 24 && (minor > 11 || (minor === 11 && patch >= 5)));
      break;
    } catch (_) {}
  }
  return xrayOnlineStatsSupportCache;
}
function xrayLevelZeroStatsPolicy() {
  const policy = { statsUserUplink: true, statsUserDownlink: true };
  // statsUserOnline baru tersedia mulai Xray 24.11.5. Jangan tulis opsi ini
  // pada core lama karena config lama dapat menolak field yang belum dikenal.
  if (xraySupportsUserOnlineStats()) policy.statsUserOnline = true;
  return policy;
}
function canValidateXrayConfig(tmpPath) {
  const testCmds = [
    ['xray', ['run', '-test', '-config', tmpPath]],
    ['xray', ['-test', '-config', tmpPath]],
    ['/usr/local/bin/xray', ['run', '-test', '-config', tmpPath]],
    ['/usr/local/bin/xray', ['-test', '-config', tmpPath]],
    ['/usr/bin/xray', ['run', '-test', '-config', tmpPath]],
    ['/usr/bin/xray', ['-test', '-config', tmpPath]]
  ];
  for (const [cmd, args] of testCmds) {
    if (safeExec(cmd, args)) return true;
  }
  return false;
}
function stopXrayFailClosed() {
  safeExec('systemctl', ['stop', 'xray']);
  safeExec('service', ['xray', 'stop']);
}

// Hot-add user Xray. Xray tidak punya reload, jadi restart memutus SEMUA
// pengguna vmess/vless/trojan. Akun baru, trial, dan perpanjangan akun yang
// sudah expired cukup ditambahkan lewat HandlerService (xray api adu).
// Penghapusan dan pergantian kredensial tetap restart: hanya restart yang
// memutus sesi lama milik user yang dicabut.
function canonicalXrayJson(value) {
  if (Array.isArray(value)) return `[${value.map(canonicalXrayJson).join(',')}]`;
  if (value && typeof value === 'object') {
    return `{${Object.keys(value).sort().map((key) => `${JSON.stringify(key)}:${canonicalXrayJson(value[key])}`).join(',')}}`;
  }
  return JSON.stringify(value);
}
function stripXrayClients(cfg) {
  const copy = JSON.parse(JSON.stringify(cfg || {}));
  for (const inbound of Array.isArray(copy.inbounds) ? copy.inbounds : []) {
    if (inbound && inbound.settings && Array.isArray(inbound.settings.clients)) inbound.settings.clients = [];
  }
  return copy;
}
// Hasilnya daftar inbound yang hanya berisi user baru, atau null kalau
// perubahan tidak aman diterapkan tanpa restart: HandlerService belum aktif
// di config yang berjalan, struktur selain daftar client berubah, ada user
// yang hilang, atau kredensial user lama berganti.
function planXrayUserHotAdd(runningCfg, nextCfg) {
  const services = runningCfg?.api?.services;
  if (!Array.isArray(services) || !services.includes('HandlerService')) return null;
  if (canonicalXrayJson(stripXrayClients(runningCfg)) !== canonicalXrayJson(stripXrayClients(nextCfg))) return null;
  const runningInbounds = Array.isArray(runningCfg.inbounds) ? runningCfg.inbounds : [];
  const nextInbounds = Array.isArray(nextCfg.inbounds) ? nextCfg.inbounds : [];
  const plan = [];
  for (let i = 0; i < nextInbounds.length; i += 1) {
    const nextClients = nextInbounds[i]?.settings?.clients;
    if (!Array.isArray(nextClients)) continue;
    const runningClients = runningInbounds[i]?.settings?.clients;
    if (!Array.isArray(runningClients)) return null;
    const running = new Map();
    for (const client of runningClients) {
      const email = String(client?.email || '');
      if (!email || running.has(email)) return null;
      running.set(email, canonicalXrayJson(client));
    }
    const seen = new Set();
    const added = [];
    for (const client of nextClients) {
      const email = String(client?.email || '');
      if (!email || seen.has(email)) return null;
      seen.add(email);
      if (!running.has(email)) added.push(client);
      else if (running.get(email) !== canonicalXrayJson(client)) return null;
    }
    for (const email of running.keys()) {
      if (!seen.has(email)) return null;
    }
    if (!added.length) continue;
    const tag = String(nextInbounds[i]?.tag || '');
    if (!tag) return null;
    plan.push({ ...nextInbounds[i], settings: { ...nextInbounds[i].settings, clients: added } });
  }
  return plan;
}
function parseXrayAddedUserCount(output) {
  const match = String(output || '').match(/Added\s+(\d+)\s+user\(s\)\s+in total/);
  return match ? Number(match[1]) : -1;
}

// Rule iptables yang dipasang apply_tunnel_outbound_guard_rules. HandlerService
// hanya aktif kalau port API tertutup untuk pengguna tunnel dan Xray tidak
// jalan sebagai root (sesi Xray bisa menjangkau 127.0.0.1 lewat freedom).
const XRAY_API_GUARD_RULE = ['OUTPUT', '-o', 'lo', '-p', 'tcp', '-d', '127.0.0.1', '--dport', '10085',
  '-m', 'owner', '!', '--uid-owner', '0', '-j', 'REJECT', '--reject-with', 'tcp-reset'];
let xrayApiGuardCache = { at: 0, value: false };
function xrayApiServices() {
  const now = Date.now();
  if (now - xrayApiGuardCache.at > 10 * 60 * 1000) {
    const ruleOk = safeExec('iptables', ['-w', '5', '-C', ...XRAY_API_GUARD_RULE]);
    const xrayUser = String(readExec('systemctl', ['show', 'xray', '-p', 'User', '--value']) || '').trim();
    xrayApiGuardCache = { at: now, value: ruleOk && xrayUser !== '' && xrayUser !== 'root' };
  }
  return xrayApiGuardCache.value ? ['HandlerService', 'StatsService'] : ['StatsService'];
}
function readXrayProcessInfo() {
  const out = String(readExec('systemctl', ['show', 'xray', '-p', 'MainPID', '-p', 'ExecMainStartTimestampMonotonic']) || '');
  const pid = Number((out.match(/^MainPID=(\d+)$/m) || [])[1] || 0);
  const startMonoUs = Number((out.match(/^ExecMainStartTimestampMonotonic=(\d+)$/m) || [])[1] || 0);
  if (!pid || !startMonoUs) return null;
  const nowMonoUs = Number(process.hrtime.bigint() / 1000n);
  return { pid, startedAtMs: Date.now() - Math.max(0, nowMonoUs - startMonoUs) / 1000 };
}
// Config yang benar-benar dimuat proses Xray. File config tidak selalu sama:
// Summary API menghapus akun dengan menulis file tanpa restart. Tanpa catatan
// hot-add untuk proses ini, file hanya dipercaya kalau tidak diubah sejak
// Xray start; selain itu kembali ke restart.
let xrayAppliedSnapshot = null;
function prepareXrayUserHotAdd(cfgPath, cfg) {
  try {
    const proc = readXrayProcessInfo();
    if (!proc) return null;
    let running = null;
    if (xrayAppliedSnapshot && xrayAppliedSnapshot.pid === proc.pid) {
      running = xrayAppliedSnapshot.cfg;
    } else if (fs.statSync(cfgPath).mtimeMs <= proc.startedAtMs) {
      running = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
    }
    if (!running) return null;
    const inbounds = planXrayUserHotAdd(running, JSON.parse(JSON.stringify(cfg)));
    return inbounds ? { pid: proc.pid, inbounds } : null;
  } catch (_) {
    return null;
  }
}
function applyXrayUserHotAdd(inbounds) {
  const expected = inbounds.reduce((total, inbound) => total + inbound.settings.clients.length, 0);
  if (expected === 0) return true;
  const xrayBin = ['/usr/local/bin/xray', '/usr/bin/xray'].find((bin) => fs.existsSync(bin)) || 'xray';
  const tmpPath = `/usr/local/etc/xray/.sc-adu-${process.pid}.json`;
  try {
    fs.writeFileSync(tmpPath, JSON.stringify({ inbounds }), { encoding: 'utf8', mode: 0o600 });
    const out = execFileSync(xrayBin, ['api', 'adu', '--server=127.0.0.1:10085', tmpPath], {
      encoding: 'utf8',
      timeout: 20000,
      maxBuffer: 1024 * 1024,
      stdio: ['ignore', 'pipe', 'pipe']
    });
    // adu tetap exit 0 walau sebagian user gagal; hitungannya yang menentukan.
    const added = parseXrayAddedUserCount(out);
    if (added !== expected) {
      console.error(`[xray-hot-add] hanya ${added}/${expected} user masuk; fallback restart`);
      return false;
    }
    console.log(`[xray-hot-add] ${added} user ditambahkan tanpa restart Xray`);
    return true;
  } catch (error) {
    console.error(`[xray-hot-add] gagal: ${String(error?.message || error).slice(0, 200)}; fallback restart`);
    return false;
  } finally {
    try { fs.unlinkSync(tmpPath); } catch (_) {}
  }
}

function writeXrayConfigAndReload(cfg, forceRestart = false) {
  const cfgDir = '/usr/local/etc/xray';
  const cfgPath = `${cfgDir}/config.json`;
  const tmpPath = `${cfgDir}/.config.${process.pid}.tmp.json`;
  fs.mkdirSync(cfgDir, { recursive: true });
  const cfgText = `${JSON.stringify(cfg, null, 2)}\n`;

  // Xray tidak punya ExecReload, jadi setiap "reload" pada praktiknya berujung
  // systemctl restart yang MEMUTUS seluruh pengguna vmess/vless/trojan.
  // renderAndReloadXray dipanggil dari banyak operasi akun, termasuk renew
  // yang sama sekali tidak mengubah daftar client. Config yang isinya tidak
  // berubah tidak boleh sampai menyentuh service.
  if (!forceRestart) {
    try {
      if (fs.existsSync(cfgPath) &&
          fs.readFileSync(cfgPath, 'utf8') === cfgText &&
          safeExec('systemctl', ['is-active', '--quiet', 'xray'])) {
        return true;
      }
    } catch (_) {}
  }

  // Dihitung sebelum file ditimpa karena acuannya config yang sedang berjalan.
  const hotAdd = forceRestart ? null : prepareXrayUserHotAdd(cfgPath, cfg);

  fs.writeFileSync(tmpPath, cfgText, { encoding: 'utf8', mode: 0o644 });

  // Validasi bersifat "best effort".
  // Beberapa build xray tidak mendukung kombinasi flag test yang sama.
  // Jika validasi tidak lolos karena mismatch command, tetap lanjut apply config.
  const xrayInstalled = safeExec('xray', ['version']) || safeExec('/usr/bin/xray', ['version']);
  if (xrayInstalled) {
    canValidateXrayConfig(tmpPath);
  }

  fs.renameSync(tmpPath, cfgPath);

  // Kompatibilitas: beberapa image/service memakai /etc/xray/config.json.
  // Mirror config ke path tersebut jika direktori ada.
  try {
    const legacyDir = '/etc/xray';
    const legacyPath = `${legacyDir}/config.json`;
    if (fs.existsSync(legacyDir)) {
      const legacyTmpPath = `${legacyPath}.tmp`;
      fs.writeFileSync(legacyTmpPath, cfgText, { encoding: 'utf8', mode: 0o644 });
      fs.renameSync(legacyTmpPath, legacyPath);
    }
  } catch (_) {}

  let applied = false;
  if (hotAdd && applyXrayUserHotAdd(hotAdd.inbounds)) {
    xrayAppliedSnapshot = { pid: hotAdd.pid, cfg: JSON.parse(cfgText) };
    applied = true;
  } else if (forceRestart) {
    applied = safeExec('systemctl', ['restart', 'xray']) || safeExec('service', ['xray', 'restart']);
  } else {
    applied = reloadXrayServiceSafe();
  }
  const active = safeExec('systemctl', ['is-active', '--quiet', 'xray']) ||
    safeExec('service', ['xray', 'status']);
  if (applied && active) {
    return true;
  }
  stopXrayFailClosed();
  return false;
}
function run(sql, params = []) {
  return new Promise((resolve, reject) => {
    db.run(sql, params, function onRun(err) {
      if (err) return reject(err);
      resolve(this);
    });
  });
}
function get(sql, params = []) {
  return new Promise((resolve, reject) => {
    db.get(sql, params, (err, row) => (err ? reject(err) : resolve(row)));
  });
}
function all(sql, params = []) {
  return new Promise((resolve, reject) => {
    db.all(sql, params, (err, rows) => (err ? reject(err) : resolve(rows)));
  });
}

function safeExec(cmd, args, input) {
  try {
    const opts = { stdio: ['pipe', 'ignore', 'ignore'], timeout: SAFE_EXEC_TIMEOUT_MS };
    if (input) opts.input = input;
    execFileSync(cmd, args, opts);
    return true;
  } catch (_) {
    return false;
  }
}

function readExec(cmd, args) {
  try {
    return execFileSync(cmd, args, {
      encoding: 'utf8',
      timeout: SAFE_EXEC_TIMEOUT_MS,
      maxBuffer: 2 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'ignore']
    });
  } catch (_) {
    return '';
  }
}

function ensureTunnelHoldShell() {
  try {
    fs.mkdirSync('/usr/local/sbin', { recursive: true });
    const content = `#!/usr/bin/env bash
set -euo pipefail
trap 'exit 0' HUP INT TERM
while true; do
  sleep 86400 &
  wait "$!" || true
done
`;
    fs.writeFileSync(DEFAULT_TUNNEL_SHELL, content, { mode: 0o755 });
    fs.chmodSync(DEFAULT_TUNNEL_SHELL, 0o755);
  } catch (_) {}
}

function resolveTunnelShell() {
  if (SSH_TUNNEL_SHELL === DEFAULT_TUNNEL_SHELL) ensureTunnelHoldShell();
  const choices = [SSH_TUNNEL_SHELL, DEFAULT_TUNNEL_SHELL, '/usr/sbin/nologin', '/sbin/nologin', '/bin/false']
    .map((v) => String(v || '').trim())
    .filter(Boolean);
  for (const shell of choices) {
    if (shell === DEFAULT_TUNNEL_SHELL) ensureTunnelHoldShell();
    try {
      if (fs.existsSync(shell)) return shell;
    } catch (_) {}
  }
  return DEFAULT_TUNNEL_SHELL;
}

function ensureTunnelShellAllowed() {
  const shell = resolveTunnelShell();
  try {
    const shellsFile = '/etc/shells';
    const current = fs.existsSync(shellsFile) ? fs.readFileSync(shellsFile, 'utf8') : '';
    const exists = current.split(/\r?\n/).map((line) => line.trim()).includes(shell);
    if (!exists) {
      const prefix = current && !current.endsWith('\n') ? '\n' : '';
      fs.appendFileSync(shellsFile, `${prefix}${shell}\n`);
    }
  } catch (_) {}
  return shell;
}

// Grup utama akun SSH. Pembatas trafik tunnel (sc-qproject-tunnel-guard)
// mengenali koneksi forwarding akun lewat grup ini. Kalau grup gagal dibuat,
// akun tetap dibuat tanpa grup; watchdog memindahkannya nanti.
const TUNNEL_GROUP = 'sc-qproject-tunnel';
function ensureTunnelGroup() {
  return safeExec('getent', ['group', TUNNEL_GROUP]) || safeExec('groupadd', ['-r', '-f', TUNNEL_GROUP]);
}

function ensureLinuxUser(username, password, expDate) {
  username = validateSshUsername(username);
  password = validateSshPassword(password);
  const shell = ensureTunnelShellAllowed();
  const groupArgs = ensureTunnelGroup() ? ['-g', TUNNEL_GROUP] : [];
  const exists = safeExec('id', ['-u', username]);
  if (!exists && !safeExec('useradd', ['-m', '-d', `/home/${username}`, '-s', shell, ...groupArgs, username])) {
    throw new Error(`gagal membuat Linux user ${username}`);
  }
  if (!safeExec('chpasswd', [], `${username}:${password}\n`)) {
    throw new Error(`gagal mengubah password Linux user ${username}`);
  }
  if (!safeExec('usermod', ['-d', `/home/${username}`, '-s', shell, ...groupArgs, username])) {
    throw new Error(`gagal mengamankan shell Linux user ${username}`);
  }
  const linuxExpDate = ymdFromDateExp(expDate);
  if (linuxExpDate && !safeExec('chage', ['-E', linuxExpDate, username])) {
    throw new Error(`gagal mengatur expired Linux user ${username}`);
  }
}

function deleteLinuxUser(username) {
  safeExec('userdel', ['-r', username]);
}

function disableSshSystemAccess(username, password = '', syncBackends = true) {
  const user = String(username || '').trim();
  const pass = String(password || '').trim();
  if (!user || user === 'root') return false;
  safeExec('pkill', ['-KILL', '-u', user]);
  safeExec('pkill', ['-KILL', '-f', `sshd: ${user}`]);
  safeExec('pkill', ['-KILL', '-f', `dropbear.*\\[${user}\\]`]);
  const deleted = safeExec('userdel', ['-r', user]);
  if (!deleted) {
    safeExec('passwd', ['-l', user]);
    safeExec('usermod', ['-s', '/usr/sbin/nologin', user]);
  }
  if (syncBackends) {
    syncZivpnUser(user, false);
    if (pass) syncUdpcustomUser(pass, false);
    syncUdpcustomUser(user, false);
  }
  return true;
}

function lockLinuxUser(username) {
  safeExec('passwd', ['-l', username]);
}

function unlockLinuxUser(username) {
  safeExec('usermod', ['-s', ensureTunnelShellAllowed(), username]);
  safeExec('passwd', ['-u', username]);
}

function zivpnReloadByRestart() {
  if (safeExec('systemctl', ['restart', ZIVPN_SERVICE])) return true;
  return safeExec('service', [ZIVPN_SERVICE, 'restart']);
}

function zivpnReloadBySignal() {
  if (safeExec('systemctl', ['reload', ZIVPN_SERVICE])) return true;
  if (safeExec('systemctl', ['kill', '-s', 'HUP', ZIVPN_SERVICE])) return true;
  if (safeExec('service', [ZIVPN_SERVICE, 'reload'])) return true;
  return false;
}

function applyZivpnAuthChange() {
  const mode = String(ZIVPN_AUTH_APPLY_MODE || 'reload-restart').trim().toLowerCase();
  if (mode === 'none' || mode === 'off' || mode === 'disabled') return true;
  if (mode === 'restart') return zivpnReloadByRestart();
  if (mode === 'reload-restart') {
    if (zivpnReloadBySignal()) return true;
    return zivpnReloadByRestart();
  }
  return zivpnReloadBySignal();
}

let zivpnReloadTimer = null;
function scheduleZivpnReload(delayMs = 8000) {
  if (zivpnReloadTimer) clearTimeout(zivpnReloadTimer);
  zivpnReloadTimer = setTimeout(() => {
    zivpnReloadTimer = null;
    applyZivpnAuthChange();
  }, Number(delayMs) || 8000);
}

function udpcustomReload() {
  // UDP Custom dan ZIVPN memakai port yang sama. Restart tanpa cek backend dulu
  // ikut menyalakan UDP Custom saat backend ZIVPN, lalu unit gagal bind dan
  // restart tiap 2 detik tanpa henti. Di luar backend UDP Custom cukup
  // try-restart, yang tidak menyalakan unit yang sedang mati.
  const backend = String(process.env.ACTIVE_UDP_BACKEND || 'zivpn').trim().toLowerCase();
  if (!['udpcustom', 'udp-custom', 'udphc'].includes(backend)) {
    safeExec('systemctl', ['try-restart', UDPCUSTOM_SERVICE]);
    return;
  }
  if (!safeExec('systemctl', ['restart', UDPCUSTOM_SERVICE])) {
    safeExec('service', [UDPCUSTOM_SERVICE, 'restart']);
  }
}

let udpcustomReloadTimer = null;
function scheduleUdpcustomReload(delayMs = 5000) {
  if (udpcustomReloadTimer) clearTimeout(udpcustomReloadTimer);
  udpcustomReloadTimer = setTimeout(() => {
    udpcustomReloadTimer = null;
    udpcustomReload();
  }, Number(delayMs) || 5000);
}

function syncZivpnUser(username, addMode) {
  if (ZIVPN_AUTH_MODE !== 'passwords') return;
  try {
    let root = { auth: { mode: 'passwords', config: [] } };
    if (fs.existsSync(ZIVPN_CONFIG)) root = JSON.parse(fs.readFileSync(ZIVPN_CONFIG, 'utf8'));
    if (!root.auth || typeof root.auth !== 'object') root.auth = {};
    if (!Array.isArray(root.auth.config)) root.auth.config = [];
    const beforeSet = new Set(root.auth.config.map((v) => String(v || '').trim().toLowerCase()).filter(Boolean));
    const set = new Set(beforeSet);
    const key = String(username || '').trim().toLowerCase();
    if (!key) return;
    if (addMode) set.add(key);
    else set.delete(key);
    let changed = false;
    if (set.size !== beforeSet.size) changed = true;
    if (!changed) {
      for (const item of set) {
        if (!beforeSet.has(item)) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;
    root.auth.config = Array.from(set);
    fs.writeFileSync(ZIVPN_CONFIG, JSON.stringify(root, null, 2));
    scheduleZivpnReload();
  } catch (_) {}
}

function syncUdpcustomUser(secret, addMode) {
  try {
    const key = String(secret || '').trim();
    if (!key) return;
    let root = { auth: { mode: 'passwords', config: [] } };
    if (fs.existsSync(UDPCUSTOM_CONFIG)) root = JSON.parse(fs.readFileSync(UDPCUSTOM_CONFIG, 'utf8'));
    if (!root.auth || typeof root.auth !== 'object') root.auth = {};
    if (!Array.isArray(root.auth.config)) root.auth.config = [];
    root.auth.mode = 'passwords';

    const beforeSet = new Set(root.auth.config.map((v) => String(v || '').trim()).filter(Boolean));
    const set = new Set(beforeSet);
    if (addMode) set.add(key);
    else set.delete(key);

    let changed = false;
    if (set.size !== beforeSet.size) changed = true;
    if (!changed) {
      for (const item of set) {
        if (!beforeSet.has(item)) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;

    root.auth.config = Array.from(set);
    fs.writeFileSync(UDPCUSTOM_CONFIG, JSON.stringify(root, null, 2));
    scheduleUdpcustomReload();
  } catch (_) {}
}

let sshBackendSyncBusy = false;
async function syncSshBackendsFromDb() {
  if (sshBackendSyncBusy) return;
  sshBackendSyncBusy = true;
  try {
    const rows = await all(
      "SELECT username, password FROM account_sshs " +
      "WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF' " +
      "AND (TRIM(COALESCE(date_exp,''))='' " +
      "OR (LENGTH(TRIM(COALESCE(date_exp,''))) > 10 AND datetime(REPLACE(TRIM(date_exp),'T',' ')) > datetime('now','localtime')) " +
      "OR (LENGTH(TRIM(COALESCE(date_exp,''))) <= 10 AND date(date_exp) >= date('now','localtime'))) " +
      "ORDER BY LOWER(username)"
    );
    const zivpnUsers = [];
    const udphcSecrets = [];
    const zivpnSeen = new Set();
    const udphcSeen = new Set();

    for (const row of rows) {
      const username = String(row?.username || '').trim().toLowerCase();
      if (username && !zivpnSeen.has(username)) {
        zivpnSeen.add(username);
        zivpnUsers.push(username);
      }
      const secret = String(row?.password || row?.username || '').trim();
      if (secret && !udphcSeen.has(secret)) {
        udphcSeen.add(secret);
        udphcSecrets.push(secret);
      }
    }

    if (ZIVPN_AUTH_MODE === 'passwords') {
      try {
        let z = { auth: { mode: 'passwords', config: [] } };
        if (fs.existsSync(ZIVPN_CONFIG)) z = JSON.parse(fs.readFileSync(ZIVPN_CONFIG, 'utf8'));
        if (!z.auth || typeof z.auth !== 'object') z.auth = {};
        const prev = Array.isArray(z.auth.config)
          ? Array.from(new Set(z.auth.config.map((v) => String(v || '').trim().toLowerCase()).filter(Boolean))).sort()
          : [];
        const next = Array.from(new Set(zivpnUsers.map((v) => String(v || '').trim().toLowerCase()).filter(Boolean))).sort();
        const changed = z.auth.mode !== 'passwords' || JSON.stringify(prev) !== JSON.stringify(next);
        if (changed) {
          z.auth.mode = 'passwords';
          z.auth.config = next;
          fs.writeFileSync(ZIVPN_CONFIG, JSON.stringify(z, null, 2));
          scheduleZivpnReload(1500);
        }
      } catch (_) {}
    }

    try {
      let u = { auth: { mode: 'passwords', config: [] } };
      if (fs.existsSync(UDPCUSTOM_CONFIG)) u = JSON.parse(fs.readFileSync(UDPCUSTOM_CONFIG, 'utf8'));
      if (!u.auth || typeof u.auth !== 'object') u.auth = {};
      const prev = Array.isArray(u.auth.config)
        ? Array.from(new Set(u.auth.config.map((v) => String(v || '').trim()).filter(Boolean))).sort()
        : [];
      const next = Array.from(new Set(udphcSecrets.map((v) => String(v || '').trim()).filter(Boolean))).sort();
      const changed = u.auth.mode !== 'passwords' || JSON.stringify(prev) !== JSON.stringify(next);
      if (changed) {
        u.auth.mode = 'passwords';
        u.auth.config = next;
        fs.writeFileSync(UDPCUSTOM_CONFIG, JSON.stringify(u, null, 2));
        scheduleUdpcustomReload(1200);
      }
    } catch (_) {}
  } catch (_) {
    // no-op: keep API running even if background sync fails
  } finally {
    sshBackendSyncBusy = false;
  }
}

function vmessLink(host, id, tls, username = '') {
  const remark = String(username || `vmess-${host}`).trim() || `vmess-${host}`;
  const allowInsecure = VMESS_BUG_PROFILE_ALLOW_INSECURE ? '1' : '0';
  const payload = {
    v: '2', ps: remark, add: host, port: tls ? '443' : '80', id, aid: '0',
    net: 'ws', type: 'none', host, path: XRAY_PATH_VMESS, tls: tls ? 'tls' : 'none', sni: host,
    allowInsecure, alpn: 'http/1.1'
  };
  return `vmess://${Buffer.from(JSON.stringify(payload)).toString('base64')}`;
}
function vmessFrontLink(address, wsHost, id, username = '', tls = true, sniHost = '') {
  const remark = String(username || `vmess-front-${address}`).trim() || `vmess-front-${address}`;
  const allowInsecure = VMESS_BUG_PROFILE_ALLOW_INSECURE ? '1' : '0';
  const payload = {
    v: '2', ps: remark, add: address, port: tls ? '443' : '80', id, aid: '0',
    net: 'ws', type: 'none', host: wsHost, path: XRAY_PATH_VMESS, tls: tls ? 'tls' : 'none',
    allowInsecure
  };
  if (tls) {
    payload.sni = normalizeHost(sniHost || address || wsHost);
    payload.alpn = 'http/1.1';
  }
  return `vmess://${Buffer.from(JSON.stringify(payload)).toString('base64')}`;
}
function vmessGrpcLink(host, id, username = '') {
  const remark = String(username || `vmess-grpc-${host}`).trim() || `vmess-grpc-${host}`;
  const allowInsecure = VMESS_BUG_PROFILE_ALLOW_INSECURE ? '1' : '0';
  const payload = {
    v: '2', ps: remark, add: host, port: '443', id, aid: '0',
    net: 'grpc', type: 'none', host, path: 'vmess-grpc', tls: 'tls', sni: host,
    allowInsecure
  };
  return `vmess://${Buffer.from(JSON.stringify(payload)).toString('base64')}`;
}
function vmessBugProfile(id, opts = {}) {
  const reqSni = String(opts?.sni || '').trim();
  const reqAddress = String(opts?.address || '').trim();
  const reqHost = String(opts?.host || '').trim();
  const sni = reqSni || VMESS_BUG_PROFILE_SNI;
  if (!sni) return null;
  const address = reqAddress || VMESS_BUG_PROFILE_ADDRESS || XRAY_PUBLIC_HOST || DOMAIN;
  if (!address) return null;
  const wsHost = reqHost || VMESS_BUG_PROFILE_HOST || XRAY_PUBLIC_HOST || DOMAIN || address;
  const cfg = {
    inbounds: [],
    outbounds: [
      {
        mux: { enabled: false },
        protocol: 'vmess',
        settings: {
          vnext: [
            {
              address,
              port: 443,
              users: [
                { alterId: 0, id, level: 8, security: 'auto' }
              ]
            }
          ]
        },
        streamSettings: {
          network: 'ws',
          security: 'tls',
          tlsSettings: {
            allowInsecure: VMESS_BUG_PROFILE_ALLOW_INSECURE,
            serverName: sni
          },
          wsSettings: {
            headers: { Host: wsHost },
            path: XRAY_PATH_VMESS
          }
        },
        tag: 'VMESS'
      }
    ],
    policy: {
      levels: {
        '8': { connIdle: 300, downlinkOnly: 1, handshake: 4, uplinkOnly: 1 }
      }
    }
  };
  return cfg;
}
function vlessLink(host, id, tls, username = '') {
  const remark = encodeURIComponent(String(username || `vless-${host}`).trim() || `vless-${host}`);
  if (tls) {
    return `vless://${id}@${host}:443?type=ws&path=${encodeURIComponent(XRAY_PATH_VLESS)}&security=tls&sni=${host}&host=${host}&alpn=http%2F1.1&encryption=none#${remark}`;
  }
  return `vless://${id}@${host}:80?type=ws&path=${encodeURIComponent(XRAY_PATH_VLESS)}&security=none&host=${host}&encryption=none#${remark}`;
}
function vlessFrontLink(address, wsHost, id, username = '', tls = true, sniHost = '') {
  const remark = encodeURIComponent(String(username || `vless-front-${address}`).trim() || `vless-front-${address}`);
  if (!tls) {
    return `vless://${id}@${address}:80?type=ws&path=${encodeURIComponent(XRAY_PATH_VLESS)}&security=none&host=${wsHost}&encryption=none#${remark}`;
  }
  const sni = normalizeHost(sniHost || address || wsHost);
  return `vless://${id}@${address}:443?type=ws&path=${encodeURIComponent(XRAY_PATH_VLESS)}&security=tls&sni=${sni}&host=${wsHost}&alpn=http%2F1.1&encryption=none#${remark}`;
}
function vlessGrpcLink(host, id, username = '') {
  const remark = encodeURIComponent(String(username || `vless-grpc-${host}`).trim() || `vless-grpc-${host}`);
  return `vless://${id}@${host}:443?type=grpc&serviceName=vless-grpc&security=tls&sni=${host}&alpn=h2&encryption=none#${remark}`;
}
function trojanLink(host, pass, tls, username = '') {
  const remark = encodeURIComponent(String(username || `trojan-${host}`).trim() || `trojan-${host}`);
  if (tls) {
    return `trojan://${pass}@${host}:443?type=ws&path=${encodeURIComponent(XRAY_PATH_TROJAN)}&security=tls&sni=${host}&host=${host}&alpn=http%2F1.1#${remark}`;
  }
  return `trojan://${pass}@${host}:80?type=ws&path=${encodeURIComponent(XRAY_PATH_TROJAN)}&security=none&host=${host}#${remark}`;
}
function trojanFrontLink(address, wsHost, pass, username = '', tls = true, sniHost = '') {
  const remark = encodeURIComponent(String(username || `trojan-front-${address}`).trim() || `trojan-front-${address}`);
  if (!tls) {
    return `trojan://${pass}@${address}:80?type=ws&path=${encodeURIComponent(XRAY_PATH_TROJAN)}&security=none&host=${wsHost}#${remark}`;
  }
  const sni = normalizeHost(sniHost || address || wsHost);
  return `trojan://${pass}@${address}:443?type=ws&path=${encodeURIComponent(XRAY_PATH_TROJAN)}&security=tls&sni=${sni}&host=${wsHost}&alpn=http%2F1.1#${remark}`;
}
function trojanGrpcLink(host, pass, username = '') {
  const remark = encodeURIComponent(String(username || `trojan-grpc-${host}`).trim() || `trojan-grpc-${host}`);
  return `trojan://${pass}@${host}:443?type=grpc&serviceName=trojan-grpc&security=tls&sni=${host}&alpn=h2#${remark}`;
}

// Path inbound httpupgrade dan XHTTP di buildXrayRuntimeConfig.
const XRAY_UPGRADE_PATH = { vmess: '/upvmess', vless: '/upvless', trojan: '/uptrojan' };
const XRAY_XHTTP_PATH_VLESS = '/xhvless';
// Dibaca sama seperti di buildXrayRuntimeConfig: inbound XHTTP hanya ada kalau
// XRAY_XHTTP_ENABLE=1, jadi link XHTTP juga hanya dibuat saat itu.
const XRAY_XHTTP_ENABLED = /^(1|true|yes|on)$/i.test(String(process.env.XRAY_XHTTP_ENABLE || '').trim());
// Path WS bebas (mux SSH-WS mengenali VMess/VLESS/Trojan dari frame pertama).
const XRAY_MULTIPATH_ENABLED = /^(1|true|yes|on)$/i.test(String(process.env.XRAY_MULTIPATH_ENABLE || '1').trim());
// Mux menulis penanda ini saat jalan. Update aman tidak me-restart mux, jadi
// path bebas baru diiklankan setelah mux versi baru benar-benar aktif.
const SSHWS_MULTIPATH_MARKER = '/run/sc-qproject/sshws-multipath';
let multipathCache = { at: 0, active: false };
function xrayMultipathActive() {
  if (!XRAY_MULTIPATH_ENABLED) return false;
  const now = Date.now();
  if (now - multipathCache.at >= 30000) {
    multipathCache = { at: now, active: fs.existsSync(SSHWS_MULTIPATH_MARKER) };
  }
  return multipathCache.active;
}

// Port TLS/NTLS tambahan dari sc-qproject-extra-ports (dialihkan ke 443/80),
// dibaca dari file state dan di-cache 30 detik. Kunci tls/none tetap satu
// port (443/80) supaya bot lain yang membacanya tidak berubah; daftar lengkap
// ada di tls_all/none_all.
const EXTRA_PORTS_STATE_FILE = '/var/lib/sc-qproject/extra-ports.state';
let extraPortsCache = { at: 0, tls: [], ntls: [] };
function extraPortsState() {
  const now = Date.now();
  if (now - extraPortsCache.at < 30000) return extraPortsCache;
  const next = { at: now, tls: [], ntls: [] };
  try {
    for (const line of fs.readFileSync(EXTRA_PORTS_STATE_FILE, 'utf8').split(/\r?\n/)) {
      const m = line.match(/^(TLS_ACTIVE|NTLS_ACTIVE)=(.*)$/);
      if (!m) continue;
      const ports = m[2].split(',').map((p) => p.trim()).filter((p) => /^\d{1,5}$/.test(p));
      if (m[1] === 'TLS_ACTIVE') next.tls = ports;
      else next.ntls = ports;
    }
  } catch (_) {}
  extraPortsCache = next;
  return next;
}
function publicPorts(extra = {}) {
  const state = extraPortsState();
  return {
    tls: '443',
    none: '80',
    tls_all: ['443', ...state.tls].join(', '),
    none_all: ['80', ...state.ntls].join(', '),
    ...extra
  };
}

// HTTPUpgrade: TLS lewat 443, non-TLS lewat 80 (nginx /up<protokol>).
function vmessUpgradeLink(host, id, tls, username = '') {
  const remark = String(username || `vmess-${host}`).trim() || `vmess-${host}`;
  const allowInsecure = VMESS_BUG_PROFILE_ALLOW_INSECURE ? '1' : '0';
  const payload = {
    v: '2', ps: remark, add: host, port: tls ? '443' : '80', id, aid: '0',
    net: 'httpupgrade', type: 'none', host, path: XRAY_UPGRADE_PATH.vmess, tls: tls ? 'tls' : 'none', sni: host,
    allowInsecure, alpn: 'http/1.1'
  };
  return `vmess://${Buffer.from(JSON.stringify(payload)).toString('base64')}`;
}
function vlessUpgradeLink(host, id, tls, username = '') {
  const remark = encodeURIComponent(String(username || `vless-${host}`).trim() || `vless-${host}`);
  const path = encodeURIComponent(XRAY_UPGRADE_PATH.vless);
  if (tls) {
    return `vless://${id}@${host}:443?type=httpupgrade&path=${path}&security=tls&sni=${host}&host=${host}&alpn=http%2F1.1&encryption=none#${remark}`;
  }
  return `vless://${id}@${host}:80?type=httpupgrade&path=${path}&security=none&host=${host}&encryption=none#${remark}`;
}
function trojanUpgradeLink(host, pass, tls, username = '') {
  const remark = encodeURIComponent(String(username || `trojan-${host}`).trim() || `trojan-${host}`);
  const path = encodeURIComponent(XRAY_UPGRADE_PATH.trojan);
  if (tls) {
    return `trojan://${pass}@${host}:443?type=httpupgrade&path=${path}&security=tls&sni=${host}&host=${host}&alpn=http%2F1.1#${remark}`;
  }
  return `trojan://${pass}@${host}:80?type=httpupgrade&path=${path}&security=none&host=${host}#${remark}`;
}

// XHTTP (VLESS saja). TLS memakai h2 (HAProxy -> nginx :8081 -> Xray),
// non-TLS memakai HTTP/1.1 lewat port 80 (nginx /xhvless -> Xray).
function vlessXhttpLink(host, id, tls, username = '') {
  const remark = encodeURIComponent(String(username || `vless-xhttp-${host}`).trim() || `vless-xhttp-${host}`);
  const path = encodeURIComponent(XRAY_XHTTP_PATH_VLESS);
  if (tls) {
    return `vless://${id}@${host}:443?type=xhttp&path=${path}&host=${host}&mode=auto&security=tls&sni=${host}&alpn=h2&encryption=none#${remark}`;
  }
  return `vless://${id}@${host}:80?type=xhttp&path=${path}&host=${host}&mode=auto&security=none&encryption=none#${remark}`;
}

// OneRing khusus aplikasi q-slows(QTUN): link WS TLS biasa dengan SNI
// "onering:<bug>:<domain>". Server tidak perlu diubah. Bug diisi domain yang
// terdaftar di server; pembeli bisa menggantinya dengan bug operatornya.
function oneringSni(host) {
  const domain = normalizeHost(host);
  return `onering:${domain}:${domain}`;
}
function vmessOneringLink(host, id, username = '') {
  const remark = `${String(username || `vmess-${host}`).trim() || `vmess-${host}`}-onering`;
  const payload = {
    v: '2', ps: remark, add: host, port: '443', id, aid: '0', scy: 'auto',
    net: 'ws', type: 'none', host, path: XRAY_PATH_VMESS, tls: 'tls', sni: oneringSni(host),
    alpn: 'http/1.1', allowInsecure: '1'
  };
  return `vmess://${Buffer.from(JSON.stringify(payload)).toString('base64')}`;
}
function vlessOneringLink(host, id, username = '') {
  const remark = encodeURIComponent(`${String(username || `vless-${host}`).trim() || `vless-${host}`}-onering`);
  return `vless://${id}@${host}:443?type=ws&path=${encodeURIComponent(XRAY_PATH_VLESS)}&security=tls&sni=${encodeURIComponent(oneringSni(host))}&host=${host}&alpn=http%2F1.1&allowInsecure=1&encryption=none#${remark}`;
}
function trojanOneringLink(host, pass, username = '') {
  const remark = encodeURIComponent(`${String(username || `trojan-${host}`).trim() || `trojan-${host}`}-onering`);
  return `trojan://${pass}@${host}:443?type=ws&path=${encodeURIComponent(XRAY_PATH_TROJAN)}&security=tls&sni=${encodeURIComponent(oneringSni(host))}&host=${host}&alpn=http%2F1.1&allowInsecure=1#${remark}`;
}

// SlowDNS Xray khusus aplikasi q-slows(QTUN) (V.QPJ.135): link WS non-TLS biasa
// ditambah parameter slowdns (domain NS Xray) dan slowdnskey (pubkey). q-slows(QTUN)
// membawa koneksi WS itu lewat DNSTT; dnstt-server meneruskannya ke inbound WS
// sesuai path. App lain mengabaikan parameter itu dan konek langsung ke port 80.
function slowdnsLinkQuery(info) {
  return `slowdns=${encodeURIComponent(info.ns)}&slowdnskey=${encodeURIComponent(info.pubkey)}`;
}
function vmessSlowdnsLink(host, id, info, username = '') {
  const remark = `${String(username || `vmess-${host}`).trim() || `vmess-${host}`}-slowdns`;
  const payload = {
    v: '2', ps: remark, add: host, port: '80', id, aid: '0', scy: 'auto',
    net: 'ws', type: 'none', host, path: XRAY_PATH_VMESS, tls: 'none',
    slowdns: info.ns, slowdnskey: info.pubkey
  };
  return `vmess://${Buffer.from(JSON.stringify(payload)).toString('base64')}`;
}
function vlessSlowdnsLink(host, id, info, username = '') {
  const remark = encodeURIComponent(`${String(username || `vless-${host}`).trim() || `vless-${host}`}-slowdns`);
  return `vless://${id}@${host}:80?type=ws&path=${encodeURIComponent(XRAY_PATH_VLESS)}&security=none&host=${host}&encryption=none&${slowdnsLinkQuery(info)}#${remark}`;
}
function trojanSlowdnsLink(host, pass, info, username = '') {
  const remark = encodeURIComponent(`${String(username || `trojan-${host}`).trim() || `trojan-${host}`}-slowdns`);
  return `trojan://${pass}@${host}:80?type=ws&path=${encodeURIComponent(XRAY_PATH_TROJAN)}&security=none&host=${host}&${slowdnsLinkQuery(info)}#${remark}`;
}
function addFrontBugLink(protocol, links, secret, username = '') {
  if (!Array.isArray(XRAY_FRONT_TARGETS) || XRAY_FRONT_TARGETS.length < 1) return links;
  const frontTlsLinks = [];
  const frontNoneLinks = [];
  for (const target of XRAY_FRONT_TARGETS) {
    let bugTlsLink = '';
    let bugNoneLink = '';
    if (protocol === 'vmess') {
      bugTlsLink = vmessFrontLink(target.address, target.host, secret, username, true, target.address);
      bugNoneLink = vmessFrontLink(target.address, target.host, secret, username, false);
    }
    if (protocol === 'vless') {
      bugTlsLink = vlessFrontLink(target.address, target.host, secret, username, true, target.address);
      bugNoneLink = vlessFrontLink(target.address, target.host, secret, username, false);
    }
    if (protocol === 'trojan') {
      bugTlsLink = trojanFrontLink(target.address, target.host, secret, username, true, target.address);
      bugNoneLink = trojanFrontLink(target.address, target.host, secret, username, false);
    }
    if (bugTlsLink) frontTlsLinks.push({ address: target.address, sni: target.address, host: target.host, host_type: target.host_type || '', link: bugTlsLink });
    if (bugNoneLink) frontNoneLinks.push({ address: target.address, host: target.host, host_type: target.host_type || '', link: bugNoneLink });
  }
  if (frontTlsLinks.length < 1 && frontNoneLinks.length < 1) return links;
  const nextLinks = { ...links };
  if (frontTlsLinks.length > 0) {
    nextLinks.bugtls = frontTlsLinks[0].link;
    nextLinks.front_tls = frontTlsLinks[0].link;
    nextLinks.bugtls_all = frontTlsLinks.map((item) => item.link);
    nextLinks.front_tls_all = frontTlsLinks;
  }
  if (frontNoneLinks.length > 0) {
    nextLinks.bugntls = frontNoneLinks[0].link;
    nextLinks.front_none = frontNoneLinks[0].link;
    nextLinks.bugntls_all = frontNoneLinks.map((item) => item.link);
    nextLinks.front_none_all = frontNoneLinks;
  }
  return nextLinks;
}

function normalizeXrayCredential(value, secretColumn) {
  const credential = String(value || '').trim();
  return secretColumn === 'uuid' ? credential.toLowerCase() : credential;
}

function selectEnforceableXrayRows(rows, secretColumn) {
  const source = Array.isArray(rows) ? rows : [];
  const blockedCredentials = new Set();
  for (const row of source) {
    const status = String(row?.status || '').trim().toUpperCase();
    const credential = normalizeXrayCredential(row?.[secretColumn], secretColumn);
    if (status !== 'AKTIF' && credential) blockedCredentials.add(credential);
  }

  const selected = [];
  const selectedCredentials = new Set();
  const collisions = [];
  for (const row of source) {
    const status = String(row?.status || '').trim().toUpperCase();
    if (status !== 'AKTIF') continue;
    const credential = normalizeXrayCredential(row?.[secretColumn], secretColumn);
    const username = String(row?.username || '').trim();
    if (!credential || !username) continue;
    if (blockedCredentials.has(credential)) {
      collisions.push({ username, reason: 'credential-owned-by-blocked-account' });
      continue;
    }
    if (selectedCredentials.has(credential)) {
      collisions.push({ username, reason: 'duplicate-active-credential' });
      continue;
    }
    selectedCredentials.add(credential);
    selected.push({ username, secret: String(row?.[secretColumn] || '').trim() });
  }
  return { rows: selected, collisions, blockedCredentials };
}

async function loadEnforceableXrayRows(table, secretColumn, protocol) {
  const rows = await all(`SELECT username, ${secretColumn}, status FROM ${table}`);
  const selected = selectEnforceableXrayRows(rows, secretColumn);
  if (selected.collisions.length > 0) {
    const users = selected.collisions.map((item) => `${item.username}:${item.reason}`).join(',');
    console.error(`[xray-enforcement] ${protocol} credential collision blocked users=${users}`);
  }
  return selected.rows;
}

// Tag inbound wajib ada dan harus sama dengan buildXrayRuntimeConfig di
// iplimit-checker: HandlerService menyasar inbound lewat tag, dan config yang
// strukturnya berbeda selalu berujung restart.
function buildXrayRuntimeConfig(vmessRows, vlessRows, trojanRows) {
  // XHTTP VLESS opsional dan mati default (hemat RAM di VPS 1 GB). Diaktifkan
  // lewat XRAY_XHTTP_ENABLE=1 di /etc/sc-qproject.env, lalu render ulang config.
  const xhttpVlessEnabled = /^(1|true|yes|on)$/i.test(
    String((typeof process !== 'undefined' && process.env && process.env.XRAY_XHTTP_ENABLE) || '').trim()
  );
  return {
    log: {
      access: '/var/log/xray/access.log',
      error: '/var/log/xray/error.log',
      loglevel: 'warning'
    },
    inbounds: [
      {
        tag: 'api',
        listen: '127.0.0.1',
        port: 10085,
        protocol: 'dokodemo-door',
        settings: { address: '127.0.0.1' }
      },
      {
        tag: 'vmess-ws', port: 10001, listen: '127.0.0.1', protocol: 'vmess',
        settings: { clients: vmessRows.map((r) => ({ id: r.secret, alterId: 0, email: r.username })) },
        streamSettings: withXrayRealIp({ network: 'ws', wsSettings: { path: XRAY_PATH_VMESS } })
      },
      {
        tag: 'vless-ws', port: 10002, listen: '127.0.0.1', protocol: 'vless',
        settings: { clients: vlessRows.map((r) => ({ id: r.secret, email: r.username })), decryption: 'none' },
        streamSettings: withXrayRealIp({ network: 'ws', security: 'none', wsSettings: { path: XRAY_PATH_VLESS } })
      },
      {
        tag: 'trojan-ws', port: 10003, listen: '127.0.0.1', protocol: 'trojan',
        settings: { clients: trojanRows.map((r) => ({ password: r.secret, email: r.username })) },
        streamSettings: withXrayRealIp({ network: 'ws', security: 'none', wsSettings: { path: XRAY_PATH_TROJAN } })
      },
      {
        tag: 'vmess-grpc', port: 11001, listen: '127.0.0.1', protocol: 'vmess',
        settings: { clients: vmessRows.map((r) => ({ id: r.secret, alterId: 0, email: r.username })) },
        streamSettings: withXrayRealIp({ network: 'grpc', grpcSettings: { serviceName: 'vmess-grpc' } })
      },
      {
        tag: 'vless-grpc', port: 11002, listen: '127.0.0.1', protocol: 'vless',
        settings: { clients: vlessRows.map((r) => ({ id: r.secret, email: r.username })), decryption: 'none' },
        streamSettings: withXrayRealIp({ network: 'grpc', security: 'none', grpcSettings: { serviceName: 'vless-grpc' } })
      },
      {
        tag: 'trojan-grpc', port: 11003, listen: '127.0.0.1', protocol: 'trojan',
        settings: { clients: trojanRows.map((r) => ({ password: r.secret, email: r.username })) },
        streamSettings: withXrayRealIp({ network: 'grpc', security: 'none', grpcSettings: { serviceName: 'trojan-grpc' } })
      },
      {
        tag: 'vmess-hu', port: 10004, listen: '127.0.0.1', protocol: 'vmess',
        settings: { clients: vmessRows.map((r) => ({ id: r.secret, alterId: 0, email: r.username })) },
        streamSettings: withXrayRealIp({ network: 'httpupgrade', httpupgradeSettings: { path: '/upvmess' } })
      },
      {
        tag: 'vless-hu', port: 10005, listen: '127.0.0.1', protocol: 'vless',
        settings: { clients: vlessRows.map((r) => ({ id: r.secret, email: r.username })), decryption: 'none' },
        streamSettings: withXrayRealIp({ network: 'httpupgrade', security: 'none', httpupgradeSettings: { path: '/upvless' } })
      },
      {
        tag: 'trojan-hu', port: 10006, listen: '127.0.0.1', protocol: 'trojan',
        settings: { clients: trojanRows.map((r) => ({ password: r.secret, email: r.username })) },
        streamSettings: withXrayRealIp({ network: 'httpupgrade', security: 'none', httpupgradeSettings: { path: '/uptrojan' } })
      },
      ...(xhttpVlessEnabled ? [{
        tag: 'vless-xhttp', port: 12002, listen: '127.0.0.1', protocol: 'vless',
        settings: { clients: vlessRows.map((r) => ({ id: r.secret, email: r.username })), decryption: 'none' },
        streamSettings: withXrayRealIp({ network: 'xhttp', security: 'none', xhttpSettings: { path: '/xhvless', scMaxBufferedPosts: 16 } })
      }] : [])
    ],
    outbounds: [{
      protocol: 'freedom',
      tag: 'direct',
      settings: { domainStrategy: XRAY_OUTBOUND_DOMAIN_STRATEGY }
    }],
    stats: {},
    api: { tag: 'api', services: xrayApiServices() },
    policy: {
      levels: { '0': xrayLevelZeroStatsPolicy() },
      system: {
        statsInboundUplink: true,
        statsInboundDownlink: true,
        statsOutboundUplink: true,
        statsOutboundDownlink: true
      }
    },
    routing: {
      rules: [{ type: 'field', inboundTag: ['api'], outboundTag: 'api' }]
    }
  };
}

async function renderAndReloadXray(forceRestart = false) {
  const vmessRows = await loadEnforceableXrayRows('account_vmesses', 'uuid', 'vmess');
  const vlessRows = await loadEnforceableXrayRows('account_vlesses', 'uuid', 'vless');
  const trojanRows = await loadEnforceableXrayRows('account_trojans', 'password', 'trojan');
  const cfg = buildXrayRuntimeConfig(vmessRows, vlessRows, trojanRows);
  if (!writeXrayConfigAndReload(cfg, forceRestart)) {
    throw new Error('Xray config could not be applied to the running service.');
  }
}

let xrayDbSyncInFlight = null;
let xrayDbSyncLastHash = '';
async function computeActiveXrayHash() {
  const vmessRows = await all("SELECT LOWER(username) AS u, COALESCE(uuid,'') AS s FROM account_vmesses WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF' ORDER BY LOWER(username)");
  const vlessRows = await all("SELECT LOWER(username) AS u, COALESCE(uuid,'') AS s FROM account_vlesses WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF' ORDER BY LOWER(username)");
  const trojanRows = await all("SELECT LOWER(username) AS u, COALESCE(password,'') AS s FROM account_trojans WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF' ORDER BY LOWER(username)");
  const payload = JSON.stringify({
    vmess: vmessRows.map((r) => `${String(r.u || '')}:${String(r.s || '')}`),
    vless: vlessRows.map((r) => `${String(r.u || '')}:${String(r.s || '')}`),
    trojan: trojanRows.map((r) => `${String(r.u || '')}:${String(r.s || '')}`)
  });
  return crypto.createHash('sha1').update(payload).digest('hex');
}

async function syncXrayFromDbIfChanged(force = false) {
  if (xrayDbSyncInFlight) {
    await xrayDbSyncInFlight;
    return false;
  }
  const operation = (async () => {
    const nowHash = await computeActiveXrayHash();
    if (!force && xrayDbSyncLastHash && nowHash === xrayDbSyncLastHash) {
      return false;
    }
    await renderAndReloadXray();
    xrayDbSyncLastHash = nowHash;
    return true;
  })();
  xrayDbSyncInFlight = operation;
  try {
    return await operation;
  } finally {
    if (xrayDbSyncInFlight === operation) xrayDbSyncInFlight = null;
  }
}

async function syncXrayFromDbAndRespond(res, force = false) {
  try {
    const changed = await syncXrayFromDbIfChanged(force);
    return ok(res, {
      synced: true,
      changed,
      at: nowTime()
    });
  } catch (error) {
    const message = error?.message || 'Xray sync failed';
    console.error(`[xray-sync] request failed: ${message}`);
    return fail(res, 500, message);
  }
}

function isExpiredDateValue(v) {
  const s = String(v || '').trim();
  if (!s) return false;
  if (/^\d{4}-\d{2}-\d{2}[ T][0-9]{2}:[0-9]{2}(:[0-9]{2})?$/.test(s)) {
    const iso = s.includes('T') ? s : s.replace(' ', 'T');
    const ts = new Date(iso).getTime();
    if (!Number.isFinite(ts)) return false;
    return Date.now() >= ts;
  }
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) {
    const today = ymdLocal(new Date());
    return s < today;
  }
  const ts = new Date(s).getTime();
  if (!Number.isFinite(ts)) return false;
  return Date.now() >= ts;
}

async function markTrialAccount(accountType, username) {
  const t = String(accountType || '').trim().toLowerCase();
  const u = String(username || '').trim();
  if (!t || !u) return;
  await run(
    "INSERT OR REPLACE INTO account_trial_flags(account_type, username, created_at) VALUES(?, ?, COALESCE((SELECT created_at FROM account_trial_flags WHERE account_type=? AND LOWER(username)=LOWER(?)), strftime('%s','now')))",
    [t, u, t, u]
  ).catch(() => {});
}

async function cleanupDeletedAccountState(accountType, username) {
  const t = String(accountType || '').trim().toLowerCase();
  const u = String(username || '').trim();
  if (!t || !u) return;
  await run(
    `UPDATE iplimit_lock_history SET unlocked_at=COALESCE(unlocked_at,strftime('%s','now')),
       unlock_reason=CASE WHEN unlock_reason='' THEN 'account-deleted' ELSE unlock_reason END
     WHERE account_type=? AND LOWER(username)=LOWER(?) AND unlocked_at IS NULL`,
    [t, u]
  ).catch(() => {});
  await run("DELETE FROM temp_ip_lock_ips WHERE account_type=? AND username=?", [t, u]).catch(() => {});
  await run("DELETE FROM temp_ip_locks WHERE account_type=? AND username=?", [t, u]).catch(() => {});
  await run("DELETE FROM temp_ip_lock_grace WHERE account_type=? AND username=?", [t, u]).catch(() => {});
  await run("DELETE FROM account_trial_flags WHERE account_type=? AND LOWER(username)=LOWER(?)", [t, u]).catch(() => {});
  if (t === 'ssh') {
    await run("DELETE FROM zivpn_live_sessions WHERE LOWER(username)=LOWER(?)", [u]).catch(() => {});
  }
}

async function cleanupPurgedAccountState(accountType, username) {
  const t = String(accountType || '').trim().toLowerCase();
  const u = String(username || '').trim();
  if (!t || !u) return;
  await cleanupDeletedAccountState(t, u);
  await run("DELETE FROM account_quota_usage WHERE account_type=? AND LOWER(username)=LOWER(?)", [t, u]).catch(() => {});
  await run("DELETE FROM account_quota_session_counters WHERE account_type=? AND LOWER(username)=LOWER(?)", [t, u]).catch(() => {});
  await run("DELETE FROM account_quota_locks WHERE account_type=? AND LOWER(username)=LOWER(?)", [t, u]).catch(() => {});
}

let deleteAllExpiredAccountsRunning = false;
const ACCOUNT_EXPIRES_AT_SQL = `(
  CASE
    WHEN LENGTH(TRIM(COALESCE(date_exp,''))) <= 10
      THEN datetime(date(TRIM(date_exp)), '+1 day')
    ELSE datetime(REPLACE(TRIM(date_exp), 'T', ' '))
  END
)`;
const EFFECTIVE_EXPIRED_ACCOUNT_SQL = `(
  (
    TRIM(COALESCE(date_exp,'')) <> ''
    AND ${ACCOUNT_EXPIRES_AT_SQL} <= datetime('now','localtime')
  )
  OR (
    UPPER(TRIM(COALESCE(status,''))) IN ('EXPIRED','RECOVERY','KADALUARSA')
    AND (
      TRIM(COALESCE(date_exp,'')) = ''
      OR ${ACCOUNT_EXPIRES_AT_SQL} IS NULL
    )
  )
)`;

async function notifyDeletedExpiredAccountsBatch(removedRows) {
  try {
    if (!TELEGRAM_BOT_TOKEN || !TELEGRAM_CHAT_ID) return;
    const counts = {};
    const names = [];
    for (const type of ['ssh', 'vmess', 'vless', 'trojan']) {
      const rows = Array.isArray(removedRows?.[type]) ? removedRows[type] : [];
      counts[type] = rows.length;
      for (const row of rows) {
        if (names.length >= 30) break;
        const username = String(row?.username || '').trim();
        if (username) names.push(`${names.length + 1}. ${notifyValue(username)} (${serviceLabel(type)})`);
      }
    }
    const total = Object.values(counts).reduce((sum, value) => sum + value, 0);
    if (total < 1) return;
    const remaining = Math.max(0, total - names.length);
    await telegramNotify(notifyMessage(`AKUN EXPIRED DIHAPUS (${total})`, [
      {
        lines: ['ssh', 'vmess', 'vless', 'trojan']
          .filter((type) => counts[type] > 0)
          .map((type) => notifyRow(serviceLabel(type), `${counts[type]} akun`))
      },
      { title: 'DAFTAR AKUN', lines: [...names, remaining > 0 ? `+${remaining} akun lainnya` : null] }
    ]));
  } catch (_) {}
}

async function deleteAllExpiredAccounts() {
  if (deleteAllExpiredAccountsRunning) {
    const e = new Error('penghapusan semua akun expired sedang berjalan');
    e.statusCode = 409;
    throw e;
  }
  deleteAllExpiredAccountsRunning = true;
  const targets = [
    { table: 'account_sshs', type: 'ssh' },
    { table: 'account_vmesses', type: 'vmess' },
    { table: 'account_vlesses', type: 'vless' },
    { table: 'account_trojans', type: 'trojan' }
  ];
  const removedRows = { ssh: [], vmess: [], vless: [], trojan: [] };
  let transactionOpen = false;

  try {
    await run('BEGIN IMMEDIATE TRANSACTION');
    transactionOpen = true;
    for (const item of targets) {
      const rows = await all(
        `SELECT username FROM ${item.table} WHERE ${EFFECTIVE_EXPIRED_ACCOUNT_SQL} ORDER BY LOWER(username)`
      );
      removedRows[item.type] = Array.isArray(rows) ? rows.filter((row) => String(row?.username || '').trim()) : [];
      if (removedRows[item.type].length > 0) {
        await run(`DELETE FROM ${item.table} WHERE ${EFFECTIVE_EXPIRED_ACCOUNT_SQL}`);
      }
    }
    await run('COMMIT');
    transactionOpen = false;

    for (const row of removedRows.ssh) {
      const username = String(row?.username || '').trim();
      if (!username) continue;
      disableSshSystemAccess(username, '', false);
      await cleanupPurgedAccountState('ssh', username);
    }
    for (const type of ['vmess', 'vless', 'trojan']) {
      for (const row of removedRows[type]) {
        const username = String(row?.username || '').trim();
        if (username) await cleanupPurgedAccountState(type, username);
      }
    }

    const sync = { ssh_backends: true, xray: true };
    if (removedRows.ssh.length > 0) {
      try {
        await syncSshBackendsFromDb();
      } catch (_) {
        sync.ssh_backends = false;
      }
    }
    const xrayTotal = removedRows.vmess.length + removedRows.vless.length + removedRows.trojan.length;
    if (xrayTotal > 0) {
      try {
        await renderAndReloadXray();
      } catch (_) {
        sync.xray = false;
      }
    }
    await notifyDeletedExpiredAccountsBatch(removedRows);

    const removed = {
      ssh: removedRows.ssh.length,
      vmess: removedRows.vmess.length,
      vless: removedRows.vless.length,
      trojan: removedRows.trojan.length
    };
    const total = Object.values(removed).reduce((sum, value) => sum + value, 0);
    console.log(
      `[delete-expired-all] total=${total} ssh=${removed.ssh} vmess=${removed.vmess} ` +
      `vless=${removed.vless} trojan=${removed.trojan}`
    );
    return { total, removed, sync };
  } catch (e) {
    if (transactionOpen) await run('ROLLBACK').catch(() => {});
    throw e;
  } finally {
    deleteAllExpiredAccountsRunning = false;
  }
}

async function repairRenewedAccountStatuses() {
  const expiredStatusSql = "UPPER(TRIM(COALESCE(status,''))) IN ('EXPIRED','RECOVERY','KADALUARSA')";
  const repaired = { ssh: 0, vmess: 0, vless: 0, trojan: 0 };
  let xrayChanged = false;

  const sshRows = await all(
    "SELECT username, password, date_exp FROM account_sshs " +
    `WHERE ${expiredStatusSql} AND TRIM(COALESCE(date_exp,'')) <> ''`
  ).catch(() => []);
  for (const row of sshRows) {
    const u = String(row?.username || '').trim();
    const pass = String(row?.password || '').trim() || u;
    const exp = String(row?.date_exp || '').trim();
    if (!u || isExpiredDateValue(exp)) continue;
    const updated = await run(
      `UPDATE account_sshs SET status='AKTIF' WHERE LOWER(username)=LOWER(?) AND date_exp=? AND ${expiredStatusSql}`,
      [u, exp]
    ).catch(() => null);
    if (Number(updated?.changes || 0) < 1) continue;
    ensureLinuxUser(u, pass, ymdFromDateExp(exp));
    syncZivpnUser(u, true);
    syncUdpcustomUser(pass, true);
    repaired.ssh += 1;
  }

  const xrayTargets = [
    { table: 'account_vmesses', type: 'vmess' },
    { table: 'account_vlesses', type: 'vless' },
    { table: 'account_trojans', type: 'trojan' }
  ];
  for (const item of xrayTargets) {
    const rows = await all(
      `SELECT username, date_exp FROM ${item.table} ` +
      `WHERE ${expiredStatusSql} AND TRIM(COALESCE(date_exp,'')) <> ''`
    ).catch(() => []);
    for (const row of rows) {
      const u = String(row?.username || '').trim();
      const exp = String(row?.date_exp || '').trim();
      if (!u || isExpiredDateValue(exp)) continue;
      const updated = await run(
        `UPDATE ${item.table} SET status='AKTIF' WHERE LOWER(username)=LOWER(?) AND date_exp=? AND ${expiredStatusSql}`,
        [u, exp]
      ).catch(() => null);
      if (Number(updated?.changes || 0) < 1) continue;
      repaired[item.type] += 1;
      xrayChanged = true;
    }
  }

  if (xrayChanged) {
    await renderAndReloadXray().catch(() => {});
  }
  const total = Object.values(repaired).reduce((sum, value) => sum + value, 0);
  if (total > 0) {
    console.log(`[renew-repair] reactivated=${total} ssh=${repaired.ssh} vmess=${repaired.vmess} vless=${repaired.vless} trojan=${repaired.trojan}`);
  }
  return repaired;
}

async function cleanupExpiredTrialAccounts() {
  let deletedSsh = 0;
  let deletedXray = 0;
  let xrayChanged = false;

  const sshRows = await all(
    "SELECT username, password, date_exp FROM account_sshs " +
    "WHERE TRIM(COALESCE(date_exp,'')) <> '' " +
    "AND (LOWER(username) LIKE 'trial%' OR EXISTS (" +
    "SELECT 1 FROM account_trial_flags f WHERE f.account_type='ssh' AND LOWER(f.username)=LOWER(account_sshs.username)))"
  ).catch(() => []);
  for (const row of sshRows) {
    const u = String(row?.username || '').trim();
    const pass = String(row?.password || '').trim();
    const exp = String(row?.date_exp || '').trim();
    if (!u || !isExpiredDateValue(exp)) continue;
    const deleted = await run("DELETE FROM account_sshs WHERE LOWER(username)=LOWER(?) AND date_exp=?", [u, exp]).catch(() => null);
    if (Number(deleted?.changes || 0) < 1) continue;
    disableSshSystemAccess(u, pass);
    await cleanupPurgedAccountState('ssh', u);
    deletedSsh += 1;
  }

  const xrayTargets = [
    { table: 'account_vmesses', type: 'vmess' },
    { table: 'account_vlesses', type: 'vless' },
    { table: 'account_trojans', type: 'trojan' }
  ];
  for (const item of xrayTargets) {
    const rows = await all(
      `SELECT username, date_exp FROM ${item.table} ` +
      "WHERE TRIM(COALESCE(date_exp,'')) <> '' " +
      `AND (LOWER(username) LIKE 'trial%' OR EXISTS (` +
      `SELECT 1 FROM account_trial_flags f WHERE f.account_type='${item.type}' AND LOWER(f.username)=LOWER(${item.table}.username)))`
    ).catch(() => []);
    for (const row of rows) {
      const u = String(row?.username || '').trim();
      const exp = String(row?.date_exp || '').trim();
      if (!u || !isExpiredDateValue(exp)) continue;
      const deleted = await run(`DELETE FROM ${item.table} WHERE LOWER(username)=LOWER(?) AND date_exp=?`, [u, exp]).catch(() => null);
      if (Number(deleted?.changes || 0) < 1) continue;
      await cleanupPurgedAccountState(item.type, u);
      deletedXray += 1;
      xrayChanged = true;
    }
  }

  if (xrayChanged) {
    await renderAndReloadXray().catch(() => {});
  }
  if (deletedSsh > 0 || deletedXray > 0) {
    console.log(`[trial-cleanup] deleted ssh=${deletedSsh} xray=${deletedXray}`);
  }
  return { deletedSsh, deletedXray };
}

async function cleanupExpiredSshAccounts() {
  const rows = await all(
    "SELECT username, password, date_exp, limitip FROM account_sshs " +
    "WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF' " +
    "AND TRIM(COALESCE(date_exp,'')) <> ''"
  ).catch(() => []);
  const expiredBatch = [];
  let changed = 0;

  for (const row of rows) {
    const u = String(row?.username || '').trim();
    const pass = String(row?.password || '').trim();
    const exp = String(row?.date_exp || '').trim();
    if (!u || !isExpiredDateValue(exp)) continue;
    const marked = await run(
      "UPDATE account_sshs SET status='EXPIRED' WHERE LOWER(username)=LOWER(?) AND date_exp=? AND UPPER(TRIM(COALESCE(status,'')))='AKTIF'",
      [u, exp]
    ).catch(() => null);
    if (Number(marked?.changes || 0) < 1) continue;
    disableSshSystemAccess(u, pass);
    await cleanupDeletedAccountState('ssh', u);
    expiredBatch.push({
      username: u,
      date_exp: exp,
      limitip: String(row?.limitip ?? '0')
    });
    changed += 1;
  }

  await notifyExpiredAccountsBatchEvent('ssh/zivpn/udphc', expiredBatch);
  if (changed > 0) {
    console.log(`[ssh-expired-cleanup] expired=${changed}`);
  }
  return { changed };
}

async function cleanupExpiredXrayAccounts() {
  const targets = [
    { table: 'account_vmesses', type: 'vmess' },
    { table: 'account_vlesses', type: 'vless' },
    { table: 'account_trojans', type: 'trojan' }
  ];
  let changed = false;
  const expiredBatch = {
    vmess: [],
    vless: [],
    trojan: []
  };
  for (const item of targets) {
    const rows = await all(
      `SELECT username, date_exp, limitip, owner_telegram_id, owner_telegram_chat_id FROM ${item.table} ` +
      "WHERE UPPER(TRIM(COALESCE(status,'')))='AKTIF' " +
      "AND TRIM(COALESCE(date_exp,'')) <> ''"
    ).catch(() => []);
    for (const row of rows) {
      const u = String(row?.username || '').trim();
      const exp = String(row?.date_exp || '').trim();
      if (!u || !isExpiredDateValue(exp)) continue;
      const marked = await run(
        `UPDATE ${item.table} SET status='EXPIRED' WHERE LOWER(username)=LOWER(?) AND date_exp=? AND UPPER(TRIM(COALESCE(status,'')))='AKTIF'`,
        [u, exp]
      ).catch(() => null);
      if (Number(marked?.changes || 0) < 1) continue;
      expiredBatch[item.type].push({
        username: u,
        date_exp: exp,
        limitip: String(row?.limitip ?? '0')
      });
      await cleanupDeletedAccountState(item.type, u);
      changed = true;
    }
  }
  await notifyExpiredAccountsBatchEvent('vmess', expiredBatch.vmess);
  await notifyExpiredAccountsBatchEvent('vless', expiredBatch.vless);
  await notifyExpiredAccountsBatchEvent('trojan', expiredBatch.trojan);
  if (changed) {
    await renderAndReloadXray().catch(() => {});
  }
}

let staleExpiredCleanupRunning = false;
async function cleanupStaleExpiredAccounts() {
  if (staleExpiredCleanupRunning) return { skipped: true };
  staleExpiredCleanupRunning = true;
  const cutoffMs = Date.now() - (EXPIRED_ACCOUNT_RETENTION_DAYS * 24 * 60 * 60 * 1000);
  const targets = [
    { table: 'account_sshs', type: 'ssh', secret: 'password' },
    { table: 'account_vmesses', type: 'vmess', secret: 'uuid' },
    { table: 'account_vlesses', type: 'vless', secret: 'uuid' },
    { table: 'account_trojans', type: 'trojan', secret: 'password' }
  ];
  const removed = { ssh: 0, vmess: 0, vless: 0, trojan: 0 };
  let xrayChanged = false;

  try {
    for (const item of targets) {
      const rows = await all(
        `SELECT username, ${item.secret} AS secret, date_exp FROM ${item.table} ` +
        "WHERE TRIM(COALESCE(date_exp,'')) <> '' " +
        "AND status IN ('EXPIRED','RECOVERY','KADALUARSA')"
      ).catch(() => []);
      for (const row of rows) {
        const username = String(row?.username || '').trim();
        const dateExp = String(row?.date_exp || '').trim();
        const expDate = parseDateExpToDate(dateExp);
        if (!username || !expDate || expDate.getTime() > cutoffMs) continue;

        // Cocokkan date_exp agar akun yang baru saja diperpanjang tidak ikut terhapus.
        const deleted = await run(
          `DELETE FROM ${item.table} WHERE LOWER(username)=LOWER(?) AND date_exp=?`,
          [username, dateExp]
        ).catch(() => null);
        if (Number(deleted?.changes || 0) < 1) continue;

        if (item.type === 'ssh') {
          disableSshSystemAccess(username, String(row?.secret || ''));
        } else {
          xrayChanged = true;
        }
        await cleanupPurgedAccountState(item.type, username);
        removed[item.type] += 1;
      }
    }
    if (xrayChanged) await renderAndReloadXray().catch(() => {});
    const total = Object.values(removed).reduce((sum, value) => sum + value, 0);
    if (total > 0) {
      console.log(
        `[expired-retention] purged=${total} retention_days=${EXPIRED_ACCOUNT_RETENTION_DAYS} ` +
        `ssh=${removed.ssh} vmess=${removed.vmess} vless=${removed.vless} trojan=${removed.trojan}`
      );
    }
    return { total, removed };
  } finally {
    staleExpiredCleanupRunning = false;
  }
}

app.get('/vps/health', (_req, res) => ok(res, { ok: true, domain: DOMAIN }));

app.post('/internal/sc-access-lock', auth, (req, res) => {
  try {
    const blocked = req.body?.blocked === true || String(req.body?.blocked || '').toLowerCase() === 'true' || String(req.body?.blocked || '') === '1';
    const reason = safeControlValue(req.body?.reason || (blocked ? 'locked-by-control-plane' : 'unlocked-by-control-plane'), 120);
    const actor = safeControlValue(req.body?.actor || '', 80);
    if (blocked) {
      atomicWriteControlFile('/etc/sc-qproject-access.lock', [
        'blocked=1',
        `reason=${reason}`,
        'managed_by=control-plane',
        `actor=${actor}`,
        `at=${Math.floor(Date.now() / 1000)}`,
        ''
      ].join('\n'));
      systemctlControl('stop', [
        'sc-qproject-sshws.service', 'dropbear.service', 'xray.service', 'zivpn.service', 'sc-qproject-udpcustom.service',
        ...sshUdpgwServiceUnits(true), ...sshUdpgwAliasServiceUnits(false)
      ]);
      return res.json({ ok: true, blocked: true, reason });
    }

    try { fs.unlinkSync('/etc/sc-qproject-access.lock'); } catch (_) {}
    const backend = String(process.env.ACTIVE_UDP_BACKEND || 'zivpn').trim().toLowerCase();
    const udpUnit = ['udpcustom', 'udp-custom', 'udphc'].includes(backend)
      ? 'sc-qproject-udpcustom.service'
      : 'zivpn.service';
    systemctlControl('start', [
      'xray.service', 'dropbear.service', 'sc-qproject-sshws.service', udpUnit,
      ...sshUdpgwServiceUnits(false), ...sshUdpgwAliasServiceUnits(true)
    ]);
    return res.json({ ok: true, blocked: false, reason });
  } catch (e) {
    return res.status(500).json({ ok: false, message: e.message });
  }
});

// ---------------------------------------------------------------------------
// Web Backup & Restore (ringan): halaman statis disajikan langsung oleh API
// yang sudah jalan, dan nginx sudah mem-proxy /vps/ ke sini. Tidak ada proses
// baru, tidak ada perubahan konfigurasi nginx, jadi biaya idle-nya nol.
// Halaman HTML-nya publik (tidak memuat data apa pun, hanya form token),
// sedangkan semua endpoint datanya tetap di belakang auth token.
// ---------------------------------------------------------------------------
function backupFileSafeName(input) {
  const name = String(input || '').trim();
  if (!name || name.length > 200) return '';
  if (!/^[A-Za-z0-9._-]+$/.test(name)) return '';
  if (name.includes('..')) return '';
  if (!/\.json$/i.test(name)) return '';
  return name;
}

function backupFileFullPath(name) {
  const safe = backupFileSafeName(name);
  if (!safe) return '';
  const path = require('path');
  const full = path.resolve(BACKUP_DIR, safe);
  const rootPrefix = path.resolve(BACKUP_DIR) + path.sep;
  if (!full.startsWith(rootPrefix)) return '';
  return full;
}

function listBackupFiles() {
  try {
    return fs.readdirSync(BACKUP_DIR)
      // File sementara hasil unggahan restore (lama, sebelum ditaruh di /tmp)
      // bukan backup asli; jangan tampilkan di daftar.
      .filter((name) => backupFileSafeName(name) && !/^upload-/.test(name))
      .map((name) => {
        try {
          const st = fs.statSync(require('path').join(BACKUP_DIR, name));
          if (!st.isFile()) return null;
          return { name, size: st.size, mtime: Math.floor(st.mtimeMs / 1000) };
        } catch (_) {
          return null;
        }
      })
      .filter(Boolean)
      .sort((a, b) => b.mtime - a.mtime)
      .slice(0, 100);
  } catch (_) {
    return [];
  }
}

// Skrip backup/restore bisa berjalan lama (upload Telegram sampai 90 detik,
// restore me-restart layanan). execFileSync akan memblokir event loop Node
// sehingga SELURUH API ikut beku, termasuk /internal/zivpn-auth yang dipakai
// ZIVPN untuk auth tiap koneksi UDP. Karena itu wajib versi async.
function runScriptAsync(cmd, args, timeoutMs) {
  return new Promise((resolve, reject) => {
    execFile(cmd, args, { timeout: timeoutMs, maxBuffer: 1024 * 1024 }, (err, stdout, stderr) => {
      if (err) {
        const detail = String(stderr || err.message || '').replace(/\s+/g, ' ').trim().slice(0, 300);
        return reject(new Error(detail || 'gagal'));
      }
      return resolve(String(stdout || ''));
    });
  });
}

// Restore menerima dua bentuk: JSON kecil {file:"nama.json"} untuk file yang
// sudah ada di server, atau teks mentah isi file backup saat diunggah. Teks
// mentah tidak di-JSON.parse di server supaya hemat RAM di VPS 1GB; validasi
// isinya tetap dikerjakan skrip restore memakai jq.
function restoreBodyParser(req, res, next) {
  if (req.path === '/vps/backup/import') return express.text({ limit: '50mb', type: () => true })(req, res, next);
  const ct = String(req.headers['content-type'] || '').toLowerCase();
  if (ct.includes('application/json')) return express.json({ limit: '16mb' })(req, res, next);
  return express.text({ limit: '50mb', type: () => true })(req, res, next);
}

const BACKUP_WEB_PAGE = `<!doctype html>
<html lang="id"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow">
<title>SC QPROJECT - Backup &amp; Restore</title>
<style>
:root{
  --bg:#f4f1ea;      /* cream */
  --panel:#ffffff;   /* kartu putih */
  --ink:#1b1917;     /* hitam lembut */
  --mut:#77726a;     /* abu */
  --line:#e4dfd4;    /* garis halus */
  --soft:#efeae0;    /* isian tipis */
  --ok:#3f7d55;
  --danger:#9a3b34;  /* merah bata teredam */
  --shadow:0 1px 2px rgba(27,25,23,.04),0 10px 30px rgba(27,25,23,.06);
}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);
  font:15px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;
  -webkit-font-smoothing:antialiased;padding:30px 16px}
.wrap{max-width:820px;margin:0 auto}
header{margin:0 0 24px}
.brand{font-size:11px;letter-spacing:3px;color:var(--mut);text-transform:uppercase;margin:0 0 6px}
h1{font-family:Georgia,"Times New Roman",serif;font-weight:600;font-size:27px;letter-spacing:.2px;margin:0}
.sub{color:var(--mut);margin:8px 0 0;font-size:13.5px}
.card{background:var(--panel);border:1px solid var(--line);border-radius:14px;
  padding:20px 22px;margin-bottom:16px;box-shadow:var(--shadow)}
.card h2{font-size:11px;margin:0 0 15px;color:var(--mut);text-transform:uppercase;letter-spacing:1.8px;font-weight:700}
input,button{font:inherit;border-radius:10px;border:1px solid var(--line)}
input{background:#fbfaf7;color:var(--ink);padding:11px 13px;width:100%}
input::placeholder{color:#a8a299}
input:focus{outline:none;border-color:#c7bfae;background:#fff}
input[type=file]{padding:9px;background:var(--soft);cursor:pointer}
button{padding:11px 18px;border:1px solid var(--ink);background:var(--ink);color:var(--bg);
  cursor:pointer;font-weight:600;font-size:14px;transition:opacity .15s,transform .04s,background .15s}
button:hover{opacity:.9}
button:active{transform:translateY(1px)}
button.sec{background:#fff;color:var(--ink);border-color:var(--line)}
button.sec:hover{background:var(--soft);opacity:1}
button.danger{background:var(--danger);border-color:var(--danger);color:#fff}
button:disabled{opacity:.45;cursor:not-allowed}
.row{display:flex;gap:10px;flex-wrap:wrap;align-items:center}
.row>*{flex:0 0 auto}
.grow{flex:1 1 240px}
.hint{color:var(--mut);font-size:12.5px}
table{width:100%;border-collapse:collapse;font-size:14px}
th,td{text-align:left;padding:11px 8px;border-bottom:1px solid var(--line)}
th{color:var(--mut);font-weight:700;font-size:10.5px;text-transform:uppercase;letter-spacing:.8px}
tr:last-child td{border-bottom:0}
td.act{white-space:nowrap;text-align:right}
td.act button{padding:6px 12px;font-size:13px;margin-left:6px}
#log{margin-top:2px;padding:13px 15px;border-radius:10px;background:var(--soft);
  border:1px solid var(--line);white-space:pre-wrap;word-break:break-word;min-height:22px;font-size:13px}
.ok{color:var(--ok)}.bad{color:var(--danger)}.mut{color:var(--mut)}
.warn{border-left:3px solid var(--danger);background:#f7ece9;padding:11px 13px;
  border-radius:0 8px 8px 0;color:#6e4b46;font-size:13px}
@media(max-width:560px){
  body{padding:20px 12px}
  h1{font-size:22px}
  .card{padding:18px 16px}
  /* Tabel jadi kartu bertumpuk: kolom sempit di HP diganti label:nilai. */
  table thead{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)}
  table,tbody,tr,td{display:block;width:100%}
  tbody tr{border:1px solid var(--line);border-radius:12px;padding:12px 14px;margin-bottom:12px;background:#fff}
  tbody td{border:0;padding:5px 0;display:flex;justify-content:space-between;align-items:baseline;gap:14px;text-align:right}
  tbody td::before{content:attr(data-label);color:var(--mut);font-size:10.5px;text-transform:uppercase;letter-spacing:.7px;font-weight:700;text-align:left;flex:0 0 auto}
  tbody td.act{display:flex;justify-content:flex-start;gap:8px;padding-top:12px;margin-top:6px;border-top:1px solid var(--line)}
  tbody td.act::before{display:none}
  tbody td.act button{margin:0}
  tbody td.msg{display:block;text-align:center;color:var(--mut);padding:8px 0}
  tbody td.msg::before{display:none}
}
</style></head><body><div class="wrap">
<header>
<p class="brand">SC QPROJECT NEXUS</p>
<h1>Backup &amp; Restore</h1>
<p class="sub">Kelola cadangan akun dan auth ZIVPN. Setiap aksi butuh API token server ini.</p>
</header>

<div class="card">
<h2>API Token</h2>
<div class="row"><input id="tok" type="password" class="grow" placeholder="Masukkan API token" autocomplete="off">
<button onclick="saveTok()">Simpan</button><button class="sec" onclick="clearTok()">Hapus</button></div>
<p class="hint" style="margin:10px 0 0">Token disimpan di sessionStorage browser dan hilang saat tab ditutup.</p>
</div>

<div class="card">
<h2>Buat Backup</h2>
<div class="row"><button id="mk" onclick="mkBackup()">Backup Sekarang</button>
<span class="hint">Menjalankan proses backup yang sama dengan menu CLI.</span></div>
</div>

<div class="card">
<h2>Daftar Backup</h2>
<div class="row" style="margin-bottom:10px"><button class="sec" onclick="loadList()">Muat Ulang</button></div>
<table><thead><tr><th>File</th><th>Ukuran</th><th>Tanggal</th><th>Aksi</th></tr></thead>
<tbody id="tb"><tr><td colspan="4" class="msg">Belum dimuat.</td></tr></tbody></table>
</div>

<div class="card">
<h2>Restore dari File</h2>
<p class="warn">Restore menimpa data akun dan me-restart layanan. Koneksi pengguna aktif akan terputus sesaat.</p>
<div class="row" style="margin-top:10px"><input id="up" type="file" accept=".json,application/json" class="grow">
<button class="danger" onclick="upRestore()">Restore File Ini</button></div>
</div>

<div class="card"><h2>Status</h2><div id="log" class="mut">Siap.</div></div>
</div>
<script>
var TK='scqproject_backup_token';
function tok(){return sessionStorage.getItem(TK)||''}
function saveTok(){var v=document.getElementById('tok').value.trim();if(!v){return say('Token kosong.',1)}sessionStorage.setItem(TK,v);say('Token disimpan.');loadList()}
function clearTok(){sessionStorage.removeItem(TK);document.getElementById('tok').value='';say('Token dihapus.')}
function say(m,bad){var l=document.getElementById('log');l.className=bad?'bad':'ok';l.textContent=m}
function busy(m){var l=document.getElementById('log');l.className='mut';l.textContent=m}
function sz(n){n=Number(n)||0;if(n<1024)return n+' B';if(n<1048576)return (n/1024).toFixed(1)+' KB';return (n/1048576).toFixed(2)+' MB'}
function dt(s){try{return new Date(Number(s)*1000).toLocaleString('id-ID')}catch(e){return '-'}}
function api(path,opt){opt=opt||{};opt.headers=Object.assign({'Authorization':'Bearer '+tok()},opt.headers||{});return fetch(path,opt)}
function unwrap(j){var c=j&&j.meta?Number(j.meta.code):0;if(c!==200)throw new Error((j&&(j.message||(j.meta&&j.meta.message)))||'gagal');return j.data}
function restoreLines(d){var l=d&&d.summary&&d.summary.lines;return (l&&l.length)?'\\n'+l.join('\\n'):''}
function esc(s){return String(s).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
function loadList(){
  if(!tok())return say('Isi API token dulu.',1);
  busy('Memuat daftar backup...');
  api('/vps/backup/list').then(function(r){return r.json()}).then(function(j){
    var d=unwrap(j);
    var rows=(d||[]);var tb=document.getElementById('tb');
    if(!rows.length){tb.innerHTML='<tr><td colspan="4" class="msg">Belum ada file backup.</td></tr>';return say('Tidak ada file backup.')}
    tb.innerHTML=rows.map(function(f){var n=esc(f.name);return '<tr><td data-label="File">'+n+'</td><td data-label="Ukuran">'+sz(f.size)+'</td><td data-label="Tanggal">'+dt(f.mtime)+'</td><td class="act">'+
      '<button class="sec" onclick="dl(\\''+n+'\\')">Unduh</button>'+
      '<button class="danger" onclick="rs(\\''+n+'\\')">Restore</button></td></tr>'}).join('');
    say('Ada '+rows.length+' file backup.')
  }).catch(function(e){say('Gagal memuat: '+e.message,1)})
}
function mkBackup(){
  if(!tok())return say('Isi API token dulu.',1);
  var b=document.getElementById('mk');b.disabled=true;busy('Membuat backup, mohon tunggu...');
  api('/vps/backup/create',{method:'POST'}).then(function(r){return r.json()}).then(function(j){
    var d=unwrap(j);
    var files=(d&&d.files)||[];
    loadList();
    if(files.length&&files[0].name){
      busy('Backup selesai, mengunduh '+files[0].name+'...');
      return dl(files[0].name,1).then(function(okDl){
        say(okDl?('Backup selesai dan file diunduh: '+files[0].name):('Backup selesai: '+files[0].name+' (unduh otomatis gagal, pakai tombol Unduh di daftar)'),okDl?0:1)
      })
    }
    say('Backup selesai.')
  }).catch(function(e){say('Backup gagal: '+e.message,1)}).then(function(){b.disabled=false})
}
function dl(name,quiet){
  if(!tok()){say('Isi API token dulu.',1);return Promise.resolve(false)}
  if(!quiet)busy('Menyiapkan unduhan...');
  return api('/vps/backup/file/'+encodeURIComponent(name)).then(function(r){if(!r.ok)throw new Error('HTTP '+r.status);return r.blob()})
  .then(function(b){var u=URL.createObjectURL(b);var a=document.createElement('a');a.href=u;a.download=name;document.body.appendChild(a);a.click();a.remove();setTimeout(function(){URL.revokeObjectURL(u)},4000);if(!quiet)say('File diunduh.');return true})
  .catch(function(e){say('Unduh gagal: '+e.message,1);return false})
}
function rs(name){
  if(!tok())return say('Isi API token dulu.',1);
  if(!confirm('Restore dari '+name+'?\\n\\nData akun akan ditimpa dan layanan di-restart.'))return;
  busy('Restore berjalan, jangan tutup halaman...');
  api('/vps/backup/restore',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({file:name})})
  .then(function(r){return r.json()}).then(function(j){
    var d=unwrap(j);
    say('Restore selesai dari '+name+'.'+restoreLines(d))
  }).catch(function(e){say('Restore gagal: '+e.message,1)})
}
function upRestore(){
  if(!tok())return say('Isi API token dulu.',1);
  var f=document.getElementById('up').files[0];
  if(!f)return say('Pilih file .json dulu.',1);
  if(!confirm('Restore dari file '+f.name+'?\\n\\nData akun akan ditimpa dan layanan di-restart.'))return;
  busy('Mengunggah dan restore...');
  var fr=new FileReader();
  fr.onload=function(){
    try{JSON.parse(fr.result)}catch(e){return say('File bukan JSON valid.',1)}
    // Dikirim sebagai teks mentah supaya server tidak perlu JSON.parse ulang.
    api('/vps/backup/restore',{method:'POST',headers:{'Content-Type':'text/plain'},body:fr.result})
    .then(function(r){return r.json()}).then(function(j){
      var d=unwrap(j);
      say('Restore selesai dari file unggahan.'+restoreLines(d));loadList()
    }).catch(function(e){say('Restore gagal: '+e.message,1)})
  };
  fr.onerror=function(){say('Gagal membaca file.',1)};
  fr.readAsText(f)
}
(function(){var t=tok();if(t){document.getElementById('tok').value=t;loadList()}})();
</script></body></html>`;

// Halaman UI: publik (tidak memuat data), didaftarkan SEBELUM middleware auth.
app.get('/vps/backup-ui', (_req, res) => {
  if (!BACKUP_WEB_ENABLE) return res.status(404).type('text/plain').send('not found');
  res.set('Cache-Control', 'no-store');
  res.set('X-Frame-Options', 'DENY');
  res.set('Referrer-Policy', 'no-referrer');
  return res.type('text/html; charset=utf-8').send(BACKUP_WEB_PAGE);
});

app.use('/vps', auth);

// --- Endpoint data Backup & Restore (di belakang auth /vps) ---------------
app.get('/vps/backup/list', (_req, res) => {
  if (!BACKUP_WEB_ENABLE) return fail(res, 404, 'web backup nonaktif');
  return ok(res, listBackupFiles());
});

app.post('/vps/backup/create', async (_req, res) => {
  if (!BACKUP_WEB_ENABLE) return fail(res, 404, 'web backup nonaktif');
  try {
    await runScriptAsync('/usr/local/sbin/sc-qproject-auto-backup', ['manual'], 180000);
    return ok(res, { created: true, files: listBackupFiles().slice(0, 5) });
  } catch (e) {
    return fail(res, 500, `backup gagal: ${e.message}`);
  }
});

app.get('/vps/backup/file/:name', (req, res) => {
  if (!BACKUP_WEB_ENABLE) return fail(res, 404, 'web backup nonaktif');
  const full = backupFileFullPath(req.params?.name);
  if (!full || !fs.existsSync(full)) return fail(res, 404, 'file backup tidak ditemukan');
  res.set('Cache-Control', 'no-store');
  return res.download(full);
});

// Authenticated bot migration uses the same engine even when the web UI is off.
app.post('/vps/backup/export', async (_req, res) => {
  const target = require('path').join(require('os').tmpdir(), `scqproject-export-${crypto.randomBytes(12).toString('hex')}.json`);
  try {
    await runScriptAsync('/usr/local/sbin/sc-qproject-auto-backup', ['export', target], 600000);
    const backup = JSON.parse(fs.readFileSync(target, 'utf8'));
    res.set('Cache-Control', 'no-store');
    return ok(res, { backup });
  } catch (_) {
    return fail(res, 500, 'Backup lengkap gagal; periksa konfigurasi/kunci pada VPS sumber.');
  } finally {
    try { fs.unlinkSync(target); } catch (_) {}
  }
});

async function restoreAccountBackup(req, res) {
  if (req.path === '/vps/backup/restore' && !BACKUP_WEB_ENABLE) return fail(res, 404, 'web backup nonaktif');
  const body = req.body;
  let target = '';
  let tempFile = '';
  let summaryFile = '';
  let source = 'upload';
  try {
    if (body && typeof body === 'object' && body.file) {
      source = String(body.file);
      target = backupFileFullPath(body.file);
      if (!target || !fs.existsSync(target)) return fail(res, 404, 'file backup tidak ditemukan');
    } else if ((typeof body === 'string' && body.trim()) || (body && typeof body === 'object' && body.data)) {
      // Native bot backups and web uploads share the exact same restore script.
      // Ditulis apa adanya tanpa JSON.parse supaya tidak boros RAM.
      // Skrip restore yang memvalidasi isinya dengan jq.
      // Ditaruh di /tmp, BUKAN di folder backup, supaya tidak muncul di daftar
      // backup dan dibersihkan sendiri oleh sistem.
      tempFile = require('path').join(require('os').tmpdir(), `scqproject-restore-${Date.now()}-${crypto.randomBytes(4).toString('hex')}.json`);
      fs.writeFileSync(tempFile, typeof body === 'string' ? body : JSON.stringify(body), { mode: 0o600 });
      target = tempFile;
    } else {
      return fail(res, 400, 'kirim JSON {file:"nama.json"} atau isi file backup sebagai teks');
    }
    summaryFile = require('path').join(require('os').tmpdir(), `scqproject-restore-summary-${Date.now()}-${crypto.randomBytes(4).toString('hex')}.json`);
    await runScriptAsync('/usr/local/sbin/sc-qproject-restore-backup', [target, summaryFile], 600000);
    return ok(res, { restored: true, source, summary: readRestoreSummary(summaryFile) });
  } catch (e) {
    return fail(res, 500, `restore gagal: ${e.message}`);
  } finally {
    if (tempFile) {
      try { fs.unlinkSync(tempFile); } catch (_) {}
    }
    if (summaryFile) {
      try { fs.unlinkSync(summaryFile); } catch (_) {}
    }
  }
}

// Ringkasan hasil restore dari skrip (jumlah akun, domain, pubkey SlowDNS).
// Skrip versi lama tidak menulis file ini: hasilnya null, restore tetap sukses.
function readRestoreSummary(file) {
  try {
    const parsed = JSON.parse(fs.readFileSync(file, 'utf8'));
    const lines = Array.isArray(parsed?.lines)
      ? parsed.lines.map((line) => String(line || '').slice(0, 300)).filter(Boolean).slice(0, 20)
      : [];
    return {
      lines,
      identity: parsed?.identity === true,
      slowdns_pubkey: /^[0-9a-f]{64}$/.test(String(parsed?.slowdns_pubkey || '')) ? String(parsed.slowdns_pubkey) : ''
    };
  } catch (_) {
    return null;
  }
}
app.post('/vps/backup/restore', restoreBodyParser, restoreAccountBackup);
app.post('/vps/backup/import', restoreBodyParser, restoreAccountBackup);

app.get('/vps/capacity', (_req, res) => ok(res, readCapacityState()));

app.get('/vps/bandwidth', (_req, res) => {
  execFile('vnstat', ['--json'], { timeout: 5000, maxBuffer: 1024 * 1024 }, (err, stdout) => {
    if (err) return fail(res, 503, 'Statistik vnStat belum tersedia.');
    try {
      const report = JSON.parse(stdout);
      const iface = report.interfaces?.[0];
      const month = new Date();
      const row = (iface?.traffic?.month || iface?.traffic?.months || []).find((entry) =>
        Number(entry.date?.year) === month.getFullYear() && Number(entry.date?.month) === month.getMonth() + 1);
      const total = row ? Number(row.rx) + Number(row.tx) : NaN;
      if (!iface || !Number.isFinite(total) || total < 0) return fail(res, 503, 'vnStat belum memiliki data bulan berjalan.');
      return ok(res, { interface: iface.name || iface.id || '', used_bytes: total * (String(report.jsonversion) === '1' ? 1024 : 1) });
    } catch (_) {
      return fail(res, 503, 'Statistik vnStat tidak dapat dibaca.');
    }
  });
});

app.get('/vps/my-accounts', async (req, res) => {
  try {
    const ownerTelegramId = parseIntId(req.query?.telegram_user_id ?? req.headers?.['x-telegram-user-id']);
    if (!ownerTelegramId) return fail(res, 400, 'telegram_user_id required');
    const includeInactive = String(req.query?.include_inactive || '0').trim() === '1';
    const statusFilter = includeInactive ? '' : "AND UPPER(TRIM(COALESCE(status,'')))='AKTIF'";

    if (req.query?.include_usage === '1') {
      const protocol = String(req.query?.type || '').toLowerCase();
      const meta = tableByQuotaType(protocol);
      const name = String(req.query?.username || '').trim();
      if (!meta || !name) return fail(res, 400, 'type and username required for usage');
      await ensureQuotaRuntimeTables();
      const row = await get(`SELECT ? AS type, a.username, a.date_exp, a.status, a.quota, a.limitip,
        COALESCE((SELECT MAX(q.used_bytes) FROM account_quota_usage q WHERE q.account_type = ? AND LOWER(q.username) = LOWER(a.username)), 0) AS used_bytes
        FROM ${meta.table} a WHERE a.owner_telegram_id = ? AND LOWER(a.username) = LOWER(?) ${statusFilter}`,
      [meta.type, meta.type, ownerTelegramId, name]);
      return ok(res, { telegram_user_id: ownerTelegramId, accounts: row ? [withAccountExpiry(row)] : [], total: row ? 1 : 0 });
    }

    const rows = await all(
      `
      SELECT type, username, date_exp, status, quota, limitip FROM (
        SELECT 'ssh' AS type, username, date_exp, status, quota, limitip FROM account_sshs
        WHERE owner_telegram_id=? ${statusFilter}
        UNION ALL
        SELECT 'vmess' AS type, username, date_exp, status, quota, limitip FROM account_vmesses
        WHERE owner_telegram_id=? ${statusFilter}
        UNION ALL
        SELECT 'vless' AS type, username, date_exp, status, quota, limitip FROM account_vlesses
        WHERE owner_telegram_id=? ${statusFilter}
        UNION ALL
        SELECT 'trojan' AS type, username, date_exp, status, quota, limitip FROM account_trojans
        WHERE owner_telegram_id=? ${statusFilter}
      ) AS owned_accounts
      ORDER BY LOWER(username), type
      `,
      [ownerTelegramId, ownerTelegramId, ownerTelegramId, ownerTelegramId]
    );
    return ok(res, {
      telegram_user_id: ownerTelegramId,
      accounts: (rows || []).map(withAccountExpiry),
      total: Array.isArray(rows) ? rows.length : 0
    });
  } catch (e) {
    return fail(res, 500, e.message);
  }
});

function withAccountExpiry(account) {
  const raw = String(account.date_exp || account.exp || '').trim();
  const expiry = parseDateExpToDate(raw);
  if (expiry && /^\d{4}-\d{2}-\d{2}$/.test(raw)) expiry.setDate(expiry.getDate() + 1);
  return { ...account, expires_at: expiry?.getTime() ?? null };
}

// Port UDP Custom hanya dikirim saat backend UDP Custom aktif. ZIVPN memakai
// port yang sama, jadi saat backend ZIVPN layanan UDP Custom memang mati.
function udpcustomPublicPort() {
  const backend = String(readServiceToggles().ACTIVE_UDP_BACKEND || process.env.ACTIVE_UDP_BACKEND || 'zivpn').trim().toLowerCase();
  if (!['udpcustom', 'udp-custom', 'udphc'].includes(backend)) return '';
  try {
    const listen = String(JSON.parse(fs.readFileSync(UDPCUSTOM_CONFIG, 'utf8'))?.listen || '');
    const match = listen.match(/:(\d{1,5})$/);
    if (match) return match[1];
  } catch (_) {}
  return String(Number(process.env.UDPCUSTOM_LISTEN_PORT) || 5667);
}

// SlowDNS (dnstt) dari sc-qproject-slowdns, dibaca dari file state dan di-cache
// 30 detik. Hanya dikirim saat service dan aturan UDP 53 aktif dan layanan SSH
// ON, jadi respons VPS tanpa SlowDNS tidak berubah sama sekali.
const SLOWDNS_STATE_FILE = '/var/lib/sc-qproject/slowdns.state';
// DNS di aplikasi: q-slows(QTUN) memakai resolver `auto` (DNS perangkat/operator)
// otomatis. Resolver publik 1.1.1.1/8.8.8.8 kini diblok sebagian operator (mis.
// XL OPOK, 24-11-2026) yang hanya menjawab UDP 53 ke DNS mereka sendiri, jadi
// jalur yang jalan adalah DNS operator yang dipilih app otomatis. Nilai ini hanya
// tampil di status/brief admin; blok akun pembeli tidak lagi menampilkan resolver.
const SLOWDNS_PUBLIC_DNS = 'auto (DNS perangkat di q-slows(QTUN))';
let slowdnsCache = { at: 0, info: null, xray: null, hc: null };
// Jalur SSH: NS utama, ROUTE_SSH tidak 0. Jalur Xray (V.QPJ.135): XRAY_NS
// dengan ROUTE_XRAY=1 (helper hanya menulis 1 kalau unit dnstt melayaninya).
function slowdnsState() {
  const now = Date.now();
  if (now - slowdnsCache.at >= 30000) {
    let info = null, xray = null, hc = null;
    try {
      const kv = {};
      for (const line of fs.readFileSync(SLOWDNS_STATE_FILE, 'utf8').split(/\r?\n/)) {
        const m = line.match(/^([A-Z_]+)=(.*)$/);
        if (m) kv[m[1]] = m[2].trim();
      }
      const ns = String(kv.NS || '').toLowerCase();
      const xns = String(kv.XRAY_NS || '').toLowerCase();
      const pubkey = String(kv.PUBKEY || '').toLowerCase();
      const validNs = (d) => /^([a-z0-9-]+\.){2,}[a-z]{2,63}$/.test(d);
      if (kv.ENABLED === '1' && kv.ACTIVE === '1' && kv.RULES === '1' && /^[0-9a-f]{64}$/.test(pubkey)) {
        const dns = SLOWDNS_PUBLIC_DNS;
        if (validNs(ns) && kv.ROUTE_SSH !== '0') info = { ns, pubkey, dns };
        if (kv.ROUTE_XRAY === '1' && validNs(xns) && xns !== ns) xray = { ns: xns, pubkey, dns };
        const hcNs = (kv.HC_NS || '').toLowerCase();
        const hcPubkey = (kv.HC_PUBKEY || '').toLowerCase();
        if (info && kv.ROUTE_SSH === '1' && kv.ROUTE_HC === '1' &&
            hcNs !== ns && hcNs !== xns && validNs(hcNs) && /^[0-9a-f]{64}$/.test(hcPubkey)) {
          hc = { ns: hcNs, pubkey: hcPubkey };
        }
      }
    } catch (_) {}
    slowdnsCache = { at: now, info, xray, hc };
  }
  return slowdnsCache;
}
function serviceToggleOff(key) {
  const value = String(readServiceToggles()[key] ?? '1').trim().toLowerCase();
  return ['0', 'false', 'no', 'off'].includes(value);
}
function slowdnsInfo() {
  const info = slowdnsState().info;
  if (!info) return null;
  return serviceToggleOff('SERVICE_SSH_ENABLE') ? null : info;
}
// SlowDNS Xray untuk satu protokol: null kalau jalurnya mati atau protokol
// itu OFF di menu ON/OFF (gerbang menutup inbound-nya, termasuk lewat SlowDNS).
function slowdnsXrayInfo(protocol) {
  const info = slowdnsState().xray;
  if (!info || !/^(vmess|vless|trojan)$/.test(String(protocol || ''))) return null;
  return serviceToggleOff(`SERVICE_${String(protocol).toUpperCase()}_ENABLE`) ? null : info;
}

// ovpntcp/ovpnudp/sshohp tetap dikirim supaya bot lain yang membacanya tanpa
// nilai cadangan tidak menampilkan "undefined", walau SC tidak memasang
// OpenVPN maupun OHP. Menu dan BotVPN tidak menampilkannya.
function sshPayload(username, password, expDate, limitip, location = null, quota = 0) {
  const udpgwPorts = SSHWS_UDPGW_PORTS.length > 0 ? SSHWS_UDPGW_PORTS : ['7300', '7200'];
  const udpcustomPort = udpcustomPublicPort();
  const slowdns = slowdnsInfo();
  const slowdnsHc = slowdns && slowdnsState().hc;
  return {
    hostname: DOMAIN,
    username,
    password,
    exp: expDate,
    time: nowTime(),
    city: sanitizeInfoText(location?.city || '-'),
    isp: sanitizeInfoText(location?.isp || '-'),
    port: publicPorts({
      ovpntcp: '1194', ovpnudp: '2200', sshohp: '8181', udpgw: udpgwPorts.join(','),
      ...(udpcustomPort ? { udpcustom: udpcustomPort } : {}),
      ...(slowdns ? { slowdns: '53' } : {}),
      ...(slowdnsHc ? { slowdns_hc: '53' } : {})
    }),
    ws_path: '/ssh-ws',
    ws_alt_path: '/ws',
    udpgw: {
      mode: 'badvpn',
      ports: udpgwPorts,
      notes: 'Untuk VC/telp/game di SSH/SSHWS, set badvpn/udpgw ke salah satu port ini.'
    },
    ...(slowdns ? { slowdns: { ns: slowdns.ns, pubkey: slowdns.pubkey, dns: slowdns.dns } } : {}),
    ...(slowdnsHc ? { slowdns_hc: slowdnsHc } : {}),
    limitip: String(limitip || 0),
    quota: String(quota || 0)
  };
}

async function ensureUsernameNotExists(table, username) {
  const row = await get(`SELECT 1 AS ok FROM ${table} WHERE LOWER(username)=LOWER(?)`, [username]);
  if (row) {
    const e = new Error(`username ${username} already exists`);
    e.statusCode = 409;
    throw e;
  }
}

async function generateTrialUsername(table, prefix = 'trial') {
  const cleanPrefix = String(prefix || 'trial').toLowerCase().replace(/[^a-z0-9]/g, '') || 'trial';
  for (let i = 0; i < 50; i += 1) {
    const candidate = `${cleanPrefix}${String(Math.floor(Math.random() * 10000)).padStart(4, '0')}`;
    const row = await get(`SELECT 1 AS ok FROM ${table} WHERE LOWER(username)=LOWER(?)`, [candidate]);
    if (!row) return candidate;
  }
  return `${cleanPrefix}${Date.now().toString().slice(-6)}`;
}

function quotaToBytesApi(quotaGb) {
  const n = Number(quotaGb || 0);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return Math.floor(n * QUOTA_BYTES_PER_GB);
}

function hasRenewQuotaInput(value) {
  return value !== undefined && value !== null && String(value).trim() !== '';
}

function firstNonEmptyInput(...values) {
  for (const value of values) {
    if (hasRenewQuotaInput(value)) return value;
  }
  return undefined;
}

function quotaInputFromBody(body = {}) {
  return firstNonEmptyInput(body?.kuota, body?.quota, body?.quota_gb, body?.quotaGb);
}

function quotaLimitGb(value) {
  const n = Number(value || 0);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return Math.floor(n);
}

function quotaLimitGbFromBody(body = {}, fallback = 0) {
  const raw = quotaInputFromBody(body);
  if (!hasRenewQuotaInput(raw)) return quotaLimitGb(fallback);
  return quotaLimitGb(raw);
}

function resolveRenewQuota(currentQuota, requestedQuotaRaw) {
  const current = quotaLimitGb(currentQuota);
  if (!hasRenewQuotaInput(requestedQuotaRaw)) return current;
  const requested = Number(requestedQuotaRaw);
  if (!Number.isFinite(requested)) return current;
  if (requested <= 0) return 0;
  const requestedLimit = Math.floor(requested);
  if (current <= 0) return requestedLimit;
  return current + requestedLimit;
}

function resolveRenewQuotaAdded(requestedQuotaRaw) {
  if (!hasRenewQuotaInput(requestedQuotaRaw)) return 0;
  const requested = Number(requestedQuotaRaw);
  if (!Number.isFinite(requested) || requested <= 0) return 0;
  return Math.floor(requested);
}

async function ensureQuotaRuntimeTables() {
  await run(`CREATE TABLE IF NOT EXISTS account_quota_usage (
    account_type TEXT NOT NULL,
    username TEXT NOT NULL,
    used_bytes INTEGER DEFAULT 0,
    last_counter_bytes INTEGER DEFAULT 0,
    updated_at INTEGER DEFAULT (strftime('%s','now')),
    PRIMARY KEY (account_type, username)
  )`).catch(() => {});
  await run(`CREATE TABLE IF NOT EXISTS account_quota_locks (
    account_type TEXT NOT NULL,
    username TEXT NOT NULL,
    quota_bytes INTEGER DEFAULT 0,
    used_bytes INTEGER DEFAULT 0,
    locked_at INTEGER DEFAULT (strftime('%s','now')),
    PRIMARY KEY (account_type, username)
  )`).catch(() => {});
}

async function getQuotaRuntimeUsage(type, username) {
  await ensureQuotaRuntimeTables();
  const row = await get(
    "SELECT used_bytes FROM account_quota_usage WHERE account_type=? AND LOWER(username)=LOWER(?)",
    [type, username]
  ).catch(() => null);
  return Number(row?.used_bytes || 0);
}

async function canUnlockQuotaAccount(type, username, quotaGb) {
  await ensureQuotaRuntimeTables();
  const lock = await get("SELECT used_bytes FROM account_quota_locks WHERE account_type=? AND LOWER(username)=LOWER(?)", [type, username]).catch(() => null);
  if (!lock) return { ok: true, usedBytes: await getQuotaRuntimeUsage(type, username), quotaBytes: quotaToBytesApi(quotaGb) };
  const usedBytes = Math.max(Number(lock?.used_bytes || 0), await getQuotaRuntimeUsage(type, username));
  const quotaBytes = quotaToBytesApi(quotaGb);
  return { ok: quotaBytes === 0 || quotaBytes > usedBytes, usedBytes, quotaBytes };
}

async function clearQuotaLock(type, username) {
  await ensureQuotaRuntimeTables();
  await run("DELETE FROM account_quota_locks WHERE account_type=? AND LOWER(username)=LOWER(?)", [type, username]).catch(() => {});
}

function randomAlnum(length = 8) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  let out = '';
  for (let i = 0; i < length; i += 1) {
    out += alphabet[crypto.randomInt(0, alphabet.length)];
  }
  return out;
}

const RESERVED_SSH_USERNAMES = new Set([
  'root', 'daemon', 'bin', 'sys', 'sync', 'games', 'man', 'lp', 'mail', 'news', 'uucp',
  'proxy', 'www-data', 'backup', 'list', 'irc', 'gnats', 'nobody', 'systemd-network',
  'systemd-resolve', 'messagebus', 'systemd-timesync', 'sshd', 'postgres', 'mysql', 'redis'
]);

function validateSshUsername(usernameRaw) {
  const username = String(usernameRaw || '').trim().toLowerCase();
  if (!/^[a-z][a-z0-9_-]{0,31}$/.test(username)) {
    throw new Error('username SSH harus diawali huruf, hanya a-z/0-9/_/-, maksimal 32 karakter');
  }
  if (RESERVED_SSH_USERNAMES.has(username)) throw new Error('username sistem tidak boleh dipakai');
  return username;
}

// Layanan yang dimatikan lewat menu ON/OFF LAYANAN (sc-qproject-service-gate).
// Trafiknya sudah ditolak di iptables; di sini akun baru ikut ditolak supaya
// pembeli tidak membayar layanan yang mati. Dibaca ulang dari .env (cache per
// mtime/ukuran), jadi mengubah status tidak perlu restart API. Backend UDP
// aktif ikut dibaca dari sini karena menu menggantinya tanpa restart API.
const SERVICE_TOGGLE_ENV_PATH = `${__dirname}/.env`;
let serviceToggleCache = { stamp: '', values: {} };
function readServiceToggles() {
  try {
    const stat = fs.statSync(SERVICE_TOGGLE_ENV_PATH);
    const stamp = `${stat.mtimeMs}:${stat.size}`;
    if (stamp !== serviceToggleCache.stamp) {
      const values = {};
      for (const line of fs.readFileSync(SERVICE_TOGGLE_ENV_PATH, 'utf8').split('\n')) {
        const match = line.match(/^(SERVICE_[A-Z]+_ENABLE|ACTIVE_UDP_BACKEND)=(.*)$/);
        if (match) values[match[1]] = match[2].replace(/["'\r]/g, '').trim();
      }
      serviceToggleCache = { stamp, values };
    }
  } catch (_) {}
  return serviceToggleCache.values;
}
function serviceToggleEnabled(service) {
  const raw = readServiceToggles()[`SERVICE_${String(service).toUpperCase()}_ENABLE`];
  if (raw === undefined || raw === '') return true;
  return !/^(0|false|no|off)$/i.test(raw);
}
// Akun SSH juga dipakai login ZIVPN/UDP Custom, jadi baru ditolak kalau SSH
// dan UDP sama-sama dimatikan.
function assertServiceOpenForNewAccount(protocol) {
  const open = protocol === 'ssh'
    ? serviceToggleEnabled('ssh') || serviceToggleEnabled('udp')
    : serviceToggleEnabled(protocol);
  if (open) return;
  const label = protocol === 'ssh' ? 'SSH/UDP' : String(protocol).toUpperCase();
  const err = new Error(`Layanan ${label} sedang dinonaktifkan admin VPS. Akun baru tidak bisa dibuat.`);
  err.statusCode = 503;
  throw err;
}

async function createOrUpdateSshFromBody(req, body, forcedDays = null) {
  assertServiceOpenForNewAccount('ssh');
  const isTrial = forcedDays !== null;
  let username = String(body?.username || '').trim().toLowerCase();
  if (!username && isTrial) {
    username = await generateTrialUsername('account_sshs', 'trial');
  }
  const owner = getOwnerInfo(req, body || {});
  username = validateSshUsername(username);
  const requestedPassword = String(body?.password || '').trim();
  const password = validateSshPassword(requestedPassword || randomAlnum(8));
  const expDays = forcedDays === null ? Number(body?.expired || 30) : Number(forcedDays || 1);
  const quota = quotaLimitGbFromBody(body, 0);
  const limitip = Number(body?.limitip || 0);
  await ensureUsernameNotExists('account_sshs', username);
  if (safeExec('id', ['-u', username])) throw new Error('username sudah dipakai oleh Linux system');
  const expDate = isTrial ? dateExpPlusMinutes(60) : dateExpPlusDays(expDays);
  const linuxExpDate = ymdFromDateExp(expDate);
  ensureLinuxUser(username, password, linuxExpDate);
  await run(
    "INSERT INTO account_sshs(username,password,date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id) VALUES(?,?,?,?,?,?,?,?)",
    [username, password, expDate, 'AKTIF', quota, limitip, owner.ownerTelegramId, owner.ownerTelegramChatId]
  );
  if (isTrial) await markTrialAccount('ssh', username);
  syncZivpnUser(username, true);
  syncUdpcustomUser(password, true);
  const location = await getVpsLocationInfo();
  const payload = sshPayload(username, password, expDate, limitip, location, quota);
  await notifyAccountEvent(isTrial ? 'trial' : 'create', 'ssh/zivpn', payload, owner);
  return withAccountExpiry(payload);
}

function validateSshPassword(password) {
  const pass = String(password || '').trim();
  if (!pass) throw new Error('password required');
  if (/[\s:]/.test(pass)) throw new Error('password tidak boleh mengandung spasi, enter, atau titik dua');
  if (pass.length > 128) throw new Error('password terlalu panjang');
  return pass;
}

async function changeSshPassword(usernameRaw, passwordRaw) {
  const username = validateSshUsername(usernameRaw);
  const password = validateSshPassword(passwordRaw);
  const row = await get(
    "SELECT username, password, date_exp, quota, limitip FROM account_sshs WHERE LOWER(username)=LOWER(?) LIMIT 1",
    [username]
  ).catch(() => null);
  if (!row) {
    const err = new Error(`account ${username} not found on server`);
    err.statusCode = 404;
    throw err;
  }

  const realUsername = String(row?.username || username).trim();
  const oldPassword = String(row?.password || '').trim();
  const linuxExpDate = ymdFromDateExp(row?.date_exp);
  ensureLinuxUser(realUsername, password, linuxExpDate);
  await run("UPDATE account_sshs SET password=? WHERE LOWER(username)=LOWER(?)", [password, realUsername]);
  syncZivpnUser(realUsername, true);
  if (oldPassword && oldPassword !== password) syncUdpcustomUser(oldPassword, false);
  syncUdpcustomUser(password, true);
  return {
    username: realUsername,
    password,
    exp: row?.date_exp || '',
    quota: String(row?.quota ?? 0),
    limitip: String(row?.limitip ?? 0),
    time: nowTime()
  };
}

async function changeAllSshPasswords(passwordRaw) {
  const password = validateSshPassword(passwordRaw);
  const rows = await all(
    "SELECT username, password AS old_password, date_exp FROM account_sshs ORDER BY LOWER(username)"
  ).catch(() => []);
  let changed = 0;
  for (const row of rows) {
    const username = String(row?.username || '').trim();
    if (!username) continue;
    const oldPassword = String(row?.old_password || '').trim();
    const linuxExpDate = ymdFromDateExp(row?.date_exp);
    ensureLinuxUser(username, password, linuxExpDate);
    await run("UPDATE account_sshs SET password=? WHERE LOWER(username)=LOWER(?)", [password, username]);
    syncZivpnUser(username, true);
    if (oldPassword && oldPassword !== password) syncUdpcustomUser(oldPassword, false);
    syncUdpcustomUser(password, true);
    changed += 1;
  }
  return { password, changed, total: rows.length, time: nowTime() };
}

app.post('/vps/sshvpn', async (req, res) => {
  try {
    return ok(res, await createOrUpdateSshFromBody(req, req.body, null));
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});

app.post('/vps/trialsshvpn', async (req, res) => {
  try {
    return ok(res, await createOrUpdateSshFromBody(req, req.body, 1));
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});

app.patch('/vps/passwordsshvpn/:username', async (req, res) => {
  try {
    return ok(res, await changeSshPassword(req.params.username, req.body?.password));
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});
app.post('/vps/passwordsshvpn/:username', async (req, res) => {
  try {
    return ok(res, await changeSshPassword(req.params.username, req.body?.password));
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});

app.patch('/vps/passwordsshvpn-all', async (req, res) => {
  try {
    return ok(res, await changeAllSshPasswords(req.body?.password));
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});
app.post('/vps/passwordsshvpn-all', async (req, res) => {
  try {
    return ok(res, await changeAllSshPasswords(req.body?.password));
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});

app.delete('/vps/delete-expired-all', async (_req, res) => {
  try {
    return ok(res, await deleteAllExpiredAccounts());
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});

// Bot Panel supplies the expected owner for account mutations made by a
// customer. Existing admin tools continue to use the authenticated API alone.
app.all(/^\/vps\/(delete|lock|unlock|renew)(sshvpn|vmess|vless|trojan)\/([^/]+)(?:\/[^/]+)?$/, async (req, res, next) => {
  const requestedOwner = req.headers['x-sc-account-owner'];
  if (requestedOwner === undefined) return next();
  const id = parseIntId(requestedOwner);
  if (!id) return fail(res, 400, 'Pemilik akun tidak valid.');
  const meta = tableByQuotaType(req.params[1]);
  try {
    const row = await get(`SELECT owner_telegram_id FROM ${meta.table} WHERE LOWER(username)=LOWER(?)`, [req.params[2]]);
    if (!row || Number(row.owner_telegram_id) !== Number(id)) return fail(res, 404, 'Akun tidak ditemukan untuk pemilik ini.');
    return next();
  } catch (err) {
    return fail(res, 500, err.message);
  }
});

app.delete('/vps/deletesshvpn/:username', async (req, res) => {
  let username;
  try {
    username = validateSshUsername(req.params.username);
  } catch (err) {
    return fail(res, 400, err.message);
  }
  try {
    const row = await get(
      "SELECT username,password,date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id FROM account_sshs WHERE LOWER(username)=LOWER(?)",
      [username]
    );
    if (safeExec('id', ['-u', username])) {
      safeExec('pkill', ['-KILL', '-u', username]);
      deleteLinuxUser(username);
      if (safeExec('id', ['-u', username])) return fail(res, 500, 'Akun SSH masih terdaftar di sistem.');
    }
    await run("DELETE FROM account_sshs WHERE LOWER(username)=LOWER(?)", [username]);
    await cleanupPurgedAccountState('ssh', username);
    syncZivpnUser(username, false);
    syncUdpcustomUser(String(row?.password || ''), false);
    syncUdpcustomUser(username, false);
    if (row) {
      const location = await getVpsLocationInfo().catch(() => ({ city: '-', isp: '-' }));
      await notifyAccountEvent('delete', 'ssh/zivpn', {
        hostname: DOMAIN,
        username: row.username || username,
        password: row.password || '-',
        exp: row.date_exp || '-',
        date_exp: row.date_exp || '-',
        status: row.status || 'DELETED',
        quota: row.quota ?? 0,
        limitip: row.limitip ?? 0,
        city: location.city,
        isp: location.isp,
        port: publicPorts({ ovpntcp: '1194', ovpnudp: '2200', sshohp: '8181', udpgw: (SSHWS_UDPGW_PORTS.length > 0 ? SSHWS_UDPGW_PORTS : ['7300', '7200']).join(',') }),
        ws_path: '/ssh-ws',
        udpgw: { ports: SSHWS_UDPGW_PORTS.length > 0 ? SSHWS_UDPGW_PORTS : ['7300', '7200'] }
      }, {
        ownerTelegramId: row.owner_telegram_id,
        ownerTelegramChatId: row.owner_telegram_chat_id
      });
    }
    return ok(res, { username: row?.username || username });
  } catch (e) {
    return fail(res, 500, e.message);
  }
});

async function renewSsh(req, res) {
  try {
    const username = validateSshUsername(req.params.username);
    const exp = Number(req.params.exp || 30);
    const body = req.body || {};
    // SlowDNS (NS/pubkey/dns) ikut di respons renew/recover supaya web/bot bisa
    // menampilkannya lagi, sama seperti saat create. null kalau SlowDNS mati.
    const slowdns = slowdnsInfo();
    const row = await get("SELECT password,limitip,quota,date_exp FROM account_sshs WHERE LOWER(username)=LOWER(?)", [username]).catch(() => null);
    const owner = getOwnerInfo(req, body);
    const bodyPassRaw = String(body?.password || '').trim();
    const bodyPass = bodyPassRaw ? validateSshPassword(bodyPassRaw) : '';
    const bodyQuotaRaw = quotaInputFromBody(body);
    const bodyQuota = Number(bodyQuotaRaw);
    const bodyLimitIp = Number(body?.limitip);
    const fromExp = String(row?.date_exp || '-');
    const baseExp = String(row?.date_exp || '');
    const expDate = dateExpPlusDays(exp, baseExp);
    const linuxExpDate = ymdFromDateExp(expDate);
    if (!row) {
      const recoverMissing = body?.recover_missing === true || String(body?.recover_missing || '').trim() === '1';
      if (!recoverMissing || !bodyPass) {
        return fail(res, 404, `account ${username} not found on server`);
      }
      const pass = bodyPass || username;
      const nextQuota = Number.isFinite(bodyQuota) ? bodyQuota : 0;
      const nextLimitIp = Number.isFinite(bodyLimitIp) ? bodyLimitIp : 0;
      if (safeExec('id', ['-u', username])) return fail(res, 409, 'username sudah dipakai oleh Linux system');
      ensureLinuxUser(username, validateSshPassword(pass), linuxExpDate);
      await run(
        "INSERT INTO account_sshs(username,password,date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id) VALUES(?,?,?,?,?,?,?,?)",
        [username, pass, expDate, 'AKTIF', nextQuota, nextLimitIp, owner.ownerTelegramId, owner.ownerTelegramChatId]
      );
      syncZivpnUser(username, true);
      syncUdpcustomUser(pass, true);
      const recoverPayload = {
        username,
        from: '-',
        to: expDate,
        exp: expDate,
        quota: String(nextQuota),
        limitip: String(nextLimitIp),
        created: true,
        recovered: true,
        status: 'AKTIF',
        time: nowTime(),
        ...(slowdns ? { slowdns, port: { slowdns: '53' } } : {})
      };
      await notifyAccountEvent('recover', 'ssh/zivpn', { ...recoverPayload, added_days: exp }, owner);
      return ok(res, withAccountExpiry(recoverPayload));
    }

    const oldPass = String(row?.password || '').trim();
    const pass = validateSshPassword(bodyPass || oldPass || username);
    const currentQuota = Number(row?.quota || 0);
    const nextQuota = resolveRenewQuota(currentQuota, bodyQuotaRaw);
    const quotaAdded = resolveRenewQuotaAdded(bodyQuotaRaw);
    const currentLimitIp = Number(row?.limitip || 0);
    const nextLimitIp = Number.isFinite(bodyLimitIp) ? bodyLimitIp : currentLimitIp;
    const quotaUnlock = await canUnlockQuotaAccount('ssh', username, nextQuota);
    const nextStatus = quotaUnlock.ok ? 'AKTIF' : 'LOCK_QUOTA';
    ensureLinuxUser(username, pass, linuxExpDate);
    await run(
      "UPDATE account_sshs SET password=?, date_exp=?, quota=?, limitip=?, status=? WHERE LOWER(username)=LOWER(?)",
      [pass, expDate, nextQuota, nextLimitIp, nextStatus, username]
    );
    if (quotaUnlock.ok) {
      await clearQuotaLock('ssh', username);
      await releaseTempLockNow('ssh', username).catch(() => {});
      syncZivpnUser(username, true);
    } else {
      lockLinuxUser(username);
    }
    if (oldPass && oldPass !== pass) syncUdpcustomUser(oldPass, false);
    if (quotaUnlock.ok) syncUdpcustomUser(pass, true);
    const renewPayload = {
      username,
      from: fromExp,
      to: expDate,
      exp: expDate,
      quota: String(nextQuota),
      quota_before: String(currentQuota),
      quota_added: String(quotaAdded),
      quota_used_bytes: String(quotaUnlock.usedBytes || 0),
      quota_unlocked: quotaUnlock.ok,
      status: nextStatus,
      limitip: String(nextLimitIp),
      created: false,
      time: nowTime(),
      ...(slowdns ? { slowdns, port: { slowdns: '53' } } : {})
    };
    await notifyAccountEvent('renew', 'ssh/zivpn', { ...renewPayload, added_days: exp }, owner);
    return ok(res, withAccountExpiry(renewPayload));
  } catch (e) {
    return fail(res, 500, e.message);
  }
}
app.post('/vps/renewsshvpn/:username/:exp', renewSsh);
app.patch('/vps/renewsshvpn/:username/:exp', renewSsh);

app.patch('/vps/locksshvpn/:username', async (req, res) => {
  const username = String(req.params.username || '').trim();
  lockLinuxUser(username);
  await run("UPDATE account_sshs SET status='LOCK' WHERE LOWER(username)=LOWER(?)", [username]).catch(() => {});
  return ok(res, { username });
});

async function syncAfterManualSshUnlock(username) {
  const u = String(username || '').trim();
  if (!u) return;
  await releaseTempLockNow('ssh', u).catch(() => {});
  safeExec('systemctl', ['start', 'sc-qproject-iplimit.service']);
  safeExec('systemctl', ['restart', 'sc-qproject-iplimit.timer']);
}

app.patch('/vps/unlocksshvpn/:username', async (req, res) => {
  const username = String(req.params.username || '').trim();
  const row = await get("SELECT quota, date_exp FROM account_sshs WHERE LOWER(username)=LOWER(?)", [username]).catch(() => null);
  if (row && isExpiredDateValue(row?.date_exp)) {
    const exp = String(row?.date_exp || '').trim();
    const marked = await run(
      "UPDATE account_sshs SET status='EXPIRED' WHERE LOWER(username)=LOWER(?) AND date_exp=?",
      [username, exp]
    ).catch(() => null);
    if (Number(marked?.changes || 0) > 0) {
      disableSshSystemAccess(username, '');
      await cleanupDeletedAccountState('ssh', username);
    }
    return fail(res, 409, 'akun sudah expired, renew dulu sebelum unlock');
  }
  const quotaUnlock = await canUnlockQuotaAccount('ssh', username, Number(row?.quota || 0));
  if (!quotaUnlock.ok) {
    return fail(res, 409, `quota habis: terpakai ${Math.ceil(quotaUnlock.usedBytes / QUOTA_BYTES_PER_GB)} GB, tambah quota dulu`);
  }
  await clearQuotaLock('ssh', username);
  unlockLinuxUser(username);
  await run("UPDATE account_sshs SET status='AKTIF' WHERE LOWER(username)=LOWER(?)", [username]).catch(() => {});
  await syncAfterManualSshUnlock(username);
  return ok(res, { username });
});
app.patch('/vps/unlocksshvpn/:username/pw', async (req, res) => {
  const username = String(req.params.username || '').trim();
  const row = await get("SELECT quota FROM account_sshs WHERE LOWER(username)=LOWER(?)", [username]).catch(() => null);
  const quotaUnlock = await canUnlockQuotaAccount('ssh', username, Number(row?.quota || 0));
  if (!quotaUnlock.ok) {
    return fail(res, 409, `quota habis: terpakai ${Math.ceil(quotaUnlock.usedBytes / QUOTA_BYTES_PER_GB)} GB, tambah quota dulu`);
  }
  await clearQuotaLock('ssh', username);
  unlockLinuxUser(username);
  await run("UPDATE account_sshs SET status='AKTIF' WHERE LOWER(username)=LOWER(?)", [username]).catch(() => {});
  await syncAfterManualSshUnlock(username);
  return ok(res, { username });
});

function xrayAccountPayload(protocol, finalUsername, secret, expDate, limitip, location, quota, options = {}) {
  const xrayHost = XRAY_LINK_HOST;
  // SlowDNS Xray: hanya dikirim saat jalurnya aktif untuk protokol ini, jadi
  // respons VPS tanpa SlowDNS Xray tidak berubah sama sekali.
  const slowdns = slowdnsXrayInfo(protocol);
  const slowdnsPort = slowdns ? { slowdns: '53' } : {};
  const slowdnsData = slowdns ? { slowdns } : {};
  let data = null;
  if (protocol === 'vmess') {
    const uuid = secret;
    const bugCfg = vmessBugProfile(uuid, {
      sni: options.bug_sni,
      address: options.bug_address,
      host: options.bug_host
    });
    const bugVmess = bugCfg ? (() => {
      const outbound = bugCfg?.outbounds?.[0] || {};
      const vnext = outbound?.settings?.vnext?.[0] || {};
      const user = (vnext?.users && vnext.users[0]) || {};
      const allowInsecure =
        outbound?.streamSettings?.tlsSettings?.allowInsecure === true ? '1' : '0';
      const payload = {
        v: '2',
        ps: finalUsername,
        add: String(vnext.address || ''),
        port: String(vnext.port || 443),
        id: String(user.id || ''),
        aid: '0',
        net: 'ws',
        type: 'none',
        host: String(outbound?.streamSettings?.wsSettings?.headers?.Host || ''),
        path: String(outbound?.streamSettings?.wsSettings?.path || XRAY_PATH_VMESS),
        tls: 'tls',
        sni: String(outbound?.streamSettings?.tlsSettings?.serverName || ''),
        allowInsecure,
        alpn: 'http/1.1'
      };
      return `vmess://${Buffer.from(JSON.stringify(payload)).toString('base64')}`;
    })() : null;
    data = {
      hostname: xrayHost, username: finalUsername, uuid, expired: expDate, exp: expDate, time: nowTime(),
      wildcard_hosts: XRAY_ALIAS_HOSTS,
      front_hosts: XRAY_FRONT_HOSTS,
      city: location.city, isp: location.isp,
      port: publicPorts({ any: '443', grpc: '443', ...slowdnsPort }),
      path: { ws: XRAY_PATH_VMESS, stn: XRAY_PATH_VMESS, multi: '/yourbug', upgrade: XRAY_UPGRADE_PATH.vmess, aliases: XRAY_PATHS_VMESS, any: xrayMultipathActive() },
      serviceName: 'vmess-grpc',
      limitip: String(limitip),
      iplimit: String(limitip),
      quota: String(quota || 0),
      link: addFrontBugLink('vmess', {
        tls: vmessLink(xrayHost, uuid, true, finalUsername),
        none: vmessLink(xrayHost, uuid, false, finalUsername),
        grpc: vmessGrpcLink(xrayHost, uuid, finalUsername),
        uptls: vmessUpgradeLink(xrayHost, uuid, true, finalUsername),
        upntls: vmessUpgradeLink(xrayHost, uuid, false, finalUsername),
        onering: vmessOneringLink(xrayHost, uuid, finalUsername),
        ...(slowdns ? { slowdns: vmessSlowdnsLink(xrayHost, uuid, slowdns, finalUsername) } : {})
      }, uuid, finalUsername),
      bug_profile: bugCfg ? { config: bugCfg, vmess: bugVmess } : null,
      ...slowdnsData
    };
  } else if (protocol === 'vless') {
    const uuid = secret;
    data = {
      hostname: xrayHost, username: finalUsername, uuid, expired: expDate, exp: expDate, time: nowTime(),
      wildcard_hosts: XRAY_ALIAS_HOSTS,
      front_hosts: XRAY_FRONT_HOSTS,
      city: location.city, isp: location.isp,
      port: publicPorts({ any: '443', grpc: '443', ...slowdnsPort }),
      path: {
        ws: XRAY_PATH_VLESS, stn: XRAY_PATH_VLESS, multi: '/yourbug/vless', upgrade: XRAY_UPGRADE_PATH.vless, aliases: XRAY_PATHS_VLESS, any: xrayMultipathActive(),
        ...(XRAY_XHTTP_ENABLED ? { xhttp: XRAY_XHTTP_PATH_VLESS } : {})
      },
      serviceName: 'vless-grpc',
      limitip: String(limitip),
      iplimit: String(limitip),
      quota: String(quota || 0),
      link: addFrontBugLink('vless', {
        tls: vlessLink(xrayHost, uuid, true, finalUsername),
        none: vlessLink(xrayHost, uuid, false, finalUsername),
        grpc: vlessGrpcLink(xrayHost, uuid, finalUsername),
        uptls: vlessUpgradeLink(xrayHost, uuid, true, finalUsername),
        upntls: vlessUpgradeLink(xrayHost, uuid, false, finalUsername),
        ...(XRAY_XHTTP_ENABLED ? {
          xhttptls: vlessXhttpLink(xrayHost, uuid, true, finalUsername),
          xhttpntls: vlessXhttpLink(xrayHost, uuid, false, finalUsername)
        } : {}),
        onering: vlessOneringLink(xrayHost, uuid, finalUsername),
        ...(slowdns ? { slowdns: vlessSlowdnsLink(xrayHost, uuid, slowdns, finalUsername) } : {})
      }, uuid, finalUsername),
      ...slowdnsData
    };
  } else if (protocol === 'trojan') {
    const pass = secret;
    data = {
      hostname: xrayHost, username: finalUsername, password: pass, uuid: pass, expired: expDate, exp: expDate, time: nowTime(),
      wildcard_hosts: XRAY_ALIAS_HOSTS,
      front_hosts: XRAY_FRONT_HOSTS,
      city: location.city, isp: location.isp,
      port: publicPorts({ any: '443', grpc: '443', ...slowdnsPort }),
      path: { ws: XRAY_PATH_TROJAN, stn: XRAY_PATH_TROJAN, multi: '/yourbug/trojan', upgrade: XRAY_UPGRADE_PATH.trojan, aliases: XRAY_PATHS_TROJAN, any: xrayMultipathActive() },
      serviceName: 'trojan-grpc',
      limitip: String(limitip),
      iplimit: String(limitip),
      quota: String(quota || 0),
      link: addFrontBugLink('trojan', {
        tls: trojanLink(xrayHost, pass, true, finalUsername),
        none: trojanLink(xrayHost, pass, false, finalUsername),
        grpc: trojanGrpcLink(xrayHost, pass, finalUsername),
        uptls: trojanUpgradeLink(xrayHost, pass, true, finalUsername),
        upntls: trojanUpgradeLink(xrayHost, pass, false, finalUsername),
        onering: trojanOneringLink(xrayHost, pass, finalUsername),
        ...(slowdns ? { slowdns: trojanSlowdnsLink(xrayHost, pass, slowdns, finalUsername) } : {})
      }, pass, finalUsername),
      ...slowdnsData
    };
  }
  return data;
}

function sshAccountConnection(account) {
  const { hostname, username, password, port, slowdns } = account;
  const credentials = `${username}:${password}`;
  const slowdnsLink = sshSlowdnsImportLink(account, slowdns);
  return {
    format: password ? {
      ssh_ws: `${hostname}:${port.none}@${credentials}`,
      ssh_ssl: `${hostname}:${port.tls}@${credentials}`,
      ...(port.udpcustom ? { udp_custom: `${hostname}:1-65535@${credentials}` } : {})
    } : {},
    payload: {
      ws: 'GET wss://[host_port]/ HTTP/1.1[crlf]Host: [host_port][crlf]Upgrade: Websocket[crlf]Connection: Keep-Alive[crlf][crlf]',
      enhanced_split: 'PATCH /ssh-ws HTTP/1.1[crlf]Host: [host][crlf]Host: www.google.com[crlf]Upgrade: websocket[crlf]Connection: Upgrade[crlf]User-Agent: [ua][crlf][crlf][split]HTTP/1.1 200 OK[crlf][crlf]'
    },
    ...(slowdnsLink ? { link: { slowdns: slowdnsLink } } : {})
  };
}

function xrayAccountConnection(account) {
  const { hostname, path, serviceName } = account;
  return {
    payload: {
      ws: { host: hostname, path: path.ws },
      httpupgrade: { host: hostname, path: path.upgrade },
      grpc: { serviceName },
      ...(path.xhttp ? { xhttp: { host: hostname, path: path.xhttp } } : {})
    }
  };
}

app.get('/vps/account-detail/:type/:username', async (req, res) => {
  res.set('Cache-Control', 'private, no-store');
  const type = String(req.params.type || '').toLowerCase();
  const meta = tableByQuotaType(type === 'udpcustom' ? 'ssh' : type);
  const username = String(req.params.username || '').trim();
  if (!meta || !username || /[\x00-\x1f\x7f]/.test(username)) return fail(res, 400, 'type atau username tidak valid');

  const ownerIds = [req.query.telegram_user_id, req.headers['x-telegram-user-id']]
    .filter((value) => value !== undefined)
    .map((value) => typeof value === 'string' && /^[0-9]+$/.test(value) ? Number(value) : NaN);
  const owner = ownerIds[0] ?? null;
  if (ownerIds.some((value) => !Number.isSafeInteger(value) || value <= 0 || value !== owner)) {
    return fail(res, 400, 'telegram_user_id tidak valid atau berbeda dengan header');
  }

  try {
    const row = await get(`SELECT username, ${meta.secretColumn} AS credential, date_exp, status, quota, limitip
      FROM ${meta.table} WHERE LOWER(username)=LOWER(?)
      ${owner === null ? '' : 'AND owner_telegram_id=?'} LIMIT 1`,
    owner === null ? [username] : [username, owner]);
    if (!row) return fail(res, 404, 'akun tidak ditemukan');

    const usage = await get(`SELECT MAX(used_bytes) AS used_bytes FROM account_quota_usage
      WHERE account_type=? AND LOWER(username)=LOWER(?)`, [meta.type, row.username]).catch((err) => {
      if (err.code === 'SQLITE_ERROR' && /no such table: account_quota_usage\b/.test(err.message)) return null;
      throw err;
    });
    const usedBytes = usage ? Math.max(0, Number(usage.used_bytes) || 0) : null;
    const quotaBytes = quotaToBytesApi(row.quota);
    const location = await getVpsLocationInfo();
    const isSsh = meta.type === 'ssh';
    const account = isSsh
      ? sshPayload(row.username, row.credential, row.date_exp, row.limitip, location, row.quota)
      : xrayAccountPayload(meta.type, row.username, row.credential, row.date_exp, row.limitip, location, row.quota);
    return ok(res, withAccountExpiry({
      ...account,
      ...(isSsh ? sshAccountConnection(account) : xrayAccountConnection(account)),
      type: meta.type,
      status: isExpiredDateValue(row.date_exp) ? 'EXPIRED' : row.status,
      quota_used_bytes: usedBytes,
      quota_remaining_bytes: quotaBytes > 0 && usedBytes !== null ? Math.max(0, quotaBytes - usedBytes) : null
    }));
  } catch (_) {
    return fail(res, 500, 'detail akun tidak dapat dibaca');
  }
});

async function createXray(req, protocol, username, expDays, quota, limitip, trial) {
  assertServiceOpenForNewAccount(protocol);
  const meta = tableByQuotaType(protocol);
  if (!meta || meta.type === 'ssh') throw new Error('invalid Xray protocol');
  const body = req?.body || {};
  const owner = getOwnerInfo(req, body);
  let finalUsername = String(username || '').trim().toLowerCase();
  if (!finalUsername && trial) {
    finalUsername = await generateTrialUsername(meta.table, 'trial');
  }
  if (!finalUsername) throw new Error('username required');
  const expDate = trial ? dateExpPlusMinutes(60) : dateExpPlusDays(expDays);
  const location = await getVpsLocationInfo();
  await ensureUsernameNotExists(meta.table, finalUsername);
  const secret = crypto.randomUUID();
  await run(
    `INSERT INTO ${meta.table}(username,${meta.secretColumn},date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id) VALUES(?,?,?,?,?,?,?,?)`,
    [finalUsername, secret, expDate, 'AKTIF', quota, limitip, owner.ownerTelegramId, owner.ownerTelegramChatId]
  );
  const data = xrayAccountPayload(meta.type, finalUsername, secret, expDate, limitip, location, quota, body);
  if (trial) await markTrialAccount(protocol, finalUsername);
  await renderAndReloadXray();
  await notifyAccountEvent(trial ? 'trial' : 'create', protocol, data, owner);
  return withAccountExpiry(data);
}

app.post('/vps/vmessall', async (req, res) => {
  try {
    const data = await createXray(req, 'vmess', String(req.body?.username || '').trim(), Number(req.body?.expired || 30), quotaLimitGbFromBody(req.body || {}, 0), Number(req.body?.limitip || 0), false);
    return ok(res, data);
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});
app.post('/vps/trialvmessall', async (req, res) => {
  try {
    const data = await createXray(req, 'vmess', String(req.body?.username || '').trim(), 1, quotaLimitGbFromBody(req.body || {}, 0), Number(req.body?.limitip || 0), true);
    return ok(res, data);
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});
app.post('/vps/vlessall', async (req, res) => {
  try {
    const data = await createXray(req, 'vless', String(req.body?.username || '').trim(), Number(req.body?.expired || 30), quotaLimitGbFromBody(req.body || {}, 0), Number(req.body?.limitip || 0), false);
    return ok(res, data);
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});
app.post('/vps/trialvlessall', async (req, res) => {
  try {
    const data = await createXray(req, 'vless', String(req.body?.username || '').trim(), 1, quotaLimitGbFromBody(req.body || {}, 0), Number(req.body?.limitip || 0), true);
    return ok(res, data);
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});
app.post('/vps/trojanall', async (req, res) => {
  try {
    const data = await createXray(req, 'trojan', String(req.body?.username || '').trim(), Number(req.body?.expired || 30), quotaLimitGbFromBody(req.body || {}, 0), Number(req.body?.limitip || 0), false);
    return ok(res, data);
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});
app.post('/vps/trialtrojanall', async (req, res) => {
  try {
    const data = await createXray(req, 'trojan', String(req.body?.username || '').trim(), 1, quotaLimitGbFromBody(req.body || {}, 0), Number(req.body?.limitip || 0), true);
    return ok(res, data);
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e.message);
  }
});

async function renewXray(table, username, exp, req) {
  const body = req?.body || {};
  const owner = getOwnerInfo(req, body);
  const secretByTable = {
    account_vmesses: 'uuid',
    account_vlesses: 'uuid',
    account_trojans: 'password'
  };
  const secretCol = String(secretByTable[table] || '').trim();
  if (!secretCol) throw new Error('invalid table');

  const row = await get(`SELECT ${secretCol} AS secret, date_exp, quota, limitip FROM ${table} WHERE LOWER(username)=LOWER(?)`, [username]).catch(() => null);
  const bodyQuotaRaw = quotaInputFromBody(body);
  const bodyQuota = Number(bodyQuotaRaw);
  const bodyLimitIp = Number(body?.limitip);
  const fromExp = String(row?.date_exp || '-');
  const baseExp = String(row?.date_exp || '');
  const expDate = dateExpPlusDays(exp, baseExp);

  if (!row) {
    const nextQuota = Number.isFinite(bodyQuota) ? bodyQuota : 0;
    const nextLimitIp = Number.isFinite(bodyLimitIp) ? bodyLimitIp : 0;
    const secret = (table === 'account_trojans') ? crypto.randomUUID() : crypto.randomUUID();
    await run(
      `INSERT INTO ${table}(username,${secretCol},date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id) VALUES(?,?,?,?,?,?,?,?)`,
      [username, secret, expDate, 'AKTIF', nextQuota, nextLimitIp, owner.ownerTelegramId, owner.ownerTelegramChatId]
    );
    await renderAndReloadXray();
    const recoverPayload = {
      username,
      from: '-',
      to: expDate,
      exp: expDate,
      quota: String(nextQuota),
      limitip: String(nextLimitIp),
      created: true,
      status: 'AKTIF',
      time: nowTime()
    };
    await notifyAccountEvent('recover', xrayTableMeta(table).protocol, { ...recoverPayload, added_days: exp }, owner);
    return recoverPayload;
  }

  const currentQuota = Number(row?.quota || 0);
  const nextQuota = resolveRenewQuota(currentQuota, bodyQuotaRaw);
  const quotaAdded = resolveRenewQuotaAdded(bodyQuotaRaw);
  const currentLimitIp = Number(row?.limitip || 0);
  const nextLimitIp = Number.isFinite(bodyLimitIp) ? bodyLimitIp : currentLimitIp;
  const secret = String(row?.secret || '').trim() || crypto.randomUUID();
  const meta = xrayTableMeta(table);
  const quotaUnlock = await canUnlockQuotaAccount(meta.protocol, username, nextQuota);
  const nextStatus = quotaUnlock.ok ? 'AKTIF' : 'LOCK_QUOTA';
  await run(
    `UPDATE ${table} SET ${secretCol}=?, date_exp=?, quota=?, limitip=?, status=? WHERE LOWER(username)=LOWER(?)`,
    [secret, expDate, nextQuota, nextLimitIp, nextStatus, username]
  );
  if (quotaUnlock.ok) {
    await clearQuotaLock(meta.protocol, username);
    await releaseTempLockNow(meta.protocol, username).catch(() => {});
  }
  await renderAndReloadXray();
  const renewPayload = {
    username,
    from: fromExp,
    to: expDate,
    exp: expDate,
    quota: String(nextQuota),
    quota_before: String(currentQuota),
    quota_added: String(quotaAdded),
    quota_used_bytes: String(quotaUnlock.usedBytes || 0),
    quota_unlocked: quotaUnlock.ok,
    status: nextStatus,
    limitip: String(nextLimitIp),
    created: false,
    time: nowTime(),
    // SlowDNS Xray (NS/pubkey/dns) ikut seperti renew SSH; null kalau jalurnya mati.
    ...(slowdnsXrayInfo(meta.protocol) ? { slowdns: slowdnsXrayInfo(meta.protocol), port: { slowdns: '53' } } : {})
  };
  await notifyAccountEvent('renew', meta.protocol, { ...renewPayload, added_days: exp }, owner);
  return renewPayload;
}
function xrayTableMeta(table) {
  const t = String(table || '').trim();
  if (t === 'account_vmesses') {
    return { protocol: 'vmess', secretColumn: 'uuid', path: XRAY_PATH_VMESS, serviceName: 'vmess-grpc' };
  }
  if (t === 'account_vlesses') {
    return { protocol: 'vless', secretColumn: 'uuid', path: XRAY_PATH_VLESS, serviceName: 'vless-grpc' };
  }
  if (t === 'account_trojans') {
    return { protocol: 'trojan', secretColumn: 'password', path: XRAY_PATH_TROJAN, serviceName: 'trojan-grpc' };
  }
  return { protocol: 'xray', secretColumn: 'uuid', path: '/', serviceName: '-' };
}
async function delXray(table, username, req = null) {
  const meta = xrayTableMeta(table);
  const row = await get(
    `SELECT username,${meta.secretColumn} AS secret,date_exp,status,quota,limitip,owner_telegram_id,owner_telegram_chat_id FROM ${table} WHERE LOWER(username)=LOWER(?)`,
    [username]
  ).catch(() => null);
  await run(`DELETE FROM ${table} WHERE LOWER(username)=LOWER(?)`, [username]);
  await cleanupPurgedAccountState(meta.protocol, username);
  await renderAndReloadXray();
  if (row) {
    const location = await getVpsLocationInfo().catch(() => ({ city: '-', isp: '-' }));
    const owner = {
      ownerTelegramId: row.owner_telegram_id ?? getOwnerInfo(req, req?.body || {}).ownerTelegramId,
      ownerTelegramChatId: row.owner_telegram_chat_id ?? getOwnerInfo(req, req?.body || {}).ownerTelegramChatId
    };
    await notifyAccountEvent('delete', meta.protocol, {
      hostname: XRAY_LINK_HOST || DOMAIN,
      username: row.username || username,
      uuid: meta.secretColumn === 'uuid' ? row.secret : undefined,
      password: meta.secretColumn === 'password' ? row.secret : undefined,
      secret: row.secret || '-',
      exp: row.date_exp || '-',
      date_exp: row.date_exp || '-',
      status: row.status || 'DELETED',
      quota: row.quota ?? 0,
      limitip: row.limitip ?? 0,
      iplimit: row.limitip ?? 0,
      city: location.city,
      isp: location.isp,
      port: publicPorts({ any: '443', grpc: '443' }),
      path: { ws: meta.path },
      serviceName: meta.serviceName
    }, owner);
  }
  return { username: row?.username || username };
}
async function setStatusXray(table, username, status) {
  await run(`UPDATE ${table} SET status=? WHERE LOWER(username)=LOWER(?)`, [status, username]);
  // Lock/unlock manual harus memutus sesi lama juga.
  // Render ulang config lalu paksa restart xray agar sesi lama benar-benar drop.
  const vmessRows = await loadEnforceableXrayRows('account_vmesses', 'uuid', 'vmess');
  const vlessRows = await loadEnforceableXrayRows('account_vlesses', 'uuid', 'vless');
  const trojanRows = await loadEnforceableXrayRows('account_trojans', 'password', 'trojan');
  const cfg = buildXrayRuntimeConfig(vmessRows, vlessRows, trojanRows);
  if (!writeXrayConfigAndReload(cfg, true)) {
    throw new Error('Xray lock/unlock could not be applied to the running service.');
  }
  return { username };
}

const renewXrayHandler = (table) => async (req, res) => {
  try {
    return ok(res, withAccountExpiry(await renewXray(table, String(req.params.username || '').trim(), Number(req.params.exp || 30), req)));
  } catch (e) {
    return fail(res, 500, e.message);
  }
};
app.post('/vps/renewvmess/:username/:exp', renewXrayHandler('account_vmesses'));
app.patch('/vps/renewvmess/:username/:exp', renewXrayHandler('account_vmesses'));
app.post('/vps/renewvless/:username/:exp', renewXrayHandler('account_vlesses'));
app.patch('/vps/renewvless/:username/:exp', renewXrayHandler('account_vlesses'));
app.post('/vps/renewtrojan/:username/:exp', renewXrayHandler('account_trojans'));
app.patch('/vps/renewtrojan/:username/:exp', renewXrayHandler('account_trojans'));

app.delete('/vps/deletevmess/:username', async (req, res) => ok(res, await delXray('account_vmesses', String(req.params.username || '').trim(), req)));
app.delete('/vps/deletevless/:username', async (req, res) => ok(res, await delXray('account_vlesses', String(req.params.username || '').trim(), req)));
app.delete('/vps/deletetrojan/:username', async (req, res) => ok(res, await delXray('account_trojans', String(req.params.username || '').trim(), req)));

app.patch('/vps/lockvmess/:username', async (req, res) => ok(res, await setStatusXray('account_vmesses', String(req.params.username || '').trim(), 'LOCK')));
app.patch('/vps/lockvless/:username', async (req, res) => ok(res, await setStatusXray('account_vlesses', String(req.params.username || '').trim(), 'LOCK')));
app.patch('/vps/locktrojan/:username', async (req, res) => ok(res, await setStatusXray('account_trojans', String(req.params.username || '').trim(), 'LOCK')));
async function releaseTempLockNow(accountType, username) {
  const t = String(accountType || '').trim().toLowerCase();
  const u = String(username || '').trim();
  if (!t || !u) return;
  const removeDropCompat = (proto, ip, port) => {
    const p = String(proto || '').trim().toLowerCase();
    const src = String(ip || '').trim();
    const dport = String(port || '').trim();
    if (!src || !dport || (p !== 'tcp' && p !== 'udp')) return;
    const cmd = src.includes(':') ? 'ip6tables' : 'iptables';
    const rule = ['INPUT', '-p', p, '-s', src, '--dport', dport, '-j', 'DROP'];
    while (safeExec(cmd, ['-D', ...rule])) {}
    // fallback nftables (jika rule dibuat via nft chain langsung)
    const fam = src.includes(':') ? 'ip6' : 'ip';
    const chainCandidates = [
      ['inet', 'filter', 'input'],
      ['ip', 'filter', 'input']
    ];
    for (const chain of chainCandidates) {
      while (safeExec('nft', ['delete', 'rule', ...chain, fam, 'saddr', src, p, 'dport', dport, 'drop'])) {}
    }
  };
  const ipRows = await all("SELECT ip FROM temp_ip_lock_ips WHERE account_type=? AND username=?", [t, u]).catch(() => []);
  if (t === 'ssh') {
    const udpLockPort = getActiveUdpLockPort();
    for (const item of ipRows) {
      const ip = String(item?.ip || '').trim();
      if (!ip) continue;
      removeDropCompat('udp', ip, udpLockPort);
    }
  } else if (t === 'vmess' || t === 'vless' || t === 'trojan') {
    for (const item of ipRows) {
      const ip = String(item?.ip || '').trim();
      if (!ip) continue;
      for (const p of XRAY_BLOCK_TCP_PORTS) {
        removeDropCompat('tcp', ip, p);
      }
    }
  }
  await run(
    `UPDATE iplimit_lock_history SET unlocked_at=COALESCE(unlocked_at,strftime('%s','now')),
       unlock_reason=CASE WHEN unlock_reason='' THEN 'manual-unlock' ELSE unlock_reason END
     WHERE account_type=? AND LOWER(username)=LOWER(?) AND unlocked_at IS NULL`,
    [t, u]
  ).catch(() => {});
  await run("DELETE FROM temp_ip_lock_ips WHERE account_type=? AND username=?", [t, u]).catch(() => {});
  await run("DELETE FROM temp_ip_locks WHERE account_type=? AND username=?", [t, u]).catch(() => {});
  await run(
    "INSERT OR REPLACE INTO temp_ip_lock_grace(account_type, username, grace_until) VALUES(?, ?, strftime('%s','now') + ?)",
    [t, u, LOCK_RECHECK_GRACE_SECONDS]
  ).catch(() => {});
}

app.patch('/vps/unlockvmess/:username', async (req, res) => {
  try {
    const username = String(req.params.username || '').trim();
    const row = await get("SELECT quota FROM account_vmesses WHERE LOWER(username)=LOWER(?)", [username]).catch(() => null);
    const quotaUnlock = await canUnlockQuotaAccount('vmess', username, Number(row?.quota || 0));
    if (!quotaUnlock.ok) return fail(res, 409, `quota habis: terpakai ${Math.ceil(quotaUnlock.usedBytes / QUOTA_BYTES_PER_GB)} GB, tambah quota dulu`);
    await clearQuotaLock('vmess', username);
    const out = await setStatusXray('account_vmesses', username, 'AKTIF');
    await releaseTempLockNow('vmess', username);
    return ok(res, out);
  } catch (e) {
    return fail(res, 500, e?.message || 'unlock vmess failed');
  }
});
app.patch('/vps/unlockvless/:username', async (req, res) => {
  try {
    const username = String(req.params.username || '').trim();
    const row = await get("SELECT quota FROM account_vlesses WHERE LOWER(username)=LOWER(?)", [username]).catch(() => null);
    const quotaUnlock = await canUnlockQuotaAccount('vless', username, Number(row?.quota || 0));
    if (!quotaUnlock.ok) return fail(res, 409, `quota habis: terpakai ${Math.ceil(quotaUnlock.usedBytes / QUOTA_BYTES_PER_GB)} GB, tambah quota dulu`);
    await clearQuotaLock('vless', username);
    const out = await setStatusXray('account_vlesses', username, 'AKTIF');
    await releaseTempLockNow('vless', username);
    return ok(res, out);
  } catch (e) {
    return fail(res, 500, e?.message || 'unlock vless failed');
  }
});
app.patch('/vps/unlocktrojan/:username', async (req, res) => {
  try {
    const username = String(req.params.username || '').trim();
    const row = await get("SELECT quota FROM account_trojans WHERE LOWER(username)=LOWER(?)", [username]).catch(() => null);
    const quotaUnlock = await canUnlockQuotaAccount('trojan', username, Number(row?.quota || 0));
    if (!quotaUnlock.ok) return fail(res, 409, `quota habis: terpakai ${Math.ceil(quotaUnlock.usedBytes / QUOTA_BYTES_PER_GB)} GB, tambah quota dulu`);
    await clearQuotaLock('trojan', username);
    const out = await setStatusXray('account_trojans', username, 'AKTIF');
    await releaseTempLockNow('trojan', username);
    return ok(res, out);
  } catch (e) {
    return fail(res, 500, e?.message || 'unlock trojan failed');
  }
});

function tableByQuotaType(type) {
  const t = String(type || '').trim().toLowerCase();
  if (t === 'ssh' || t === 'zivpn' || t === 'sshvpn') return { type: 'ssh', table: 'account_sshs', secretColumn: 'password' };
  if (t === 'vmess') return { type: 'vmess', table: 'account_vmesses', secretColumn: 'uuid' };
  if (t === 'vless') return { type: 'vless', table: 'account_vlesses', secretColumn: 'uuid' };
  if (t === 'trojan') return { type: 'trojan', table: 'account_trojans', secretColumn: 'password' };
  return null;
}

async function updateAccountQuota(typeRaw, usernameRaw, body = {}) {
  const meta = tableByQuotaType(typeRaw);
  if (!meta) {
    const err = new Error('invalid account type');
    err.statusCode = 400;
    throw err;
  }
  const username = String(usernameRaw || '').trim();
  if (!username) {
    const err = new Error('username required');
    err.statusCode = 400;
    throw err;
  }
  const row = await get(
    `SELECT username, ${meta.secretColumn} AS secret, quota, status, date_exp FROM ${meta.table} WHERE LOWER(username)=LOWER(?)`,
    [username]
  ).catch(() => null);
  if (!row) {
    const err = new Error(`account ${username} not found`);
    err.statusCode = 404;
    throw err;
  }
  const currentQuota = Number(row?.quota || 0);
  const rawQuota = quotaInputFromBody(body);
  const inputQuota = Number(rawQuota);
  if (!Number.isFinite(inputQuota) || inputQuota < 0) {
    const err = new Error('quota harus angka 0 atau lebih');
    err.statusCode = 400;
    throw err;
  }
  const addMode = body?.add === true || String(body?.mode || '').trim().toLowerCase() === 'add' || String(body?.tambah || '').trim() === '1';
  const nextQuota = addMode ? currentQuota + inputQuota : inputQuota;
  const quotaUnlock = await canUnlockQuotaAccount(meta.type, username, nextQuota);
  const oldStatus = String(row?.status || '').trim().toUpperCase();
  const nextStatus = oldStatus === 'LOCK_QUOTA' && quotaUnlock.ok ? 'AKTIF' : oldStatus || 'AKTIF';
  await run(`UPDATE ${meta.table} SET quota=?, status=? WHERE LOWER(username)=LOWER(?)`, [nextQuota, nextStatus, username]);

  if (oldStatus === 'LOCK_QUOTA' && quotaUnlock.ok) {
    await clearQuotaLock(meta.type, username);
    if (meta.type === 'ssh') {
      const password = String(row?.secret || '').trim();
      if (password) safeExec('chpasswd', [], `${username}:${password}\n`);
      safeExec('usermod', ['-s', ensureTunnelShellAllowed(), username]);
      unlockLinuxUser(username);
      syncZivpnUser(username, true);
      if (password) syncUdpcustomUser(password, true);
      safeExec('systemctl', ['start', 'sc-qproject-iplimit.service']);
    } else {
      await renderAndReloadXray();
    }
  }

  return {
    username: String(row?.username || username),
    type: meta.type,
    quota_before: String(currentQuota),
    quota: String(nextQuota),
    quota_used_bytes: String(quotaUnlock.usedBytes || 0),
    quota_unlocked: oldStatus === 'LOCK_QUOTA' && quotaUnlock.ok,
    status: nextStatus,
    time: nowTime()
  };
}

async function quotaRoute(type, req, res) {
  try {
    return ok(res, await updateAccountQuota(type, String(req.params.username || '').trim(), req.body || {}));
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e?.message || 'edit quota failed');
  }
}

app.patch('/vps/quota/:type/:username', async (req, res) => quotaRoute(String(req.params.type || ''), req, res));
app.patch('/vps/editquotasshvpn/:username', async (req, res) => quotaRoute('ssh', req, res));
app.patch('/vps/editquotavmess/:username', async (req, res) => quotaRoute('vmess', req, res));
app.patch('/vps/editquotavless/:username', async (req, res) => quotaRoute('vless', req, res));
app.patch('/vps/editquotatrojan/:username', async (req, res) => quotaRoute('trojan', req, res));

// Endpoint untuk dipanggil bot setelah proses restore/import DB selesai.
// Auto-sync runtime restore hanya on-demand agar ringan dan deterministik.
app.post('/vps/sync-xray', async (_req, res) => {
  return syncXrayFromDbAndRespond(res, true);
});
app.post('/vps/sync-ssh-backends', async (_req, res) => {
  try {
    await syncSshBackendsFromDb();
    return ok(res, { synced: true, at: nowTime() });
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e?.message || 'sync ssh backend failed');
  }
});
app.post('/vps/restore-finished', async (_req, res) => {
  try {
    await syncSshBackendsFromDb();
    const xrayChanged = await syncXrayFromDbIfChanged(true);
    return ok(res, {
      ssh_backends_synced: true,
      xray_synced: true,
      xray_changed: xrayChanged,
      at: nowTime()
    });
  } catch (e) {
    return fail(res, Number(e?.statusCode || 500), e?.message || 'restore final sync failed');
  }
});

app.use((err, _req, res, _next) => {
  return fail(res, 500, err?.message || 'internal error');
});

app.listen(PORT, '127.0.0.1', () => {
  ensureApiRuntimeTables()
    .then(() => repairRenewedAccountStatuses())
    .then(() => cleanupExpiredTrialAccounts())
    .then(() => cleanupExpiredSshAccounts())
    .then(() => cleanupExpiredXrayAccounts())
    .then(() => cleanupStaleExpiredAccounts())
    .catch(() => {});
  setInterval(() => { cleanupZivpnLiveSessions().catch(() => {}); }, 60 * 1000);
  setInterval(() => { cleanupExpiredTrialAccounts().catch(() => {}); }, 60 * 1000);
  setInterval(() => { cleanupExpiredSshAccounts().catch(() => {}); }, 60 * 1000);
  syncSshBackendsFromDb();
  setInterval(syncSshBackendsFromDb, 2 * 60 * 1000);
  syncXrayFromDbIfChanged(true).catch((error) => {
    console.error(`[xray-sync] startup failed: ${error?.message || error}`);
  });
  setInterval(() => { cleanupExpiredXrayAccounts().catch(() => {}); }, 60 * 1000);
  const expiredPurgeTimer = setInterval(() => {
    cleanupStaleExpiredAccounts().catch(() => {});
  }, EXPIRED_ACCOUNT_PURGE_INTERVAL_MS);
  if (typeof expiredPurgeTimer.unref === 'function') expiredPurgeTimer.unref();
  console.log(`sc-qproject-api on 127.0.0.1:${PORT}`);
});
EOF

  cat > "${APP_DIR}/ssh-ws.js" <<'EOF'
const net = require('net');
try { require('dotenv').config(); } catch (_) {}

const PORT = Number(process.env.SSH_WS_PORT || 2082);
const SSH_HOST = process.env.SSH_WS_TARGET_HOST || '127.0.0.1';
const SSH_PORT = Number(process.env.SSH_WS_TARGET_PORT || 109);
const HTTP_BACKEND_HOST = process.env.SSH_HTTP_BACKEND_HOST || '127.0.0.1';
const HTTP_BACKEND_PORT = Number(process.env.SSH_HTTP_BACKEND_PORT || 80);
const TCP_KEEPALIVE_SECONDS = Math.max(0, Math.min(3600, Number(process.env.SSHWS_TCP_KEEPALIVE_SECONDS || 30)));

function firstLine(head) {
  const i = head.indexOf('\r\n');
  return (i >= 0 ? head.slice(0, i) : head).trim();
}

function tuneSocket(sock) {
  try { sock.setNoDelay(true); } catch (_) {}
  try {
    if (TCP_KEEPALIVE_SECONDS > 0) sock.setKeepAlive(true, TCP_KEEPALIVE_SECONDS * 1000);
  } catch (_) {}
  try { sock.setTimeout(0); } catch (_) {}
}

const server = net.createServer((client) => {
  let upstream = null;
  let closed = false;
  let stage = 'first';
  let stash = Buffer.alloc(0);
  tuneSocket(client);

  const closeAll = () => {
    if (closed) return;
    closed = true;
    try { client.destroy(); } catch (_) {}
    try { if (upstream) upstream.destroy(); } catch (_) {}
  };

  const startPipeTo = (host, port, firstPayload, firstResponse) => {
    upstream = net.connect({ host, port }, () => {
      tuneSocket(upstream);
      if (firstResponse) client.write(firstResponse);
      if (firstPayload && firstPayload.length > 0) upstream.write(firstPayload);
      client.pipe(upstream);
      upstream.pipe(client);
      stage = 'tunnel';
    });
    upstream.on('error', closeAll);
    upstream.on('close', closeAll);
    tuneSocket(upstream);
  };

  const startRawSshTunnel = (firstPayload) => {
    startPipeTo(SSH_HOST, SSH_PORT, firstPayload, null);
  };

  const startWsSshTunnel = (leftover) => {
    startPipeTo(
      SSH_HOST,
      SSH_PORT,
      leftover,
      'HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n'
    );
  };

  const startHttpProxy = (firstPayload) => {
    startPipeTo(HTTP_BACKEND_HOST, HTTP_BACKEND_PORT, firstPayload, null);
  };

  const handleHttpLike = (chunk) => {
    stash = Buffer.concat([stash, chunk]);
    const idx = stash.indexOf('\r\n\r\n');
    if (idx < 0) {
      if (stash.length > 65536) {
        // Payload terlalu random, fallback sebagai raw SSH.
        startRawSshTunnel(stash);
        stash = Buffer.alloc(0);
      }
      return;
    }

    const headRaw = stash.slice(0, idx).toString('utf8');
    const head = headRaw.toLowerCase();
    const line = firstLine(headRaw).toLowerCase();
    const parts = line.split(/\s+/);
    const method = parts[0] || '';
    const path = parts[1] || '';
    const rest = stash.slice(idx + 4);
    stash = Buffer.alloc(0);

    if (stage === 'first' && method === 'connect') {
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      stage = 'wait-upgrade';
      if (rest.length > 0) handleHttpLike(rest);
      return;
    }

    if (head.includes('upgrade: websocket') || (head.includes('upgrade:') && head.includes('host:'))) {
      startWsSshTunnel(rest);
      return;
    }

    // Mode longgar SSL-only: setelah CONNECT, apapun request HTTP berikutnya
    // langsung diperlakukan sebagai tunnel SSH-WS agar client HC tetap nyambung.
    if (stage === 'wait-upgrade' && method && /\bhttp\//i.test(line)) {
      startWsSshTunnel(rest);
      return;
    }

    if (path.startsWith('/vps/') || path.startsWith('/vmess') || path.startsWith('/vless') || path.startsWith('/trojan')) {
      const req = Buffer.concat([Buffer.from(headRaw + '\r\n\r\n', 'utf8'), rest]);
      startHttpProxy(req);
      return;
    }

    if (method && /\bhttp\//i.test(line)) {
      client.write('HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: keep-alive\r\n\r\n');
      stage = 'wait-upgrade';
      if (rest.length > 0) handleHttpLike(rest);
      return;
    }

    // Fallback: raw SSH.
    startRawSshTunnel(Buffer.concat([Buffer.from(headRaw + '\r\n\r\n', 'utf8'), rest]));
  };

  client.on('data', (chunk) => {
    if (stage === 'tunnel') return;

    if ((stage === 'first' || stage === 'wait-upgrade') && chunk.length >= 4 && chunk.slice(0, 4).toString() === 'SSH-') {
      startRawSshTunnel(chunk);
      return;
    }

    handleHttpLike(chunk);
  });

  client.on('error', closeAll);
  client.on('close', closeAll);
  tuneSocket(client);
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`ssh-ws mux on 127.0.0.1:${PORT} -> ssh ${SSH_HOST}:${SSH_PORT}, http ${HTTP_BACKEND_HOST}:${HTTP_BACKEND_PORT}`);
});
EOF

  cd "${APP_DIR}"
  # Gunakan prebuilt sqlite3 lebih dulu. Source build tetap menjadi fallback
  # untuk arsitektur yang tidak menyediakan binary siap pakai.
  export npm_config_build_from_source=false
  unset npm_config_update_binary
  export npm_config_fallback_to_build=true
  export SETUPTOOLS_USE_DISTUTILS=local
  npm config set fund false >/dev/null 2>&1 || true
  npm config set audit false >/dev/null 2>&1 || true

  local need_npm_install="0"
  local node_deps_check="require('sqlite3'); require('express'); require('dotenv'); require('ws');"
  if [[ ! -d node_modules ]]; then
    need_npm_install="1"
    log "node_modules belum ada, install dependency..."
  elif ! node -e "${node_deps_check}" >/dev/null 2>&1; then
    need_npm_install="1"
    log "Dependency Node terdeteksi rusak/kurang, reinstall dependency..."
  else
    log "Dependency Node sudah OK, skip reinstall sqlite."
  fi

  if [[ "${need_npm_install}" == "1" ]]; then
    log "Menyiapkan paket build untuk sqlite3 native binding..."
    if ! apt_get_safe install -y build-essential python3 python3-setuptools python3-packaging make g++ gcc libc6-dev pkg-config libsqlite3-dev >/tmp/sc-qproject-node-build-deps.log 2>&1; then
      log "Install paket build sqlite3 gagal. Cek log: /tmp/sc-qproject-node-build-deps.log"
      tail -n 80 /tmp/sc-qproject-node-build-deps.log || true
      exit 1
    fi

    if [[ -d node_modules || -f package-lock.json ]]; then
      log "Membersihkan dependency Node lama supaya binding sqlite3 dibuat ulang..."
      rm -rf node_modules package-lock.json
    fi

    if ! npm install --omit=dev --foreground-scripts >/tmp/sc-qproject-npm-install.log 2>&1; then
      log "Install npm dependency gagal. Cek log: /tmp/sc-qproject-npm-install.log"
      tail -n 80 /tmp/sc-qproject-npm-install.log || true
      exit 1
    fi
  fi

  if ! node -e "${node_deps_check}" >/tmp/sc-qproject-node-deps-check.log 2>&1; then
    log "sqlite3 belum bisa diload setelah npm install, coba rebuild native binding..."
    if ! npm rebuild sqlite3 --build-from-source --foreground-scripts >/tmp/sc-qproject-npm-rebuild.log 2>&1; then
      log "Rebuild sqlite3 gagal. Cek log: /tmp/sc-qproject-npm-rebuild.log"
      tail -n 80 /tmp/sc-qproject-npm-rebuild.log || true
      exit 1
    fi
  fi

  if ! node -e "${node_deps_check}" >/tmp/sc-qproject-node-deps-check.log 2>&1; then
    log "Dependency Node masih gagal setelah rebuild. Cek log: /tmp/sc-qproject-node-deps-check.log"
    cat /tmp/sc-qproject-node-deps-check.log || true
    exit 1
  fi

  node -e "require('sqlite3'); console.log('sqlite3 load ok')"
}
