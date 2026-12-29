#!/bin/sh
set -eu
umask 077

fail() {
    printf 'SojuBox: %s\n' "$1" >&2
    exit 1
}

config=/config/config
[ -w /config ] || fail '/config must be writable by the container UID/GID.'
[ -w /run/soju ] || fail 'Mount a private writable tmpfs at /run/soju.'

if [ ! -e "$config" ] && [ ! -L "$config" ]; then
    hostname=${SOJU_HOSTNAME:-soju.local}
    title=${SOJU_TITLE:-Soju}
    port=${SOJU_IRC_PORT:-6667}
    expiry=${SOJU_MESSAGE_EXPIRY:-365d}
    case "$hostname" in
        *[!a-zA-Z0-9.-]*) fail 'SOJU_HOSTNAME must contain only DNS hostname characters.' ;;
    esac
    case "$title" in
        *[!a-zA-Z0-9._\ -]*) fail 'SOJU_TITLE accepts letters, digits, spaces, periods, underscores and hyphens.' ;;
    esac
    case "$port" in
        *[!0-9]*|0*) fail 'SOJU_IRC_PORT must be between 1024 and 65535.' ;;
    esac
    [ "${#port}" -le 5 ] && [ "$port" -ge 1024 ] && [ "$port" -le 65535 ] ||
        fail 'SOJU_IRC_PORT must be between 1024 and 65535.'
    days=${expiry%d}
    case "$days" in
        ''|0*|*[!0-9]*) fail 'SOJU_MESSAGE_EXPIRY must be a positive whole number of days, e.g. 365d.' ;;
    esac
    [ "$expiry" = "${days}d" ] && [ "${#days}" -le 5 ] && [ "$days" -le 100000 ] ||
        fail 'SOJU_MESSAGE_EXPIRY must be between 1d and 100000d.'

    temp=$(mktemp /config/.config.XXXXXX)
    trap 'rm -f "$temp"' EXIT
    trap 'exit 1' HUP INT TERM
    cat >"$temp" <<EOF
hostname $hostname
title "$title"
listen irc+insecure://:$port
listen unix+admin:///run/soju/admin
db sqlite3 /config/soju.db
message-store db
message-expiry $expiry
EOF
    ln -T "$temp" "$config" || [ -f "$config" ] ||
        fail 'Unable to install config. Use appdata on a filesystem that supports hard links.'
    rm -f "$temp"
    trap - EXIT HUP INT TERM
fi

[ -f "$config" ] && [ -r "$config" ] || fail '/config/config must be a readable file.'
exec soju -config "$config" "$@"
