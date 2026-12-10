#!/usr/bin/env bash
set -e
PANEL_PORT=7010
USERNAME="admin"
PASSWORD="yao581581"
PANEL_VERSION="v3.12.0"
INSTALL_SCRIPT_URL="https://raw.githubusercontent.com/MHSanaei/3x-ui/${PANEL_VERSION}/install.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/config.json"
read -r -d '' DEFAULT_CONFIG_JSON << 'JSONEOF' || true
{
  "log": {
    "loglevel": "none"
  },
  "inbounds": [
    {
      "tag": "inbound-443",
      "port": 443,
      "listen": "0.0.0.0",
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "9e264d67-fe47-4d2f-b55e-731a12e46a30",
            "flow": "xtls-rprx-vision"
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "target": "dash.cloudflare.com:443",
          "xver": 0,
          "serverNames": [
            "dash.cloudflare.com"
          ],
          "privateKey": "SBznh0LAR5I-Xo2XDMAJrCC_UoS1Wb7gjycfKTFyZmA",
          "shortIds": [
            "abcdef12",
            "abcdef22"
          ]
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic",
          "fakedns"
        ],
        "metadataOnly": false,
        "routeOnly": false
      }
    },
    {
      "tag": "inbound-8443",
      "port": 8443,
      "listen": "0.0.0.0",
      "protocol": "hysteria",
      "settings": {
        "version": 2,
        "clients": [
          {
            "auth": "9e264d67-fe47-4d2f-b55e-731a12e46a30"
          }
        ]
      },
      "streamSettings": {
        "network": "hysteria",
        "security": "tls",
        "hysteriaSettings": {
          "version": 2,
          "udpIdleTimeout": 60,
          "masquerade": {
            "type": "proxy",
            "url": "https://www.bing.com",
            "rewriteHost": true
          }
        },
        "tlsSettings": {
          "serverName": "www.bing.com",
          "alpn": [
            "h3"
          ],
          "certificates": [
            {
              "certificateFile": "/etc/x-ui/hysteria_cert.crt",
              "keyFile": "/etc/x-ui/hysteria_private.key",
              "ocspStapling": 0,
              "oneTimeLoading": false,
              "usage": "encipherment",
              "buildChain": false
            }
          ],
          "settings": {
            "fingerprint": "",
            "pinnedPeerCertSha256": [
              "ba515ecab2b16e232f66d7f504415833f3669605c4c416f957906156e75e8cd6"
            ]
          }
        },
        "finalmask": {
          "udp": [
            {
              "type": "salamander",
              "settings": {
                "password": "wGW1duwjo7gWV0F4aqJu44jJBG4ELk3WNgbs3ATJu3M"
              }
            }
          ],
          "quicParams": {
            "congestion": "bbr",
            "initStreamReceiveWindow": 16777216,
            "maxStreamReceiveWindow": 16777216,
            "initConnectionReceiveWindow": 33554432,
            "maxConnectionReceiveWindow": 33554432
          }
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic",
          "fakedns"
        ],
        "metadataOnly": false,
        "routeOnly": false
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct",
      "settings": {
        "domainStrategy": "UseIPv4"
      }
    }
  ]
}
JSONEOF
if [ "$(id -u)" -ne 0 ]; then
  echo "请使用 root 用户运行此脚本：sudo bash $0"
  exit 1
fi
find_xui_bin() {
  local bin_candidates=("3x-ui" "/usr/local/3x-ui/3x-ui" "/usr/bin/3x-ui" "/usr/local/x-ui/x-ui" "x-ui")
  XUI_BIN=""
  for bin in "${bin_candidates[@]}"; do
    if command -v "$bin" >/dev/null 2>&1 || [ -x "$bin" ]; then
      XUI_BIN="$bin"
      break
    fi
  done
}
find_db_file() {
  local db_candidates=("/etc/x-ui/x-ui.db" "/usr/local/x-ui/bin/x-ui.db" "/usr/local/3x-ui/bin/x-ui.db")
  DB_FILE=""
  for db in "${db_candidates[@]}"; do
    if [ -f "$db" ]; then
      DB_FILE="$db"
      break
    fi
  done
}
find_xray_bin() {
  XRAY_BIN=""
  for candidate in /usr/local/x-ui/bin/xray-linux-* /usr/local/3x-ui/bin/xray-linux-* /usr/local/x-ui/bin/xray /usr/local/3x-ui/bin/xray; do
    if [ -x "$candidate" ]; then
      XRAY_BIN="$candidate"
      break
    fi
  done
  if [ -z "$XRAY_BIN" ] && command -v xray >/dev/null 2>&1; then
    XRAY_BIN="$(command -v xray)"
  fi
}
load_panel_conn_info() {
  PANEL_ACTIVE_PORT="$PANEL_PORT"
  PANEL_SCHEME="http"
  PANEL_HOST="127.0.0.1"
  WEB_BASE_PATH="/"
  if [ -n "$DB_FILE" ] && [ -f "$DB_FILE" ] && command -v sqlite3 >/dev/null 2>&1; then
    local db_port db_path db_cert db_key db_listen
    db_port=$(sqlite3 "$DB_FILE" "SELECT value FROM settings WHERE key = 'webPort';" 2>/dev/null || echo "")
    if [[ "$db_port" =~ ^[0-9]+$ ]] && [ "$db_port" -gt 0 ] && [ "$db_port" -le 65535 ]; then
      PANEL_ACTIVE_PORT="$db_port"
    fi
    db_path=$(sqlite3 "$DB_FILE" "SELECT value FROM settings WHERE key = 'webBasePath';" 2>/dev/null || echo "")
    if [ -n "$db_path" ]; then
      WEB_BASE_PATH="$db_path"
    fi
    db_cert=$(sqlite3 "$DB_FILE" "SELECT value FROM settings WHERE key = 'webCertFile';" 2>/dev/null || echo "")
    db_key=$(sqlite3 "$DB_FILE" "SELECT value FROM settings WHERE key = 'webKeyFile';" 2>/dev/null || echo "")
    if [ -n "$db_cert" ] && [ -n "$db_key" ]; then
      PANEL_SCHEME="https"
    fi
    db_listen=$(sqlite3 "$DB_FILE" "SELECT value FROM settings WHERE key = 'webListen';" 2>/dev/null || echo "")
    if [ -n "$db_listen" ] && [ "$db_listen" != "0.0.0.0" ] && [ "$db_listen" != "::" ]; then
      PANEL_HOST="$db_listen"
    fi
  fi
  case "$WEB_BASE_PATH" in
    /*) ;;
    *) WEB_BASE_PATH="/$WEB_BASE_PATH" ;;
  esac
  case "$WEB_BASE_PATH" in
    */) ;;
    *) WEB_BASE_PATH="$WEB_BASE_PATH/" ;;
  esac
  PANEL_BASE_URL="${PANEL_SCHEME}://${PANEL_HOST}:${PANEL_ACTIVE_PORT}${WEB_BASE_PATH}"
}
restart_xui_service() {
  systemctl restart x-ui >/dev/null 2>&1 || service x-ui restart >/dev/null 2>&1 || "$XUI_BIN" restart >/dev/null 2>&1 || true
}
wait_for_panel() {
  local url="${PANEL_BASE_URL:-http://127.0.0.1:${PANEL_PORT}${WEB_BASE_PATH}}"
  local i=0
  while [ "$i" -lt 20 ]; do
    local code
    code=$(curl -sk -o /dev/null -w "%{http_code}" "$url" || true)
    if [ -n "$code" ] && [ "$code" != "000" ]; then
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}
read -r -d '' PY_HTTP_LIB << 'PYEOF' || true
import copy
import http.cookiejar
import ipaddress
import json
import os
import re
import socket
import ssl
import struct
import subprocess
import urllib.error
import urllib.parse
import urllib.request
class PanelClient:
    def __init__(self, base_url, cookie_file=""):
        self.base_url = base_url
        self.cookie_file = cookie_file
        if cookie_file:
            self.jar = http.cookiejar.MozillaCookieJar(cookie_file)
            if os.path.isfile(cookie_file) and os.path.getsize(cookie_file) > 0:
                try:
                    self.jar.load(ignore_discard=True, ignore_expires=True)
                except Exception:
                    pass
        else:
            self.jar = http.cookiejar.CookieJar()
        ctx = ssl._create_unverified_context()
        self.opener = urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx), urllib.request.HTTPCookieProcessor(self.jar))
        self.csrf_token = ""
    def _save_cookies(self):
        if self.cookie_file and isinstance(self.jar, http.cookiejar.MozillaCookieJar):
            self.jar.save(ignore_discard=True, ignore_expires=True)
    def fetch_csrf(self):
        token = ""
        req = urllib.request.Request(f"{self.base_url}csrf-token", headers={"Accept": "application/json", "Accept-Encoding": "identity"}, method="GET")
        try:
            with self.opener.open(req, timeout=10) as resp:
                hdr = resp.headers.get("X-CSRF-Token") or resp.headers.get("x-csrf-token")
                if hdr:
                    token = hdr.strip()
                raw = resp.read().decode("utf-8", errors="ignore").strip()
                if not token and raw:
                    parsed = json.loads(raw)
                    if isinstance(parsed, dict) and isinstance(parsed.get("obj"), str):
                        token = parsed["obj"].strip()
        except Exception:
            pass
        if token:
            self.csrf_token = token
        self._save_cookies()
        return self.csrf_token
    def request_json(self, path, payload=None, form_data=None, method=None, retry_csrf=True):
        if payload is not None:
            data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            content_type = "application/json"
            req_method = method or "POST"
        elif form_data is not None:
            data = urllib.parse.urlencode(form_data).encode("utf-8")
            content_type = "application/x-www-form-urlencoded; charset=UTF-8"
            req_method = method or "POST"
        else:
            data = None
            content_type = ""
            req_method = method or "GET"
        if req_method in ("POST", "PUT", "DELETE") and not self.csrf_token:
            self.fetch_csrf()
        headers = {"Accept": "application/json", "Accept-Encoding": "identity"}
        if content_type:
            headers["Content-Type"] = content_type
        if self.csrf_token:
            headers["X-CSRF-Token"] = self.csrf_token
        req = urllib.request.Request(f"{self.base_url}{path}", data=data, headers=headers, method=req_method)
        try:
            with self.opener.open(req, timeout=20) as resp:
                hdr = resp.headers.get("X-CSRF-Token") or resp.headers.get("x-csrf-token")
                if hdr:
                    self.csrf_token = hdr.strip()
                self._save_cookies()
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            if e.code == 403 and retry_csrf:
                self.fetch_csrf()
                return self.request_json(path, payload=payload, form_data=form_data, method=req_method, retry_csrf=False)
            err_body = ""
            try:
                err_body = e.read().decode("utf-8", errors="ignore").strip()
            except Exception:
                pass
            if err_body:
                raise RuntimeError(f"HTTP {e.code} ({path}): {err_body}")
            raise
    def login(self, username, password):
        self.fetch_csrf()
        res = self.request_json("login", payload={"username": username, "password": password})
        if res.get("success"):
            self.fetch_csrf()
            self._save_cookies()
            return True
        return False
    def get_xray_setting(self):
        api_prefix = "panel/api/xray"
        xray_res = self.request_json(f"{api_prefix}/", method="POST")
        if not xray_res.get("success"):
            raise RuntimeError(xray_res.get("msg", "获取 Xray 模板失败"))
        obj = xray_res.get("obj") or {}
        outbound_test_url = obj.get("outboundTestUrl", "") if isinstance(obj, dict) else ""
        raw_xs = obj.get("xraySetting") if isinstance(obj, dict) else obj
        xs = json.loads(raw_xs) if isinstance(raw_xs, str) else (dict(raw_xs) if isinstance(raw_xs, dict) else {})
        while isinstance(xs, dict) and "xraySetting" in xs and isinstance(xs["xraySetting"], (dict, str)):
            inner = xs["xraySetting"]
            xs = json.loads(inner) if isinstance(inner, str) else inner
        return xs, outbound_test_url, api_prefix
    def update_xray_setting(self, xs, outbound_test_url="", api_prefix="panel/api/xray"):
        update_payload = {"xraySetting": json.dumps(xs, ensure_ascii=False, indent=2)}
        if outbound_test_url:
            update_payload["outboundTestUrl"] = outbound_test_url
        upd_res = self.request_json(f"{api_prefix}/update", form_data=update_payload)
        if not upd_res.get("success"):
            raise RuntimeError(upd_res.get("msg", "更新 Xray 配置失败"))
