if [[ "$(sleep_disabled)" == 1 ]]; then
    guard_running && exit 0
    printf 'Sleep is already disabled, and the Road Mode guard is not running. Restore normal sleep before starting Road Mode.\n' >&2
    exit 1
fi

[[ "$(sleep_disabled)" == 0 ]]
if launchctl print "$target" >/dev/null 2>&1; then
    launchctl bootout "$target"
fi
write_status STARTING 'Checking battery and temperature.'
staging=$(mktemp "$run_dir/$label.plist.XXXXXXXX")
printf '%s' '{{PLIST_BASE64}}' | base64 -D > "$staging"
chmod 644 "$staging"
mv -fh "$staging" "$plist"
if ! launchctl bootstrap system "$plist"; then
    write_status ERROR 'Could not start the system sleep guard.'
    exit 1
fi
for attempt in {1..24}; do
    case "$(head -n 1 "$status")" in
        ON)
            if guard_running && [[ "$(sleep_disabled)" == 1 ]]; then exit 0; fi
            ;;
        OFF|ERROR) tail -n +2 "$status" >&2; exit 1 ;;
    esac
    sleep 0.25
done
printf 'The guard is still starting. Check the Road Mode window for live state.\n' >&2
