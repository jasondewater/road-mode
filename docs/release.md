# Build and release Road Mode

Use a clean checkout. Run the tests before packaging:

```sh
bash app/test.sh
bash app/build.sh
```

The default build uses a local ad hoc signature for development. For a public binary, use a **Developer ID Application** certificate and a configured `notarytool` keychain profile.

```sh
DEVELOPER_ID='Developer ID Application: YOUR NAME (TEAMID)' bash app/build.sh app/dist-release
bash app/package.sh 'app/dist-release/Road Mode.app' app/dist-release/Road-Mode-notary-upload.zip
xcrun notarytool submit app/dist-release/Road-Mode-notary-upload.zip --keychain-profile road-mode-notary --wait
xcrun stapler staple 'app/dist-release/Road Mode.app'
xcrun stapler validate 'app/dist-release/Road Mode.app'
spctl --assess --type execute --verbose=4 'app/dist-release/Road Mode.app'
bash app/package.sh 'app/dist-release/Road Mode.app' app/dist-release/Road-Mode.zip
```

Publish the final archive and its SHA-256 on a GitHub Release. Test that exact download on a clean Mac with Gatekeeper enabled. Verify Start, Stop, administrator cancellation, closed-lid operation, the 10% cutoff and lock-on-wake, and recovery after a guard interruption or reboot. Record tested macOS versions and hardware in the release notes. See [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and [Gatekeeper testing guidance](https://developer.apple.com/forums/thread/130560).
