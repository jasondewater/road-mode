#!/bin/bash
set -euo pipefail

if (( $# != 2 )); then
    printf 'Usage: %s PATH_TO_APP OUTPUT_ZIP\n' "$0" >&2
    exit 2
fi
app=$1
zip=$2
[[ -d "$app" && ! -e "$zip" && ! -L "$zip" ]] || {
    printf 'The app must exist and the ZIP path must be unused.\n' >&2
    exit 1
}
/usr/bin/codesign --verify --strict "$app"
/usr/bin/ditto -c -k --keepParent "$app" "$zip"
/usr/bin/shasum -a 256 "$zip"
