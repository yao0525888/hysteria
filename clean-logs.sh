#!/bin/bash
export LANG=en_US.UTF-8
if [ "$EUID" -ne 0 ]; then
    echo "请使用 root 权限运行此脚本"
    exit 1
fi
mkdir -p /etc/systemd/journald.conf.d /etc/cron.daily >/dev/null 2>&1
cat > /etc/systemd/journald.conf.d/99-disable-logs.conf << 'EOF'
[Journal]
Storage=none
ForwardToSyslog=no
ForwardToKMsg=no
ForwardToConsole=no
ForwardToWall=no
EOF
systemctl restart systemd-journald >/dev/null 2>&1 || true
systemctl disable --now rsyslog.service syslog.socket >/dev/null 2>&1 || true
systemctl mask rsyslog.service syslog.socket >/dev/null 2>&1 || true
rm -rf /var/log/journal >/dev/null 2>&1 || true
for svc in frps xray hysteria-server hysteria-server2; do
    if systemctl list-unit-files "${svc}.service" 2>/dev/null | grep -q "^${svc}\.service" || [ -f "/etc/systemd/system/${svc}.service" ]; then
        mkdir -p "/etc/systemd/system/${svc}.service.d"
        cat > "/etc/systemd/system/${svc}.service.d/99-no-logs.conf" << 'EOF'
[Service]
StandardOutput=null
StandardError=null
EOF
        if [[ "$svc" == hysteria-server* ]]; then
            echo "Environment=HYSTERIA_LOG_LEVEL=error" >> "/etc/systemd/system/${svc}.service.d/99-no-logs.conf"
        fi
    fi
done
if [ -f /etc/frp/frps.toml ] && ! grep -qE '^\s*log\.' /etc/frp/frps.toml; then
    cp -n /etc/frp/frps.toml /etc/frp/frps.toml.bak >/dev/null 2>&1 || true
    cp /etc/frp/frps.toml /tmp/frps_check.toml
    printf '\nlog.to = "/dev/null"\nlog.level = "error"\n' >> /tmp/frps_check.toml
    if [ -x /usr/local/frp/frps ] && /usr/local/frp/frps verify -c /tmp/frps_check.toml >/dev/null 2>&1; then
        mv /tmp/frps_check.toml /etc/frp/frps.toml
    else
        rm -f /tmp/frps_check.toml
    fi
fi
if [ -f /usr/local/etc/xray/config.json ] && command -v jq >/dev/null 2>&1; then
    cp -n /usr/local/etc/xray/config.json /usr/local/etc/xray/config.json.bak >/dev/null 2>&1 || true
    if jq '.log = {"loglevel":"none","access":"none","error":"none"}' /usr/local/etc/xray/config.json > /tmp/xray_check.json 2>/dev/null; then
        if [ -x /usr/local/bin/xray ] && /usr/local/bin/xray run -test -config /tmp/xray_check.json >/dev/null 2>&1; then
            mv /tmp/xray_check.json /usr/local/etc/xray/config.json
        else
            rm -f /tmp/xray_check.json
        fi
    else
        rm -f /tmp/xray_check.json
    fi
fi
systemctl daemon-reload >/dev/null 2>&1 || true
for svc in frps xray hysteria-server hysteria-server2; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
        systemctl restart "$svc" >/dev/null 2>&1 || true
    fi
done
rm -rf /var/log/*.gz /var/log/*.[0-9] /var/log/*.[0-9].gz /var/log/*.old /var/log/apt/*.gz /var/log/unattended-upgrades/*.gz /var/log/sysstat/sa* >/dev/null 2>&1 || true
find /var/log -maxdepth 3 -type f -exec truncate -s 0 {} + >/dev/null 2>&1 || true
if command -v docker >/dev/null 2>&1; then
    find /var/lib/docker/containers -type f -name '*-json.log' -exec truncate -s 0 {} + >/dev/null 2>&1 || true
fi
cat > /etc/cron.daily/clear-system-logs << 'EOF'
#!/bin/sh
find /var/log -maxdepth 3 -type f -exec truncate -s 0 {} + 2>/dev/null || true
rm -rf /var/log/*.gz /var/log/*.[0-9] /var/log/*.[0-9].gz 2>/dev/null || true
if command -v docker >/dev/null 2>&1; then
    find /var/lib/docker/containers -type f -name '*-json.log' -exec truncate -s 0 {} + 2>/dev/null || true
fi
EOF
chmod +x /etc/cron.daily/clear-system-logs >/dev/null 2>&1 || true
echo "已完成全面禁日志与定时兜底配置"
df -hT /
du -sh /var/log 2>/dev/null || true