#!/bin/bash
# Run in test.sh's disposable workspace with the pinned Nikki and staged r54.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
export IPKG_INSTROOT="$PWD/mock"
mkdir -p mock/{lib,etc/nikki/scripts,etc/nikkic/scripts,var/run/{nikki,nikkic},var/lock}
sed 's|"/var/run/|"$IPKG_INSTROOT/var/run/|g' nikki/files/scripts/include.sh > mock/etc/nikki/scripts/include.sh
sed 's|/var/|$IPKG_INSTROOT/var/|g' root/etc/nikkic/scripts/interlock.sh > mock/etc/nikkic/scripts/interlock.sh
cat > mock/lib/functions.sh <<'MOCK'
config_load() { test "$1" = nikki; }
config_get_bool() { case "$1" in core_only) core_only=0 ;; *) export "$1=1" ;; esac; }
config_get() { case "$1" in tun_device) tun_device=nikki ;; *) export "$1=tun" ;; esac; }
pidof() { test "$1" = mihomo && test "${live:-0}" = 1; }
nft() {
    case "$1" in
        insert) echo "$*" >> mock/rules ;;
        list) echo "${tables:-}" ;;
        *) return 1 ;;
    esac
}
ubus() { echo '{}'; }
ucode() { test "$PEER" = nikkic; }
MOCK
include=nikki/files/scripts/firewall_include.sh
run_include() {
    : > mock/rules
    timeout 3 sh "$include"
    test "$(wc -l < mock/rules)" = "$1"
}
# The unmodified fw4 entry accepts a stale TUN solely on saved UCI.
touch mock/var/run/nikkic/hijack-owned
run_include 3
cp mock/rules mock/expected
git apply "$here/nikki-fw4.patch"
if (action=start; initscript=/etc/init.d/nikki; . mock/etc/nikkic/scripts/interlock.sh) 2>/dev/null; then
    echo 'Nikki start should have been rejected' >&2
    exit 1
fi
run_include 0
live=1 run_include 0
touch mock/var/run/nikki/started.flag
live=1 run_include 0
rm mock/var/run/nikkic/hijack-owned
live=1 tables='table inet nikkic' run_include 0
run_include 0
# service_started holds FD 5 and invokes the include before setting hijacked.flag.
exec 5>>mock/var/lock/nikki-services.lock
flock -x 5
live=1 run_include 3
cmp mock/expected mock/rules
exec 5>&-
touch mock/var/run/nikki/hijacked.flag
live=1 run_include 3
cmp mock/expected mock/rules
echo "PASS original fw4 reproducer, blocked start, startup and firewall reload"

. root/etc/nikkic/scripts/cron.sh
NIKKIC_CRONTAB="$PWD/mock/crontab"
NIKKIC_CRON_LOCK="$PWD/mock/cron.lock"
echo '0 3 * * * /etc/init.d/nikkic scheduled_restart #nikkic scheduled restart' > mock/crontab
nikkic_service_crontab 1 '0 4 * * *' 1 '*/5 * * * *'
test "$(wc -l < mock/crontab)" = 2
cp mock/crontab mock/saved
echo '0 2 * * * /etc/init.d/nikki restart #nikki scheduled restart' >> mock/crontab
sed -i '/#nikki/d' mock/crontab
cmp mock/saved mock/crontab
nikkic_service_crontab 0 '' 0 ''
test ! -s mock/crontab
echo "PASS r54 cron migration, Nikki cleanup and Concord removal"
