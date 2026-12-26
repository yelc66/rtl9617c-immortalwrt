# PT1570-H10-CT 2.5G · Nikki Concord r54

工作流只接受手动调度，沿用 51900377404 的参数。默认不装 Lucky，保留 WireGuard、原八个额外包和 DDNS-Go 三包。保留基线的 222 行配置和 278 个已装包，仍排除 FRPC、ZeroTier。配置和包清单各自做包含性检查，原 Nikki、Mihomo 及 LuCI 和翻译另核版本。八个 Git feed 的提交见 `feeds.lock`。原上游脚本拉取的三个 FTTR 本地链接没有记录提交，目标机型不装 FTTR。

构建时在固定的 Nikki feed 中只补 `firewall_include.sh`，保留原 init、配置和 Mihomo。fw4 仅在有启动标记、Mihomo 进程存在且 Concord 空闲时放行。启动时原 init 已持锁，调用 include 后才写入接管标记，因此 include 不重复加锁，也不等待接管标记。换回未打补丁的 Nikki 包会丢失这层保护。

固定上游的 `rc.common` 只对这两项服务做调度检查。为覆盖自带路由的用户配置，两项服务互斥，包括纯核心模式。切换须手动关闭并停止原服务，再启用另一项。检查失败不会代停对方。旧固件单装新 APK 缺少反向检查，启动会被拒绝。

新包不预置订阅，首启或安装只在本机生成随机认证信息。服务、开机启动、TUN、DNS 和透明代理默认关闭。需要自启时另行启用启动项。只有显式开启代理并通过就绪检查才注册防火墙 include。面板更新保留 HTTPS 校验，自签控制器需提供可信证书。

## 离线检查

在本仓库根目录运行，需要 Bash、Git、GNU Make、支持静态链接的宿主 C 编译器、Python 3 和 Node.js。

```sh
bash pt1570/test.sh "$HOME/dev-worktrees/nikki-concord--ss-concord-review1226"
git diff --check
```

测试从本地对象导出固定源码，校验两个补丁、包元数据、LuCI、热插拔、启动项、冲突及哈希拒绝路径。另用原版 fw4 入口复现拒启后的三条放行规则，核对修复后拒启、正常启动及重载。Concord 重写定时任务时兼容旧标记，改用 `# nikkic` 避开原版清理规则。测试用的宿主日志程序、占位核心和未翻译 PO 仅存在于临时目录。

## Ship 复查

工作流单独检出触发提交的 `pt1570/`，在固定上游中新增包。构建使用 Rust 1.100.0、Go 1.27.3、OpenWrt musl GCC/G++、Clang/libclang、CMake、Perl 和 LuCI 的 po2lmo。日志程序沿用原 C 源码和静态链接参数，改用目标 GCC 编译。Rust 构建使用锁文件、动态 musl、Cortex-A53 和 4 KiB jemalloc。Zashboard 3.30.0 来自 r54 源码。APK 使用 OpenWrt 本次构建的签名。

实际 ITB 的安装清单和内核模块目录均须包含 8852CE、8192XBE 两个驱动，通用清单不含机型专属包。原固件归档和验证归档分开。后者含公钥、签名 APK、校验日志、实际安装清单、摘要和可选 Tailscale 库。在验证归档目录用 APK Tools 3 复核，公钥应与同次 ITB 中的 `/etc/apk/keys/public-key.pem` 一致。需从可信运行记录独立确认产物来源。

```sh
sha256sum -c SHA256SUMS
apk --keys-dir "$PWD/keys" --no-network verify ./luci-app-nikki-concord-0.1.0-r54.apk
```

Tailscale 按 r54 设计独立分发，默认不加载。CI 不发布 Release，LuCI 上游下载地址未必有本次构建的库。需要时使用同一验证归档内的 `libconcord_tsnet-aarch64-<SHA256>.so`，保留文件名放在 `/etc/nikkic/tsnet/`，由 root 拥有，仅 root 可写，再从 LuCI 启用。脚本和核心都校验绑定的摘要。
