#!/usr/bin/env bash
set -e
PANEL_PORT=7019
USERNAME="admin"
PASSWORD="yao581581"
INSTALL_SCRIPT_URL="https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/config.json"
read -r -d '' DEFAULT_CONFIG_JSON << 'JSONEOF' || true
{
  "log": {
    "loglevel": "none"
  },
  "inbounds": [
    {
      "port": 443,
      "listen": "0.0.0.0",
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "9e264d67-fe47-4d2f-b55e-631a12e46a30",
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
          "dest": "dash.cloudflare.com:443",
          "xver": 0,
          "serverNames": [
            "dash.cloudflare.com"
          ],
          "privateKey": "SBznh0LAR5I-Xo2XDMAJrCC_UoS1Wb7gjycfKTFyZmA",
          "shortIds": [
            "abcdef12"
          ]
        }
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
get_setting_table() {
  SETTING_TABLE="settings"
  if [ -n "$DB_FILE" ] && [ -f "$DB_FILE" ] && command -v sqlite3 >/dev/null 2>&1; then
    local detected
    detected=$(sqlite3 "$DB_FILE" "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('settings', 'setting') LIMIT 1;" 2>/dev/null || echo "")
    if [ -n "$detected" ]; then
      SETTING_TABLE="$detected"
    fi
  fi
}
load_panel_conn_info() {
  PANEL_ACTIVE_PORT="$PANEL_PORT"
  PANEL_SCHEME="http"
  PANEL_HOST="127.0.0.1"
  WEB_BASE_PATH="/"
  get_setting_table
  if [ -n "$DB_FILE" ] && [ -f "$DB_FILE" ] && command -v sqlite3 >/dev/null 2>&1; then
    local db_port db_path db_cert db_key db_listen
    db_port=$(sqlite3 "$DB_FILE" "SELECT value FROM ${SETTING_TABLE} WHERE key = 'webPort';" 2>/dev/null || echo "")
    if [[ "$db_port" =~ ^[0-9]+$ ]] && [ "$db_port" -gt 0 ] && [ "$db_port" -le 65535 ]; then
      PANEL_ACTIVE_PORT="$db_port"
    fi
    db_path=$(sqlite3 "$DB_FILE" "SELECT value FROM ${SETTING_TABLE} WHERE key = 'webBasePath';" 2>/dev/null || echo "")
    if [ -n "$db_path" ]; then
      WEB_BASE_PATH="$db_path"
    fi
    db_cert=$(sqlite3 "$DB_FILE" "SELECT value FROM ${SETTING_TABLE} WHERE key = 'webCertFile';" 2>/dev/null || echo "")
    db_key=$(sqlite3 "$DB_FILE" "SELECT value FROM ${SETTING_TABLE} WHERE key = 'webKeyFile';" 2>/dev/null || echo "")
    if [ -n "$db_cert" ] && [ -n "$db_key" ]; then
      PANEL_SCHEME="https"
    fi
    db_listen=$(sqlite3 "$DB_FILE" "SELECT value FROM ${SETTING_TABLE} WHERE key = 'webListen';" 2>/dev/null || echo "")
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
import http.cookiejar
import json
import os
import re
import ssl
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
        try:
            req = urllib.request.Request(f"{self.base_url}csrf-token", headers={"Accept": "application/json", "Accept-Encoding": "identity"}, method="GET")
            with self.opener.open(req, timeout=10) as resp:
                hdr = resp.headers.get("X-CSRF-Token") or resp.headers.get("x-csrf-token")
                if hdr:
                    token = hdr.strip()
                raw = resp.read().decode("utf-8", errors="ignore").strip()
                if not token and raw:
                    try:
                        parsed = json.loads(raw)
                        if isinstance(parsed, dict):
                            for key in ("obj", "token", "csrfToken", "data"):
                                val = parsed.get(key)
                                if isinstance(val, str) and val.strip():
                                    token = val.strip()
                                    break
                    except Exception:
                        if not raw.startswith("<"):
                            token = raw
        except urllib.error.HTTPError as e:
            if e.code != 404:
                pass
        except Exception:
            pass
        if not token:
            try:
                req = urllib.request.Request(self.base_url, headers={"Accept": "text/html", "Accept-Encoding": "identity"}, method="GET")
                with self.opener.open(req, timeout=10) as resp:
                    hdr = resp.headers.get("X-CSRF-Token") or resp.headers.get("x-csrf-token")
                    if hdr:
                        token = hdr.strip()
                    else:
                        html = resp.read().decode("utf-8", errors="ignore")
                        m = re.search(r'<meta[^>]+name=["\']csrf-token["\'][^>]+content=["\']([^"\']+)["\']', html, re.IGNORECASE)
                        if not m:
                            m = re.search(r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+name=["\']csrf-token["\']', html, re.IGNORECASE)
                        if m:
                            token = m.group(1).strip()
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
        try:
            xray_res = self.request_json("panel/api/xray/", method="POST")
            api_prefix = "panel/api/xray"
        except RuntimeError as e:
            if "HTTP 404" in str(e):
                xray_res = self.request_json("panel/xray/", method="POST")
                api_prefix = "panel/xray"
            else:
                raise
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
PYEOF
import_builtin_nodes() {
  find_xray_bin
  NODE_SUMMARY_OUTPUT=""
  IMPORTED_PORTS=""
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
            for ob in cfg["outbounds"]:
                tag = ob.get("tag")
                replaced = False
                if tag:
                    for idx, existing in enumerate(new_outbounds):
                        if isinstance(existing, dict) and existing.get("tag") == tag:
                            if existing != ob:
                                new_outbounds[idx] = ob
                                modified = True
                            replaced = True
                            break
                if not replaced and ob not in new_outbounds:
                    new_outbounds.append(ob)
                    modified = True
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
    match = re.search(r"(?:Public\s*key|PublicKey|Password)\s*:\s*(\S+)", out, re.IGNORECASE)
    return match.group(1).strip() if match else ""
def random_sub_id():
    alphabet = string.ascii_lowercase + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(16))
list_res = client.request_json("panel/api/inbounds/list")
if not list_res.get("success"):
    raise RuntimeError(f"获取节点列表失败: {list_res.get('msg', '未知错误')}")
existing_inbounds = list_res.get("obj") or []
existing_ports = set()
for item in existing_inbounds:
    if isinstance(item, dict) and item.get("port") is not None:
        existing_ports.add(int(item["port"]))
ports_to_allow = []
summary_lines = []
for idx, inbound in enumerate(inbounds, start=1):
    port = int(inbound["port"])
    protocol = inbound["protocol"]
    listen = inbound.get("listen", "")
    remark = inbound.get("remark") or inbound.get("tag") or f"{protocol}-{port}"
    ports_to_allow.append(str(port))
    if port in existing_ports:
        summary_lines.append(f"跳过已存在端口 {port} ({remark})")
        continue
    settings = copy.deepcopy(inbound.get("settings") or {})
    clients = settings.get("clients")
    if isinstance(clients, list):
        for c_idx, c_item in enumerate(clients, start=1):
            if not c_item.get("email"):
                c_item["email"] = f"node-{port}-{c_idx}"
            c_item.setdefault("enable", True)
            c_item.setdefault("limitIp", 0)
            c_item.setdefault("totalGB", 0)
            c_item.setdefault("expiryTime", 0)
            c_item.setdefault("reset", 0)
            c_item.setdefault("tgId", "")
            if not c_item.get("subId"):
                c_item["subId"] = random_sub_id()
    if protocol == "vless":
        settings.setdefault("decryption", "none")
        if isinstance(settings.get("fallbacks"), list) and not settings["fallbacks"]:
            settings.pop("fallbacks", None)
    stream = copy.deepcopy(inbound.get("streamSettings") or {})
    network = stream.get("network", "tcp")
    security = stream.get("security", "none")
    if network == "tcp":
        stream.setdefault("tcpSettings", {"acceptProxyProtocol": False, "header": {"type": "none"}})
    if security == "reality":
        rs = stream.setdefault("realitySettings", {})
        rs.setdefault("show", False)
        rs.setdefault("xver", 0)
        rs.setdefault("minClientVer", "")
        rs.setdefault("maxClientVer", "")
        rs.setdefault("maxTimeDiff", 0)
        rs_settings = rs.setdefault("settings", {})
        rs_settings.setdefault("fingerprint", "chrome")
        rs_settings.setdefault("serverName", "")
        rs_settings.setdefault("spiderX", "/")
        if not rs_settings.get("publicKey") and rs.get("privateKey"):
            derived_pbk = derive_public_key(rs["privateKey"])
            if derived_pbk:
                rs_settings["publicKey"] = derived_pbk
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
    if inbound.get("tag"):
        payload["tag"] = inbound["tag"]
    add_res = client.request_json("panel/api/inbounds/add", payload=payload)
    if not add_res.get("success"):
        raise RuntimeError(f"添加节点 {remark} (端口 {port}) 失败: {add_res.get('msg', '未知错误')}")
    existing_ports.add(port)
    summary_lines.append(f"已导入节点：{remark} ({protocol}:{port})")
    if protocol == "vless" and isinstance(clients, list) and clients:
        c_first = clients[0]
        uid = c_first.get("id", "")
        flow = c_first.get("flow", "")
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
print("PORTS=" + ",".join(ports_to_allow))
for line in summary_lines:
    print("INFO=" + line)
PYEOF
  } | CONFIG_FILE="$CONFIG_FILE" DEFAULT_CONFIG_JSON="$DEFAULT_CONFIG_JSON" PANEL_BASE_URL="$PANEL_BASE_URL" USERNAME="$USERNAME" PASSWORD="$PASSWORD" XRAY_BIN="$XRAY_BIN" SERVER_IP="$SERVER_IP" python3 - 2>&1); then
    echo "警告：自动导入内置节点失败：$py_output"
    return 0
  fi
  while IFS= read -r line; do
    case "$line" in
      PORTS=*)
        IMPORTED_PORTS="${line#PORTS=}"
        ;;
      INFO=*)
        if [ -z "$NODE_SUMMARY_OUTPUT" ]; then
          NODE_SUMMARY_OUTPUT="${line#INFO=}"
        else
          NODE_SUMMARY_OUTPUT="${NODE_SUMMARY_OUTPUT}"$'\n'"${line#INFO=}"
        fi
        ;;
    esac
  done <<< "$py_output"
  if command -v ufw >/dev/null 2>&1 && [ -n "$IMPORTED_PORTS" ]; then
    local IFS=','
    for p in $IMPORTED_PORTS; do
      if [ -n "$p" ]; then
        ufw allow "${p}"/tcp >/dev/null 2>&1 || true
      fi
    done
  fi
}
install_panel() {
  echo "正在安装 3x-ui 面板，请稍候..."
  if ! command -v apt >/dev/null 2>&1; then
    echo "错误：当前系统不是基于 Debian/Ubuntu"
    exit 1
  fi
  apt update -y >/dev/null 2>&1
  apt install -y curl socat sqlite3 python3 >/dev/null 2>&1
  printf "y\n%s\n" "$PANEL_PORT" | bash <(curl -Ls "$INSTALL_SCRIPT_URL") >/dev/null 2>&1
  find_xui_bin
  if [ -z "$XUI_BIN" ]; then
    echo "错误：未找到 x-ui 可执行文件"
    return 1
  fi
  "$XUI_BIN" setting -port "$PANEL_PORT" >/dev/null 2>&1 || true
  "$XUI_BIN" setting -username "$USERNAME" -password "$PASSWORD" >/dev/null 2>&1 || true
  find_db_file
  get_setting_table
  "$XUI_BIN" setting -webBasePath / >/dev/null 2>&1 || "$XUI_BIN" setting -webPath / >/dev/null 2>&1 || true
  if [ -n "$DB_FILE" ] && [ -f "$DB_FILE" ] && command -v sqlite3 >/dev/null 2>&1; then
    sqlite3 "$DB_FILE" "UPDATE ${SETTING_TABLE} SET value = '/' WHERE key = 'webBasePath';" >/dev/null 2>&1 || \
    sqlite3 "$DB_FILE" "INSERT OR REPLACE INTO ${SETTING_TABLE} (key, value) VALUES ('webBasePath', '/');" >/dev/null 2>&1 || true
    WEB_PATH=$(sqlite3 "$DB_FILE" "SELECT value FROM ${SETTING_TABLE} WHERE key = 'webBasePath';" 2>/dev/null || echo "")
    if [ "$WEB_PATH" != "/" ]; then
      sqlite3 "$DB_FILE" "DELETE FROM ${SETTING_TABLE} WHERE key = 'webBasePath'; INSERT INTO ${SETTING_TABLE} (key, value) VALUES ('webBasePath', '/');" >/dev/null 2>&1 || true
    fi
  fi
  load_panel_conn_info
  restart_xui_service
  wait_for_panel || sleep 3
  if command -v ufw >/dev/null 2>&1; then
    ufw allow "${PANEL_PORT}"/tcp >/dev/null 2>&1 || true
  fi
  echo ""
  echo "==== 安装完成 ===="
  SERVER_IP=$(curl -4s https://api.ipify.org 2>/dev/null || curl -4s https://ifconfig.me 2>/dev/null || echo "<你的公网IP>")
  echo "正在导入内置节点配置..."
  import_builtin_nodes
  PANEL_DOMAIN_INPUT=""
  read -rp "是否配置自定义域名用于访问面板？(y/N): " _use_domain
  echo ""
  if [[ "$_use_domain" =~ ^[Yy]$ ]]; then
    read -rp "请输入域名（例如 panel.example.com）: " PANEL_DOMAIN_INPUT
    PANEL_DOMAIN_INPUT=$(echo "$PANEL_DOMAIN_INPUT" | tr -d '[:space:]')
    if [ -n "$PANEL_DOMAIN_INPUT" ]; then
      echo "正在为域名 $PANEL_DOMAIN_INPUT 配置 nginx..."
      apt update -y >/dev/null 2>&1
      apt install -y nginx certbot python3-certbot-nginx >/dev/null 2>&1 || true
      cat > /etc/nginx/sites-available/3x-ui << EOF
server {
    listen 80;
    server_name ${PANEL_DOMAIN_INPUT};
    location / {
        proxy_pass http://127.0.0.1:${PANEL_PORT};
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
      ln -sf /etc/nginx/sites-available/3x-ui /etc/nginx/sites-enabled/ 2>/dev/null || true
      rm -f /etc/nginx/sites-enabled/default 2>/dev/null || true
      nginx -t >/dev/null 2>&1 && systemctl restart nginx >/dev/null 2>&1
      if command -v ufw >/dev/null 2>&1; then
        ufw allow 80/tcp >/dev/null 2>&1 || true
        ufw allow 443/tcp >/dev/null 2>&1 || true
      fi
    else
      echo "域名为空，跳过域名配置。"
    fi
  else
    :
  fi
  echo ""
  echo -e "\033[0;32m✓ 服务安装完成\033[0m"
  echo ""
  echo -e "\033[1;33m3x-ui 管理面板地址:\033[0m"
  if [ -n "$PANEL_DOMAIN_INPUT" ]; then
    echo -e "\033[0;32mhttp://${PANEL_DOMAIN_INPUT}\033[0m"
  fi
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
  get_setting_table
  if [ -n "$DB_FILE" ] && [ -f "$DB_FILE" ]; then
    if ! command -v sqlite3 >/dev/null 2>&1; then
      echo "安装 sqlite3 工具..."
      apt update -y && apt install -y sqlite3 2>/dev/null || true
    fi
    if command -v sqlite3 >/dev/null 2>&1; then
      echo "设置面板路径为根目录..."
      sqlite3 "$DB_FILE" "UPDATE ${SETTING_TABLE} SET value = '/' WHERE key = 'webBasePath';" 2>/dev/null || \
      sqlite3 "$DB_FILE" "INSERT OR REPLACE INTO ${SETTING_TABLE} (key, value) VALUES ('webBasePath', '/');" 2>/dev/null || true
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
add_sk5_outbound() {
  echo "==== 添加 SOCKS5(sk5) 出站 ===="
  find_xui_bin
  find_db_file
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
  local raw_sk5_input
  read -rp "请输入 sk5 地址（支持 ip:port:user:pass / socks5://... / 或只填 IP）: " raw_sk5_input
  raw_sk5_input=$(echo "$raw_sk5_input" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  if [ -z "$raw_sk5_input" ]; then
    rm -f "$cookie_file"
    echo "错误：SOCKS5 地址不能为空。"
    return 1
  fi
  local parsed_info sk5_host="" sk5_port="" sk5_user="" sk5_pass=""
  if ! parsed_info=$(RAW_SK5="$raw_sk5_input" python3 - << 'PYEOF'
import os
import urllib.parse
raw = os.environ["RAW_SK5"].strip()
host = ""
port = ""
user = ""
password = ""
if "://" in raw:
    u = urllib.parse.urlparse(raw)
    host = u.hostname or ""
    port = str(u.port or "")
    user = urllib.parse.unquote(u.username or "")
    password = urllib.parse.unquote(u.password or "")
elif "@" in raw:
    auth_part, addr_part = raw.rsplit("@", 1)
    if ":" in auth_part:
        user, password = auth_part.split(":", 1)
    else:
        user = auth_part
    if addr_part.startswith("[") and "]:" in addr_part:
        host, port = addr_part[1:].split("]:", 1)
    elif ":" in addr_part:
        host, port = addr_part.rsplit(":", 1)
    else:
        host = addr_part.strip("[]")
else:
    parts = raw.split(":")
    if len(parts) == 1:
        host = raw.strip("[]")
    elif len(parts) == 2:
        host, port = parts[0].strip("[]"), parts[1]
    elif len(parts) == 4:
        host, port, user, password = parts[0].strip("[]"), parts[1], parts[2], parts[3]
    elif raw.startswith("[") and "]:" in raw:
        host, port = raw[1:].split("]:", 1)
    else:
        host = raw
if not host:
    raise SystemExit(1)
print(f"HOST={host}")
print(f"PORT={port}")
print(f"USER={user}")
print(f"PASS={password}")
PYEOF
  ); then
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
      read -rsp "请输入 sk5 密码: " sk5_pass
      echo ""
    fi
  fi
  local sk5_tag
  read -rp "请输入出站标识 tag（回车默认 sk5-${sk5_port}）: " sk5_tag
  sk5_tag=$(echo "$sk5_tag" | tr -d '[:space:]')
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
  echo "2) 绑定指定入站节点走此 sk5"
  echo "3) 仅添加到出站列表（不改动路由规则）"
  local route_mode
  read -rp "请输入选项[1/2/3]（默认1）: " route_mode
  if [ -z "$route_mode" ]; then
    route_mode="1"
  fi
  local selected_inb_indices=""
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
    read -rp "请输入要绑定的节点编号（多选用逗号分隔，例如 1,2）: " selected_inb_indices
    selected_inb_indices=$(echo "$selected_inb_indices" | tr -d '[:space:]')
    if [ -z "$selected_inb_indices" ]; then
      rm -f "$cookie_file"
      echo "错误：未选择任何入站节点。"
      return 1
    fi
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
existing_tags = {ob.get("tag") for ob in outbounds if isinstance(ob, dict) and ob.get("tag")}
tag = os.environ.get("SK5_TAG", "").strip()
port = int(os.environ["SK5_PORT"])
if not tag:
    base_tag = f"sk5-{port}"
    tag = base_tag
    suffix = 2
    while tag in existing_tags:
        tag = f"{base_tag}-{suffix}"
        suffix += 1
server_obj = {"address": os.environ["SK5_HOST"], "port": port}
sk5_user = os.environ.get("SK5_USER", "")
sk5_pass = os.environ.get("SK5_PASS", "")
if sk5_user or sk5_pass:
    server_obj["users"] = [{"user": sk5_user, "pass": sk5_pass, "level": 0}]
new_outbound = {"tag": tag, "protocol": "socks", "settings": {"servers": [server_obj]}}
route_mode = os.environ["ROUTE_MODE"]
outbounds = [ob for ob in outbounds if not (isinstance(ob, dict) and ob.get("tag") == tag)]
if route_mode == "1":
    outbounds.insert(0, new_outbound)
else:
    outbounds.append(new_outbound)
xs["outbounds"] = outbounds
routing = xs.get("routing")
if not isinstance(routing, dict):
    routing = {"domainStrategy": "AsIs", "rules": []}
rules = routing.get("rules")
if not isinstance(rules, list):
    rules = []
bound_tags = []
if route_mode == "1":
    filter_keys = {"domain", "domains", "ip", "port", "sourcePort", "source", "user", "inboundTag", "protocol", "attrs"}
    for rule in rules:
        if isinstance(rule, dict) and rule.get("outboundTag") == "direct":
            if not any(k in rule and rule[k] for k in filter_keys):
                rule["outboundTag"] = tag
elif route_mode == "2":
    inb_res = client.request_json("panel/api/inbounds/list")
    inbounds = inb_res.get("obj") or []
    idx_map = {}
    for idx, item in enumerate(inbounds, start=1):
        if isinstance(item, dict):
            idx_map[str(idx)] = item.get("tag") or f"inbound-{item.get('port', '')}"
    for part in os.environ.get("SELECTED_INB", "").split(","):
        part = part.strip()
        if part in idx_map and idx_map[part] not in bound_tags:
            bound_tags.append(idx_map[part])
    if not bound_tags:
        raise RuntimeError("所选入站节点编号无效")
    bound_set = set(bound_tags)
    cleaned_rules = []
    for rule in rules:
        if isinstance(rule, dict) and isinstance(rule.get("inboundTag"), list):
            other_keys = set(rule.keys()) - {"type", "inboundTag", "outboundTag", "enabled", "id"}
            if not other_keys:
                remaining = [t for t in rule["inboundTag"] if t not in bound_set]
                if not remaining:
                    continue
                rule = dict(rule)
                rule["inboundTag"] = remaining
        cleaned_rules.append(rule)
    new_rule = {"type": "field", "inboundTag": bound_tags, "outboundTag": tag}
    insert_pos = 0
    for idx, rule in enumerate(cleaned_rules):
        if isinstance(rule, dict):
            if rule.get("outboundTag") == "api" or (rule.get("outboundTag") == "blocked" and "geoip:private" in (rule.get("ip") or [])):
                insert_pos = idx + 1
    cleaned_rules.insert(insert_pos, new_rule)
    rules = cleaned_rules
routing["rules"] = rules
xs["routing"] = routing
client.update_xray_setting(xs, outbound_test_url, api_prefix)
print(f"TAG={tag}")
print("BOUND=" + ",".join(bound_tags))
PYEOF
  } | PANEL_BASE_URL="$PANEL_BASE_URL" COOKIE_FILE="$cookie_file" SK5_HOST="$sk5_host" SK5_PORT="$sk5_port" SK5_USER="$sk5_user" SK5_PASS="$sk5_pass" SK5_TAG="$sk5_tag" ROUTE_MODE="$route_mode" SELECTED_INB="$selected_inb_indices" python3 - 2>&1); then
    rm -f "$cookie_file"
    echo "错误：添加 sk5 出站失败：$apply_result"
    return 1
  fi
  rm -f "$cookie_file"
  local final_tag="" final_bound=""
  while IFS= read -r line; do
    case "$line" in
      TAG=*) final_tag="${line#TAG=}" ;;
      BOUND=*) final_bound="${line#BOUND=}" ;;
    esac
  done <<< "$apply_result"
  echo ""
  echo -e "\033[0;32m✓ sk5 出站已添加并生效\033[0m"
  echo "出站标签：$final_tag"
  echo "代理地址：${sk5_host}:${sk5_port}"
  if [ -n "$sk5_user" ]; then
    echo "认证方式：用户名密码 (${sk5_user})"
  else
    echo "认证方式：无认证"
  fi
  if [ "$route_mode" = "1" ]; then
    echo "生效策略：默认全局出站"
  elif [ "$route_mode" = "2" ]; then
    echo "生效策略：绑定入站节点 (${final_bound})"
  else
    echo "生效策略：仅添加到出站列表"
  fi
}
uninstall_panel() {
  echo "==== 卸载 3x-ui 面板 ===="
  if command -v x-ui >/dev/null 2>&1; then
    x-ui uninstall
  elif command -v 3x-ui >/dev/null 2>&1; then
    3x-ui uninstall
  elif [ -x /usr/local/x-ui/x-ui ]; then
    /usr/local/x-ui/x-ui uninstall
  elif [ -x /usr/local/3x-ui/3x-ui ]; then
    /usr/local/3x-ui/3x-ui uninstall
  else
    echo "未找到 x-ui / 3x-ui 可执行文件，可能尚未安装。"
  fi
}
echo "====== 3x-ui 管理脚本 ======"
echo "1) 安装面板"
echo "2) 卸载面板"
echo "3) 重置账号密码"
echo "4) 添加 SOCKS5(sk5) 出站"
echo "0) 退出"
read -rp "请输入选项[1/2/3/4/0]: " choice
case "$choice" in
  1) install_panel ;;
  2) uninstall_panel ;;
  3) reset_account ;;
  4) add_sk5_outbound ;;
  0) echo "已退出"; exit 0 ;;
  *) echo "无效选项"; exit 1 ;;
esac
