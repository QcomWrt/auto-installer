# ==============================================================================
# lib/01_common_domain.sh
# Helper umum: log, normalisasi domain/host, sertifikat Cloudflare, peta host Xray & Nginx.
# Langkah install yang memanggil fungsi di bagian ini: (tidak dipanggil langsung; dipakai fungsi lain)
# Fungsi: log, flag_enabled, trim_env_value, clean_cloudflare_secret, write_cloudflare_certbot_credentials, sanitize_domain_host, certificate_dns_host_valid, normalize_domain_host_list, csv_first_item, build_xray_alias_hosts, build_xray_public_host, build_xray_front_hosts, build_nginx_server_names, build_sshws_realip_nginx_map, domain_covered_by_one_label_wildcard
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

log() {
  echo "[autoscript-QPROJECT-NEXUS] $*"
}

flag_enabled() {
  case "$(echo "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" in
    1|true|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

trim_env_value() {
  local value
  value="$(printf '%s' "${1:-}" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  value="${value%\"}"
  value="${value#\"}"
  value="${value%\'}"
  value="${value#\'}"
  echo "${value}"
}

clean_cloudflare_secret() {
  local value
  value="$(trim_env_value "${1:-}")"
  value="$(printf '%s' "${value}" | sed -E 's/^[Bb]earer[[:space:]]+//; s/[[:space:]]+//g')"
  echo "${value}"
}

write_cloudflare_certbot_credentials() {
  local cred_file cf_email cf_key
  cred_file="${1:-/root/.secrets/certbot/cloudflare.ini}"
  cf_email="$(trim_env_value "${WILDCARD_CF_EMAIL:-}")"
  cf_key="$(clean_cloudflare_secret "${WILDCARD_CF_API_KEY:-}")"

  mkdir -p "$(dirname "${cred_file}")"
  if [[ -n "${cf_email}" && -n "${cf_key}" ]]; then
    WILDCARD_CF_API_TOKEN=""
    WILDCARD_CF_EMAIL="${cf_email}"
    WILDCARD_CF_API_KEY="${cf_key}"
    cat > "${cred_file}" <<EOF
dns_cloudflare_email = ${cf_email}
dns_cloudflare_api_key = ${cf_key}
EOF
  else
    return 1
  fi
  chmod 600 "${cred_file}"
  return 0
}

sanitize_domain_host() {
  local host
  host="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  host="${host#https://}"
  host="${host#http://}"
  host="${host%%/*}"
  host="${host%%:*}"
  host="$(printf '%s' "${host}" | sed -E 's/[^a-z0-9.-]//g; s/^\.+//; s/\.+$//; s/\.\.+/./g')"
  echo "${host}"
}

certificate_dns_host_valid() {
  local host label
  host="$(sanitize_domain_host "${1:-}")"
  [[ -n "${host}" && "${host}" == *.* ]] || return 1
  [[ ! "${host}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  IFS='.' read -ra __certificate_labels <<< "${host}"
  for label in "${__certificate_labels[@]}"; do
    [[ "${#label}" -ge 1 && "${#label}" -le 63 ]] || return 1
    [[ "${label}" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]] || return 1
  done
  return 0
}

normalize_domain_host_list() {
  local raw item host out
  raw="$(printf '%s' "${1:-}" | tr '\r\n\t ;|' ',')"
  out=""
  IFS=',' read -ra __host_items <<< "${raw}"
  for item in "${__host_items[@]}"; do
    host="$(sanitize_domain_host "${item}")"
    [[ -z "${host}" ]] && continue
    if [[ ",${out}," != *",${host},"* ]]; then
      out="${out}${out:+,}${host}"
    fi
  done
  echo "${out}"
}

csv_first_item() {
  local raw first
  raw="${1:-}"
  first="${raw%%,*}"
  echo "${first}"
}

build_xray_alias_hosts() {
  local domain aliases exact_hosts prefix_hosts host prefix candidate
  domain="$(sanitize_domain_host "${DOMAIN:-}")"
  aliases=""

  if [[ -n "${WILDCARD_XRAY_HOSTS:-}${WILDCARD_XRAY_HOST:-}${WILDCARD_BUG_PREFIXES:-}${WILDCARD_BUG_PREFIX:-}" ]]; then
    exact_hosts="$(normalize_domain_host_list "${WILDCARD_XRAY_HOSTS:-},${WILDCARD_XRAY_HOST:-}")"
  else
    exact_hosts="$(normalize_domain_host_list "${XRAY_PUBLIC_HOST:-}")"
  fi
  IFS=',' read -ra __exact_hosts <<< "${exact_hosts}"
  for host in "${__exact_hosts[@]}"; do
    [[ -z "${host}" || "${host}" == "${domain}" ]] && continue
    if [[ ",${aliases}," != *",${host},"* ]]; then
      aliases="${aliases}${aliases:+,}${host}"
    fi
  done

  prefix_hosts="$(normalize_domain_host_list "${WILDCARD_BUG_PREFIXES:-},${WILDCARD_BUG_PREFIX:-}")"
  IFS=',' read -ra __prefix_hosts <<< "${prefix_hosts}"
  for prefix in "${__prefix_hosts[@]}"; do
    [[ -z "${prefix}" || -z "${domain}" ]] && continue
    if [[ "${prefix}" == "${domain}" || "${prefix}" == *".${domain}" ]]; then
      candidate="${prefix}"
    else
      candidate="${prefix}.${domain}"
    fi
    candidate="$(sanitize_domain_host "${candidate}")"
    [[ -z "${candidate}" || "${candidate}" == "${domain}" ]] && continue
    if [[ ",${aliases}," != *",${candidate},"* ]]; then
      aliases="${aliases}${aliases:+,}${candidate}"
    fi
  done

  echo "${aliases}"
}

build_xray_public_host() {
  local aliases first domain
  domain="$(sanitize_domain_host "${DOMAIN:-}")"
  aliases="$(build_xray_alias_hosts)"
  first="$(csv_first_item "${aliases}")"
  echo "${first:-${domain}}"
}

build_xray_front_hosts() {
  normalize_domain_host_list "${XRAY_FRONT_DOMAINS:-},${XRAY_FRONT_DOMAIN:-}"
}

build_nginx_server_names() {
  local names host base aliases
  names=""
  for host in "${DOMAIN:-}"; do
    host="$(sanitize_domain_host "${host}")"
    [[ -z "${host}" ]] && continue
    if [[ " ${names} " != *" ${host} "* ]]; then
      names="${names}${names:+ }${host}"
    fi
  done
  aliases="$(build_xray_alias_hosts)"
  IFS=',' read -ra __nginx_aliases <<< "${aliases}"
  for host in "${__nginx_aliases[@]}"; do
    [[ -z "${host}" ]] && continue
    if [[ " ${names} " != *" ${host} "* ]]; then
      names="${names}${names:+ }${host}"
    fi
  done
  if flag_enabled "${WILDCARD_ENABLE:-0}"; then
    base="$(sanitize_domain_host "${WILDCARD_BASE_DOMAIN:-}")"
    if [[ -n "${base}" && " ${names} " != *" *.${base} "* ]]; then
      names="${names}${names:+ }*.${base}"
    fi
  fi
  [[ -z "${names}" ]] && names="_"
  echo "${names}"
}

build_sshws_realip_nginx_map() {
  cat <<'EOF'
# sc-qproject-trusted-realip-v2: trust CF-Connecting-IP only from Cloudflare peers
map $proxy_protocol_addr $sc_sshws_peer_ip {
    "" $remote_addr;
    default $proxy_protocol_addr;
}
geo $sc_sshws_peer_ip $sc_sshws_peer_is_cloudflare {
    default 0;
    173.245.48.0/20 1;
    103.21.244.0/22 1;
    103.22.200.0/22 1;
    103.31.4.0/22 1;
    141.101.64.0/18 1;
    108.162.192.0/18 1;
    190.93.240.0/20 1;
    188.114.96.0/20 1;
    197.234.240.0/22 1;
    198.41.128.0/17 1;
    162.158.0.0/15 1;
    104.16.0.0/13 1;
    104.24.0.0/14 1;
    172.64.0.0/13 1;
    131.0.72.0/22 1;
    2400:cb00::/32 1;
    2606:4700::/32 1;
    2803:f800::/32 1;
    2405:b500::/32 1;
    2405:8100::/32 1;
    2a06:98c0::/29 1;
    2c0f:f248::/32 1;
}
map "$sc_sshws_peer_is_cloudflare:$http_cf_connecting_ip" $sc_sshws_real_ip {
    ~^1:.+ $http_cf_connecting_ip;
    default $sc_sshws_peer_ip;
}
EOF
}

domain_covered_by_one_label_wildcard() {
  local host base left
  host="$(sanitize_domain_host "${1:-}")"
  base="$(sanitize_domain_host "${2:-}")"
  [[ -n "${host}" && -n "${base}" ]] || return 1
  [[ "${host}" == *".${base}" ]] || return 1
  left="${host%.${base}}"
  [[ -n "${left}" && "${left}" != *.* ]]
}
