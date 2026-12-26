#!/bin/bash
# Run at the pinned OpenWrt root before scanning packages.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
pkg=luci-app-nikki-concord
test ! -e "package/$pkg"
cp -R "$here/$pkg" "package/$pkg"
# rc.common covers CLI, LuCI, scheduled restarts, procd and S99nikki at boot.
git apply --check "$here/rc.patch"
git apply "$here/rc.patch"
sed -i '/^src-git rtl9617c/ s/;main$//' feeds.conf.default
while read -r kind feed uri; do
    case "$feed" in
        rtl9617c|rtl9617c_toys) sed -i "/^src-git $feed /s/\$/^${uri##*^}/" feeds.conf.default ;;
        nikki) echo "$kind $feed $uri" >> feeds.conf.default ;;
    esac
done < "$here/feeds.lock"
diff -u "$here/feeds.lock" <(grep '^src-git ' feeds.conf.default)
