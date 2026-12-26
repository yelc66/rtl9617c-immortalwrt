#!/bin/bash
# All inputs come from local Git objects. No feeds, network, keys or target needed.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
repo=$(git -C "$here" rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir src bin
ln -s "$repo" src/concord
ln -s "${1:?path to local nikki-concord repository}" src/r54
git -C "$repo" archive 58c68ca206d70abee37ed1b0da16926f027a2ff4 \
    package/base-files package/system/procd/files include rules.mk scripts config feeds.conf.default | tar xf -
git -C "$repo" archive 2f47af550bc2562f103b4966f494e456b0e0b931 nikki | tar xf -
bash "$here/prepare.sh"
pkg=package/luci-app-nikki-concord
make -s -C "$pkg" TOPDIR="$work" OPENWRT_BUILD=1 DUMP=1 > metadata
grep -Fx 'Version: 0.1.0-r54' metadata
cp "$here/51900377404.config" .config
cat >>.config <<'CONFIG'
CONFIG_TARGET_ARCH_PACKAGES="aarch64_cortex-a53"
CONFIG_PACKAGE_luci-app-nikki-concord=y
CONFIG_USE_APK=y
CONFIG_USE_MUSL=y
CONFIG_SIGNED_PACKAGES=y
CONFIG_SIGN_EACH_PACKAGE=y
CONFIG_SIGNATURE_CHECK=y
CONFIG_DOWNLOAD_CHECK_CERTIFICATE=y
CONFIG_BUSYBOX_DEFAULT_FLOCK=y
CONFIG_BUSYBOX_DEFAULT_CMP=y
CONFIG_BUSYBOX_DEFAULT_SHA256SUM=y
CONFIG_BUSYBOX_DEFAULT_FEATURE_MD5_SHA1_SUM_CHECK=y
CONFIG
bash "$here/check-config.sh" >/dev/null
cp .config baseline
for symbol in PACKAGE_nikki SIGN_EACH_PACKAGE PACKAGE_ddns-go; do
    grep -vx "CONFIG_$symbol=y" baseline > .config
    if bash "$here/check-config.sh" >/dev/null 2>&1; then exit 1; fi
done
cp baseline .config
echo CONFIG_PACKAGE_zerotier=y >> .config
if bash "$here/check-config.sh" >/dev/null; then exit 1; fi
echo "PASS configuration, signing and baseline retention"
bash "$pkg/sources.sh" src build
test -s build/core/crates/controller/src/openwrt.rs
test -s build/core/vendor/tailscale/go.mod
# Host log writer, dummy core and untranslated PO bytes exercise staging only.
printf '%s\n' '#!/bin/sh' 'shift; exec cc "$@"' > bin/host-cc
printf '%s\n' '#!/bin/sh' 'cp "$1" "$2"' > bin/po2lmo
chmod +x bin/*
echo fixture | gzip -nc > core.gz
PATH="$work/bin:$PATH" TARGET_CC_NOCACHE=host-cc python3 build/r54/build-root.py root --core core.gz --direct-core
python3 "$pkg/adapt.py" root
bash "$here/test-fw4.sh"
python3 "$here/check-tree.py" root
# Retain r54 UI behavior tests with negative assertions for the removed updater.
sed -f "$here/luci-test.sed" build/r54/check-luci.mjs > check-luci.mjs
node check-luci.mjs root
sh build/r54/check-hotplug.sh root/etc/hotplug.d/net/99-nikkic
cmp build/r54/files/hotplug-net.sh root/etc/hotplug.d/net/99-nikkic
cmp build/r54/files/first-boot.sh root/etc/uci-defaults/99_init_nikkic
grep -Fq "list 'port' '80'" root/etc/config/nikkic
printf x >> root/usr/libexec/nikkic/concord
if python3 "$here/check-tree.py" root >/dev/null 2>&1; then exit 1; fi

# Exercise the actual rc.common dispatch in a disposable root.
cp -R package/base-files/files/{etc,lib} root/
mkdir -p root/etc/rc.d root/usr/share/libubox root/var/lock
touch root/usr/share/libubox/jshn.sh
cp package/system/procd/files/procd.sh root/lib/functions/
cp -R nikki/files root/etc/nikki
cp nikki/files/nikki.init root/etc/init.d/nikki
for service in nikki nikkic; do
    IPKG_INSTROOT="$work/root" bash root/etc/rc.common "root/etc/init.d/$service" enable
done
test -L root/etc/rc.d/S99nikki
test ! -L root/etc/rc.d/S99nikkic
test ! -L root/etc/rc.d/K10nikkic
for action in enable start; do
    pkgname=luci-app-nikki-concord action=$action bash -c '. root/etc/init.d/nikkic; exit 1'
done

# Redirect only filesystem paths. Stub every service/state probe.
mkdir -p run/{nikki,nikkic}
sed -e 's|/var/lock/|./|' -e 's|/var/run/|./run/|g' "$pkg/interlock.sh" > guard
dispatch() (
    initscript=$1 action=$2
    pidof() { [[ ${process:-} == "$1" ]]; }
    nft() { [[ ${nft_error:-0} == 0 ]] && echo "${tables:-}"; }
    ubus() { echo '{}'; }
    ucode() { [[ ${busy:-} != "$PEER" ]]; }
    config_load() { test "$1" = nikki; }
    config_get_bool() { nikki_enabled=${enabled:-0}; }
    . ./guard
)
reject() {
    if dispatch "$@" 2>/dev/null; then echo "unexpected success: $*" >&2; exit 1; fi
}
for action in boot start restart reload trace scheduled_restart; do
    dispatch nikkic "$action"
    dispatch nikki "$action"
    enabled=1 reject nikkic "$action"
    nft_error=1 reject nikki "$action"
    process=mihomo reject nikkic "$action"
    process=concord reject nikki "$action"
    tables='table inet nikki' reject nikkic "$action"
    tables='table inet nikkic' reject nikki "$action"
    busy=nikkic reject S99nikki "$action"
    busy=nikki reject S99nikkic "$action"
done
# A second service must wait until the first publishes its ownership.
exec 4>>nikki-services.lock
flock -x 4
dispatch nikki start 4>&- 2>/dev/null &
waiter=$!
touch run/nikkic/hijack-owned
flock -u 4
if wait "$waiter"; then exit 1; fi
reject nikki start
dispatch nikki stop
echo "PASS default install, boot and bidirectional exclusion"