def parse_sk5_spec(raw):
    text = (raw or "").strip()
    if not text:
        raise ValueError("SOCKS5 地址不能为空")
    lower = text.lower()
    if lower.startswith("socks5://"):
        body = text[9:]
    elif lower.startswith("socks://"):
        body = text[8:]
    elif "://" in text:
        u = urllib.parse.urlparse(text)
        host = u.hostname or ""
        port = str(u.port or "")
        user = urllib.parse.unquote(u.username or "")
        password = urllib.parse.unquote(u.password or "")
        if not host:
            raise ValueError("无效的 SOCKS5 地址")
        return host, port, user, password
    else:
        body = text
    host = ""
    port = ""
    user = ""
    password = ""
    if "@" in body:
        auth_part, addr_part = body.rsplit("@", 1)
        if ":" in auth_part:
            user, password = auth_part.split(":", 1)
        else:
            user = auth_part
        user = urllib.parse.unquote(user)
        password = urllib.parse.unquote(password)
        if addr_part.startswith("[") and "]:" in addr_part:
            host, port = addr_part[1:].split("]:", 1)
        elif ":" in addr_part:
            host, port = addr_part.rsplit(":", 1)
        else:
            host = addr_part.strip("[]")
    elif body.startswith("[") and "]:" in body:
        end_idx = body.index("]:")
        host = body[1:end_idx]
        rest = body[end_idx + 2:]
        rest_parts = rest.split(":", 2)
        if len(rest_parts) == 1:
            port = rest_parts[0]
        elif len(rest_parts) >= 3:
            port, user, password = rest_parts[0], rest_parts[1], rest_parts[2]
        else:
            port = rest
    else:
        parts = body.split(":", 3)
        if len(parts) == 1:
            host = body.strip("[]")
        elif len(parts) == 2:
            host, port = parts[0].strip("[]"), parts[1]
        elif len(parts) == 4 and parts[1].isdigit():
            host, port, user, password = parts[0].strip("[]"), parts[1], parts[2], parts[3]
        else:
            host = body
    if not host:
        raise ValueError("无效的 SOCKS5 地址")
    return host, port, user, password
def xray_supports_target_strategy(xray_bin=""):
    if not xray_bin:
        return True
    try:
        out = subprocess.check_output([xray_bin, "version"], stderr=subprocess.STDOUT, text=True, timeout=5)
        m = re.search(r"Xray\s+(\d+)\.(\d+)\.(\d+)", out)
        if m:
            ver = (int(m.group(1)), int(m.group(2)), int(m.group(3)))
            return ver >= (25, 9, 5)
    except Exception:
        pass
    return True
def build_sk5_outbound(host, port, user="", password="", tag="", with_target_strategy=True):
    port_num = int(port)
    if port_num < 1 or port_num > 65535:
        raise ValueError(f"无效的端口: {port}")
    server_obj = {"address": host, "port": port_num}
    if user or password:
        server_obj["users"] = [{"user": user, "pass": password, "level": 0}]
    ob = {
        "tag": tag or f"sk5-{port_num}",
        "protocol": "socks",
        "settings": {"servers": [server_obj]},
        "streamSettings": {"sockopt": {"tcpNoDelay": True}},
    }
    if with_target_strategy:
        ob["targetStrategy"] = "AsIs"
    return ob
def normalize_config_outbounds(raw_outbounds, with_target_strategy=True):
    result = []
    for item in raw_outbounds:
        if isinstance(item, str):
            host, port, user, password = parse_sk5_spec(item)
            result.append((build_sk5_outbound(host, port, user, password, with_target_strategy=with_target_strategy), False))
        elif isinstance(item, dict):
            spec = item.get("sk5") or item.get("socks")
            is_default = bool(item.get("default"))
            if isinstance(spec, str) and spec.strip():
                host, port, user, password = parse_sk5_spec(spec)
                result.append((build_sk5_outbound(host, port, user, password, item.get("tag", ""), with_target_strategy=with_target_strategy), is_default))
            else:
                cleaned = {k: v for k, v in item.items() if k != "default"}
                result.append((cleaned, is_default))
    return result
def _recv_exact(sock, size):
    buf = bytearray()
    while len(buf) < size:
        chunk = sock.recv(size - len(buf))
        if not chunk:
            raise RuntimeError("SOCKS5 连接意外关闭")
        buf.extend(chunk)
    return bytes(buf)
def _socks5_connect(host, port, user="", password="", timeout=6):
    sock = socket.create_connection((host, int(port)), timeout=timeout)
    try:
        if user or password:
            sock.sendall(b"\x05\x02\x00\x02")
        else:
            sock.sendall(b"\x05\x01\x00")
        ver, method = _recv_exact(sock, 2)
        if ver != 5:
            raise RuntimeError("目标服务不是 SOCKS5 协议")
        if method == 0xFF:
            raise RuntimeError("SOCKS5 认证方式被服务端拒绝")
        if method == 0x02:
            u_b = (user or "").encode("utf-8")
            p_b = (password or "").encode("utf-8")
            if len(u_b) > 255 or len(p_b) > 255:
                raise RuntimeError("SOCKS5 用户名或密码过长")
            sock.sendall(bytes([1, len(u_b)]) + u_b + bytes([len(p_b)]) + p_b)
            auth_ver, status = _recv_exact(sock, 2)
            if auth_ver != 1 or status != 0:
                raise RuntimeError("SOCKS5 用户名或密码认证失败")
        elif method != 0x00:
            raise RuntimeError(f"不支持的 SOCKS5 认证方式: {method}")
        return sock
    except Exception:
        sock.close()
        raise
def _read_socks5_reply(sock):
    hdr = _recv_exact(sock, 4)
    if hdr[0] != 5:
        raise RuntimeError("无效的 SOCKS5 响应头")
    rep, atyp = hdr[1], hdr[3]
    if atyp == 1:
        bnd_addr = socket.inet_ntop(socket.AF_INET, _recv_exact(sock, 4))
    elif atyp == 4:
        bnd_addr = socket.inet_ntop(socket.AF_INET6, _recv_exact(sock, 16))
    elif atyp == 3:
        ln = _recv_exact(sock, 1)[0]
        bnd_addr = _recv_exact(sock, ln).decode("utf-8", errors="ignore")
    else:
        raise RuntimeError(f"未知的 SOCKS5 地址类型: {atyp}")
    bnd_port = struct.unpack("!H", _recv_exact(sock, 2))[0]
    return rep, bnd_addr, bnd_port
def _is_valid_ip_text(val):
    try:
        ipaddress.ip_address((val or "").strip())
        return True
    except Exception:
        return False
def probe_sk5_proxy(host, port, user="", password=""):
    res = {"tcp_ok": False, "auth_ok": False, "udp_ok": False, "udp_detail": "未检测", "exit_ip": "", "error": ""}
    try:
        s = _socks5_connect(host, port, user, password, timeout=6)
        s.close()
        res["tcp_ok"] = True
        res["auth_ok"] = True
    except Exception as e:
        res["error"] = str(e)
        return res
    for target_host, target_port, req_path in (("api.ipify.org", 80, "/"), ("icanhazip.com", 80, "/"), ("ifconfig.me", 80, "/ip")):
        conn = None
        try:
            conn = _socks5_connect(host, port, user, password, timeout=6)
            host_b = target_host.encode("ascii")
            conn.sendall(b"\x05\x01\x00\x03" + bytes([len(host_b)]) + host_b + struct.pack("!H", target_port))
            rep, _, _ = _read_socks5_reply(conn)
            if rep != 0:
                continue
            http_req = f"GET {req_path} HTTP/1.1\r\nHost: {target_host}\r\nUser-Agent: curl/8.0\r\nConnection: close\r\n\r\n".encode("ascii")
            conn.sendall(http_req)
            chunks = []
            while True:
                data = conn.recv(4096)
                if not data:
                    break
                chunks.append(data)
            raw_resp = b"".join(chunks).decode("utf-8", errors="ignore")
            body = raw_resp.split("\r\n\r\n", 1)[1].strip() if "\r\n\r\n" in raw_resp else raw_resp.strip()
            candidate = body.splitlines()[0].strip() if body else ""
            if _is_valid_ip_text(candidate):
                res["exit_ip"] = candidate
                break
        except Exception:
            pass
        finally:
            if conn:
                try:
                    conn.close()
                except Exception:
                    pass
    ctrl = None
    udp_sock = None
    try:
        ctrl = _socks5_connect(host, port, user, password, timeout=5)
        if ctrl.family == socket.AF_INET6:
            ctrl.sendall(b"\x05\x03\x00\x04" + b"\x00" * 16 + b"\x00\x00")
        else:
            ctrl.sendall(b"\x05\x03\x00\x01" + b"\x00\x00\x00\x00\x00\x00")
        rep, bnd_addr, bnd_port = _read_socks5_reply(ctrl)
        if rep != 0 or bnd_port == 0:
            res["udp_detail"] = f"服务端拒绝 UDP ASSOCIATE (REP={rep})"
        else:
            peer_ip = ctrl.getpeername()[0]
            relay_ip = bnd_addr
            try:
                ip_obj = ipaddress.ip_address(bnd_addr)
                if ip_obj.is_unspecified or (ip_obj.is_private and not ipaddress.ip_address(peer_ip).is_private):
                    relay_ip = peer_ip
            except Exception:
                relay_ip = peer_ip
            af = socket.AF_INET6 if ":" in relay_ip else socket.AF_INET
            udp_sock = socket.socket(af, socket.SOCK_DGRAM)
            udp_sock.settimeout(2.5)
            dns_query = b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x07example\x03com\x00\x00\x01\x00\x01"
            udp_pkt = b"\x00\x00\x00\x01" + socket.inet_aton("1.1.1.1") + struct.pack("!H", 53) + dns_query
            udp_sock.sendto(udp_pkt, (relay_ip, bnd_port))
            recv_pkt, _ = udp_sock.recvfrom(2048)
            if len(recv_pkt) > 10 and b"\x12\x34" in recv_pkt:
                res["udp_ok"] = True
                res["udp_detail"] = "支持 UDP 转发 (DNS 回包验证通过)"
            else:
                res["udp_detail"] = "UDP 回包格式异常"
    except socket.timeout:
        res["udp_detail"] = "不支持 UDP 或 UDP 数据包被丢弃/超时"
    except Exception as e:
        res["udp_detail"] = f"UDP 检测失败 ({e})"
    finally:
        for sk in (udp_sock, ctrl):
            if sk:
                try:
                    sk.close()
                except Exception:
                    pass
    return res
def ensure_sniffing_dict(raw_sniff):
    sniff = json.loads(raw_sniff) if isinstance(raw_sniff, str) and raw_sniff.strip() else (copy.deepcopy(raw_sniff) if isinstance(raw_sniff, dict) else {})
    before = copy.deepcopy(sniff)
    sniff["enabled"] = True
    sniff["metadataOnly"] = False
    sniff["routeOnly"] = False
    cur_dest = sniff.get("destOverride")
    dest_list = list(cur_dest) if isinstance(cur_dest, list) else []
    for proto in ("http", "tls", "quic", "fakedns"):
        if proto not in dest_list:
            dest_list.append(proto)
    sniff["destOverride"] = dest_list
    return sniff, sniff != before
def ensure_bound_inbounds_ready(client, inbounds, selected_indices):
    idx_item_map = {}
    for idx, item in enumerate(inbounds, start=1):
        if isinstance(item, dict):
            idx_item_map[str(idx)] = item
    bound_tags = []
    unbound_labels = []
    selected_set = set()
    for part in selected_indices:
        if part in idx_item_map and part not in selected_set:
            selected_set.add(part)
            item = idx_item_map[part]
            cur_tag = (item.get("tag") or "").strip()
            target_tag = cur_tag or f"inbound-{item.get('port', '')}"
            sniff, sniff_changed = ensure_sniffing_dict(item.get("sniffing"))
            if (not cur_tag or sniff_changed) and item.get("id"):
                ex_settings = item.get("settings")
                ex_stream = item.get("streamSettings")
                upd_payload = {
                    "id": item["id"],
                    "up": item.get("up", 0),
                    "down": item.get("down", 0),
                    "total": item.get("total", 0),
                    "remark": item.get("remark") or target_tag,
                    "enable": item.get("enable", True),
                    "expiryTime": item.get("expiryTime", 0),
                    "listen": item.get("listen", ""),
                    "port": int(item.get("port", 0)),
                    "protocol": item.get("protocol", ""),
                    "settings": ex_settings if isinstance(ex_settings, str) else json.dumps(ex_settings or {}, ensure_ascii=False),
                    "streamSettings": ex_stream if isinstance(ex_stream, str) else json.dumps(ex_stream or {}, ensure_ascii=False),
                    "sniffing": json.dumps(sniff, ensure_ascii=False),
                    "tag": target_tag,
                }
                upd_res = client.request_json(f"panel/api/inbounds/update/{item['id']}", payload=upd_payload)
                if not upd_res.get("success"):
                    raise RuntimeError(f"更新入站 {target_tag} 的防泄漏配置失败: {upd_res.get('msg', '未知错误')}")
            if target_tag not in bound_tags:
                bound_tags.append(target_tag)
    for idx, item in enumerate(inbounds, start=1):
        if isinstance(item, dict) and str(idx) not in selected_set:
            u_tag = (item.get("tag") or f"inbound-{item.get('port', '')}").strip()
            u_remark = (item.get("remark") or u_tag).strip()
            unbound_labels.append(f"{u_remark}({u_tag})")
    return bound_tags, unbound_labels
