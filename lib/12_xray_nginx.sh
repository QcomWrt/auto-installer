# ==============================================================================
# lib/12_xray_nginx.sh
# Shim payload HTTPUpgrade (Go) dan setup Nginx + sertifikat.
# Langkah install yang memanggil fungsi di bagian ini: 13_nginx_upgrade_headers
# Fungsi: setup_xray_payload_shim, setup_nginx_and_cert
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

setup_xray_payload_shim() {
  # Satu bridge Go untuk semua HTTPUpgrade; WS/gRPC/XHTTP tetap langsung ke
  # inbound lama. Aktifkan sebelum Nginx beralih agar update tidak membuka 502.
  local work changed=0 attempt
  mkdir -p "${APP_DIR}/go" "${APP_DIR}/bin" || return 1
  work="$(mktemp -d "${APP_DIR}/go/.xray-payload-shim.XXXXXX")" || return 1
  cat > "${work}/xray_payload_shim.go" <<'XRAY_PAYLOAD_SHIM_GO' || { rm -rf -- "${work}"; return 1; }
package main

import (
	"bufio"
	"bytes"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync/atomic"
	"time"
)

// Klien payload non-mux membuka satu koneksi per koneksi aplikasi: satu HP aktif
// bisa memegang 50-110 koneksi sekaligus. Batas lama 256 untuk SEMUA user habis
// oleh 3 HP saja; koneksi berikutnya ditutup diam-diam dan klien melihat 502.
const shimMaxConnections = 2048

var shimRejected int64

const (
	shimListenAddress    = "127.0.0.1:10007"
	shimMagic            = "HTTP/ 69\r\n\r\n"
	shimHeaderLimit      = 64 * 1024
	shimHandshakeTimeout = 8 * time.Second
)

var shimRoutes = map[string]string{
	"/upvmess":  "127.0.0.1:10004",
	"/upvless":  "127.0.0.1:10005",
	"/uptrojan": "127.0.0.1:10006",
}

// Keep bytes read beyond the header in the SAME reader for the raw stream.
func shimReadHeaders(reader *bufio.Reader) ([]byte, error) {
	var headers []byte
	for {
		part, err := reader.ReadSlice('\n')
		if len(headers)+len(part) > shimHeaderLimit {
			return nil, fmt.Errorf("HTTP header exceeds limit")
		}
		headers = append(headers, part...)
		if bytes.HasSuffix(headers, []byte("\r\n\r\n")) {
			return headers, nil
		}
		if err != nil && err != bufio.ErrBufferFull {
			return nil, err
		}
	}
}

func shimHeaderToken(value, token string) bool {
	for _, item := range strings.Split(value, ",") {
		if strings.EqualFold(strings.TrimSpace(item), token) {
			return true
		}
	}
	return false
}

func shimUpstreamRequest(request *http.Request) *http.Request {
	clean := &http.Request{
		Method: "GET", URL: &url.URL{Path: request.URL.Path}, Host: request.Host,
		Header: make(http.Header),
	}
	clean.Header.Set("Connection", "Upgrade")
	clean.Header.Set("Upgrade", "websocket")
	// Forward application metadata from standard upgrade requests to the Xray inbound.
	for name, values := range request.Header {
		if !shimApplicationHeader(name) || len(values) != 1 || len(values[0]) == 0 || len(values[0]) > 512 ||
			shimHeaderToken(strings.Join(request.Header.Values("Connection"), ","), name) {
			continue
		}
		if strings.IndexFunc(values[0], func(r rune) bool { return r < ' ' || r > '~' }) < 0 {
			clean.Header.Set(name, values[0])
		}
	}
	// Recent Xray clients check Sec-WebSocket-Accept even on HTTPUpgrade.
	for _, name := range []string{"Sec-WebSocket-Key", "Sec-WebSocket-Version"} {
		if value := request.Header.Get(name); value != "" {
			clean.Header.Set(name, value)
		}
	}
	// Nginx owns these headers. Preserve the existing trusted real-IP chain;
	// never replace X-Forwarded-For with this bridge's loopback address.
	if request.Header.Get("X-SC-Real-IP-Proxy") == "1" {
		clean.Header.Set("X-SC-Real-IP-Proxy", "1")
		clean.Header.Set("X-Forwarded-For", request.Header.Get("X-Forwarded-For"))
	}
	return clean
}

func shimApplicationHeader(name string) bool {
	name = strings.ToLower(name)
	if name == "user-agent" || name == "accept-language" {
		return true
	}
	const prefix = "x-1ftunnel-"
	if !strings.HasPrefix(name, prefix) {
		return false
	}
	suffix := name[len(prefix):]
	if len(suffix) == 0 || len(suffix) > 40 || suffix[0] == '-' {
		return false
	}
	for _, c := range suffix {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
			return false
		}
	}
	return true
}

