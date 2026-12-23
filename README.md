# Filament IQ

Native iPhone app for running a 3D printing business. SwiftUI, SwiftData, iOS 18 or later. No third-party dependencies.

- `Packages/FilamentIQCore`: money, units, input checks and (from Phase 3) all pricing math. Runs without Apple frameworks.
- `FilamentIQ`: the app. Screens call services; only services save data.
- `FilamentIQTests`, `FilamentIQUITests`: database, settings and full-flow tests.

Every push is built and tested by GitHub Actions. The latest log and screenshots are on the `ci-results` branch.