def apply_bound_sk5_rules(routing, bound_tags, sk5_tag, udp_mode="block_quic"):
    if not isinstance(routing, dict):
        routing = {"domainStrategy": "AsIs", "rules": []}
    cur_ds = (routing.get("domainStrategy") or "").strip()
    ds_adjusted = False
    if not cur_ds:
        routing["domainStrategy"] = "AsIs"
    elif cur_ds == "IPOnDemand":
        routing["domainStrategy"] = "IPIfNonMatch"
        ds_adjusted = True
    rules = routing.get("rules")
    if not isinstance(rules, list):
        rules = []
    bound_set = set(bound_tags)
    system_rules = []
    other_rules = []
    for rule in rules:
        if not isinstance(rule, dict):
            continue
        inb_list = rule.get("inboundTag")
        is_api = rule.get("outboundTag") == "api"
        is_global_private = (
            rule.get("outboundTag") == "blocked"
            and not inb_list
            and "geoip:private" in (rule.get("ip") or [])
        )
        if is_api or is_global_private:
            system_rules.append(rule)
            continue
        if isinstance(inb_list, list):
            remaining = [t for t in inb_list if t not in bound_set]
            if not remaining:
                continue
            if len(remaining) != len(inb_list):
                rule = dict(rule)
                rule["inboundTag"] = remaining
        other_rules.append(rule)
    bound_rules = [
        {"type": "field", "inboundTag": list(bound_tags), "domain": ["localhost", "domain:local"], "outboundTag": "blocked"}
    ]
    if udp_mode == "block_quic":
        bound_rules.append({"type": "field", "inboundTag": list(bound_tags), "network": "udp", "port": "443", "outboundTag": "blocked"})
    elif udp_mode == "block_all_udp":
        bound_rules.append({"type": "field", "inboundTag": list(bound_tags), "network": "udp", "outboundTag": "blocked"})
    bound_rules.append({"type": "field", "inboundTag": list(bound_tags), "outboundTag": sk5_tag})
    routing["rules"] = system_rules + bound_rules + other_rules
    return routing, ds_adjusted
def _socks_outbound_addr_port(ob):
    if not isinstance(ob, dict) or ob.get("protocol") != "socks":
        return None
    servers = (ob.get("settings") or {}).get("servers") or []
    if not servers or not isinstance(servers[0], dict):
        return None
    addr = str(servers[0].get("address", "")).strip().lower()
    try:
        port = int(servers[0].get("port", 0))
    except Exception:
        return None
    if not addr or port <= 0:
        return None
    return (addr, port)
def upsert_sk5_outbound(outbounds, host, port, user="", password="", requested_tag="", with_target_strategy=True, insert_front=False):
    if not isinstance(outbounds, list):
        outbounds = []
    target_key = (str(host).strip().lower(), int(port))
    same_addr_tags = []
    for ob in outbounds:
        if _socks_outbound_addr_port(ob) == target_key and ob.get("tag"):
            same_addr_tags.append(str(ob["tag"]))
    req_tag = (requested_tag or "").strip()
    base_tag = f"sk5-{int(port)}"
    if req_tag:
        final_tag = req_tag
    elif same_addr_tags:
        final_tag = base_tag if base_tag in same_addr_tags else same_addr_tags[0]
    else:
        existing_tags = {ob.get("tag") for ob in outbounds if isinstance(ob, dict) and ob.get("tag")}
        final_tag = base_tag
        suffix = 2
        while final_tag in existing_tags:
            final_tag = f"{base_tag}-{suffix}"
            suffix += 1
    replaced_tags = set(same_addr_tags)
    replaced_tags.add(final_tag)
    new_ob = build_sk5_outbound(host, port, user, password, final_tag, with_target_strategy=with_target_strategy)
    new_outbounds = []
    replaced_pos = None
    for ob in outbounds:
        if not isinstance(ob, dict):
            new_outbounds.append(ob)
            continue
        ob_tag = ob.get("tag")
        if (ob_tag in replaced_tags) or (_socks_outbound_addr_port(ob) == target_key):
            if replaced_pos is None:
                replaced_pos = len(new_outbounds)
            continue
        new_outbounds.append(ob)
    if insert_front:
        new_outbounds.insert(0, new_ob)
    elif replaced_pos is not None:
        new_outbounds.insert(replaced_pos, new_ob)
    else:
        new_outbounds.append(new_ob)
    removed_tags = [t for t in replaced_tags if t != final_tag]
    return new_outbounds, final_tag, removed_tags, bool(same_addr_tags or final_tag in replaced_tags and replaced_pos is not None)
def _restore_direct_default(xs, target_tag):
    outbounds = xs.get("outbounds")
    if not isinstance(outbounds, list):
        return
    has_target_first = bool(outbounds and isinstance(outbounds[0], dict) and outbounds[0].get("tag") == target_tag)
    if has_target_first:
        direct_idx = None
        for idx, ob in enumerate(outbounds):
            if isinstance(ob, dict) and (ob.get("tag") == "direct" or ob.get("protocol") == "freedom") and ob.get("tag") != target_tag:
                direct_idx = idx
                break
        if direct_idx is not None:
            direct_ob = outbounds.pop(direct_idx)
            outbounds.insert(0, direct_ob)
    routing = xs.get("routing")
    if isinstance(routing, dict) and isinstance(routing.get("rules"), list):
        filter_keys = {"domain", "domains", "ip", "port", "sourcePort", "source", "user", "inboundTag", "protocol", "attrs"}
        for rule in routing["rules"]:
            if isinstance(rule, dict) and rule.get("outboundTag") == target_tag:
                if not any(k in rule and rule[k] for k in filter_keys):
                    rule["outboundTag"] = "direct"
def _is_bound_aux_block_rule(rule):
    if not isinstance(rule, dict) or rule.get("outboundTag") != "blocked":
        return False
    if not isinstance(rule.get("inboundTag"), list):
        return False
    if rule.get("domain") == ["localhost", "domain:local"]:
        return True
    if rule.get("network") == "udp":
        return True
    return False
def unbind_sk5_rules(routing, target_tag, target_inbounds=None):
    if not isinstance(routing, dict):
        return routing
    rules = routing.get("rules")
    if not isinstance(rules, list):
        return routing
    target_set = set(target_inbounds) if target_inbounds is not None else None
    affected_inbounds = set()
    kept_after_direct = []
    for rule in rules:
        if not isinstance(rule, dict):
            kept_after_direct.append(rule)
            continue
        if rule.get("outboundTag") == target_tag:
            inb_list = rule.get("inboundTag")
            if isinstance(inb_list, list):
                if target_set is None:
                    affected_inbounds.update(inb_list)
                    continue
                remaining = [t for t in inb_list if t not in target_set]
                affected_inbounds.update([t for t in inb_list if t in target_set])
                if not remaining:
                    continue
                new_rule = dict(rule)
                new_rule["inboundTag"] = remaining
                kept_after_direct.append(new_rule)
                continue
            elif target_set is None:
                filter_keys = {"domain", "domains", "ip", "port", "sourcePort", "source", "user", "inboundTag", "protocol", "attrs"}
                if not any(k in rule and rule[k] for k in filter_keys):
                    new_rule = dict(rule)
                    new_rule["outboundTag"] = "direct"
                    kept_after_direct.append(new_rule)
                    continue
        kept_after_direct.append(rule)
    still_bound = set()
    for rule in kept_after_direct:
        if isinstance(rule, dict) and isinstance(rule.get("inboundTag"), list) and not _is_bound_aux_block_rule(rule):
            if rule.get("outboundTag") not in ("api", "blocked", "direct"):
                still_bound.update(rule["inboundTag"])
    clean_tags = affected_inbounds - still_bound
    if not clean_tags:
        routing["rules"] = kept_after_direct
        return routing
    final_rules = []
    for rule in kept_after_direct:
        if _is_bound_aux_block_rule(rule):
            inb_list = rule.get("inboundTag") or []
            remaining = [t for t in inb_list if t not in clean_tags]
            if not remaining:
                continue
            if len(remaining) != len(inb_list):
                rule = dict(rule)
                rule["inboundTag"] = remaining
        final_rules.append(rule)
    routing["rules"] = final_rules
    return routing
def delete_sk5_outbound(xs, target_tag):
    _restore_direct_default(xs, target_tag)
    routing = xs.get("routing")
    if isinstance(routing, dict):
        unbind_sk5_rules(routing, target_tag)
    outbounds = xs.get("outbounds")
    if isinstance(outbounds, list):
        outbounds = [ob for ob in outbounds if not (isinstance(ob, dict) and ob.get("tag") == target_tag)]
        if outbounds and isinstance(outbounds[0], dict) and outbounds[0].get("tag") == "blocked":
            for idx, ob in enumerate(outbounds):
                if isinstance(ob, dict) and (ob.get("tag") == "direct" or ob.get("protocol") == "freedom"):
                    outbounds.insert(0, outbounds.pop(idx))
                    break
        xs["outbounds"] = outbounds
    return xs
def list_sk5_outbounds_status(xs, inbounds=None):
    outbounds = xs.get("outbounds") if isinstance(xs.get("outbounds"), list) else []
    routing = xs.get("routing") if isinstance(xs.get("routing"), dict) else {}
    rules = routing.get("rules") if isinstance(routing.get("rules"), list) else []
    filter_keys = {"domain", "domains", "ip", "port", "sourcePort", "source", "user", "inboundTag", "protocol", "attrs"}
    default_global_tag = outbounds[0].get("tag", "") if outbounds and isinstance(outbounds[0], dict) else ""
    bound_by_tag = {}
    global_tags = set()
    udp_blocks_by_inb = {}
    for rule in rules:
        if not isinstance(rule, dict):
            continue
        ob_tag = rule.get("outboundTag", "")
        inb_list = rule.get("inboundTag")
        if _is_bound_aux_block_rule(rule) and rule.get("network") == "udp":
            mode = "阻断QUIC(UDP443)" if str(rule.get("port", "")) == "443" else "阻断全部UDP"
            for t in (inb_list or []):
                if mode == "阻断全部UDP" or t not in udp_blocks_by_inb:
                    udp_blocks_by_inb[t] = mode
        if isinstance(inb_list, list) and ob_tag and ob_tag not in ("api", "blocked", "direct"):
            lst = bound_by_tag.setdefault(ob_tag, [])
            for t in inb_list:
                if t not in lst:
                    lst.append(t)
        elif ob_tag and not any(k in rule and rule[k] for k in filter_keys):
            global_tags.add(ob_tag)
    all_bound_inbs = set()
    for lst in bound_by_tag.values():
        all_bound_inbs.update(lst)
    unbound_inbs = []
    for item in (inbounds or []):
        if isinstance(item, dict):
            t = (item.get("tag") or f"inbound-{item.get('port', '')}").strip()
            if t and t not in all_bound_inbs:
                unbound_inbs.append(f"{t}({item.get('protocol', '')}:{item.get('port', '')})")
    items = []
    for ob in outbounds:
        if not isinstance(ob, dict) or ob.get("protocol") != "socks":
            continue
        tag = str(ob.get("tag") or "")
        servers = (ob.get("settings") or {}).get("servers") or []
        srv = servers[0] if servers and isinstance(servers[0], dict) else {}
        host = str(srv.get("address", ""))
        port = str(srv.get("port", ""))
        users = srv.get("users") or []
        user = str(users[0].get("user", "")) if users and isinstance(users[0], dict) else ""
        password = str(users[0].get("pass", "")) if users and isinstance(users[0], dict) else ""
        b_list = bound_by_tag.get(tag, [])
        udp_desc = "放行UDP"
        if b_list:
            modes = {udp_blocks_by_inb.get(t, "放行UDP") for t in b_list}
            udp_desc = "/".join(sorted(modes))
        is_global = (tag == default_global_tag) or (tag in global_tags)
        items.append({
            "tag": tag,
            "host": host,
            "port": port,
            "user": user,
            "password": password,
            "is_global": is_global,
            "bound_inbounds": b_list,
            "udp_desc": udp_desc,
        })
    ds = str(routing.get("domainStrategy") or "AsIs")
    return items, unbound_inbs, ds
