# How Road Mode gets better

1. **Collect.** GitHub Issues offers separate forms for bugs and improvements. Report the macOS version, Mac family, power source, and the smallest set of steps someone else can repeat. Leave out serial numbers, credentials, and raw system logs.
2. **Review.** The weekly issue digest summarizes up to 30 recent open issues in GitHub Actions. Maintainers can also run it manually. Start with reports of unwanted sleep behavior or inaccurate status, then look for repeated requests.
3. **Reproduce.** Describe the expected and observed behavior in the issue. Capture simulated or redacted evidence. For battery, heat, and lid changes, record the affected Mac model and OS version.
4. **Test the fix.** Add a regression case to the existing tests where possible. CI builds and tests each pull request. Changes to sleep behavior also need a real Mac check covering the affected path.
5. **Ship and check back.** A maintainer reviews the evidence and publishes a tagged release. Record the fix and ask affected reporters to verify it on the same setup.

The digest reads issues and writes a workflow summary. It needs no model API keys and makes no repository or issue changes.

## First issues to tackle

- Verify recovery across a reboot with the override still armed. The current preview only owns recovery within the same boot. A future helper should restore an override it can prove Road Mode set.
- Verify 10% cutoff, immediate lock on wake, and USB tether behavior on more MacBook models.
- Verify the Intel build on physical hardware before claiming support.
