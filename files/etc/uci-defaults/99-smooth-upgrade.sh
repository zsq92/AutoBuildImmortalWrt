#!/bin/sh
# 平滑升级辅助脚本：仅补齐缺失项，绝不覆盖用户已有的网络/防火墙/LuCI 配置
LOGFILE="/etc/config/uci-defaults-log.txt"
echo "99-smooth-upgrade.sh at $(date)" >> "$LOGFILE"

# lucky SSL 证书任务要求映射目录存在
mkdir -p /etc/certs

# 新装首次启动时安装随固件附带的 rtp2httpd 3.17.2 LuCI 配套包
# （sysupgrade 保留 /etc 时本脚本不会再运行，此时手动执行 apk add --allow-untrusted /etc/smooth-upgrade/*.apk）
if ! apk info -e luci-app-rtp2httpd >/dev/null 2>&1 && [ -d /etc/smooth-upgrade ]; then
    apk add --allow-untrusted /etc/smooth-upgrade/*.apk >/dev/null 2>&1
    echo "Installed bundled rtp2httpd 3.17.2 LuCI apks" >> "$LOGFILE"
fi

# 补齐 lucky watchdog（若尚未配置）
if [ -f /etc/crontabs/root ] && ! grep -q 'pidof lucky' /etc/crontabs/root; then
    echo '*/3 * * * * test -z "$(pidof lucky)" && /etc/init.d/lucky start >/dev/null 2>&1' >> /etc/crontabs/root
    /etc/init.d/cron restart >/dev/null 2>&1
    echo "Added lucky watchdog" >> "$LOGFILE"
fi