PYEOF
import_builtin_nodes() {
  find_xray_bin
  NODE_SUMMARY_OUTPUT=""
  local py_output
  if ! py_output=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
import copy
import re
import secrets
import string
import subprocess
config_file = os.environ.get("CONFIG_FILE", "")
if config_file and os.path.isfile(config_file):
    with open(config_file, "r", encoding="utf-8") as f:
        cfg = json.load(f)
else:
    cfg = json.loads(os.environ["DEFAULT_CONFIG_JSON"])
client = PanelClient(os.environ["PANEL_BASE_URL"])
if not client.login(os.environ["USERNAME"], os.environ["PASSWORD"]):
    raise RuntimeError("登录面板失败")
if isinstance(cfg.get("log"), dict) or isinstance(cfg.get("outbounds"), list):
    try:
        xs, outbound_test_url, api_prefix = client.get_xray_setting()
        modified = False
        if isinstance(cfg.get("log"), dict) and cfg["log"]:
            tpl_log = xs.get("log") if isinstance(xs.get("log"), dict) else {}
            merged_log = dict(tpl_log)
            merged_log.update(cfg["log"])
            if merged_log != xs.get("log"):
                xs["log"] = merged_log
                modified = True
        if isinstance(cfg.get("outbounds"), list) and cfg["outbounds"]:
            tpl_outbounds = xs.get("outbounds") if isinstance(xs.get("outbounds"), list) else []
            new_outbounds = list(tpl_outbounds)
            with_ts = xray_supports_target_strategy(os.environ.get("XRAY_BIN", ""))
            norm_outbounds = normalize_config_outbounds(cfg["outbounds"], with_target_strategy=with_ts)
            default_tag = ""
            for ob, is_default in norm_outbounds:
                tag = ob.get("tag")
                if is_default and tag:
                    default_tag = tag
                replaced = False
                if tag:
                    for idx, existing in enumerate(new_outbounds):
                        if isinstance(existing, dict) and existing.get("tag") == tag:
                            if is_default and idx != 0:
                                new_outbounds.pop(idx)
                                new_outbounds.insert(0, ob)
                                modified = True
                            elif existing != ob:
                                new_outbounds[idx] = ob
                                modified = True
                            replaced = True
                            break
                if not replaced and ob not in new_outbounds:
                    if is_default:
                        new_outbounds.insert(0, ob)
                    else:
                        new_outbounds.append(ob)
                    modified = True
            if default_tag:
                routing = xs.get("routing") if isinstance(xs.get("routing"), dict) else {"domainStrategy": "AsIs", "rules": []}
                if routing.get("domainStrategy") == "IPOnDemand":
                    routing["domainStrategy"] = "IPIfNonMatch"
                    modified = True
                rules = routing.get("rules") if isinstance(routing.get("rules"), list) else []
                filter_keys = {"domain", "domains", "ip", "port", "sourcePort", "source", "user", "inboundTag", "protocol", "attrs"}
                for rule in rules:
                    if isinstance(rule, dict) and rule.get("outboundTag") == "direct" and not any(k in rule and rule[k] for k in filter_keys):
                        rule["outboundTag"] = default_tag
                        modified = True
                routing["rules"] = rules
                xs["routing"] = routing
            if modified:
                xs["outbounds"] = new_outbounds
        if modified:
            client.update_xray_setting(xs, outbound_test_url, api_prefix)
    except Exception as e:
        print(f"INFO=警告：同步模板配置跳过 ({e})")
inbounds = cfg.get("inbounds") or []
if not inbounds:
    raise SystemExit(0)
xray_bin = os.environ.get("XRAY_BIN", "")
server_ip = os.environ.get("SERVER_IP", "<你的公网IP>")
def derive_public_key(private_key):
    if not private_key or not xray_bin:
        return ""
    try:
        out = subprocess.check_output([xray_bin, "x25519", "-i", private_key], stderr=subprocess.STDOUT, text=True, timeout=10)
    except Exception:
        return ""
    match = re.search(r"(?:Public\s*key|PublicKey|Password)\b[^:\n]*:\s*(\S+)", out, re.IGNORECASE)
    return match.group(1).strip() if match else ""
def random_sub_id():
    alphabet = string.ascii_lowercase + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(16))
list_res = client.request_json("panel/api/inbounds/list")
if not list_res.get("success"):
    raise RuntimeError(f"获取节点列表失败: {list_res.get('msg', '未知错误')}")
existing_inbounds = list_res.get("obj") or []
existing_by_port = {}
used_emails = set()
for item in existing_inbounds:
    if isinstance(item, dict) and item.get("port") is not None:
        existing_by_port[int(item["port"])] = item
        ex_raw_set = item.get("settings")
        ex_s_obj = json.loads(ex_raw_set) if isinstance(ex_raw_set, str) and ex_raw_set.strip() else (ex_raw_set if isinstance(ex_raw_set, dict) else {})
        for ex_c in (ex_s_obj.get("clients") or []):
            if isinstance(ex_c, dict) and ex_c.get("email"):
                used_emails.add(str(ex_c["email"]).lower())
def alloc_email(port):
    seq = 1
    while f"node-{port}-{seq}".lower() in used_emails:
        seq += 1
    email = f"node-{port}-{seq}"
    used_emails.add(email.lower())
    return email
def normalize_client_item(raw_c, port, protocol):
    c_item = copy.deepcopy(raw_c)
    if not c_item.get("email"):
        c_item["email"] = alloc_email(port)
    else:
        used_emails.add(str(c_item["email"]).lower())
    c_item.setdefault("enable", True)
    c_item.setdefault("limitIp", 0)
    c_item.setdefault("totalGB", 0)
    c_item.setdefault("expiryTime", 0)
    c_item.setdefault("reset", 0)
    c_item.setdefault("tgId", 0 if protocol == "hysteria" else "")
    c_item.setdefault("comment", "")
    if not c_item.get("subId"):
        c_item["subId"] = random_sub_id()
    return c_item
def client_cred_key(c_item):
    if not isinstance(c_item, dict):
        return ""
    return str(c_item.get("id") or c_item.get("auth") or c_item.get("password") or "")
def normalize_reality_settings(rs, fallback_target=""):
    if rs.get("dest") and not rs.get("target"):
        rs["target"] = rs.pop("dest")
    else:
        rs.pop("dest", None)
    if not rs.get("target") and fallback_target:
        rs["target"] = fallback_target
    if not rs.get("target"):
        sni_defaults = rs.get("serverNames") or []
        if sni_defaults:
            rs["target"] = f"{sni_defaults[0]}:443"
    if "maxTimeDiff" in rs and "maxTimediff" not in rs:
        rs["maxTimediff"] = rs.pop("maxTimeDiff")
    else:
        rs.pop("maxTimeDiff", None)
    rs.setdefault("show", False)
    rs.setdefault("xver", 0)
    rs.setdefault("minClientVer", "")
    rs.setdefault("maxClientVer", "")
    rs.setdefault("maxTimediff", 0)
    rs_settings = rs.setdefault("settings", {})
    rs_settings.setdefault("fingerprint", "chrome")
    rs_settings.setdefault("serverName", "")
    rs_settings.setdefault("spiderX", "/")
    if not rs_settings.get("publicKey") and rs.get("privateKey"):
        derived_pbk = derive_public_key(rs["privateKey"])
        if derived_pbk:
            rs_settings["publicKey"] = derived_pbk
def download_text(url, expected_marker):
    req = urllib.request.Request(url, headers={"User-Agent": "curl/8.0"})
    with urllib.request.urlopen(req, timeout=15) as resp:
        content = resp.read().decode("utf-8", errors="ignore")
        if expected_marker not in content:
            raise RuntimeError("证书内容无效")
        return content
