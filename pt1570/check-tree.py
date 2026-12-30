"""Check the generated service tree, both after staging and inside the final ITB."""
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
etc = root / "etc"
home = etc / "nikkic"
config = etc / "config/nikkic"
core = root / "usr/libexec/nikkic"
share = root / "usr/share"
js = root / "www/luci-static/resources"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


sections = {}
for line in config.read_text().splitlines():
    fields = shlex.split(line, comments=True)
    if not fields:
        continue
    if fields[0] == "config":
        section = fields[2] if len(fields) == 3 else None
        require(fields[1] != "subscription", "preconfigured subscription")
        if section:
            require(section not in sections, f"duplicate {section}")
            sections[section] = {}
    elif fields[0] == "option":
        _, key, value = fields
        if key in ("password", "api_secret", "url"):
            require(not value, f"preconfigured {key}")
        if section:
            sections[section][key] = value
for section, keys in {
    "config": "enabled scheduled_restart",
    "proxy": "enabled ipv4_dns_hijack ipv6_dns_hijack fake_ip_ping_hijack ipv4_proxy ipv6_proxy router_proxy lan_proxy",
    "mixin": "tun_enabled dns_enabled tun_dns_hijack",
}.items():
    for key in keys.split():
        require(sections[section][key] == "0", f"{section}.{key} must be off")
require(sections["config"]["init"] == "1" and not sections["config"]["profile"], "bad initialization")
require(sections["mixin"]["tun_device"] == "nikkic", "shared TUN")
require(sections["routing"]["tproxy_route_table"] == "82" and
        sections["routing"]["tun_route_table"] == "83", "shared route tables")
require(config.stat().st_mode & 0o077 == 0, "public UCI")
require(not list((etc / "rc.d").glob("*nikkic")), "nikkic autostart")
require(not list((home / "subscriptions").iterdir()), "bundled subscription data")
require((home / "profiles/default.yaml").read_text().strip() == "mode: rule\nrules:\n  - MATCH,DIRECT", "unexpected profile")
require(not (etc / "uci-defaults/99_firewall_nikkic").exists(), "firewall boot hook")
require((etc / "uci-defaults/99_init_nikkic").read_bytes() ==
        (home / "scripts/first-boot.sh").read_bytes(), "unexpected boot script")
require((home / "scripts/interlock.sh").read_bytes() ==
        Path(__file__).with_name("luci-app-nikki-concord").joinpath("interlock.sh").read_bytes(), "service interlock")
require(not (home / "scripts/upgrade.sh").exists(), "unsigned updater")
require((core / "core-revision").read_text().strip() == sha256(core / "concord"), "core hash mismatch")
# Retain the upstream packer's host-path check without building an unsigned APK.
host_paths = re.compile(
    rb"/(?:Users/[^/\s\x00]+/|home/[^/\s\x00]+/\.(?:cargo|rustup)/"
    rb"|root/\.(?:cargo|rustup)/|(?:private/)?var/folders/|private/tmp/"
    rb"|opt/homebrew/|Library/Developer/|Applications/Xcode"
    rb"|tmp/(?:nikkic-|nikki-concord-)|(?:root|var/tmp)/nikki-r[0-9]+-release\.)"
)
for binary in (core / "concord", root / "usr/libexec/nikkic-log"):
    data = binary.read_bytes()
    require(os.fsencode(Path.home()) + b"/" not in data and not host_paths.search(data), "host path in binary")
require((home / "run/dashboard/current").readlink() == Path("bundled"), "dashboard link")
for path in (share / "nikkic/dashboard/index.html", share / "nikkic/dashboard/assets/index-pEas8lRg.js",
             share / "ucode/luci/template/nikkic/config.ut", root / "usr/libexec/nikkic-log",
             root / "usr/lib/lua/luci/i18n/nikkic.zh-cn.lmo", root / "usr/lib/lua/luci/i18n/nikkic.zh-tw.lmo"):
    require(path.stat().st_size > 0, str(path))
menu = json.loads((share / "luci/menu.d/luci-app-nikkic.json").read_text())
require(menu["admin/services/nikkic"]["title"] == "Nikki Concord", "menu")
acl = share / "rpcd/acl.d/luci-app-nikkic.json"
rpc = share / "rpcd/ucode/luci.nikkic"
permissions = json.loads(acl.read_text())["luci-app-nikkic"]
for rules in (permissions["read"], permissions["write"]):
    require(list(rules["ubus"]) == ["luci.nikkic"] and rules["uci"] == ["nikkic"], "ACL namespace")
scripts = [etc / "init.d/nikkic", etc / "hotplug.d/net/99-nikkic", *(home / "scripts").glob("*.sh")]
for path in scripts:
    subprocess.run(["sh", "-n", path], check=True)
views = [*(js / "tools").glob("nikkic*.js"), *(js / "view/nikkic").rglob("*.js")]
for path in views:
    subprocess.run(["node", "--check", path], check=True)
for path in [acl, rpc, *scripts, *views]:
    require(not re.search(r"allow-untrusted|--insecure|upgrade\.sh|upgrade_app|check_update|upgrade_status|upgradeApp|checkUpdate|--force-checksum",
                          path.read_text()), f"unsafe updater in {path}")
print("PASS nikkic defaults, hooks, namespaces, LuCI, dashboard and core digest")