// Remove exactly one marker at the beginning, including fragmented markers.
// A differing prefix (or a partial prefix at EOF) is ordinary protocol data.
func shimStripMagic(reader *bufio.Reader) ([]byte, error) {
	prefix := make([]byte, 0, len(shimMagic))
	for i := 0; i < len(shimMagic); i++ {
		value, err := reader.ReadByte()
		if err == io.EOF {
			return prefix, nil
		}
		if err != nil {
			return nil, err
		}
		prefix = append(prefix, value)
		if value != shimMagic[i] {
			return prefix, nil
		}
	}
	return nil, nil
}

func shimCloseWrite(conn net.Conn) {
	if tcp, ok := conn.(*net.TCPConn); ok {
		_ = tcp.CloseWrite()
	}
}

func shimHandle(downstream net.Conn, routes map[string]string) {
	defer downstream.Close()
	_ = downstream.SetDeadline(time.Now().Add(shimHandshakeTimeout))
	clientReader := bufio.NewReader(downstream)
	headers, err := shimReadHeaders(clientReader)
	if err != nil {
		return
	}
	request, err := http.ReadRequest(bufio.NewReader(bytes.NewReader(headers)))
	if err != nil {
		return
	}
	target, ok := routes[request.URL.Path]
	if !ok {
		_, _ = io.WriteString(downstream, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
		return
	}
	if request.Method != "GET" || !shimHeaderToken(request.Header.Get("Connection"), "upgrade") ||
		!strings.EqualFold(request.Header.Get("Upgrade"), "websocket") || request.ContentLength > 0 || len(request.TransferEncoding) > 0 {
		_, _ = io.WriteString(downstream, "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
		return
	}
	upstream, err := net.DialTimeout("tcp", target, shimHandshakeTimeout)
	if err != nil {
		_, _ = io.WriteString(downstream, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
		return
	}
	defer upstream.Close()
	_ = upstream.SetDeadline(time.Now().Add(shimHandshakeTimeout))
	if err := shimUpstreamRequest(request).Write(upstream); err != nil {
		return
	}
	serverReader := bufio.NewReader(upstream)
	responseHeaders, err := shimReadHeaders(serverReader)
	if err != nil {
		return
	}
	response, err := http.ReadResponse(bufio.NewReader(bytes.NewReader(responseHeaders)), request)
	if err != nil {
		return
	}
	if _, err = downstream.Write(responseHeaders); err != nil {
		return
	}
	if response.StatusCode != http.StatusSwitchingProtocols {
		// Include already-buffered error bodies without waiting for keepalive.
		_, _ = io.CopyN(downstream, serverReader, int64(serverReader.Buffered()))
		return
	}
	_ = downstream.SetDeadline(time.Time{})
	_ = upstream.SetDeadline(time.Time{})
	_ = downstream.SetReadDeadline(time.Now().Add(shimHandshakeTimeout))
	uploadDone := make(chan struct{})
	go func() {
		defer close(uploadDone)
		prefix, err := shimStripMagic(clientReader)
		_ = downstream.SetReadDeadline(time.Time{})
		if err == nil && len(prefix) > 0 {
			_, err = upstream.Write(prefix)
		}
		if err == nil {
			_, err = io.Copy(upstream, clientReader)
		}
		if err != nil {
			_ = upstream.Close()
			_ = downstream.Close()
			return
		}
		shimCloseWrite(upstream)
	}()
	// Start download immediately: server-first data must not wait for a marker.
	_, _ = io.Copy(downstream, serverReader)
	shimCloseWrite(downstream)
	select {
	case <-uploadDone:
	case <-time.After(time.Second):
	}
	_ = downstream.Close()
	_ = upstream.Close()
	<-uploadDone
}

func shimServe(listener net.Listener, routes map[string]string, maxConnections int) error {
	slots := make(chan struct{}, maxConnections)
	for {
		conn, err := listener.Accept()
		if err != nil {
			return err
		}
		select {
		case slots <- struct{}{}:
			if tcp, ok := conn.(*net.TCPConn); ok {
				_ = tcp.SetNoDelay(true)
				_ = tcp.SetKeepAlive(true)
				_ = tcp.SetKeepAlivePeriod(30 * time.Second)
			}
			go func() {
				defer func() { <-slots }()
				shimHandle(conn, routes)
			}()
		default:
			_ = conn.Close()
			// Catat (jarang-jarang) supaya slot penuh terlihat di journalctl.
			if n := atomic.AddInt64(&shimRejected, 1); n == 1 || n%100 == 0 {
				log.Printf("slot shim penuh (%d): %d koneksi ditolak sejak start", maxConnections, n)
			}
		}
	}
}

func main() {
	listener, err := net.Listen("tcp", shimListenAddress)
	if err != nil {
		log.Fatal(err)
	}
	defer listener.Close()
	log.Printf("HTTPUpgrade payload shim on %s (VMess/VLESS/Trojan)", shimListenAddress)
	log.Fatal(shimServe(listener, shimRoutes, shimMaxConnections))
}
XRAY_PAYLOAD_SHIM_GO
  if [[ ! -x "${APP_DIR}/bin/xray-payload-shim" ]] ||
     ! cmp -s "${work}/xray_payload_shim.go" "${APP_DIR}/go/xray_payload_shim.go"; then
    log "Build Go shim payload HTTPUpgrade (VMess/VLESS/Trojan)..."
    if ! GO111MODULE=off GOCACHE="${GOCACHE:-${XDG_CACHE_HOME:-${HOME:-/root}/.cache}/go-build}" \
      go build -ldflags "-s -w" -o "${work}/xray-payload-shim" "${work}/xray_payload_shim.go"; then
      rm -rf -- "${work}"
      log "Build shim gagal; konfigurasi Nginx sebelumnya dipertahankan."
      return 1
    fi
    if ! chmod 755 "${work}/xray-payload-shim" ||
       ! mv -f "${work}/xray-payload-shim" "${APP_DIR}/bin/xray-payload-shim" ||
       ! install -m 644 "${work}/xray_payload_shim.go" "${APP_DIR}/go/xray_payload_shim.go"; then
      rm -rf -- "${work}"
      return 1
    fi
    changed=1
  fi
  cat > "${work}/shim.service" <<EOF || { rm -rf -- "${work}"; return 1; }
[Unit]
Description=SC QPROJECT Xray HTTPUpgrade Payload Shim
After=network.target
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart=${APP_DIR}/bin/xray-payload-shim
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
TasksMax=256
# 2 fd per koneksi x 2048 slot + cadangan. Memori ~30-50 KB per koneksi aktif.
LimitNOFILE=8192
MemoryMax=256M

[Install]
WantedBy=multi-user.target
EOF
  if ! cmp -s "${work}/shim.service" /etc/systemd/system/sc-qproject-xray-payload-shim.service; then
    if ! install -m 644 "${work}/shim.service" /etc/systemd/system/sc-qproject-xray-payload-shim.service; then
      rm -rf -- "${work}"
      return 1
    fi
    changed=1
  fi
  rm -rf -- "${work}"
  systemctl daemon-reload || return 1
  systemctl enable sc-qproject-xray-payload-shim || return 1
  if [[ "${changed}" == "1" ]]; then
    systemctl restart sc-qproject-xray-payload-shim || return 1
  else
    systemctl start sc-qproject-xray-payload-shim || return 1
  fi
  for attempt in {1..10}; do
    sleep 1
    if systemctl is-active --quiet sc-qproject-xray-payload-shim && tcp_listener_present 10007; then
      return 0
    fi
  done
  log "Shim HTTPUpgrade belum siap di loopback :10007; konfigurasi Nginx sebelumnya dipertahankan."
  return 1
}

setup_nginx_and_cert() {
  setup_xray_payload_shim || return 1
  log "Setup Nginx vhost (80 only)..."
  mkdir -p /var/www/html
  local sshws_nginx_limit_conf sshws_nginx_limit_rules sshws_realip_nginx_map nginx_server_names
  local xray_realip_nginx_map xray_realip_ws_listener xray_realip_grpc_listener
  local xray_proxy_realip_headers xray_grpc_realip_headers nginx_ipv6_listen
  sshws_nginx_limit_conf=""
  sshws_nginx_limit_rules=""
  sshws_realip_nginx_map="$(build_sshws_realip_nginx_map)"
  xray_realip_nginx_map=""
  xray_realip_ws_listener=""
  xray_realip_grpc_listener=""
  xray_proxy_realip_headers=""
  xray_grpc_realip_headers=""
  XRAY_PUBLIC_HOST="$(build_xray_public_host)"
  nginx_server_names="$(build_nginx_server_names)"
  if flag_enabled "${SSHWS_NGINX_LIMIT_ENABLE:-1}"; then
    sshws_nginx_limit_conf=$(cat <<EOF_LIMIT
map \$sc_sshws_real_ip \$sc_sshws_limit_key {
    "" \$binary_remote_addr;
    default \$sc_sshws_real_ip;
}
# Klien WebSocket asli (Sec-WebSocket-Key) adalah Xray multi path yang
# membuka satu koneksi per aplikasi. Kunci kosong = tidak dihitung, sama
# seperti location /vmess, /vless, dan /trojan yang tidak dibatasi.
map \$http_sec_websocket_key \$sc_sshws_limit_scope {
    "" \$sc_sshws_limit_key;
    default "";
}
limit_req_zone \$sc_sshws_limit_scope zone=sc_sshws_req:10m rate=${SSHWS_NGINX_LIMIT_RATE};
limit_conn_zone \$sc_sshws_limit_scope zone=sc_sshws_conn:10m;

EOF_LIMIT
)
    sshws_nginx_limit_rules=$(cat <<EOF_LIMIT
        limit_req zone=sc_sshws_req burst=${SSHWS_NGINX_LIMIT_BURST} nodelay;
        limit_conn sc_sshws_conn ${SSHWS_NGINX_LIMIT_CONN};
        limit_req_status 429;
        limit_conn_status 429;
EOF_LIMIT
)
  fi
  if flag_enabled "${XRAY_REAL_IP_ENABLE:-0}"; then
    xray_realip_nginx_map=$(cat <<'EOF_REALIP'
map $sc_sshws_real_ip $sc_xray_real_ip {
    default $sc_sshws_real_ip;
}
EOF_REALIP
)
    xray_realip_ws_listener="    listen 127.0.0.1:8080 proxy_protocol;"
    xray_realip_grpc_listener="    listen 127.0.0.1:8082 proxy_protocol http2;"
    xray_proxy_realip_headers=$(cat <<'EOF_REALIP'
        proxy_set_header X-Forwarded-For $sc_xray_real_ip;
        proxy_set_header X-SC-Real-IP-Proxy "1";
EOF_REALIP
)
    xray_grpc_realip_headers=$(cat <<'EOF_REALIP'
        grpc_set_header X-Forwarded-For $sc_xray_real_ip;
        grpc_set_header X-SC-Real-IP-Proxy "1";
EOF_REALIP
)
  fi
  nginx_ipv6_listen=""
  if ipv6_supported; then
    nginx_ipv6_listen="    listen [::]:80;"
  else
    log "IPv6 tidak tersedia di VPS ini. Nginx listen IPv4 saja (port 80)."
  fi
  nginx_vhost_backup="/var/lib/sc-qproject/backup/nginx/sc-qproject.conf.pre-$(date +%s)"
  nginx_conf_backup="/var/lib/sc-qproject/backup/nginx/nginx.conf.pre-$(date +%s)"
  mkdir -p /var/lib/sc-qproject/backup/nginx 2>/dev/null || true
  if [[ -e /etc/nginx/sites-available/sc-qproject.conf ]]; then
    cp -a /etc/nginx/sites-available/sc-qproject.conf "${nginx_vhost_backup}" 2>/dev/null || true
  fi
  cp -a /etc/nginx/nginx.conf "${nginx_conf_backup}" 2>/dev/null || true
  cat > /etc/nginx/sites-available/sc-qproject.conf <<EOF
${sshws_realip_nginx_map}
${sshws_nginx_limit_conf}
${xray_realip_nginx_map}

server {
    listen 80;
${nginx_ipv6_listen}
    listen 127.0.0.1:8083 proxy_protocol;
${xray_realip_ws_listener}
    server_name ${nginx_server_names};
    keepalive_timeout 30;

    location /.well-known/acme-challenge/ { root /var/www/html; }


    location = /cdn-cgi/trace {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:2082;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-SC-SSHWS-IP \$sc_sshws_real_ip;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /vps/ {
        proxy_pass http://127.0.0.1:${API_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }

    include /etc/nginx/snippets/sc-qproject-api-docs.conf;

    location /vmess {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:10001;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /yourbug {
        access_log off;
        proxy_redirect off;
        rewrite ^ /vmess break;
        proxy_pass http://127.0.0.1:10001;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /vless {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:10002;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /yourbug/vless {
        access_log off;
        proxy_redirect off;
        rewrite ^ /vless break;
        proxy_pass http://127.0.0.1:10002;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /trojan {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:10003;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /upvmess {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:10007;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /upvless {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:10007;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location /uptrojan {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:10007;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    # XHTTP VLESS lewat HTTP/1.1: non-TLS port 80 dan TLS dengan ALPN http/1.1.
    # Unduhan (GET panjang) dan unggahan (POST) harus mengalir tanpa buffer.
    # Inbound hanya ada bila XRAY_XHTTP_ENABLE=1.
    location /xhvless {
        access_log off;
        proxy_redirect off;
        proxy_pass http://127.0.0.1:12002;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_request_buffering off;
        proxy_buffering off;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
    }

    location /vmess-grpc {
        access_log off;
        grpc_set_header Host \$host;
${xray_grpc_realip_headers}
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        grpc_pass grpc://127.0.0.1:11001;
    }

    location /vless-grpc {
        access_log off;
        grpc_set_header Host \$host;
${xray_grpc_realip_headers}
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        grpc_pass grpc://127.0.0.1:11002;
    }

    location /trojan-grpc {
        access_log off;
        grpc_set_header Host \$host;
${xray_grpc_realip_headers}
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        grpc_pass grpc://127.0.0.1:11003;
    }

    location /yourbug/trojan {
        access_log off;
        proxy_redirect off;
        rewrite ^ /trojan break;
        proxy_pass http://127.0.0.1:10003;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
${xray_proxy_realip_headers}
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location ~ ^/(ssh-ws|ws|ws-ssh|ssh)$ {
        access_log off;
${sshws_nginx_limit_rules}
        proxy_redirect off;
        proxy_pass http://127.0.0.1:2082;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-SC-SSHWS-IP \$sc_sshws_real_ip;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }

    location / {
        access_log off;
${sshws_nginx_limit_rules}
        proxy_redirect off;
        proxy_pass http://127.0.0.1:2082;
        proxy_http_version 1.1;
        proxy_method GET;
        proxy_set_header Upgrade "websocket";
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-SC-SSHWS-IP \$sc_sshws_real_ip;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_connect_timeout 60s;
        proxy_buffering off;
    }
}

server {
    listen 127.0.0.1:8081 http2;
${xray_realip_grpc_listener}
    server_name _;

    include /etc/nginx/snippets/sc-qproject-api-docs.conf;

    # Browser memakai HTTP/2 (ALPN h2), dan HAProxy mengarahkan semua koneksi
    # h2 ke backend gRPC ini. Tanpa location /vps/ di sini, halaman web yang
    # dilayani API (mis. /vps/backup-ui) selalu jatuh ke "location /" dan
    # balasannya 404 dari nginx, padahal lewat HTTP/1.1 normal saja.
    location /vps/ {
        proxy_pass http://127.0.0.1:${API_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }

    location /vmess-grpc {
        access_log off;
        grpc_set_header Host \$host;
${xray_grpc_realip_headers}
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        grpc_pass grpc://127.0.0.1:11001;
    }

    location /vless-grpc {
        access_log off;
        grpc_set_header Host \$host;
${xray_grpc_realip_headers}
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        grpc_pass grpc://127.0.0.1:11002;
    }

    location /trojan-grpc {
        access_log off;
        grpc_set_header Host \$host;
${xray_grpc_realip_headers}
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        grpc_pass grpc://127.0.0.1:11003;
    }

    # XHTTP VLESS (stream-up lewat H2). Inbound hanya ada bila XRAY_XHTTP_ENABLE=1.
    location /xhvless {
        access_log off;
        grpc_set_header Host \$host;
${xray_grpc_realip_headers}
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        grpc_pass grpc://127.0.0.1:12002;
    }

    location / {
        return 404;
    }
}
EOF

  if declare -F prepare_api_docs_site >/dev/null 2>&1; then
    prepare_api_docs_site || true
  else
    mkdir -p /etc/nginx/snippets
    cat > /etc/nginx/snippets/sc-qproject-api-docs.conf <<'EOF'
# SC QPROJECT API docs disabled
location = /docs {
    return 404;
}

location ^~ /docs/ {
    return 404;
}
EOF
  fi
  ln -sf /etc/nginx/sites-available/sc-qproject.conf /etc/nginx/sites-enabled/sc-qproject.conf
  rm -f /etc/nginx/sites-enabled/default
  disable_broken_foreign_nginx_confs
  tune_nginx_capacity
  if nginx -t; then
    systemctl enable nginx
    if systemctl is-active --quiet nginx; then
      systemctl reload nginx
    else
      systemctl start nginx
    fi
  else
    log "ERROR: nginx -t gagal. Mengembalikan konfigurasi Nginx sebelumnya; nginx TIDAK di-reload/start."
    rm -f /etc/nginx/sites-enabled/sc-qproject.conf
    if [[ -n "${nginx_vhost_backup:-}" && -f "${nginx_vhost_backup}" ]]; then
      cp -a "${nginx_vhost_backup}" /etc/nginx/sites-available/sc-qproject.conf
      ln -sf /etc/nginx/sites-available/sc-qproject.conf /etc/nginx/sites-enabled/sc-qproject.conf
    else
      rm -f /etc/nginx/sites-available/sc-qproject.conf
    fi
    if [[ -n "${nginx_conf_backup:-}" && -f "${nginx_conf_backup}" ]]; then
      cp -a "${nginx_conf_backup}" /etc/nginx/nginx.conf
    fi
    log "Detail: jalankan nginx -t secara manual untuk melihat pesan error lengkapnya."
    return 1
  fi

  if ! issue_letsencrypt_cert; then
    log "Let's Encrypt gagal. Lanjut tanpa TLS 443 (haproxy belum diaktifkan)."
  fi
}
