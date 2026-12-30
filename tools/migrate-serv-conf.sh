CONF="${AWG_CONF:-awg0.conf}"
cp -p "$CONF" "${CONF}.bak.$(date +%Y%m%d_%H%M%S)" && \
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
