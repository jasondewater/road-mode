#!/usr/bin/env python3
"""Embed the reviewed guard and control scripts in the app binary."""

import base64
import pathlib
import plistlib
import sys


root = pathlib.Path(__file__).resolve().parent
metadata = plistlib.loads((root / "Info.plist").read_bytes())
label = metadata["CFBundleIdentifier"]
guard = (root / "road-guard.sh").read_text().replace("{{BUNDLE_IDENTIFIER}}", label)
plist = plistlib.dumps(
    {
        "Label": metadata["CFBundleIdentifier"],
        "ProgramArguments": ["/bin/bash", "-c", guard],
        "RunAtLoad": True,
        "KeepAlive": False,
        "ExitTimeOut": 20,
    }
)
common = (root / "road-control-common.sh").read_text().replace("{{BUNDLE_IDENTIFIER}}", label)
start = common + (root / "road-start.sh").read_text().replace(
    "{{PLIST_BASE64}}", base64.b64encode(plist).decode()
)
stop = common + (root / "road-stop.sh").read_text()
pathlib.Path(sys.argv[1]).write_text(
    f'let roadServiceIdentifier = "{label}"\n\n'
    'let roadStartScript = #"""\n' + start + '"""#\n\n'
    'let roadStopScript = #"""\n' + stop + '"""#\n',
    encoding="utf-8",
)
