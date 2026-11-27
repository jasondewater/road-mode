# Road Mode

Keep your local Codex or Claude Code run going when you close your MacBook.

Open Road Mode, click **Start**, and approve the macOS prompt. **Road ON** in the menu bar shows that the Mac will stay awake with the lid closed. Road Mode restores normal sleep at **10% battery**, or sooner if macOS reports serious thermal pressure. You can stop it from the menu bar at any time.

My first run was a highway drive. The Mac worked for three hours and eleven minutes over an iPhone USB tether, then macOS logged sleep at 10%.

## Run it

The first build targets **Apple silicon MacBooks on macOS Tahoe (26)**. To build a copy from source, install the Xcode command-line tools and run:

```sh
bash app/test.sh
bash app/build.sh
```

Open the resulting **Road Mode.app**. In **System Settings → Lock Screen**, set **Require password after screen saver begins or display is turned off** to **Immediately** so waking from sleep requires an unlock.

Road Mode uses your Mac's existing internet connection. Keep the Mac on a ventilated surface while it works. The app requires administrator approval to change system sleep settings and uses a local background guard. It includes no telemetry or account sign-in.

## If Road Mode closes unexpectedly

Open Road Mode and check the menu bar state. If it can identify a stale override from this boot, it offers **Restore Sleep**. After a reboot, macOS may retain the override while the app loses its temporary ownership record. If macOS still reports `SleepDisabled 1` and you have confirmed Road Mode was the utility that set it, run `sudo pmset -a disablesleep 0` in Terminal to restore normal sleep.

## Help improve it

Open a **Bug report** or **Improvement idea** in Issues. Include your Mac model family, macOS version, power source, and what you expected. A weekly issue digest helps surface the reports maintainers should reproduce first. [How improvements are reviewed](docs/improvements.md)

[MIT License](LICENSE)
