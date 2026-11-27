set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022
label='{{BUNDLE_IDENTIFIER}}'
run_dir=/private/var/run
status=$run_dir/$label.status
owner=$run_dir/$label.owner

write_status() {
    local staging
    staging=$(mktemp "$run_dir/$label.status.XXXXXXXX") || return 1
    printf '%s\n%s\n' "$1" "$2" > "$staging" &&
        chmod 644 "$staging" &&
        mv -fh "$staging" "$status"
}

record_owner() {
    local staging
    staging=$(mktemp "$run_dir/$label.owner.XXXXXXXX") || return 1
    printf '%s\n' "$$" > "$staging" &&
        chmod 644 "$staging" &&
        mv -fh "$staging" "$owner"
}

sleep_disabled() {
    local settings
    settings=$(pmset -g) || return 1
    awk '$1 == "SleepDisabled" { print $2; found = 1; exit } END { if (!found) print 0 }' <<< "$settings"
}

reason='Stopped. Normal sleep enabled.'
armed=0
auto_sleep=0
battery=
previous_battery=

finish() {
    trap - EXIT
    local attempt
    if (( armed )); then
        if (( auto_sleep )); then
            sync
            pmset displaysleepnow >/dev/null 2>&1 || true
        fi
        for attempt in 1 2 3; do
            if pmset -a disablesleep 0 && [[ "$(sleep_disabled)" == 0 ]]; then
                rm -f "$owner"
                write_status OFF "$reason"
                if (( auto_sleep )); then
                    pmset sleepnow || write_status OFF 'Normal sleep enabled. macOS did not accept the immediate sleep request.'
                fi
                return 0
            fi
            sleep 1
        done
        write_status ERROR 'Sleep override could not be cleared. Use Stop to retry.'
        return 1
    fi
    write_status OFF "$reason"
}

read_battery_percent() {
    local snapshot level registry current maximum
    if snapshot=$(pmset -g batt 2>/dev/null); then
        level=$(awk '/InternalBattery/ && match($0, /[0-9]+%/) { print substr($0, RSTART, RLENGTH - 1); exit }' <<< "$snapshot")
        if [[ "$level" =~ ^[0-9]{1,3}$ ]] && (( 10#$level <= 100 )); then
            printf '%s\n' "$(( 10#$level ))"
            return 0
        fi
    fi

    registry=$(ioreg -a -r -n AppleSmartBattery -d 1 2>/dev/null) || return 1
    current=$(plutil -extract 0.CurrentCapacity raw -o - - <<< "$registry" 2>/dev/null) || return 1
    maximum=$(plutil -extract 0.MaxCapacity raw -o - - <<< "$registry" 2>/dev/null) || return 1
    [[ "$current" =~ ^[0-9]{1,9}$ && "$maximum" =~ ^[0-9]{1,9}$ ]] || return 1
    (( 10#$maximum > 0 && 10#$current <= 10#$maximum )) || return 1
    printf '%s\n' "$(( (10#$current * 100) / 10#$maximum ))"
}

read_limits() {
    local thermal
    if ! battery=$(read_battery_percent); then
        sleep 1
        if ! battery=$(read_battery_percent); then
            if (( armed )); then
                reason='Battery level unavailable. Normal sleep enabled.'
            else
                reason='Road Mode could not read the battery level.'
            fi
            return 1
        fi
    fi
    if (( battery <= 10 )); then
        if (( armed )); then
            reason="Battery reached $battery%. Sleep requested. Unlock is required on wake."
        else
            reason="Battery is at $battery%. Charge above 10% to start Road Mode."
        fi
        return 1
    fi
    thermal=$(osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSProcessInfo.processInfo.thermalState' 2>/dev/null) || thermal=
    case "$thermal" in
        0|1) return 0 ;;
        2|3) reason='Thermal pressure reached serious or higher. Mac requested sleep early.' ;;
        *) reason='Thermal state unavailable. Mac requested sleep early.' ;;
    esac
    return 1
}

trap finish EXIT
trap 'exit 0' HUP INT TERM
if [[ "$(sleep_disabled)" != 0 ]]; then
    reason='A sleep override was already present. Use Stop to restore normal sleep first.'
    exit 1
fi
read_limits || exit 1
if ! record_owner; then
    reason='Could not register ownership of the sleep override.'
    exit 1
fi
armed=1
if ! pmset -a disablesleep 1 || [[ "$(sleep_disabled)" != 1 ]]; then
    reason='macOS did not confirm the override. Normal sleep restored.'
    exit 1
fi

while true; do
    if [[ "$(sleep_disabled)" != 1 ]]; then
        reason='Sleep override was cleared. Normal sleep enabled.'
        exit 0
    fi
    if ! read_limits; then
        auto_sleep=1
        exit 0
    fi
    if [[ "$battery" != "$previous_battery" ]]; then
        write_status ON "Battery: $battery%. Sleeps at 10% or on serious thermal pressure." || exit 1
        previous_battery=$battery
    fi
    sleep 5
done
