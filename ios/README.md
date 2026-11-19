# rentacuenta iOS

SwiftUI app (landlord and tenant modes) plus the `RentacuentaCore` Swift package with the models, formatting, validation, view models and backend protocol.

## Setup

```sh
brew install xcodegen
cp Config/Local.example.xcconfig Config/Local.xcconfig   # set CONVEX_URL
xcodegen generate
open Rentacuenta.xcodeproj
```

Without a `CONVEX_URL` the app runs in demo mode on the in-memory backend.

## Tests

```sh
(cd RentacuentaCore && swift test)
xcodebuild -project Rentacuenta.xcodeproj -scheme Rentacuenta \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Building the UI test target also runs `scripts/check-design-tokens.sh`, so `xcodebuild test` fails on a design token violation.

The UI tests launch the app with `-useFakeBackend -fakeSeed <empty|landlord|landlordWithLease>`. The seeded landlord signs in with phone `5512345678` and PIN `123456`.

## Design system

`Rentacuenta/DesignSystem/` implements [docs/design-system.md](../docs/design-system.md): `Spacing`, `Radius`, `Size`, `Typography`, `StatusColor` and the components (`Card`, `CardSection`, `SectionHeader`, `StatusBadge`, `.primary` / `.secondary` button styles, `PrimaryActionButton`, `RentRow`, `FormField`, `FormSection`, `EmptyState`, `InfoBox`, `ScreenContainer`). Screens use only these: no raw numbers for padding, spacing, corner radii or frame sizes. Check with:

```sh
scripts/check-design-tokens.sh
```

It prints `file:line: error:` for each raw value outside `DesignSystem/` and exits 1. A literal `0` is allowed.

## Install on an iPhone

```sh
scripts/install-device.sh                      # every connected iPhone, Debug (dev Convex URL)
scripts/install-device.sh "iPhone de Roberto"  # one device, by name or UDID
scripts/install-device.sh all Release          # Release config
scripts/install-device.sh --no-launch          # install without opening the app
```

It builds with automatic development signing for team `497964PB6L`, using the App Store Connect API key from `~/.appstoreconnect/rentacuenta.env`. That lets Xcode register a new iPhone and refresh the development profile. Then it installs and launches the app with `xcrun devicectl`. The phone must be connected (by cable the first time), unlocked, trusting this Mac, and have Developer Mode on (Settings > Privacy & Security > Developer Mode).

## TestFlight (fallback)

Xcode Cloud will deliver to TestFlight later. Until then, `scripts/testflight.sh` archives with automatic signing, exports an IPA and uploads it. Use `--skip-upload` to stop after the export. The App Store Connect app record for `com.rentacuenta.app` must exist first.
