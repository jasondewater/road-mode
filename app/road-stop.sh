if launchctl print "$target" >/dev/null 2>&1; then
    if guard_running; then
        launchctl kill SIGTERM "$target" || true
        wait_for_normal_sleep || true
    fi
    if ! launchctl bootout "$target"; then
        if launchctl print "$target" >/dev/null 2>&1; then exit 1; fi
    fi
fi
if [[ "$(sleep_disabled)" != 0 ]]; then
    if [[ ! -r "$owner" ]] || ! IFS= read -r owner_pid < "$owner" || [[ ! "$owner_pid" =~ ^[1-9][0-9]*$ ]]; then
        printf 'Road Mode does not own this sleep override. Restore it using the app or settings that applied it.\n' >&2
        exit 1
    fi
    pmset -a disablesleep 0
fi
[[ "$(sleep_disabled)" == 0 ]]
rm -f "$owner"
write_status OFF 'Stopped. Normal sleep enabled.'
