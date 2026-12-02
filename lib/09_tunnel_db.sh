# ==============================================================================
# lib/09_tunnel_db.sh
# Guard outbound akun tunnel, dan inisialisasi database (init_db).
# Langkah install yang memanggil fungsi di bagian ini: 37_tunnel_guard, 11_database
# Fungsi: apply_tunnel_outbound_guard_rules, init_db
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

apply_tunnel_outbound_guard_rules() {
  local ssh_enabled abuse_enabled ssh_ports abuse_ports applied
  if command -v iptables >/dev/null 2>&1; then
    ssh_enabled="$(echo "${SSH_TUNNEL_BLOCK_OUTBOUND_SSH:-1}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    abuse_enabled="$(echo "${TUNNEL_ABUSE_GUARD_ENABLE:-1}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    ssh_ports="$(echo "${SSH_TUNNEL_BLOCK_OUTBOUND_PORTS:-22,2222}" | tr -cd '0-9,')"
    abuse_ports="$(echo "${TUNNEL_ABUSE_BLOCK_TCP_PORTS:-3389,5900,5901,5902,445,135,139,25,465,587}" | tr -cd '0-9,')"
    [[ -z "${ssh_ports}" ]] && ssh_ports="22"
    [[ -z "${abuse_ports}" ]] && abuse_ports="3389"
    applied=0

    # Port API Xray hanya untuk proses root. Pengguna tunnel SSH (UID user) dan
    # sesi Xray (nobody) bisa menjangkau 127.0.0.1 lewat forwarding; tanpa rule
    # ini HandlerService membuat mereka bisa menambah akun sendiri. API dan
    # IP-limit baru mengaktifkan HandlerService kalau rule ini terpasang.
    iptables -w 10 -C OUTPUT -o lo -p tcp -d 127.0.0.1 --dport 10085 -m owner ! --uid-owner 0 -j REJECT --reject-with tcp-reset >/dev/null 2>&1 || \
      iptables -w 10 -I OUTPUT -o lo -p tcp -d 127.0.0.1 --dport 10085 -m owner ! --uid-owner 0 -j REJECT --reject-with tcp-reset >/dev/null 2>&1 || true
    applied=1

    if [[ "${ssh_enabled}" == "1" || "${ssh_enabled}" == "true" || "${ssh_enabled}" == "yes" || "${ssh_enabled}" == "on" ]]; then
      iptables -w 10 -C OUTPUT -p tcp -m multiport --dports "${ssh_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || \
        iptables -w 10 -I OUTPUT -p tcp -m multiport --dports "${ssh_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || true
      if command -v ip6tables >/dev/null 2>&1; then
        ip6tables -w 10 -C OUTPUT -p tcp -m multiport --dports "${ssh_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || \
          ip6tables -w 10 -I OUTPUT -p tcp -m multiport --dports "${ssh_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || true
      fi
      applied=1
      log "Outbound SSH guard aktif untuk UID non-root: tcp/${ssh_ports}."
    else
      # PENTING: rule lama wajib dihapus, bukan cuma dilewati. Kalau hanya
      # dilewati, VPS yang sudah pernah memasang rule ini akan tetap memblokir
      # dan sudah ikut tersimpan oleh netfilter-persistent, jadi bertahan
      # walau sudah reboot.
      local del_ports
      for del_ports in "${ssh_ports}" "22,2222" "22"; do
        [[ -z "${del_ports}" ]] && continue
        while iptables -w 10 -D OUTPUT -p tcp -m multiport --dports "${del_ports}"           -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1; do :; done
        if command -v ip6tables >/dev/null 2>&1; then
          while ip6tables -w 10 -D OUTPUT -p tcp -m multiport --dports "${del_ports}"             -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1; do :; done
        fi
      done
      applied=1
      log "Outbound SSH guard nonaktif: rule blokir tcp/${ssh_ports} dibersihkan (Xray kini bisa SSH ke VPS lain)."
    fi

    if [[ "${abuse_enabled}" == "1" || "${abuse_enabled}" == "true" || "${abuse_enabled}" == "yes" || "${abuse_enabled}" == "on" ]]; then
      iptables -w 10 -C OUTPUT -p tcp -m multiport --dports "${abuse_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || \
        iptables -w 10 -I OUTPUT -p tcp -m multiport --dports "${abuse_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || true
      if command -v ip6tables >/dev/null 2>&1; then
        ip6tables -w 10 -C OUTPUT -p tcp -m multiport --dports "${abuse_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || \
          ip6tables -w 10 -I OUTPUT -p tcp -m multiport --dports "${abuse_ports}" -m owner ! --uid-owner 0 -j REJECT >/dev/null 2>&1 || true
      fi
      applied=1
      log "Tunnel abuse guard aktif untuk UID non-root: tcp/${abuse_ports}."
    else
      log "Tunnel abuse guard nonaktif (TUNNEL_ABUSE_GUARD_ENABLE=${TUNNEL_ABUSE_GUARD_ENABLE:-0})."
    fi

    if [[ "${applied}" == "1" ]] && command -v netfilter-persistent >/dev/null 2>&1; then
      netfilter-persistent save >/dev/null 2>&1 || true
    fi
  else
    log "iptables tidak tersedia, outbound tunnel guard dilewati."
  fi
}

init_db() {
  log "Inisialisasi DB"
  mkdir -p "$(dirname "${DB_PATH}")"
  local sql_err try db_init_ok
  sql_err="$(mktemp)"
  trap 'rm -f "${sql_err:-}"' RETURN
  db_init_ok="0"
  for try in {1..20}; do
    if sqlite3 "${DB_PATH}" 2>"${sql_err}" <<SQL
PRAGMA busy_timeout=10000;
PRAGMA journal_mode=WAL;

CREATE TABLE IF NOT EXISTS servers (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  key TEXT UNIQUE NOT NULL
);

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

CREATE INDEX IF NOT EXISTS idx_account_sshs_status_exp ON account_sshs(status, date_exp);
CREATE INDEX IF NOT EXISTS idx_account_vmesses_status_exp ON account_vmesses(status, date_exp);
CREATE INDEX IF NOT EXISTS idx_account_vlesses_status_exp ON account_vlesses(status, date_exp);
CREATE INDEX IF NOT EXISTS idx_account_trojans_status_exp ON account_trojans(status, date_exp);

CREATE TABLE IF NOT EXISTS temp_ip_locks (
  account_type TEXT NOT NULL,
  username TEXT NOT NULL,
  locked_until INTEGER NOT NULL,
  zivpn_removed INTEGER DEFAULT 0,
  created_at INTEGER DEFAULT (strftime('%s','now')),
  PRIMARY KEY (account_type, username)
);

CREATE TABLE IF NOT EXISTS iplimit_lock_history (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account_type TEXT NOT NULL,
  service TEXT NOT NULL,
  username TEXT NOT NULL,
  limitip INTEGER NOT NULL DEFAULT 0,
  detected INTEGER NOT NULL DEFAULT 0,
  detected_raw INTEGER NOT NULL DEFAULT 0,
  detected_effective INTEGER NOT NULL DEFAULT 0,
  ips_json TEXT NOT NULL DEFAULT '[]',
  lock_reason TEXT NOT NULL DEFAULT '',
  device_detected_label TEXT NOT NULL DEFAULT '',
  owner_telegram_id INTEGER,
  owner_telegram_chat_id INTEGER,
  locked_at INTEGER NOT NULL,
  locked_until INTEGER NOT NULL,
  unlocked_at INTEGER,
  unlock_reason TEXT NOT NULL DEFAULT '',
  admin_notify_status TEXT NOT NULL DEFAULT 'pending',
  webhook_notify_status TEXT NOT NULL DEFAULT 'pending',
  admin_notify_attempts INTEGER NOT NULL DEFAULT 0,
  webhook_notify_attempts INTEGER NOT NULL DEFAULT 0,
  admin_notify_error TEXT NOT NULL DEFAULT '',
  webhook_notify_error TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_iplimit_lock_history_user_time
  ON iplimit_lock_history(account_type, username, locked_at DESC);

CREATE TABLE IF NOT EXISTS iplimit_violation_pending (
  account_type TEXT NOT NULL,
  username TEXT NOT NULL,
  signal TEXT NOT NULL,
  first_seen INTEGER NOT NULL,
  last_seen INTEGER NOT NULL,
  hits INTEGER NOT NULL DEFAULT 1,
  detected INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (account_type, username, signal)
);

CREATE TABLE IF NOT EXISTS account_trial_flags (
  account_type TEXT NOT NULL,
  username TEXT NOT NULL,
  created_at INTEGER DEFAULT (strftime('%s','now')),
  PRIMARY KEY (account_type, username)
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

-- Fondasi migrasi credential per perangkat. Slot 0 adalah credential legacy
-- yang sudah dipakai user; slot perangkat baru belum diaktifkan otomatis.
CREATE TABLE IF NOT EXISTS xray_device_slots (
  account_type TEXT NOT NULL,
  username TEXT NOT NULL,
  slot_no INTEGER NOT NULL DEFAULT 0,
  client_email TEXT NOT NULL,
  mode TEXT NOT NULL DEFAULT 'LEGACY',
  enabled INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  updated_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  PRIMARY KEY (account_type, username, slot_no),
  UNIQUE (account_type, client_email)
);

INSERT OR IGNORE INTO xray_device_slots(account_type, username, slot_no, client_email, mode)
  SELECT 'vmess', LOWER(username), 0, LOWER(username), 'LEGACY' FROM account_vmesses WHERE TRIM(COALESCE(username,''))<>'';
INSERT OR IGNORE INTO xray_device_slots(account_type, username, slot_no, client_email, mode)
  SELECT 'vless', LOWER(username), 0, LOWER(username), 'LEGACY' FROM account_vlesses WHERE TRIM(COALESCE(username,''))<>'';
INSERT OR IGNORE INTO xray_device_slots(account_type, username, slot_no, client_email, mode)
  SELECT 'trojan', LOWER(username), 0, LOWER(username), 'LEGACY' FROM account_trojans WHERE TRIM(COALESCE(username,''))<>'';

DELETE FROM servers;
INSERT OR IGNORE INTO servers("key") VALUES('${API_AUTH_TOKEN}');
SQL
    then
      db_init_ok="1"
      break
    fi
    if grep -qi "database is locked" "${sql_err}"; then
      if [[ "${try}" -eq 1 ]]; then
        log "DB sedang terkunci, menunggu lock sqlite dilepas..."
      fi
      sleep 2
      continue
    fi
    cat "${sql_err}" >&2 || true
    return 1
  done
  if [[ "${db_init_ok}" != "1" ]]; then
    log "Gagal inisialisasi DB: sqlite lock tidak lepas."
    return 1
  fi

  # Backward-compatible migration for older DB schema.
  local t
  for t in account_sshs account_vmesses account_vlesses account_trojans; do
    if ! sqlite3 "${DB_PATH}" "PRAGMA table_info(${t});" | grep -q '|owner_telegram_id|'; then
      sqlite3 "${DB_PATH}" "ALTER TABLE ${t} ADD COLUMN owner_telegram_id INTEGER;" >/dev/null 2>&1 || true
    fi
    if ! sqlite3 "${DB_PATH}" "PRAGMA table_info(${t});" | grep -q '|owner_telegram_chat_id|'; then
      sqlite3 "${DB_PATH}" "ALTER TABLE ${t} ADD COLUMN owner_telegram_chat_id INTEGER;" >/dev/null 2>&1 || true
    fi
  done
  chmod 600 "${DB_PATH}" "${DB_PATH}-wal" "${DB_PATH}-shm" >/dev/null 2>&1 || true
}