def ensure_tls_cert_files(cert_file, key_file, server_name):
    os.makedirs(os.path.dirname(cert_file) or "/etc/x-ui", exist_ok=True)
    os.makedirs(os.path.dirname(key_file) or "/etc/x-ui", exist_ok=True)
    need_cert = not (os.path.isfile(cert_file) and os.path.getsize(cert_file) > 0 and os.path.isfile(key_file) and os.path.getsize(key_file) > 0)
    if need_cert:
        downloaded = False
        try:
            cert_pem = download_text("https://github.com/yao0525888/hysteria/releases/download/v1/cert.crt", "BEGIN CERTIFICATE")
            key_pem = download_text("https://github.com/yao0525888/hysteria/releases/download/v1/private.key", "PRIVATE KEY")
            with open(cert_file, "w", encoding="utf-8") as cf:
                cf.write(cert_pem)
            with open(key_file, "w", encoding="utf-8") as kf:
                kf.write(key_pem)
            downloaded = True
        except Exception:
            downloaded = False
        if not downloaded:
            cn = server_name or "www.bing.com"
            subprocess.check_call(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-days", "3650", "-subj", f"/CN={cn}", "-keyout", key_file, "-out", cert_file], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        os.chmod(cert_file, 0o644)
        os.chmod(key_file, 0o644)
    try:
        out = subprocess.check_output(["openssl", "x509", "-in", cert_file, "-noout", "-fingerprint", "-sha256"], stderr=subprocess.DEVNULL, text=True, timeout=10)
        m = re.search(r"=\s*([0-9A-Fa-f:]+)", out)
        if m:
            return m.group(1).replace(":", "").lower()
    except Exception:
        pass
    return ""
def normalize_tls_settings(tls_s, is_hysteria=False):
    if is_hysteria:
        tls_s.setdefault("serverName", "www.bing.com")
        tls_s.setdefault("alpn", ["h3"])
    else:
        tls_s.setdefault("serverName", "")
        tls_s.setdefault("alpn", ["h2", "http/1.1"])
    tls_s.setdefault("minVersion", "1.2")
    tls_s.setdefault("maxVersion", "1.3")
    tls_s.setdefault("cipherSuites", "")
    tls_s.setdefault("rejectUnknownSni", False)
    tls_s.setdefault("disableSystemRoot", False)
    tls_s.setdefault("enableSessionResumption", False)
    tls_s.setdefault("echServerKeys", "")
    tls_cs = tls_s.setdefault("settings", {})
    tls_cs.setdefault("fingerprint", "" if is_hysteria else "chrome")
    tls_cs.setdefault("echConfigList", "")
    tls_cs.setdefault("pinnedPeerCertSha256", [])
    tls_cs.setdefault("verifyPeerCertByName", "")
    certs = tls_s.get("certificates") or []
    for cert in certs:
        if isinstance(cert, dict) and cert.get("certificateFile") and cert.get("keyFile"):
            sha256_hex = ensure_tls_cert_files(cert["certificateFile"], cert["keyFile"], tls_s.get("serverName", ""))
            if sha256_hex:
                tls_cs["pinnedPeerCertSha256"] = [sha256_hex]
            break
summary_lines = []
for idx, inbound in enumerate(inbounds, start=1):
    port = int(inbound["port"])
    protocol = inbound["protocol"]
    listen = inbound.get("listen", "")
    remark = inbound.get("remark") or inbound.get("tag") or f"{protocol}-{port}"
    in_stream = inbound.get("streamSettings") or {}
    if port in existing_by_port:
        ex_item = existing_by_port[port]
        ex_raw_stream = ex_item.get("streamSettings")
        ex_stream = json.loads(ex_raw_stream) if isinstance(ex_raw_stream, str) and ex_raw_stream.strip() else (copy.deepcopy(ex_raw_stream) if isinstance(ex_raw_stream, dict) else {})
        updated_existing = False
        if ex_stream.get("security") == "reality":
            ex_rs = ex_stream.setdefault("realitySettings", {})
            ex_rs_settings = ex_rs.get("settings") if isinstance(ex_rs.get("settings"), dict) else {}
            in_rs = in_stream.get("realitySettings") or {}
            in_sids = in_rs.get("shortIds") or []
            ex_sids = ex_rs.get("shortIds") if isinstance(ex_rs.get("shortIds"), list) else []
            missing_sids = [s for s in in_sids if s not in ex_sids]
            if not ex_rs.get("target") or "dest" in ex_rs or not ex_rs_settings.get("publicKey") or missing_sids:
                fb_target = in_rs.get("target") or in_rs.get("dest") or ""
                if missing_sids:
                    ex_rs["shortIds"] = ex_sids + missing_sids
                normalize_reality_settings(ex_rs, fb_target)
                ex_settings = ex_item.get("settings")
                ex_sniffing = ex_item.get("sniffing")
                upd_payload = {
                    "id": ex_item["id"],
                    "up": ex_item.get("up", 0),
                    "down": ex_item.get("down", 0),
                    "total": ex_item.get("total", 0),
                    "remark": ex_item.get("remark") or remark,
                    "enable": ex_item.get("enable", True),
                    "expiryTime": ex_item.get("expiryTime", 0),
                    "listen": ex_item.get("listen", ""),
                    "port": int(ex_item.get("port", port)),
                    "protocol": ex_item.get("protocol", protocol),
                    "settings": ex_settings if isinstance(ex_settings, str) else json.dumps(ex_settings or {}, ensure_ascii=False),
                    "streamSettings": json.dumps(ex_stream, ensure_ascii=False),
                    "sniffing": ex_sniffing if isinstance(ex_sniffing, str) else json.dumps(ex_sniffing or {}, ensure_ascii=False),
                }
                if ex_item.get("tag"):
                    upd_payload["tag"] = ex_item["tag"]
                upd_res = client.request_json(f"panel/api/inbounds/update/{ex_item['id']}", payload=upd_payload)
                if not upd_res.get("success"):
                    raise RuntimeError(f"修复节点 {remark} (端口 {port}) 失败: {upd_res.get('msg', '未知错误')}")
                summary_lines.append(f"已修复节点配置：{upd_payload['remark']} ({protocol}:{port})")
                updated_existing = True
        elif ex_stream.get("security") == "tls":
            ex_tls = ex_stream.get("tlsSettings") or {}
            for cert in (ex_tls.get("certificates") or []):
                if isinstance(cert, dict) and cert.get("certificateFile") and cert.get("keyFile"):
                    ensure_tls_cert_files(cert["certificateFile"], cert["keyFile"], ex_tls.get("serverName", ""))
                    break
        ex_raw_set = ex_item.get("settings")
        ex_set_obj = json.loads(ex_raw_set) if isinstance(ex_raw_set, str) and ex_raw_set.strip() else (ex_raw_set if isinstance(ex_raw_set, dict) else {})
        ex_cred_keys = {client_cred_key(c) for c in (ex_set_obj.get("clients") or []) if client_cred_key(c)}
        in_clients = (inbound.get("settings") or {}).get("clients") or []
        for in_c in in_clients:
            ck = client_cred_key(in_c)
            if ck and ck not in ex_cred_keys and ex_item.get("id"):
                new_c = normalize_client_item(in_c, port, protocol)
                add_c_res = client.request_json("panel/api/clients/add", payload={"client": new_c, "inboundIds": [ex_item["id"]]})
                if not add_c_res.get("success"):
                    raise RuntimeError(f"追加客户端 {ck} 到端口 {port} 失败: {add_c_res.get('msg', '未知错误')}")
                ex_cred_keys.add(ck)
                summary_lines.append(f"已为端口 {port} 追加客户端：{new_c['email']} ({ck})")
                updated_existing = True
        if not updated_existing:
            summary_lines.append(f"跳过已存在端口 {port} ({remark})")
        continue
    settings = copy.deepcopy(inbound.get("settings") or {})
    clients = settings.get("clients")
    if isinstance(clients, list):
        settings["clients"] = [normalize_client_item(c_item, port, protocol) for c_item in clients]
        clients = settings["clients"]
    if protocol == "vless":
        settings.setdefault("decryption", "none")
        if isinstance(settings.get("fallbacks"), list) and not settings["fallbacks"]:
            settings.pop("fallbacks", None)
    elif protocol == "hysteria":
        settings.setdefault("version", 2)
    stream = copy.deepcopy(in_stream)
    network = stream.get("network", "tcp")
    security = stream.get("security", "none")
    if network == "tcp":
        stream.setdefault("tcpSettings", {"acceptProxyProtocol": False, "header": {"type": "none"}})
    elif network == "hysteria":
        hs = stream.setdefault("hysteriaSettings", {})
        hs.setdefault("version", 2)
        hs.setdefault("udpIdleTimeout", 60)
        if isinstance(hs.get("masquerade"), dict):
            masq = hs["masquerade"]
            masq.setdefault("type", "")
            masq.setdefault("dir", "")
            masq.setdefault("url", "")
            masq.setdefault("rewriteHost", False)
            masq.setdefault("insecure", False)
            masq.setdefault("content", "")
            masq.setdefault("headers", {})
            masq.setdefault("statusCode", 0)
    if security == "reality":
        rs = stream.setdefault("realitySettings", {})
        normalize_reality_settings(rs)
    elif security == "tls":
        tls_s = stream.setdefault("tlsSettings", {})
        normalize_tls_settings(tls_s, is_hysteria=(protocol == "hysteria"))
    sniffing = copy.deepcopy(inbound.get("sniffing") or {"enabled": True, "destOverride": ["http", "tls", "quic", "fakedns"], "metadataOnly": False, "routeOnly": False})
    payload = {
        "up": 0,
        "down": 0,
        "total": 0,
        "remark": remark,
        "enable": True,
        "expiryTime": 0,
        "listen": listen,
        "port": port,
        "protocol": protocol,
        "settings": json.dumps(settings, ensure_ascii=False),
        "streamSettings": json.dumps(stream, ensure_ascii=False),
        "sniffing": json.dumps(sniffing, ensure_ascii=False),
    }
    payload["tag"] = inbound.get("tag") or f"inbound-{port}"
    add_res = client.request_json("panel/api/inbounds/add", payload=payload)
    if not add_res.get("success"):
        raise RuntimeError(f"添加节点 {remark} (端口 {port}) 失败: {add_res.get('msg', '未知错误')}")
    existing_by_port[port] = add_res.get("obj") if isinstance(add_res.get("obj"), dict) else {"port": port}
    summary_lines.append(f"已导入节点：{remark} ({protocol}:{port})")
    if protocol == "vless" and isinstance(clients, list) and clients:
        if security == "reality":
            rs = stream.get("realitySettings") or {}
            rs_settings = rs.get("settings") or {}
            pbk = rs_settings.get("publicKey", "")
            fp = rs_settings.get("fingerprint", "chrome")
            sni_list = rs.get("serverNames") or []
            sni = sni_list[0] if sni_list else ""
            sid_list = rs.get("shortIds") or []
            sid = sid_list[0] if sid_list else ""
            spx = rs_settings.get("spiderX", "/")
            for c_item in clients:
                uid = c_item.get("id", "")
                flow = c_item.get("flow", "")
                query_params = [f"type={urllib.parse.quote(network, safe='')}", "security=reality"]
                if pbk:
                    query_params.append(f"pbk={urllib.parse.quote(pbk, safe='')}")
                if fp:
                    query_params.append(f"fp={urllib.parse.quote(fp, safe='')}")
                if sni:
                    query_params.append(f"sni={urllib.parse.quote(sni, safe='')}")
                if sid:
                    query_params.append(f"sid={urllib.parse.quote(sid, safe='')}")
                if spx:
                    query_params.append(f"spx={urllib.parse.quote(spx, safe='')}")
                if flow:
                    query_params.append(f"flow={urllib.parse.quote(flow, safe='')}")
                link = f"vless://{uid}@{server_ip}:{port}?{'&'.join(query_params)}#{urllib.parse.quote(remark, safe='')}"
                summary_lines.append(f"节点链接：{link}")
    elif protocol == "hysteria" and isinstance(clients, list) and clients:
        if security == "tls":
            tls_s = stream.get("tlsSettings") or {}
            tls_cs = tls_s.get("settings") or {}
            q = ["security=tls"]
            alpn_list = tls_s.get("alpn") or []
            if alpn_list:
                q.append(f"alpn={urllib.parse.quote(','.join(alpn_list), safe='')}")
            sni = tls_s.get("serverName", "")
            if sni:
                q.append(f"sni={urllib.parse.quote(sni, safe='')}")
            pins = tls_cs.get("pinnedPeerCertSha256") or []
            if pins:
                q.append(f"pinSHA256={urllib.parse.quote(pins[0], safe='')}")
            fm_udp = (stream.get("finalmask") or {}).get("udp") or []
            for mask in fm_udp:
                if isinstance(mask, dict) and mask.get("type") == "salamander":
                    obfs_pw = (mask.get("settings") or {}).get("password", "")
                    if obfs_pw:
                        q.append("obfs=salamander")
                        q.append(f"obfs-password={urllib.parse.quote(obfs_pw, safe='')}")
                    break
            for c_item in clients:
                auth = c_item.get("auth", "")
                if auth:
                    link = f"hy2://{urllib.parse.quote(auth, safe='')}@{server_ip}:{port}?{'&'.join(q)}#{urllib.parse.quote(remark, safe='')}"
                    summary_lines.append(f"节点链接：{link}")
for line in summary_lines:
    print("INFO=" + line)
PYEOF
  } | CONFIG_FILE="$CONFIG_FILE" DEFAULT_CONFIG_JSON="$DEFAULT_CONFIG_JSON" PANEL_BASE_URL="$PANEL_BASE_URL" USERNAME="$USERNAME" PASSWORD="$PASSWORD" XRAY_BIN="$XRAY_BIN" SERVER_IP="$SERVER_IP" python3 - 2>&1); then
    echo "警告：自动导入内置节点失败：$py_output"
    return 0
  fi
  while IFS= read -r line; do
    case "$line" in
      INFO=*)
        if [ -z "$NODE_SUMMARY_OUTPUT" ]; then
          NODE_SUMMARY_OUTPUT="${line#INFO=}"
        else
          NODE_SUMMARY_OUTPUT="${NODE_SUMMARY_OUTPUT}"$'\n'"${line#INFO=}"
        fi
        ;;
    esac
  done <<< "$py_output"
}
has_any_match() {
  local pat matched
  for pat in "$@"; do
    if [[ "$pat" == *"*"* ]]; then
      matched=$(compgen -G "$pat" 2>/dev/null || true)
      if [ -n "$matched" ]; then
        return 0
      fi
    elif [ -e "$pat" ]; then
      return 0
    fi
  done
  return 1
}
stop_and_remove_units() {
  local pattern unit
  if ! command -v systemctl >/dev/null 2>&1; then
    return 0
  fi
  for pattern in "$@"; do
    for unit in $(systemctl list-units --plain --full --all --no-legend "$pattern" 2>/dev/null | awk '{print $1}'); do
      systemctl stop "$unit" >/dev/null 2>&1 || true
      systemctl disable "$unit" >/dev/null 2>&1 || true
    done
    for unit in $(systemctl list-unit-files --no-legend "$pattern" 2>/dev/null | awk '{print $1}'); do
      systemctl disable "$unit" >/dev/null 2>&1 || true
    done
  done
}
cleanup_existing_xray_and_hy2() {
  local need_reload=0
  if has_any_match /usr/local/bin/xray /usr/bin/xray /usr/local/etc/xray /etc/xray /usr/local/share/xray /etc/systemd/system/xray*.service /lib/systemd/system/xray*.service || pgrep -f '^(/usr/local/bin/xray|/usr/bin/xray)' >/dev/null 2>&1; then
    echo "检测到已安装的独立 Xray，正在卸载..."
    stop_and_remove_units "xray.service" "xray@*.service"
    pkill -f '^(/usr/local/bin/xray|/usr/bin/xray)' >/dev/null 2>&1 || true
    rm -rf /etc/systemd/system/xray*.service /etc/systemd/system/xray*.service.d /lib/systemd/system/xray*.service /usr/local/bin/xray /usr/bin/xray /usr/local/etc/xray /etc/xray /usr/local/share/xray /var/log/xray
    need_reload=1
  fi
  if has_any_match /usr/local/bin/hysteria /usr/bin/hysteria /etc/hysteria /etc/hysteria2 /root/hy /root/hy2 /etc/systemd/system/hysteria*.service /etc/systemd/system/hy2*.service /lib/systemd/system/hysteria*.service /lib/systemd/system/hy2*.service || pgrep -f '^(/usr/local/bin/hysteria|/usr/bin/hysteria)' >/dev/null 2>&1; then
    echo "检测到已安装的 Hysteria2，正在卸载..."
    stop_and_remove_units "hysteria*.service" "hy2*.service"
    pkill -f '^(/usr/local/bin/hysteria|/usr/bin/hysteria)' >/dev/null 2>&1 || true
    rm -rf /etc/systemd/system/hysteria*.service /etc/systemd/system/hysteria*.service.d /etc/systemd/system/hy2*.service /etc/systemd/system/hy2*.service.d /lib/systemd/system/hysteria*.service /lib/systemd/system/hy2*.service /usr/local/bin/hysteria /usr/bin/hysteria /etc/hysteria /etc/hysteria2 /root/hy /root/hy2 /var/log/hysteria*
    need_reload=1
  fi
  if [ "$need_reload" -eq 1 ] && command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl reset-failed >/dev/null 2>&1 || true
  fi
}
install_panel() {
  echo "正在安装 3x-ui ${PANEL_VERSION} 面板，请稍候..."
  if ! command -v apt >/dev/null 2>&1; then
    echo "错误：当前系统不是基于 Debian/Ubuntu"
    exit 1
  fi
  cleanup_existing_xray_and_hy2
  apt update -y >/dev/null 2>&1
  apt install -y curl socat sqlite3 python3 openssl >/dev/null 2>&1
  INSTALL_SCRIPT_TMP=$(mktemp)
  INSTALL_LOG_TMP=$(mktemp)
  if ! curl -fsSL "$INSTALL_SCRIPT_URL" -o "$INSTALL_SCRIPT_TMP"; then
    rm -f "$INSTALL_SCRIPT_TMP" "$INSTALL_LOG_TMP"
    echo "错误：下载 3x-ui ${PANEL_VERSION} 安装脚本失败"
    return 1
  fi
  if ! env XUI_NONINTERACTIVE=1 XUI_PANEL_PORT="$PANEL_PORT" XUI_USERNAME="$USERNAME" XUI_PASSWORD="$PASSWORD" XUI_WEB_BASE_PATH="/" XUI_DB_TYPE="sqlite" XUI_SSL_MODE="none" bash "$INSTALL_SCRIPT_TMP" "$PANEL_VERSION" </dev/null >"$INSTALL_LOG_TMP" 2>&1; then
    tail -n 20 "$INSTALL_LOG_TMP" >&2 || true
    rm -f "$INSTALL_SCRIPT_TMP" "$INSTALL_LOG_TMP"
    echo "错误：安装 3x-ui ${PANEL_VERSION} 失败"
    return 1
  fi
  rm -f "$INSTALL_SCRIPT_TMP" "$INSTALL_LOG_TMP"
  find_xui_bin
  if [ -z "$XUI_BIN" ]; then
    echo "错误：未找到 x-ui 可执行文件"
    return 1
  fi
  "$XUI_BIN" setting -port "$PANEL_PORT" >/dev/null 2>&1 || true
  "$XUI_BIN" setting -username "$USERNAME" -password "$PASSWORD" >/dev/null 2>&1 || true
  find_db_file
  "$XUI_BIN" setting -webBasePath / >/dev/null 2>&1 || true
  if [ -n "$DB_FILE" ] && [ -f "$DB_FILE" ] && command -v sqlite3 >/dev/null 2>&1; then
    sqlite3 "$DB_FILE" "UPDATE settings SET value = '/' WHERE key = 'webBasePath';" >/dev/null 2>&1 || \
    sqlite3 "$DB_FILE" "INSERT OR REPLACE INTO settings (key, value) VALUES ('webBasePath', '/');" >/dev/null 2>&1 || true
    WEB_PATH=$(sqlite3 "$DB_FILE" "SELECT value FROM settings WHERE key = 'webBasePath';" 2>/dev/null || echo "")
    if [ "$WEB_PATH" != "/" ]; then
      sqlite3 "$DB_FILE" "DELETE FROM settings WHERE key = 'webBasePath'; INSERT INTO settings (key, value) VALUES ('webBasePath', '/');" >/dev/null 2>&1 || true
    fi
  fi
  load_panel_conn_info
  restart_xui_service
  wait_for_panel || sleep 3
  echo ""
  echo "==== 安装完成 ===="
  SERVER_IP=$(curl -4s https://api.ipify.org 2>/dev/null || curl -4s https://ifconfig.me 2>/dev/null || echo "<你的公网IP>")
  echo "正在导入内置节点配置..."
  import_builtin_nodes
  echo ""
  echo -e "\033[0;32m✓ 服务安装完成\033[0m"
  echo ""
  echo -e "\033[1;33m3x-ui 管理面板地址:\033[0m"
  echo -e "\033[0;32mhttp://${SERVER_IP}:${PANEL_PORT}\033[0m"
  echo ""
  echo "用户名：$USERNAME"
  echo "密  码：$PASSWORD"
  if [ -n "$NODE_SUMMARY_OUTPUT" ]; then
    echo ""
    echo -e "\033[1;33m内置节点信息:\033[0m"
    echo "$NODE_SUMMARY_OUTPUT"
  fi
}
reset_account() {
  echo "==== 重置面板账号密码 ===="
  find_xui_bin
  if [ -z "$XUI_BIN" ]; then
    echo "未找到 x-ui 可执行文件，请先安装面板。"
    return 1
  fi
  NEW_USERNAME="admin"
  NEW_PASSWORD="admin"
  echo "重置为：用户名=admin, 密码=admin"
  echo "通过命令行设置账号密码..."
  SET_RESULT=$("$XUI_BIN" setting -username "$NEW_USERNAME" -password "$NEW_PASSWORD" 2>&1)
  echo "$SET_RESULT"
  find_db_file
  if [ -n "$DB_FILE" ] && [ -f "$DB_FILE" ]; then
    if ! command -v sqlite3 >/dev/null 2>&1; then
      echo "安装 sqlite3 工具..."
      apt update -y && apt install -y sqlite3 2>/dev/null || true
    fi
    if command -v sqlite3 >/dev/null 2>&1; then
      echo "设置面板路径为根目录..."
      sqlite3 "$DB_FILE" "UPDATE settings SET value = '/' WHERE key = 'webBasePath';" 2>/dev/null || \
      sqlite3 "$DB_FILE" "INSERT OR REPLACE INTO settings (key, value) VALUES ('webBasePath', '/');" 2>/dev/null || true
    fi
  fi
  echo "重启 x-ui 服务..."
  restart_xui_service
  sleep 2
  echo "==== 重置完成 ===="
  find_db_file
  load_panel_conn_info
  SERVER_IP=$(curl -4s https://api.ipify.org || curl -4s https://ifconfig.me || echo "<你的公网IP>")
  echo -e "面板地址：\033[0;32m${PANEL_SCHEME}://${SERVER_IP}:${PANEL_ACTIVE_PORT}${WEB_BASE_PATH}\033[0m"
  echo "用户名：$NEW_USERNAME"
  echo "密码：$NEW_PASSWORD"
}
panel_login_to_cookie() {
  local try_user="$1"
  local try_pass="$2"
  local cookie_file="$3"
  { printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
client = PanelClient(os.environ["PANEL_BASE_URL"], os.environ["COOKIE_FILE"])
try:
    if client.login(os.environ["TRY_USER"], os.environ["TRY_PASS"]):
        raise SystemExit(0)
except Exception:
    pass
raise SystemExit(1)
PYEOF
  } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" TRY_USER="$try_user" TRY_PASS="$try_pass" python3 - >/dev/null 2>&1
}
prepare_panel_session() {
  SESSION_COOKIE_FILE=""
  find_xui_bin
  find_db_file
  find_xray_bin
  if [ -z "$XUI_BIN" ] || [ -z "$DB_FILE" ]; then
    echo "错误：未检测到已安装的 3x-ui 面板或数据库文件。"
    return 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    echo "正在安装 python3..."
    apt update -y >/dev/null 2>&1
    apt install -y python3 >/dev/null 2>&1
  fi
  load_panel_conn_info
  if ! wait_for_panel; then
    echo "面板未运行，正在尝试启动 x-ui..."
    restart_xui_service
    if ! wait_for_panel; then
      echo "错误：无法连接本地面板 ${PANEL_BASE_URL}"
      return 1
    fi
  fi
  local cookie_file
  cookie_file=$(mktemp)
  local auth_ok=0
  if panel_login_to_cookie "$USERNAME" "$PASSWORD" "$cookie_file" || panel_login_to_cookie "admin" "admin" "$cookie_file"; then
    auth_ok=1
  fi
  if [ "$auth_ok" -ne 1 ]; then
    echo "默认账号密码无法登录面板，请输入当前面板账号密码："
    read -rp "面板用户名: " input_panel_user
    read -rsp "面板密码: " input_panel_pass
    echo ""
    if ! panel_login_to_cookie "$input_panel_user" "$input_panel_pass" "$cookie_file"; then
      rm -f "$cookie_file"
      echo "错误：登录 3x-ui 面板失败，请检查账号密码。"
      return 1
    fi
  fi
  SESSION_COOKIE_FILE="$cookie_file"
  return 0
}
select_udp_mode_prompt() {
  local probe_udp_flag="${1:-0}"
  local default_udp_choice="1"
  if [ "$probe_udp_flag" = "1" ]; then
    default_udp_choice="3"
  fi
  echo "请选择所选入站的 UDP/QUIC 防泄漏策略（仅作用于所选入站，不影响其他入站）："
  echo "1) 阻断 QUIC (UDP 443)，防止不支持 UDP 时浏览器超时降级泄漏"
  echo "2) 阻断全部 UDP 流量（仅放行 TCP，最严格防止 UDP 旁路与 WebRTC 探测）"
  echo "3) 放行全部 UDP 流量（全部通过 sk5 转发，不回退直连）"
  local udp_choice
  read -rp "请输入选项[1/2/3]（默认${default_udp_choice}）: " udp_choice
  if [ -z "$udp_choice" ]; then
    udp_choice="$default_udp_choice"
  fi
  case "$udp_choice" in
    1) SELECTED_UDP_MODE="block_quic" ;;
    2) SELECTED_UDP_MODE="block_all_udp" ;;
    3) SELECTED_UDP_MODE="allow_all" ;;
    *)
      echo "错误：无效的 UDP 策略选项。"
      return 1
      ;;
  esac
  return 0
}
add_sk5_outbound() {
  echo "==== 添加 SOCKS5(sk5) 出站 ===="
  if ! prepare_panel_session; then
    return 1
  fi
  local cookie_file="$SESSION_COOKIE_FILE"
  local raw_sk5_input
  read -rp "请输入 sk5 地址（支持 ip:port:user:pass / socks5://... / user:pass@ip:port / ip）: " raw_sk5_input
  raw_sk5_input=$(echo "$raw_sk5_input" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  if [ -z "$raw_sk5_input" ]; then
    rm -f "$cookie_file"
    echo "错误：SOCKS5 地址不能为空。"
    return 1
  fi
  local parsed_info sk5_host="" sk5_port="" sk5_user="" sk5_pass=""
  if ! parsed_info=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
host, port, user, password = parse_sk5_spec(os.environ["RAW_SK5"])
print(f"HOST={host}")
print(f"PORT={port}")
print(f"USER={user}")
print(f"PASS={password}")
PYEOF
  } | RAW_SK5="$raw_sk5_input" python3 - 2>/dev/null); then
    rm -f "$cookie_file"
    echo "错误：无法解析 SOCKS5 地址格式。"
    return 1
  fi
  while IFS= read -r line; do
    case "$line" in
      HOST=*) sk5_host="${line#HOST=}" ;;
      PORT=*) sk5_port="${line#PORT=}" ;;
      USER=*) sk5_user="${line#USER=}" ;;
      PASS=*) sk5_pass="${line#PASS=}" ;;
    esac
  done <<< "$parsed_info"
  if [ -z "$sk5_port" ]; then
    read -rp "请输入 sk5 端口 (1-65535): " sk5_port
    sk5_port=$(echo "$sk5_port" | tr -d '[:space:]')
  fi
  if ! [[ "$sk5_port" =~ ^[0-9]+$ ]] || [ "$sk5_port" -lt 1 ] || [ "$sk5_port" -gt 65535 ]; then
    rm -f "$cookie_file"
    echo "错误：端口必须是 1-65535 的数字。"
    return 1
  fi
  if [ -z "$sk5_user" ] && [ -z "$sk5_pass" ]; then
    read -rp "请输入 sk5 用户名（无认证请直接回车）: " sk5_user
    if [ -n "$sk5_user" ]; then
      read -rp "请输入 sk5 密码: " sk5_pass
    fi
  fi
  local sk5_tag
  read -rp "请输入出站标识 tag（回车默认 sk5-${sk5_port}）: " sk5_tag
  sk5_tag=$(echo "$sk5_tag" | tr -d '[:space:]')
  echo "正在检测 SOCKS5 连通性、实际出口 IP 与 UDP 支持..."
  local probe_out probe_tcp="0" probe_udp="0" probe_exit_ip="" probe_udp_detail="" probe_err=""
  probe_out=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
