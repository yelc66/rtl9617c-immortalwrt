#!/bin/bash
set -euo pipefail
src=$(realpath "$1")
mkdir -p "$2"/{r54,core}
build=$(realpath "$2")
r54=5e3f1121f8959094ae1df86eb4cef176356e284a
core=3eb1c48768551095ed85057169bfd1ab760c0261
git -C "$src/r54" archive "$r54" | tar -x -C "$build/r54"
test "$(cat "$build/r54/core/upstream-revision")" = "$core"
git -C "$src/concord" archive "$core" | tar -x -C "$build/core"
cd "$build/core"
export GIT_CEILING_DIRECTORIES="$build"
git apply ../r54/core/concord.patch
git apply ../r54/core/concord-openwrt-controller.patch
grep -q -- '--check-openwrt-controller' bins/desktop/src/*.rs
test -s crates/tsnet/go/openwrt-musl-overlay.py

# Only the bounded log writer uses zig cc. Use the same musl GCC as the target.
sed -i -e 's/zig = shutil.which("zig")/zig = os.environ["TARGET_CC_NOCACHE"]/' \
    -e 's/\[zig, "cc", "-target", f"{args.cpu}-linux-musl",/[zig, "-mcpu=cortex-a53",/' ../r54/build-root.py
grep -Fq '[zig, "-mcpu=cortex-a53", "-static", "-Os", "-s",' ../r54/build-root.py
