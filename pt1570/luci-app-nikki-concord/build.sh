#!/bin/bash
set -euo pipefail
here=$PWD
cd "$1"
build=$PWD
toolchain=$2
prefix=$3
target=aarch64-unknown-linux-musl
export TARGET_CC_NOCACHE="${prefix}gcc"
export GO="${PT_GO_ROOT:?}/bin/go"
export GOFLAGS=-mod=readonly
export CARGO_TARGET_DIR="$build/target"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER="$TARGET_CC_NOCACHE"
export CC_aarch64_unknown_linux_musl="$TARGET_CC_NOCACHE"
export CXX_aarch64_unknown_linux_musl="${prefix}g++"
export AR_aarch64_unknown_linux_musl="${prefix}ar"
export RANLIB_aarch64_unknown_linux_musl="${prefix}ranlib"
# Native Cargo dependencies can embed __FILE__ from the registry outside $build.
export CFLAGS_aarch64_unknown_linux_musl="-mcpu=cortex-a53 -ffile-prefix-map=$HOME=/rust -ffile-prefix-map=$build=/build"
export CXXFLAGS_aarch64_unknown_linux_musl="$CFLAGS_aarch64_unknown_linux_musl"
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_unknown_linux_musl="--target=$target -isystem $toolchain/include"
export JEMALLOC_SYS_WITH_LG_PAGE=12
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_RUSTFLAGS="-C target-cpu=cortex-a53 \
-C target-feature=-crt-static -C link-self-contained=no \
--remap-path-prefix=$build=/build --remap-path-prefix=$HOME=/rust"
command -v po2lmo
cd core
CC="$TARGET_CC_NOCACHE" CONCORD_TSNET_MUSL=1 sh crates/tsnet/go/build.sh linux arm64 "$build"
CONCORD_TSNET_SHA256=$(sha256sum ../libconcord_tsnet.so | cut -d' ' -f1)
export CONCORD_TSNET_SHA256
# Use the separately built, pinned OpenWrt library, not build.rs's generic Go variant.
rustup run 1.100.0 cargo build --locked --release --target "$target" \
    -p concord-desktop --bin concord --features jemalloc -j2
cd ..
gzip -nc "target/$target/release/concord" > concord.gz
stage=$(mktemp -d "$build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
python3 r54/build-root.py "$stage/root" --cpu aarch64 --direct-core --core concord.gz \
    --tsnet libconcord_tsnet.so --tsnet-assets "$stage/assets" --release-version 0.1.0-r54
python3 "$here/adapt.py" "$stage/root"
for file in "$stage/root"/usr/libexec/{nikkic/concord,nikkic-log} libconcord_tsnet.so; do
    readelf -h "$file" | grep -q 'Machine:.*AArch64'
done
mkdir -p "$stage/root/usr/share/licenses/luci-app-nikkic"
cp core/LICENSE "$stage/root/usr/share/licenses/luci-app-nikkic/concord-LICENSE"
cp core/THIRD_PARTY_NOTICES.md "$stage/root/usr/share/licenses/luci-app-nikkic/"
cp r54/assets/zashboard-LICENSE "$stage/root/usr/share/licenses/luci-app-nikkic/"
rm -rf root assets
mv "$stage"/{root,assets} .