res = probe_sk5_proxy(os.environ["SK5_HOST"], os.environ["SK5_PORT"], os.environ.get("SK5_USER", ""), os.environ.get("SK5_PASS", ""))
print("TCP_OK=" + ("1" if res["tcp_ok"] else "0"))
print("UDP_OK=" + ("1" if res["udp_ok"] else "0"))
print("EXIT_IP=" + res["exit_ip"])
print("UDP_DETAIL=" + res["udp_detail"])
print("ERROR=" + res["error"])
PYEOF
  } | SK5_HOST="$sk5_host" SK5_PORT="$sk5_port" SK5_USER="$sk5_user" SK5_PASS="$sk5_pass" python3 - 2>/dev/null || true)
  while IFS= read -r line; do
    case "$line" in
      TCP_OK=*) probe_tcp="${line#TCP_OK=}" ;;
      UDP_OK=*) probe_udp="${line#UDP_OK=}" ;;
      EXIT_IP=*) probe_exit_ip="${line#EXIT_IP=}" ;;
      UDP_DETAIL=*) probe_udp_detail="${line#UDP_DETAIL=}" ;;
      ERROR=*) probe_err="${line#ERROR=}" ;;
    esac
  done <<< "$probe_out"
  if [ "$probe_tcp" = "1" ]; then
    echo -e "\033[0;32m✓ SOCKS5 TCP 与认证验证通过\033[0m"
    if [ -n "$probe_exit_ip" ]; then
      echo -e "✓ 检测到实际落地出口 IP：\033[0;32m${probe_exit_ip}\033[0m"
    else
      echo "⚠ 未获取到落地出口 IP（TCP 已通，可能无法访问 IP 检测接口）"
    fi
    if [ "$probe_udp" = "1" ]; then
      echo -e "\033[0;32m✓ UDP 支持检测：${probe_udp_detail}\033[0m"
    else
      echo -e "\033[1;33m⚠ UDP 支持检测：${probe_udp_detail}\033[0m"
    fi
  else
    echo -e "\033[0;31m✗ SOCKS5 检测未通过：${probe_err:-连接失败}\033[0m"
    local continue_on_fail
    read -rp "是否仍强制继续添加此 sk5 出站？[y/N]: " continue_on_fail
    case "$continue_on_fail" in
      y|Y) ;;
      *)
        rm -f "$cookie_file"
        echo "已取消添加。"
        return 1
        ;;
    esac
  fi
  echo "正在读取当前面板入站与出站配置..."
  local panel_snapshot
  if ! panel_snapshot=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
