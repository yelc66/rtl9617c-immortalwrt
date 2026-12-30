#!/bin/bash
set -euo pipefail
here=$(dirname "$(realpath "$0")")
# Allow new dependencies, but keep every explicit baseline selection.
missing=$(grep -Fvx -f .config "$here/51900377404.config" || test "$?" = 1)
if [[ -n "$missing" ]]; then
    echo "Missing 51900377404 configuration:" >&2
    echo "$missing" >&2
    exit 1
fi
busybox=DEFAULT
if grep -Fxq CONFIG_BUSYBOX_CUSTOM=y .config; then busybox=CONFIG; fi
for symbol in USE_APK USE_MUSL SIGNED_PACKAGES SIGN_EACH_PACKAGE SIGNATURE_CHECK \
    DOWNLOAD_CHECK_CERTIFICATE PACKAGE_luci-app-nikki-concord \
    BUSYBOX_${busybox}_FLOCK BUSYBOX_${busybox}_CMP BUSYBOX_${busybox}_SHA256SUM \
    BUSYBOX_${busybox}_FEATURE_MD5_SHA1_SUM_CHECK; do
    grep -Fx "CONFIG_$symbol=y" .config
done
grep -Fx 'CONFIG_TARGET_ARCH_PACKAGES="aarch64_cortex-a53"' .config
if grep -E '^CONFIG_(BUILDBOT|TARGET_ALL_PROFILES|PACKAGE_((luci-(app|i18n)-)?(frpc|zerotier|lucky)(-zh-cn)?|mihomo-alpha|nikki|mihomo-meta|luci-app-nikki|luci-i18n-nikki-zh-cn))=[ym]$' .config; then
    exit 1
fi
