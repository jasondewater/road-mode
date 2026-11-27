#!/bin/bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
for script in "$source_dir"/*.sh; do
    /bin/bash -n "$script"
done
python3 "$source_dir/test-guard.py"

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/road-mode-test.XXXXXXXX")
trap 'find "$work_dir" -depth -delete' EXIT
python3 - "$source_dir/RoadMode.swift" "$work_dir/ReceiptTests.swift" <<'PY'
from pathlib import Path
from sys import argv

source = Path(argv[1]).read_text()
receipt = source[source.index("private enum RoadSleepReceipt"):source.index("private struct RoadState")]
checks = r'''
let formatter = ISO8601DateFormatter()
guard let stop = formatter.date(from: "2025-06-15T18:25:22Z") else {
    fatalError("Invalid fixture date")
}
let sleep = "2025-06-15 18:25:27 +0000 Sleep    Entering Sleep state due to 'Software Sleep pid=123':TCPKeepAlive=active Using Batt (Charge:10%)"
precondition(RoadSleepReceipt.verifiedDetail(from: sleep, stopTime: stop)?.contains("10% battery") == true)
precondition(RoadSleepReceipt.verifiedDetail(from: sleep.replacingOccurrences(of: "10%", with: "11%"), stopTime: stop) == nil)
precondition(RoadSleepReceipt.verifiedDetail(from: sleep.replacingOccurrences(of: "Software Sleep pid=123", with: "Clamshell Sleep"), stopTime: stop) == nil)
precondition(RoadSleepReceipt.verifiedDetail(from: sleep, stopTime: stop.addingTimeInterval(-60)) == nil)
precondition(RoadSleepReceipt.verifiedDetail(from: sleep + "\n" + sleep, stopTime: stop) == nil)
print("5 sleep-receipt checks passed")
'''
Path(argv[2]).write_text("import Foundation\n\n" + receipt + checks)
PY
xcrun swift -module-cache-path "$work_dir/cache" "$work_dir/ReceiptTests.swift"