client = PanelClient(os.environ["PANEL_BASE_URL"], os.environ["COOKIE_FILE"])
client.fetch_csrf()
inb_res = client.request_json("panel/api/inbounds/list")
inbounds = inb_res.get("obj") or []
xs, _, _ = client.get_xray_setting()
out_tags = [ob.get("tag", "") for ob in (xs.get("outbounds") or []) if isinstance(ob, dict) and ob.get("tag")]
print("OUTTAGS=" + ",".join(out_tags))
for idx, item in enumerate(inbounds, start=1):
    if not isinstance(item, dict):
        continue
    tag = item.get("tag") or f"inbound-{item.get('port', '')}"
    remark = item.get("remark") or tag
    proto = item.get("protocol", "")
    port = item.get("port", "")
    print(f"INB={idx}|{tag}|{remark}|{proto}|{port}")
PYEOF
  } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" python3 - 2>&1); then
    rm -f "$cookie_file"
    echo "错误：读取面板配置失败：$panel_snapshot"
    return 1
  fi
  local existing_outtags=""
  local -a inb_display=()
  while IFS= read -r line; do
    case "$line" in
      OUTTAGS=*) existing_outtags="${line#OUTTAGS=}" ;;
      INB=*) inb_display+=("${line#INB=}") ;;
    esac
  done <<< "$panel_snapshot"
  if [ -n "$existing_outtags" ]; then
    echo "当前已有出站 tag: $existing_outtags"
  fi
  echo "请选择 sk5 出站生效方式："
  echo "1) 设为默认全局出站（所有未单独分流的流量默认走此 sk5）"
  echo "2) 绑定指定入站节点走此 sk5（严格防泄漏隔离，不影响未选中的入站）"
  echo "3) 仅添加到出站列表（不改动路由规则）"
  local route_mode
  read -rp "请输入选项[1/2/3]（默认2）: " route_mode
  if [ -z "$route_mode" ]; then
    route_mode="2"
  fi
  local selected_inb_indices="" udp_mode="allow_all"
  if [ "$route_mode" = "2" ]; then
    if [ "${#inb_display[@]}" -eq 0 ]; then
      rm -f "$cookie_file"
      echo "错误：当前面板没有任何入站节点可供绑定。"
      return 1
    fi
    echo "当前入站节点列表："
    for item in "${inb_display[@]}"; do
      IFS='|' read -r i_idx i_tag i_remark i_proto i_port <<< "$item"
      echo "${i_idx}) [${i_tag}] ${i_remark} (${i_proto}:${i_port})"
    done
    if [ "${#inb_display[@]}" -eq 1 ]; then
      read -rp "请输入要绑定的节点编号（回车默认1）: " selected_inb_indices
      if [ -z "$selected_inb_indices" ]; then
        selected_inb_indices="1"
      fi
    else
      read -rp "请输入要绑定的节点编号（多选用逗号分隔，例如 1,2）: " selected_inb_indices
    fi
    selected_inb_indices=$(echo "$selected_inb_indices" | tr -d '[:space:]')
    if [ -z "$selected_inb_indices" ]; then
      rm -f "$cookie_file"
      echo "错误：未选择任何入站节点。"
      return 1
    fi
    if ! select_udp_mode_prompt "$probe_udp"; then
      rm -f "$cookie_file"
      return 1
    fi
    udp_mode="$SELECTED_UDP_MODE"
  elif [ "$route_mode" != "1" ] && [ "$route_mode" != "3" ]; then
    rm -f "$cookie_file"
    echo "错误：无效选项。"
    return 1
  fi
  local apply_result
  if ! apply_result=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
client = PanelClient(os.environ["PANEL_BASE_URL"], os.environ["COOKIE_FILE"])
client.fetch_csrf()
xs, outbound_test_url, api_prefix = client.get_xray_setting()
outbounds = xs.get("outbounds")
if not isinstance(outbounds, list):
    outbounds = []
req_tag = os.environ.get("SK5_TAG", "").strip()
port = int(os.environ["SK5_PORT"])
route_mode = os.environ["ROUTE_MODE"]
with_ts = xray_supports_target_strategy(os.environ.get("XRAY_BIN", ""))
outbounds, tag, removed_tags, overwritten = upsert_sk5_outbound(
    outbounds,
    os.environ["SK5_HOST"],
    port,
    os.environ.get("SK5_USER", ""),
    os.environ.get("SK5_PASS", ""),
    req_tag,
    with_target_strategy=with_ts,
    insert_front=(route_mode == "1"),
)
xs["outbounds"] = outbounds
routing = xs.get("routing")
if not isinstance(routing, dict):
    routing = {"domainStrategy": "AsIs", "rules": []}
rules = routing.get("rules")
if not isinstance(rules, list):
    rules = []
if removed_tags:
    removed_set = set(removed_tags)
    for rule in rules:
        if isinstance(rule, dict) and rule.get("outboundTag") in removed_set:
            rule["outboundTag"] = tag
bound_tags = []
unbound_labels = []
ds_adjusted = False
if route_mode == "1":
    if routing.get("domainStrategy") == "IPOnDemand":
        routing["domainStrategy"] = "IPIfNonMatch"
        ds_adjusted = True
    filter_keys = {"domain", "domains", "ip", "port", "sourcePort", "source", "user", "inboundTag", "protocol", "attrs"}
    for rule in rules:
        if isinstance(rule, dict) and rule.get("outboundTag") == "direct":
            if not any(k in rule and rule[k] for k in filter_keys):
                rule["outboundTag"] = tag
    routing["rules"] = rules
elif route_mode == "2":
    inb_res = client.request_json("panel/api/inbounds/list")
    inbounds = inb_res.get("obj") or []
    selected_parts = [p.strip() for p in os.environ.get("SELECTED_INB", "").split(",") if p.strip()]
    bound_tags, unbound_labels = ensure_bound_inbounds_ready(client, inbounds, selected_parts)
    if not bound_tags:
        raise RuntimeError("所选入站节点编号无效")
    routing, ds_adjusted = apply_bound_sk5_rules(routing, bound_tags, tag, os.environ.get("UDP_MODE", "block_quic"))
xs["routing"] = routing
client.update_xray_setting(xs, outbound_test_url, api_prefix)
print(f"TAG={tag}")
print("BOUND=" + ",".join(bound_tags))
print("UNBOUND=" + ",".join(unbound_labels))
print("DS=" + str(routing.get("domainStrategy", "")))
print("DS_ADJ=" + ("1" if ds_adjusted else "0"))
print("OVERWRITTEN=" + ("1" if overwritten else "0"))
print("MERGED=" + ",".join(removed_tags))
PYEOF
  } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" SK5_HOST="$sk5_host" SK5_PORT="$sk5_port" SK5_USER="$sk5_user" SK5_PASS="$sk5_pass" SK5_TAG="$sk5_tag" ROUTE_MODE="$route_mode" SELECTED_INB="$selected_inb_indices" UDP_MODE="$udp_mode" XRAY_BIN="$XRAY_BIN" python3 - 2>&1); then
    rm -f "$cookie_file"
    echo "错误：添加 sk5 出站失败：$apply_result"
    return 1
  fi
  rm -f "$cookie_file"
  local final_tag="" final_bound="" final_unbound="" final_ds="" final_ds_adj="0" final_overwritten="0" final_merged=""
  while IFS= read -r line; do
    case "$line" in
      TAG=*) final_tag="${line#TAG=}" ;;
      BOUND=*) final_bound="${line#BOUND=}" ;;
      UNBOUND=*) final_unbound="${line#UNBOUND=}" ;;
      DS=*) final_ds="${line#DS=}" ;;
      DS_ADJ=*) final_ds_adj="${line#DS_ADJ=}" ;;
      OVERWRITTEN=*) final_overwritten="${line#OVERWRITTEN=}" ;;
      MERGED=*) final_merged="${line#MERGED=}" ;;
    esac
  done <<< "$apply_result"
  echo ""
  if [ "$final_overwritten" = "1" ]; then
    echo -e "\033[0;32m✓ 同出站已覆盖更新并生效\033[0m"
  else
    echo -e "\033[0;32m✓ sk5 出站已添加并生效\033[0m"
  fi
  echo "出站标签：$final_tag"
  if [ -n "$final_merged" ]; then
    echo "已合并清理重复出站：$final_merged"
  fi
  echo "代理地址：${sk5_host}:${sk5_port}"
  if [ -n "$probe_exit_ip" ]; then
    echo "落地出口 IP：${probe_exit_ip}"
  fi
  if [ -n "$sk5_user" ]; then
    echo "认证方式：用户名密码 (${sk5_user})"
  else
    echo "认证方式：无认证"
  fi
  if [ "$route_mode" = "1" ]; then
    echo "生效策略：默认全局出站"
  elif [ "$route_mode" = "2" ]; then
    echo "生效策略：仅绑定入站 (${final_bound})，已开启域名嗅探与 targetStrategy=AsIs 远端解析"
    if [ "$udp_mode" = "block_quic" ]; then
      echo "UDP 策略：已对所选入站阻断 QUIC (UDP 443) 防止超时降级"
    elif [ "$udp_mode" = "block_all_udp" ]; then
      echo "UDP 策略：已对所选入站阻断全部 UDP 流量"
    else
      echo "UDP 策略：所选入站全量 TCP+UDP 走 sk5"
    fi
    if [ -n "$final_unbound" ]; then
      echo "未受影响入站：${final_unbound}（保持原有直连/分流配置不变）"
    fi
  else
    echo "生效策略：仅添加到出站列表"
  fi
  if [ "$final_ds_adj" = "1" ]; then
    echo "路由解析策略：已自动从 IPOnDemand 优化为 ${final_ds}（杜绝中转机本地发 DNS 查询，同时保留其他入站规则）"
  elif [ -n "$final_ds" ]; then
    echo "路由解析策略：${final_ds}"
  fi
  echo "防泄漏提示：中转机服务端已隔离锁死，请在客户端侧同时开启“远程 DNS / FakeDNS”并禁用浏览器 WebRTC，确保全链路零泄漏。"
}
manage_sk5_outbounds() {
  if ! prepare_panel_session; then
    return 1
  fi
  local cookie_file="$SESSION_COOKIE_FILE"
  while true; do
    echo ""
    echo "==== SOCKS5(sk5) 出站管理 ===="
    local status_out
    if ! status_out=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
client = PanelClient(os.environ["PANEL_BASE_URL"], os.environ["COOKIE_FILE"])
client.fetch_csrf()
inb_res = client.request_json("panel/api/inbounds/list")
inbounds = inb_res.get("obj") or []
xs, _, _ = client.get_xray_setting()
items, unbound_inbs, ds = list_sk5_outbounds_status(xs, inbounds)
print("DS=" + ds)
print("UNBOUND=" + (", ".join(unbound_inbs) if unbound_inbs else "无"))
for idx, item in enumerate(items, start=1):
    auth_txt = f"认证:{item['user']}" if item["user"] else "无认证"
    roles = []
    if item["is_global"]:
        roles.append("默认全局")
    if item["bound_inbounds"]:
        roles.append("绑定入站:" + ",".join(item["bound_inbounds"]) + f"[{item['udp_desc']}]")
    if not roles:
        roles.append("仅在出站列表(未绑定路由)")
    role_txt = " | ".join(roles)
    print(f"SK5={idx}|{item['tag']}|{item['host']}|{item['port']}|{item['user']}|{item['password']}|{auth_txt}|{role_txt}")
for idx, item in enumerate(inbounds, start=1):
    if isinstance(item, dict):
        i_tag = item.get("tag") or f"inbound-{item.get('port', '')}"
        i_remark = item.get("remark") or i_tag
        print(f"INB={idx}|{i_tag}|{i_remark}|{item.get('protocol', '')}|{item.get('port', '')}")
PYEOF
    } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" python3 - 2>&1); then
      echo "错误：读取 sk5 出站状态失败：$status_out"
      rm -f "$cookie_file"
      return 1
    fi
    local cur_ds="" cur_unbound=""
    local -a sk5_rows=() inb_rows=()
    while IFS= read -r line; do
      case "$line" in
        DS=*) cur_ds="${line#DS=}" ;;
        UNBOUND=*) cur_unbound="${line#UNBOUND=}" ;;
        SK5=*) sk5_rows+=("${line#SK5=}") ;;
        INB=*) inb_rows+=("${line#INB=}") ;;
      esac
    done <<< "$status_out"
    echo "路由策略：${cur_ds} | 未绑定任何 sk5 的入站：${cur_unbound}"
    if [ "${#sk5_rows[@]}" -eq 0 ]; then
      echo "当前暂无已配置的 sk5 出站。"
    else
      echo "当前 sk5 出站列表："
      for row in "${sk5_rows[@]}"; do
        IFS='|' read -r s_idx s_tag s_host s_port s_user s_pass s_auth s_role <<< "$row"
        echo "${s_idx}) [${s_tag}] ${s_host}:${s_port} (${s_auth}) | ${s_role}"
      done
    fi
    echo ""
    echo "1) 添加 / 覆盖 sk5 出站"
    echo "2) 检测指定 sk5 连通性、落地 IP 与 UDP 支持"
    echo "3) 修改指定 sk5 的入站绑定 / UDP 防泄漏策略"
    echo "4) 解绑指定 sk5 的入站规则（保留出站，不影响其他入站）"
    echo "5) 删除指定 sk5 出站（自动清理关联隔离规则）"
    echo "6) 刷新列表"
    echo "0) 退出"
    local m_choice
    read -rp "请输入管理选项[1-6/0]: " m_choice
    case "$m_choice" in
      1)
        add_sk5_outbound || true
        ;;
      2|3|4|5)
        if [ "${#sk5_rows[@]}" -eq 0 ]; then
          echo "当前没有可操作的 sk5 出站，请先添加。"
          continue
        fi
        local target_idx=""
        if [ "${#sk5_rows[@]}" -eq 1 ]; then
          read -rp "请输入要操作的 sk5 编号（回车默认1）: " target_idx
          if [ -z "$target_idx" ]; then
            target_idx="1"
          fi
        else
          read -rp "请输入要操作的 sk5 编号 (1-${#sk5_rows[@]}): " target_idx
        fi
        target_idx=$(echo "$target_idx" | tr -d '[:space:]')
        if ! [[ "$target_idx" =~ ^[0-9]+$ ]] || [ "$target_idx" -lt 1 ] || [ "$target_idx" -gt "${#sk5_rows[@]}" ]; then
          echo "错误：无效的 sk5 编号。"
          continue
        fi
        local sel_row="${sk5_rows[$((target_idx - 1))]}"
        local t_idx t_tag t_host t_port t_user t_pass t_auth t_role
        IFS='|' read -r t_idx t_tag t_host t_port t_user t_pass t_auth t_role <<< "$sel_row"
        if [ "$m_choice" = "2" ]; then
          echo "正在检测 [${t_tag}] (${t_host}:${t_port})..."
          local p_out p_tcp="0" p_udp="0" p_ip="" p_udp_msg="" p_err=""
          p_out=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
