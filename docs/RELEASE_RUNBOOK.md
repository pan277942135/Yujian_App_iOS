# Release runbook

TestFlight requires an Apple Developer Program account, an App Store Connect app, a unique Bundle ID, Team ID, signing certificate, provisioning profile and App Store Connect API key. No values have been supplied or fabricated. Signing material belongs in GitHub Actions secrets and must never be committed.

The release workflow is not configured until the account and signing setup are available. Current state is `TESTFLIGHT_BLOCKED_SIGNING_OR_ACCOUNT`. A future release must build the exact `main` SHA, require macOS CI PASS, archive, sign, export IPA, compute its SHA-256, upload to App Store Connect and record the TestFlight result.
