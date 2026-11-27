#!/usr/bin/env python3
"""Exercise battery and override handling without changing macOS power settings."""

from pathlib import Path
from subprocess import PIPE, run
from tempfile import TemporaryDirectory
import os
import unittest


SOURCE = Path(__file__).resolve().parent
MOCK_COMMANDS = r"""
pmset() {
    case "$*" in
        '-g')
            printf ' SleepDisabled %s\n' "$(cat "$FIXTURE/override")"
            ;;
        '-g batt')
            local count current
            count=$(cat "$FIXTURE/read-count")
            current=$(sed -n "$((count + 1))p" "$FIXTURE/battery")
            printf '%s\n' "$((count + 1))" > "$FIXTURE/read-count"
            printf '%s\n' 'Now drawing from Battery Power'
            if [[ "$current" != "unavailable" ]]; then
                [[ -n "$current" ]] || return 1
                printf ' -InternalBattery-0 (id=1)  %s%%; discharging\n' "$current"
            fi
            ;;
        '-a disablesleep 1') printf '1\n' > "$FIXTURE/override" ;;
        '-a disablesleep 0') printf '0\n' > "$FIXTURE/override" ;;
        displaysleepnow) : ;;
        sleepnow) printf 'requested\n' > "$FIXTURE/sleep" ;;
        *) return 2 ;;
    esac
}
ioreg() {
    [[ -f "$FIXTURE/registry" ]] || return 1
    printf 'fixture plist\n'
}
plutil() {
    case "$2" in
        0.CurrentCapacity) head -n 1 "$FIXTURE/registry" ;;
        0.MaxCapacity) tail -n 1 "$FIXTURE/registry" ;;
        *) return 2 ;;
    esac
}
osascript() {
    local count
    count=$(cat "$FIXTURE/read-count")
    if [[ -f "$FIXTURE/thermal" ]]; then
        sed -n "${count}p" "$FIXTURE/thermal"
    else
        printf '0\n'
    fi
}
launchctl() { return 1; }
sync() { :; }
sleep() { :; }
"""


class GuardTest(unittest.TestCase):

    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.fixture = Path(temporary.name)
        self.write("override", "0")
        self.write("read-count", "0")

    def write(self, name, data):
        (self.fixture / name).write_text(data + "\n")

    def run_scripts(self, *filenames):
        scripts = "".join((SOURCE / name).read_text() for name in filenames)
        scripts = scripts.replace("{{BUNDLE_IDENTIFIER}}", "app.roadmode.macos")
        scripts = scripts.replace("run_dir=/private/var/run", 'run_dir="$FIXTURE"')
        env = dict(os.environ, FIXTURE=str(self.fixture))
        return run(
            ["/bin/bash"],
            input=MOCK_COMMANDS + "\n" + scripts,
            text=True,
            stdout=PIPE,
            stderr=PIPE,
            env=env,
            timeout=5,
        )

    def test_battery_cutoff_after_running_and_restoration(self):
        self.write("battery", "78\n78\n10")
        result = self.run_scripts("road-guard.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.fixture / "override").read_text().strip(), "0")
        self.assertIn("Battery reached 10%", (self.fixture / "app.roadmode.macos.status").read_text())
        self.assertTrue((self.fixture / "sleep").exists())
        self.assertFalse((self.fixture / "app.roadmode.macos.owner").exists())

    def test_falls_back_to_registry_when_power_output_lacks_capacity(self):
        self.write("battery", "78\n78\nunavailable")
        self.write("registry", "10\n100")
        result = self.run_scripts("road-guard.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Battery reached 10%", (self.fixture / "app.roadmode.macos.status").read_text())
        self.assertTrue((self.fixture / "sleep").exists())

    def test_thermal_pressure_restores_normal_sleep(self):
        self.write("battery", "78\n78\n77")
        self.write("thermal", "0\n0\n2")
        result = self.run_scripts("road-guard.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Thermal pressure", (self.fixture / "app.roadmode.macos.status").read_text())
        self.assertEqual((self.fixture / "override").read_text().strip(), "0")
        self.assertTrue((self.fixture / "sleep").exists())

    def test_low_battery_refuses_start(self):
        self.write("battery", "10")
        result = self.run_scripts("road-guard.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Charge above 10%", (self.fixture / "app.roadmode.macos.status").read_text())
        self.assertFalse((self.fixture / "sleep").exists())
        self.assertEqual((self.fixture / "override").read_text().strip(), "0")

    def test_leaves_unmanaged_override_alone(self):
        self.write("override", "1")
        result = self.run_scripts("road-control-common.sh", "road-stop.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not own this sleep override", result.stderr)
        self.assertEqual((self.fixture / "override").read_text().strip(), "1")

    def test_can_restore_stale_owned_override(self):
        self.write("override", "1")
        self.write("app.roadmode.macos.owner", "123")
        result = self.run_scripts("road-control-common.sh", "road-stop.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.fixture / "override").read_text().strip(), "0")
        self.assertFalse((self.fixture / "app.roadmode.macos.owner").exists())

    def test_start_rejects_an_existing_override(self):
        self.write("override", "1")
        result = self.run_scripts("road-control-common.sh", "road-start.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Sleep is already disabled", result.stderr)
        self.assertEqual((self.fixture / "override").read_text().strip(), "1")


if __name__ == "__main__":
    unittest.main()