res = probe_sk5_proxy(os.environ["SK5_HOST"], os.environ["SK5_PORT"], os.environ.get("SK5_USER", ""), os.environ.get("SK5_PASS", ""))
print("TCP_OK=" + ("1" if res["tcp_ok"] else "0"))
print("UDP_OK=" + ("1" if res["udp_ok"] else "0"))
print("EXIT_IP=" + res["exit_ip"])
print("UDP_DETAIL=" + res["udp_detail"])
print("ERROR=" + res["error"])
PYEOF
          } | SK5_HOST="$t_host" SK5_PORT="$t_port" SK5_USER="$t_user" SK5_PASS="$t_pass" python3 - 2>/dev/null || true)
          while IFS= read -r line; do
            case "$line" in
              TCP_OK=*) p_tcp="${line#TCP_OK=}" ;;
              UDP_OK=*) p_udp="${line#UDP_OK=}" ;;
              EXIT_IP=*) p_ip="${line#EXIT_IP=}" ;;
              UDP_DETAIL=*) p_udp_msg="${line#UDP_DETAIL=}" ;;
              ERROR=*) p_err="${line#ERROR=}" ;;
            esac
          done <<< "$p_out"
          if [ "$p_tcp" = "1" ]; then
            echo -e "\033[0;32m✓ TCP 与认证通过\033[0m"
            [ -n "$p_ip" ] && echo -e "✓ 落地出口 IP：\033[0;32m${p_ip}\033[0m" || echo "⚠ 未获取到落地出口 IP"
            [ "$p_udp" = "1" ] && echo -e "\033[0;32m✓ UDP 检测：${p_udp_msg}\033[0m" || echo -e "\033[1;33m⚠ UDP 检测：${p_udp_msg}\033[0m"
          else
            echo -e "\033[0;31m✗ 检测失败：${p_err:-连接超时或认证失败}\033[0m"
          fi
        elif [ "$m_choice" = "3" ]; then
          echo "正在修改 [${t_tag}] 的生效策略："
          echo "1) 设为默认全局出站"
          echo "2) 绑定指定入站节点走此 sk5（严格防泄漏隔离，不影响其他入站）"
          local bind_mode
          read -rp "请输入选项[1/2]（默认2）: " bind_mode
          if [ -z "$bind_mode" ]; then
            bind_mode="2"
          fi
          local sel_inb="" udp_m="block_quic"
          if [ "$bind_mode" = "2" ]; then
            if [ "${#inb_rows[@]}" -eq 0 ]; then
              echo "错误：当前没有任何入站节点。"
              continue
            fi
            echo "当前入站节点列表："
            for irow in "${inb_rows[@]}"; do
              IFS='|' read -r i_idx i_tag i_remark i_proto i_port <<< "$irow"
              echo "${i_idx}) [${i_tag}] ${i_remark} (${i_proto}:${i_port})"
            done
            if [ "${#inb_rows[@]}" -eq 1 ]; then
              read -rp "请输入要绑定的节点编号（回车默认1）: " sel_inb
              [ -z "$sel_inb" ] && sel_inb="1"
            else
              read -rp "请输入要绑定的节点编号（多选用逗号分隔，例如 1,2）: " sel_inb
            fi
            sel_inb=$(echo "$sel_inb" | tr -d '[:space:]')
            if [ -z "$sel_inb" ]; then
              echo "错误：未选择任何入站节点。"
              continue
            fi
            if ! select_udp_mode_prompt "0"; then
              continue
            fi
            udp_m="$SELECTED_UDP_MODE"
          elif [ "$bind_mode" != "1" ]; then
            echo "错误：无效选项。"
            continue
          fi
          local mod_res
          if mod_res=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
client = PanelClient(os.environ["PANEL_BASE_URL"], os.environ["COOKIE_FILE"])
client.fetch_csrf()
xs, outbound_test_url, api_prefix = client.get_xray_setting()
target_tag = os.environ["TARGET_TAG"]
bind_mode = os.environ["BIND_MODE"]
outbounds = xs.get("outbounds") if isinstance(xs.get("outbounds"), list) else []
if bind_mode == "1":
    for idx, ob in enumerate(outbounds):
        if isinstance(ob, dict) and ob.get("tag") == target_tag:
            outbounds.insert(0, outbounds.pop(idx))
            break
    xs["outbounds"] = outbounds
    routing = xs.get("routing") if isinstance(xs.get("routing"), dict) else {"domainStrategy": "AsIs", "rules": []}
    if routing.get("domainStrategy") == "IPOnDemand":
        routing["domainStrategy"] = "IPIfNonMatch"
    rules = routing.get("rules") if isinstance(routing.get("rules"), list) else []
    filter_keys = {"domain", "domains", "ip", "port", "sourcePort", "source", "user", "inboundTag", "protocol", "attrs"}
    for rule in rules:
        if isinstance(rule, dict) and rule.get("outboundTag") == "direct" and not any(k in rule and rule[k] for k in filter_keys):
            rule["outboundTag"] = target_tag
    routing["rules"] = rules
    xs["routing"] = routing
    print("MSG=已设为默认全局出站")
else:
    _restore_direct_default(xs, target_tag)
    inb_res = client.request_json("panel/api/inbounds/list")
    inbounds = inb_res.get("obj") or []
    selected_parts = [p.strip() for p in os.environ.get("SELECTED_INB", "").split(",") if p.strip()]
    bound_tags, unbound_labels = ensure_bound_inbounds_ready(client, inbounds, selected_parts)
    if not bound_tags:
        raise RuntimeError("所选入站节点编号无效")
    routing = xs.get("routing") if isinstance(xs.get("routing"), dict) else {"domainStrategy": "AsIs", "rules": []}
    unbind_sk5_rules(routing, target_tag)
    routing, _ = apply_bound_sk5_rules(routing, bound_tags, target_tag, os.environ.get("UDP_MODE", "block_quic"))
    xs["routing"] = routing
    msg = "已绑定入站(" + ",".join(bound_tags) + ")"
    if unbound_labels:
        msg += "，未受影响入站(" + ",".join(unbound_labels) + ")"
    print("MSG=" + msg)
client.update_xray_setting(xs, outbound_test_url, api_prefix)
PYEOF
          } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" TARGET_TAG="$t_tag" BIND_MODE="$bind_mode" SELECTED_INB="$sel_inb" UDP_MODE="$udp_m" python3 - 2>&1); then
            echo -e "\033[0;32m✓ 修改成功：${mod_res#MSG=}\033[0m"
          else
            echo "错误：修改绑定策略失败：$mod_res"
          fi
        elif [ "$m_choice" = "4" ]; then
          local unbind_res
          if unbind_res=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
client = PanelClient(os.environ["PANEL_BASE_URL"], os.environ["COOKIE_FILE"])
client.fetch_csrf()
xs, outbound_test_url, api_prefix = client.get_xray_setting()
target_tag = os.environ["TARGET_TAG"]
_restore_direct_default(xs, target_tag)
if isinstance(xs.get("routing"), dict):
    unbind_sk5_rules(xs["routing"], target_tag)
client.update_xray_setting(xs, outbound_test_url, api_prefix)
print("OK")
PYEOF
          } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" TARGET_TAG="$t_tag" python3 - 2>&1); then
            echo -e "\033[0;32m✓ 已解绑 [${t_tag}] 的路由隔离规则（出站配置仍保留，未影响其他入站）\033[0m"
          else
            echo "错误：解绑失败：$unbind_res"
          fi
        elif [ "$m_choice" = "5" ]; then
          local confirm_del
          read -rp "确认删除 sk5 出站 [${t_tag}] (${t_host}:${t_port}) 并清理关联路由规则？[y/N]: " confirm_del
          case "$confirm_del" in
            y|Y)
              local del_res
              if del_res=$({ printf '%s\n' "$PY_HTTP_LIB"; cat << 'PYEOF'
client = PanelClient(os.environ["PANEL_BASE_URL"], os.environ["COOKIE_FILE"])
client.fetch_csrf()
xs, outbound_test_url, api_prefix = client.get_xray_setting()
delete_sk5_outbound(xs, os.environ["TARGET_TAG"])
client.update_xray_setting(xs, outbound_test_url, api_prefix)
print("OK")
PYEOF
              } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" TARGET_TAG="$t_tag" python3 - 2>&1); then
                echo -e "\033[0;32m✓ 已删除 sk5 出站 [${t_tag}] 并清理其关联规则\033[0m"
              else
                echo "错误：删除失败：$del_res"
              fi
              ;;
            *) echo "已取消删除。" ;;
          esac
        fi
        ;;
      6) continue ;;
      0)
        rm -f "$cookie_file"
        echo "已退出 sk5 出站管理"
        return 0
        ;;
      *) echo "无效选项" ;;
    esac
  done
}
uninstall_panel() {
  echo "==== 卸载 3x-ui 面板并清理所有数据 ===="
  local xui_cmd=""
  for cmd in "x-ui" "3x-ui" "/usr/bin/x-ui" "/usr/local/bin/x-ui"; do
    if command -v "$cmd" >/dev/null 2>&1 || [ -x "$cmd" ]; then
      xui_cmd="$cmd"
      break
    fi
  done
  if [ -n "$xui_cmd" ]; then
    printf "y\n" | "$xui_cmd" uninstall >/dev/null 2>&1 || true
  fi
  systemctl stop x-ui 2>/dev/null || service x-ui stop 2>/dev/null || true
  systemctl disable x-ui 2>/dev/null || true
  systemctl stop 3x-ui 2>/dev/null || true
  systemctl disable 3x-ui 2>/dev/null || true
  pkill -f "/usr/local/x-ui" 2>/dev/null || true
  pkill -f "/usr/local/3x-ui" 2>/dev/null || true
  rm -rf /etc/systemd/system/x-ui.service /etc/systemd/system/x-ui.service.d /etc/systemd/system/3x-ui.service /etc/systemd/system/3x-ui.service.d
  systemctl daemon-reload 2>/dev/null || true
  systemctl reset-failed 2>/dev/null || true
  rm -rf /etc/x-ui /etc/3x-ui /usr/local/x-ui /usr/local/3x-ui /etc/default/x-ui /var/log/x-ui* /var/log/3x-ui* /var/log/xray*
  rm -f /usr/bin/x-ui /usr/bin/3x-ui /usr/local/bin/x-ui /usr/local/bin/3x-ui
  echo -e "\033[0;32m✓ 3x-ui 面板及所有数据已彻底卸载删除\033[0m"
}
echo "====== 3x-ui 管理脚本 ======"
echo "1) 安装面板"
echo "2) 卸载面板"
echo "3) 重置账号密码"
echo "4) 添加 SOCKS5(sk5) 出站"
echo "5) SOCKS5(sk5) 出站管理"
echo "0) 退出"
read -rp "请输入选项[1/2/3/4/5/0]: " choice
case "$choice" in
  1) install_panel ;;
  2) uninstall_panel ;;
  3) reset_account ;;
  4) add_sk5_outbound ;;
  5) manage_sk5_outbounds ;;
  0) echo "已退出"; exit 0 ;;
  *) echo "无效选项"; exit 1 ;;
esac
