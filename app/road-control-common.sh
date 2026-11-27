set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
umask 022
label='{{BUNDLE_IDENTIFIER}}'
run_dir=/private/var/run
target=system/$label
status=$run_dir/$label.status
owner=$run_dir/$label.owner
plist=$run_dir/$label.plist

sleep_disabled() {
    local settings
    settings=$(pmset -g) || return 1
    awk '$1 == "SleepDisabled" { print $2; found = 1; exit } END { if (!found) print 0 }' <<< "$settings"
}

write_status() {
    local staging
    staging=$(mktemp "$run_dir/$label.status.XXXXXXXX") || return 1
    printf '%s\n%s\n' "$1" "$2" > "$staging"
    chmod 644 "$staging"
    mv -fh "$staging" "$status"
}

wait_for_normal_sleep() {
    local attempt
    for attempt in {1..20}; do
        if [[ "$(sleep_disabled)" == 0 ]]; then return 0; fi
        sleep 0.5
    done
    return 1
}

guard_running() {
    local job
    job=$(launchctl print "$target" 2>/dev/null) || return 1
    grep -Eq '^[[:space:]]*state = running$' <<< "$job"
}
