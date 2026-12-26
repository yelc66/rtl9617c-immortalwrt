nikki_peer_idle() {
    local peer="$1" core="$2" tables state
    [ ! -e "/var/run/$peer/started.flag" ] &&
        [ ! -e "/var/run/$peer/hijacked.flag" ] &&
        [ ! -e "/var/run/$peer/hijack-owned" ] || return 1
    if pidof "$core" >/dev/null; then return 1; fi
    tables=$(nft list tables) || return 1
    if printf '%s\n' "$tables" | grep -qx "table inet $peer"; then return 1; fi
    # Include respawning instances, even during the gap between processes.
    state=$(ubus -t 3 call service list "{\"name\":\"$peer\"}") || return 1
    PEER="$peer" STATE="$state" ucode -e '
        const services = json(getenv("STATE"));
        const name = getenv("PEER");
        if (type(services) != "object") exit(1);
        if (!(name in services)) exit(0);
        if (type(services[name]) != "object") exit(1);
        // A disabled service may have only a reload trigger.
        if (!("instances" in services[name])) exit(0);
        const instances = services[name].instances;
        if (type(instances) != "object" || length(keys(instances))) exit(1);
    '
}

# Sourced before rc.common dispatch. FD 5 survives the asynchronous boot_func.
case "$action" in
    # service_started invokes this include with the service lock already held.
    nikki_fw4) nikki_peer_idle nikkic concord; return $? ;;
    stop|shutdown|stop_for_removal) ;;
    start|boot|trace|reload|restart|scheduled_restart) ;;
    *) return 0 ;;
esac
exec 5>>/var/lock/nikki-services.lock || return 1
flock -x 5 || return 1
case "$action" in
    stop|shutdown|stop_for_removal) return 0 ;;
esac

case "${initscript##*/}" in
    *nikkic)
        # The original fw4 include also keys off saved UCI when Mihomo is stopped.
        if (config_load nikki && config_get_bool nikki_enabled config enabled 0 &&
            [ "$nikki_enabled" = 0 ]) && nikki_peer_idle nikki mihomo; then
            return 0
        fi ;;
    *) nikki_peer_idle nikkic concord && return 0 ;;
esac
echo "Nikki / Nikki Concord conflict or unknown service state. Disable and stop the other service first." >&2
return 1
