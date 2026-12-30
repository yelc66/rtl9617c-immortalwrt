"""Adapt only the staged r54 tree. Fail closed if a pinned anchor changes."""
import json
import shutil
import sys
from pathlib import Path

root = Path(sys.argv[1])
scripts = root / "etc/nikkic/scripts"
resources = root / "www/luci-static/resources"


def replace(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"unexpected r54 anchor {old!r}")
    return text.replace(old, new)


def cut(text, start, end):
    first = text.index(start)
    return text[:first] + text[text.index(end, first):]


uci = root / "etc/config/nikkic"
config = cut(uci.read_text(), "config subscription 'subscription'", "config mixin 'mixin'")
config = replace(config, "option 'profile' 'subscription:subscription'", "option 'profile' ''")
config = replace(config, "config proxy 'proxy'\n\toption 'enabled' '1'",
                 "config proxy 'proxy'\n\toption 'enabled' '0'")
for key in ("tun_enabled", "dns_enabled", "ipv4_dns_hijack", "ipv6_dns_hijack",
            "fake_ip_ping_hijack", "ipv4_proxy", "ipv6_proxy", "router_proxy", "lan_proxy"):
    config = replace(config, f"option '{key}' '1'", f"option '{key}' '0'")
# Nikki's cleanup unconditionally flushes tables 80/81, even on a disabled reload.
config, routing = config.split("config routing 'routing'")
config = replace(config, "option 'tun_device' 'nikki'", "option 'tun_device' 'nikkic'")
for old, new in (("nikki", "nikkic"), ("nikki-dummy", "nikkic-dummy"),
                 ("0x12061206", "0x12061207"), ("0x80", "0x82"), ("0x81", "0x83"),
                 ("1024", "1026"), ("1025", "1027"), ("80", "82"), ("81", "83")):
    routing = routing.replace(f"'{old}'", f"'{new}'")
uci.write_text(config + "config routing 'routing'" + routing)

(root / "etc/uci-defaults/99_firewall_nikkic").unlink()
shutil.copyfile(Path(__file__).with_name("interlock.sh"), scripts / "interlock.sh")
init = root / "etc/init.d/nikkic"
text = replace(init.read_text(), "START=99", '''# Both rootfs preparation and apk default_postinst invoke rc.common automatically.
case "$action" in
    enable|start)
        [ -z "$IPKG_INSTROOT" ] && [ "$pkgname" != luci-app-nikki-concord ] || exit 0 ;;
esac
case "$action" in
    boot|start|trace|restart|scheduled_restart|reload)
        # A standalone APK on older firmware lacks the reverse interlock.
        [ -f /etc/nikkic/scripts/interlock.sh ] &&
            grep -Fq '. /etc/nikkic/scripts/interlock.sh' /etc/rc.common || exit 1 ;;
esac
START=99''')
anchor = '\t\t: >> "$TEMP_DIR/hijack-entries" || return 1'
init.write_text(replace(text, anchor, '\t\t"$SH_DIR/firewall-register.sh" || return 1\n' + anchor))
# Nikki removes every crontab line containing "#nikki". Read both r54 tags
# when rescheduling, but write only the distinct spaced form.
cron = scripts / "cron.sh"
text = cron.read_text()
for task in ("scheduled restart", "log scheduled clear"):
    text = replace(text, f"/#nikkic {task}$/d", r"/# \{0,1\}nikkic " + task + "$/d")
    text = replace(text, f" #nikkic {task}", f" # nikkic {task}")
cron.write_text(text)

dashboard = scripts / "update-dashboard.sh"
dashboard.write_text(replace(dashboard.read_text(), " --insecure ", " "))

# Keep the controller's dashboard API. Remove the unsigned package updater,
# including both front ends, the RPC implementation and its permissions.
(scripts / "upgrade.sh").unlink()
acl = root / "usr/share/rpcd/acl.d/luci-app-nikkic.json"
data = json.loads(acl.read_text())
for access, method in (("read", "check_update"), ("read", "upgrade_status"), ("write", "upgrade_app")):
    data["luci-app-nikkic"][access]["ubus"]["luci.nikkic"].remove(method)
acl.write_text(json.dumps(data, indent=4) + "\n")
rpc = root / "usr/share/rpcd/ucode/luci.nikkic"
text = cut(rpc.read_text(), "    check_update: {", "\tversion: {")
rpc.write_text(replace(text, "        if (index(flags, 'u') >= 0) res.upgrade = methods.upgrade_status.call();\n", ""))

tools = resources / "tools/nikkic.js"
text = cut(tools.read_text(), "const callCheckUpdate=", "const callOverview=")
tools.write_text(cut(text, "checkUpdate:function()", "status:async function()"))

app = resources / "view/nikkic/app.js"
text = cut(app.read_text(), "function phaseLabel(", "const appSpec=")
text = cut(text, "const initUpgrade=", "const stats=")
text = cut(text, "let upgradeActive=", "const shell=")
text = cut(text, "function showUpgradeState(", "const openDashBtn=")
text = cut(text, "E('button',{\ntype:'button',\nclass:'nk-tile-btn',\nclick:function () {\nif (upgradeActive)", "openDashBtn\n")
text = cut(text, "if (initUpgrade.state", "shell.applyStatus(")
text = cut(text, "if (r.upgrade)", "shell.applyStatus(")
text = replace(text, "overview('vsu')", "overview('vs')")
text = replace(text, "overview(upgradeActive?'u':'')", "overview('')")
for status in ("initStatus", "r.status"):
    text = replace(text, f"nikkic.statusDuringUpgrade({status},upgradeSeenAt)", status)
app.write_text(text)

classic = app.parent / "classic/app.js"
text = cut(classic.read_text(), "nikkic.upgradeStatus?", "]);")
text = cut(text, "const updateBox=", "function showWarnings(")
text = text.replace("function showWarnings(", "let previousReport;\nfunction showWarnings(")
text = cut(text, "function setUpdateBox(", "showWarnings(data[4]);")
text = cut(text, "if (data[5]?.state", "let m,s,o;")
text = cut(text, "if (upgradeActive", "return Promise.all(tasks)")
text = cut(text, "if (upgrade)\n", "updateStatus(document")
text = cut(text, "o=s.option(form.Button,'check_update')", "s=m.section(form.NamedSection,'config'")
text = replace(text, "nikkic.statusDuringUpgrade(running,upgradeSeenAt)", "running")
text = replace(text, "[running,report,upgrade]", "[running,report]")
classic.write_text(replace(text, "[warningBox,updateBox,node]", "[warningBox,node]"))
