#!/bin/bash
# Log file for debugging
# 目前支持少部分第三方软件apk 通过打开shell/apk-custom-packages.sh的注释来集成
source shell/apk-custom-packages.sh
echo "第三方apk软件包: $CUSTOM_PACKAGES"
LOGFILE="/tmp/uci-defaults-log.txt"
echo "Starting 99-custom.sh at $(date)" >> $LOGFILE
echo "编译固件大小为: $PROFILE MB"
echo "Include Docker: $INCLUDE_DOCKER"

echo "Create pppoe-settings"
mkdir -p  /home/build/immortalwrt/files/etc/config

# 创建pppoe配置文件 yml传入环境变量ENABLE_PPPOE等 写入配置文件 供99-custom.sh读取
cat << EOF > /home/build/immortalwrt/files/etc/config/pppoe-settings
enable_pppoe=${ENABLE_PPPOE}
pppoe_account=${PPPOE_ACCOUNT}
pppoe_password=${PPPOE_PASSWORD}
EOF

echo "cat pppoe-settings"
cat /home/build/immortalwrt/files/etc/config/pppoe-settings

if [ -z "$CUSTOM_PACKAGES" ]; then
  echo "⚪️ 未选择 任何第三方软件包"
else
  # ============= 同步第三方插件库==============
  # 同步第三方软件仓库run/apk
  echo "🔄 正在同步第三方软件仓库 Cloning run file repo..."
  git clone --depth=1 https://github.com/wukongdaily/apk.git /tmp/store-apk-repo

  # 拷贝 run/x86 下所有 run 文件和apk文件 到 extra-packages 目录
  mkdir -p /home/build/immortalwrt/extra-packages
  cp -r /tmp/store-apk-repo/run/x86/* /home/build/immortalwrt/extra-packages/

  echo "✅ Run files copied to extra-packages:"
  # 解压并拷贝apk到packages目录
  sh shell/apk-prepare-packages.sh
  # 清理第三方仓库中的旧版包，避免覆盖在线源新版（argon 3.1.4 / 2026-10 geo 数据）
  rm -f /home/build/immortalwrt/packages/luci-theme-argon-2.*.apk \
        /home/build/immortalwrt/packages/luci-app-argon-config-26.159.*.apk \
        /home/build/immortalwrt/packages/luci-i18n-argon-config-zh-cn-26.159.*.apk \
        /home/build/immortalwrt/packages/v2ray-geoip-2026*.apk \
        /home/build/immortalwrt/packages/v2ray-geosite-2026*.apk
  ls -lah /home/build/immortalwrt/packages/
fi


# 输出调试信息
echo "$(date '+%Y-%m-%d %H:%M:%S') - 开始构建固件..."

# ============= imm仓库内的插件==============
# 定义所需安装的包列表 下列插件你都可以自行删减
PACKAGES=""
PACKAGES="$PACKAGES curl"
PACKAGES="$PACKAGES luci-i18n-diskman-zh-cn"
PACKAGES="$PACKAGES luci-i18n-firewall-zh-cn"
PACKAGES="$PACKAGES luci-theme-argon"
PACKAGES="$PACKAGES luci-app-argon-config"
PACKAGES="$PACKAGES luci-i18n-argon-config-zh-cn"
#25.12
PACKAGES="$PACKAGES luci-i18n-package-manager-zh-cn"
PACKAGES="$PACKAGES luci-i18n-ttyd-zh-cn"
PACKAGES="$PACKAGES openssh-sftp-server"

# 文件管理器
PACKAGES="$PACKAGES luci-i18n-filemanager-zh-cn"

# ============= 平滑升级补充：对齐现机已装应用与 Web 架构 =============
# Web 服务改用 nginx（与现机 /etc/config/nginx + quickfile.locations 一致，sysupgrade 保留配置后直接生效）
PACKAGES="$PACKAGES nginx-ssl luci-nginx nginx-mod-luci nginx-mod-ubus nginx-ssl-util"
# 现机已装的官方源插件与常用工具
PACKAGES="$PACKAGES luci-app-airplay2 shairport-sync-openssl luci-app-mwan3 luci-app-wol luci-app-timewol"
PACKAGES="$PACKAGES dae daed coreutils wget-ssl unzip zoneinfo-all ip-full ipset tcping"
PACKAGES="$PACKAGES v2ray-geoip v2ray-geosite"
# rtp2httpd 主程序 3.17.2 由本地 packages 目录提供（在线源无同名主包）；配套 LuCI apk 随固件附带
PACKAGES="$PACKAGES rtp2httpd"
# ======== shell/apk-custom-packages.sh =======
# 合并imm仓库以外的第三方插件 暂时注释
PACKAGES="$PACKAGES $CUSTOM_PACKAGES"


# 判断是否需要编译 Docker 插件
if [ "$INCLUDE_DOCKER" = "yes" ]; then
    PACKAGES="$PACKAGES luci-i18n-dockerman-zh-cn"
    echo "Adding package: luci-i18n-dockerman-zh-cn"
fi

# 若构建openclash 则添加内核
if echo "$PACKAGES" | grep -q "luci-app-openclash"; then
    echo "✅ 已选择 luci-app-openclash，添加 openclash core"
    mkdir -p files/etc/openclash/core
    # Download clash_meta
    META_URL="https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-amd64-v1.tar.gz"
    wget -qO- $META_URL | tar xOvz > files/etc/openclash/core/clash_meta
    chmod +x files/etc/openclash/core/clash_meta
    # Download GeoIP and GeoSite
    wget -q https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat -O files/etc/openclash/GeoIP.dat
    wget -q https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat -O files/etc/openclash/GeoSite.dat
    # Download latest openclash Client
    URL=$(curl -s https://api.github.com/repos/vernesong/OpenClash/releases/latest \
      | grep "browser_download_url.*apk" \
      | head -n1 \
      | cut -d '"' -f 4)
    echo "OpenClash latest apk: $URL"
    wget "$URL" -P /home/build/immortalwrt/packages/
else
    echo "⚪️ 未选择 luci-app-openclash"
fi

if echo "$PACKAGES" | grep -q "luci-app-ssr-plus"; then
    echo "✅ 已选择 luci-app-ssr-plus，添加 mihomo core"
    mkdir -p files/usr/bin
    # Download mihomo
    MIHOMO_URL="https://github.com/MetaCubeX/mihomo/releases/download/v1.19.24/mihomo-linux-amd64-compatible-v1.19.24.gz"
    mkdir -p files/usr/bin
    wget -qO- "$MIHOMO_URL" | gzip -dc > files/usr/bin/mihomo
    chmod +x files/usr/bin/mihomo
    echo "✅ 已下载 mihomo core"
    ls -lah files/usr/bin
else
    echo "⚪️ 未选择 luci-app-ssr-plus"
fi

# ============= 平滑升级：固化 lucky 3.8.1 与 rtp2httpd 3.17.2 =============
# 1) lucky 3.8.1 wanji 官方二进制（双源 + SHA256 校验），覆盖第三方 apk 内的旧版 2.27.2
LUCKY_SHA256="c81713a6260f9b6d6fb2e7a1a28494f3ff0de0b1e2b0bb53d7694c626b9c435d"
for LUCKY_URL in \
  "https://release.66666.host/v3.8.1/3.8.1_wanji/lucky_3.8.1_Linux_x86_64_wanji.tar.gz" \
  "https://lucky666.cn/release/v3.8.1/3.8.1_wanji/lucky_3.8.1_Linux_x86_64_wanji.tar.gz"; do
  wget -q -T 25 -O /tmp/lucky381.tar.gz "$LUCKY_URL" || continue
  if [ "$(sha256sum /tmp/lucky381.tar.gz 2>/dev/null | awk '{print $1}')" = "$LUCKY_SHA256" ]; then
    LUCKY_BIN=$(tar -tzf /tmp/lucky381.tar.gz | grep -E '(^|/)lucky$' | head -n1)
    if [ -n "$LUCKY_BIN" ]; then
      mkdir -p files/usr/bin
      tar -xzOf /tmp/lucky381.tar.gz "$LUCKY_BIN" > files/usr/bin/lucky
      chmod 755 files/usr/bin/lucky
      echo "✅ 已固化 lucky 3.8.1 (sha256 verified)"
      break
    fi
  fi
done
[ -x files/usr/bin/lucky ] || echo "⚠️ lucky 3.8.1 下载失败，将使用第三方 apk 自带版本"

# 2) rtp2httpd 3.17.2 GitHub 官方 apk 三件套，覆盖第三方仓库自带的 3.12.2 与源内 26.298
RTP2_BASE="https://github.com/stackia/rtp2httpd/releases/download/v3.17.2"
mkdir -p /home/build/immortalwrt/packages
rm -f /home/build/immortalwrt/packages/*rtp2httpd-3.12.2*.apk
for RTP2_APK in \
  "rtp2httpd-3.17.2-r1_x86_64.apk" \
  "luci-app-rtp2httpd-3.17.2-r1.apk" \
  "luci-i18n-rtp2httpd-zh-cn-3.17.2.apk"; do
  RTP2_LOCAL=$(echo "$RTP2_APK" | sed 's/_x86_64\.apk$/.apk/')
  if wget -q -T 30 -O "/home/build/immortalwrt/packages/$RTP2_LOCAL" "$RTP2_BASE/$RTP2_APK"; then
    echo "✅ 已准备 $RTP2_LOCAL"
  else
    echo "⚠️ 下载失败 $RTP2_APK"
  fi
done

# 3) 把 rtp2httpd 3.17.2 配套 LuCI apk 随固件附带，刷机后执行
#    apk add --allow-untrusted /etc/smooth-upgrade/*.apk 即可装回匹配版本
mkdir -p files/etc/smooth-upgrade
cp -f /home/build/immortalwrt/packages/luci-app-rtp2httpd-3.17.2-r1.apk \
      /home/build/immortalwrt/packages/luci-i18n-rtp2httpd-zh-cn-3.17.2.apk \
      files/etc/smooth-upgrade/ 2>/dev/null || true

# 4) 证书映射目录（lucky SSL 任务要求存在）
mkdir -p files/etc/certs

# 构建镜像
echo "$(date '+%Y-%m-%d %H:%M:%S') - Building image with the following packages:"
echo "$PACKAGES"

make image PROFILE="generic" PACKAGES="$PACKAGES" FILES="/home/build/immortalwrt/files" ROOTFS_PARTSIZE=$PROFILE

if [ $? -ne 0 ]; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') - Error: Build failed!"
    exit 1
fi

echo "$(date '+%Y-%m-%d %H:%M:%S') - Build completed successfully."
