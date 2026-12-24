# Filament IQ

Native iPhone app for running a 3D printing business. SwiftUI, SwiftData, iOS 18 or later. No third-party dependencies.

- `Packages/FilamentIQCore`: money, units, input checks and all pricing math. Runs without Apple frameworks.
- `FilamentIQ`: the app. Screens call services; only services save data.
- `FilamentIQTests`, `FilamentIQUITests`: database, settings and full-flow tests.

Every push builds an IPA on one Mac and puts it on the `builds` branch within minutes. A commit message with `[test]` also runs the full tests on iOS 26 and iOS 18, with results and screenshots on the `ci-results` branch. A merge to `main` publishes that IPA only when exactly the same code passed every test.
