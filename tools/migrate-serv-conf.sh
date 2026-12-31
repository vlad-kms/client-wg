#!/bin/sh

CONF="${AWG_CONF:-awg0.conf}"
cp -p "$CONF" "${CONF}.bak.$(date +%Y%m%d_%H%M%S)"
if [ "$1" = "1" ]; then
    # Все после 'Client' до конца строки
    awk '
    /^[[:space:]]*###[[:space:]]+Client[[:space:]]+/ {
        line = $0
        sub(/^[[:space:]]*###[[:space:]]+Client[[:space:]]+/, "", line)
        sub(/[[:space:]]*$/, "", line)
        pending_name = line
        next
    }
    /^[[:space:]]*###[[:space:]]+END[[:space:]]+Client[[:space:]]+/ {
        pending_name = ""
        next
    }
    /^\[Peer\]/ {
        print $0
        if (pending_name != "") {
            print "# NAME = " pending_name
            pending_name = ""
        }
        next
    }
    { print $0 }
    ' "$CONF" > "${CONF}.tmp" && mv "${CONF}.tmp" "$CONF" && chmod 0600 "$CONF"
elif [ -z "$1" ] || [ "$1" = "2" ]; then
    # Только первое слово после 'Client'
    awk '
    /^[[:space:]]*###[[:space:]]+Client[[:space:]]+/ {
        pending_name = $3
        next
    }
    /^[[:space:]]*###[[:space:]]+END[[:space:]]+Client[[:space:]]+/ {
        pending_name = ""
        next
    }
    /^\[Peer\]/ {
        print $0
        if (pending_name != "") {
            print "# NAME = " pending_name
            pending_name = ""
        }
        next
    }
    { print $0 }
    ' "$CONF" > "${CONF}.tmp" && mv "${CONF}.tmp" "$CONF" && chmod 0600 "$CONF"
else
    echo "Если есть аргумент, то он должен быть числовым 1..2"
fi