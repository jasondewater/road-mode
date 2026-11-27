#!/bin/bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
output_dir=${1:-"$source_dir/dist"}
mkdir -p "$output_dir"
output_dir=$(cd -- "$output_dir" && pwd -P)
app="$output_dir/Road Mode.app"
if [[ -e "$app" || -L "$app" ]]; then
    printf 'Build output already exists. Select an empty destination.\n' >&2
    exit 1
fi

work_dir=$(mktemp -d "$output_dir/.road-mode-build.XXXXXXXX")
trap 'find "$work_dir" -depth -delete' EXIT
bundle="$work_dir/Road Mode.app"
mkdir -p "$bundle/Contents/MacOS"
cp "$source_dir/Info.plist" "$bundle/Contents/Info.plist"

python3 "$source_dir/generate-commands.py" "$work_dir/RoadGuard.swift"
architecture_list=${ARCHS:-$(uname -m)}
read -r -a architectures <<< "$architecture_list"
products=()
for architecture in "${architectures[@]}"; do
    case "$architecture" in
        arm64|x86_64) ;;
        *) printf 'Unsupported architecture: %s\n' "$architecture" >&2; exit 1 ;;
    esac
    program="$work_dir/RoadMode-$architecture"
    xcrun swiftc -O -target "$architecture-apple-macos26.0" \
        -module-cache-path "$work_dir/swift-cache" \
        "$source_dir/RoadMode.swift" "$work_dir/RoadGuard.swift" -o "$program"
    products+=("$program")
done

executable="$bundle/Contents/MacOS/RoadMode"
if (( ${#products[@]} == 1 )); then
    mv "${products[0]}" "$executable"
else
    xcrun lipo -create "${products[@]}" -output "$executable"
fi

if [[ -n ${DEVELOPER_ID:-} ]]; then
    codesign --sign "$DEVELOPER_ID" --options runtime --timestamp "$bundle"
else
    codesign --sign - "$bundle"
fi
codesign --verify --strict "$bundle"
mv "$bundle" "$app"
printf 'Built %s\n' "$app"
