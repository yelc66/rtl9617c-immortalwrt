#!/bin/bash
# Run after make, before the original ITB archive step. Never copy the build tree.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
proof=${1:?evidence directory}
mkdir "$proof" "$proof/keys"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
bin=bin/targets/taurus/generic
name=immortalwrt-taurus-generic-youhua_pt1570_h10_ct_2p5g
itb="$bin/$name-squashfs-sysupgrade.itb"
pkg=luci-app-nikki-concord
version=0.1.0-r54
apk=staging_dir/host/bin/apk
root=$work/root
bash "$here/check-config.sh" > "$proof/config-check.txt"
diff -u "$here/feeds.lock" <(grep '^src-git ' "$bin/feeds.buildinfo")
grep -Fx "CONFIG_PACKAGE_$pkg=y" "$bin/config.buildinfo"
grep -Fx 'CONFIG_TARGET_DEVICE_taurus_generic_DEVICE_youhua_pt1570_h10_ct_2p5g=y' "$bin/config.buildinfo"

# mkits.sh + mkimage -E -p put the filesystem at an absolute FIT data-position.
node=/images/rootfs-1
offset=$(fdtget -tu "$itb" "$node" data-position)
size=$(fdtget -tu "$itb" "$node" data-size)
test "$offset" -gt 0
test "$size" -gt 0
dd if="$itb" of="$work/rootfs" bs=1M iflag=skip_bytes,count_bytes skip="$offset" count="$size" status=none
test "$(stat -c%s "$work/rootfs")" = "$size"
staging_dir/host/bin/unsquashfs4 -no-progress -d "$root" "$work/rootfs" etc usr lib www bin sbin
bash -n "$root/etc/rc.common"
grep -Fq '. /etc/nikkic/scripts/interlock.sh' "$root/etc/rc.common"
test -L "$root/etc/rc.d/S99nikki"
test "$(readlink "$root/usr/bin/mihomo")" = /usr/libexec/mihomo
test -x "$root/usr/libexec/mihomo"
for file in etc/init.d/nikkic usr/libexec/nikkic/concord usr/libexec/nikkic-log etc/nikkic/scripts/core.sh; do
    test -x "$root/$file"
done
test -s "$root/usr/share/luci/menu.d/luci-app-nikki.json"
test -s "$root/usr/share/rpcd/ucode/luci.nikki"
cmp feeds/nikki/nikki/files/nikki.init "$root/etc/init.d/nikki"
cmp feeds/nikki/nikki/files/nikki.conf "$root/etc/config/nikki"
fw4="$root/etc/nikki/scripts/firewall_include.sh"
cmp feeds/nikki/nikki/files/scripts/firewall_include.sh "$fw4"
grep -Fq 'action=nikki_fw4' "$fw4"
python3 "$here/check-tree.py" "$root" | tee "$proof/tree-check.txt"
core="$root/usr/libexec/nikkic"
readelf -lW "$core/concord" | grep -F '/lib/ld-musl-aarch64.so.1'
read -r tag cpu digest bytes < "$core/tsnet-manifest"
test "$tag $cpu" = "v$version aarch64"
[[ $digest =~ ^[0-9a-f]{64}$ ]]
asset="libconcord_tsnet-aarch64-$digest.so"
cp build_dir/target-aarch64_cortex-a53_musl*/"$pkg-0.1.0/assets/$asset" "$proof/"
test "$(stat -c%s "$proof/$asset")" = "$bytes"
echo "$digest  $proof/$asset" | sha256sum -c -
grep -aFq "$digest" "$core/concord"
cp "$core"/{core-revision,tsnet-manifest} "$proof/"

# Use the installed database as well as the image manifest (which uses root.orig).
"$apk" --root "$root" --arch aarch64_cortex-a53 --no-network --no-logfile \
    --repositories-file /dev/null list --installed --quiet --manifest | sort | sed 's/ / - /' > "$proof/installed.manifest"
# Device packages are absent from the generic root.orig manifest.
for driver in 8852ce 8192xbe; do
    grep "^kmod-rtw89-$driver - " "$proof/installed.manifest"
    test -s "$root"/lib/modules/*/rtw89_"$driver".ko*
done
for manifest in "$bin/$name.manifest" "$proof/installed.manifest"; do
    grep -Fx "$pkg - $version" "$manifest"
    missing=$(comm -23 <(awk '{print $1}' "$here/51900377404.manifest" | sort) <(awk '{print $1}' "$manifest" | sort))
    if [[ -n "$missing" ]]; then echo "Missing packages in $manifest: $missing" >&2; exit 1; fi
    grep -E '^(nikki|mihomo-meta|luci-app-nikki|luci-i18n-nikki-zh-cn) ' "$here/51900377404.manifest" |
        while read -r entry; do grep -Fx "$entry" "$manifest"; done
    if grep -E '^((luci-(app|i18n)-)?(frpc|zerotier|lucky)(-zh-cn)?|mihomo-alpha) ' "$manifest"; then exit 1; fi
done

# Parse and re-encode only the public key. Verify with an isolated trust directory.
openssl pkey -pubin -in "$root/etc/apk/keys/public-key.pem" -pubout -out "$proof/keys/public-key.pem"
cmp public-key.pem "$proof/keys/public-key.pem"
cmp "$root/etc/apk/keys/public-key.pem" "$proof/keys/public-key.pem"
file="$pkg-$version.apk"
cp "bin/packages/aarch64_cortex-a53/base/$file" "$proof/"
mkdir "$work/empty"
if "$apk" --keys-dir "$work/empty" --no-network verify "$proof/$file" >/dev/null 2>&1; then
    echo "APK accepted without the signing public key" >&2
    exit 1
fi
"$apk" --keys-dir "$proof/keys" --no-network verify "$proof/$file" 2>&1 | tee "$proof/apk-verify.txt"
echo "PASS apk verify, empty trust directory rejected" >> "$proof/apk-verify.txt"
sha256sum "$itb" "$work/rootfs" "$core/concord" | sed 's|  .*/|  |' > "$proof/image.sha256"
(cd "$proof" && sha256sum keys/public-key.pem "$file" "$asset" *.txt *.manifest core-revision tsnet-manifest image.sha256 > SHA256SUMS)
