# rentacuenta iOS

SwiftUI app (one home for landlords and tenants) plus the `RentacuentaCore` Swift package with the models, formatting, validation, view models and backend protocol.

## Setup

```sh
brew install xcodegen
cp Config/Local.example.xcconfig Config/Local.xcconfig   # set API_URL (https, the stage URL without /rpc)
xcodegen generate
open Rentacuenta.xcodeproj
```

Without an `API_URL` the app runs in demo mode on the in-memory backend. With one, `RPCTransport` (in `RentacuentaCore`) talks to the HTTP RPC API (`POST {API_URL}/rpc`, see `aws/PORTING.md`). Queries are polled every 2 s while the app is active (10 s after 5 minutes without change) and paused in the background.

## Tests

```sh
(cd RentacuentaCore && swift test)
xcodebuild -project Rentacuenta.xcodeproj -scheme Rentacuenta \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Building the UI test target also runs `scripts/check-design-tokens.sh`, so `xcodebuild test` fails on a design rule violation.

The UI tests launch the app with `-useFakeBackend -fakeSeed <empty|landlord|landlordWithLease|tenant|both|landlordHistory>` (`tenant`: Roberto pays María Fernández's rent; `both`: he also collects Ana's; `landlordHistory`: Ana's rental plus thirteen months of Historial across two years, with an ended rental). The seeded user signs in with phone `5512345678` and SMS code `123456` (the fake backend, like the dev backend's static SMS mode, accepts `123456` for every phone).

## Design system

The app follows Apple's Human Interface Guidelines with the system's Liquid Glass look (minimum iOS 26). Screens use `NavigationStack`, `List`, `Form`, toolbar items, sheets, `ContentUnavailableView` and the system button styles (`.glassProminent`, `.glass`, button roles); the system owns margins, insets, corner radii and glass. See the "Platform rules" in [docs/design-system.md](../docs/design-system.md).

`Rentacuenta/DesignSystem/` holds only what Apple doesn't provide: `Spacing` (for the inside of custom views), `Typography` (Lora and Allo roles scaled with Dynamic Type, plus the navigation title fonts), `Palette` and `StatusColor` (asset catalog colors with dark variants), the palette list backgrounds in `Surfaces.swift`, the shared button styles in `Buttons.swift` (`primaryActionStyle()`, `secondaryActionStyle()`, `buttonFont()` for blue text buttons in lists, `destructiveButtonFont()` for red ones; every button label is Allo Medium), `Haptics` (the four haptics and the `.haptic(...)` / `submitHaptics(...)` wrappers screens play them with), and the custom views `StatusText`, `RentRow`, `BankAccountRow`, `MonthSummary`, `ScreenHeader`, `TextTabs` (the "Este mes" / "Historial" and "Pagos" / "Renta" tabs) and `ErrorText`. The fonts and their OFL licenses are in `Rentacuenta/Fonts/`. Check the rules with:

```sh
scripts/check-design-tokens.sh
```

It prints `file:line: error:` and exits 1 when a custom view uses raw numbers for padding, spacing, radii or sizes, or when a screen in `Views/` overrides a system container (explicit padding, corner radii, rounded shapes, row insets, content margins, section spacing), when a screen sets `.glassProminent` or `.glass` directly instead of the shared button styles, when code uses a raw color or a font outside `Colors.swift` and `Typography.swift`, and when anything outside `Haptics.swift` calls `.sensoryFeedback`. A literal `0` and bare `.padding()` / `.scenePadding()` are allowed.
## Install on an iPhone

```sh
scripts/install-device.sh                      # every connected iPhone, Debug (dev API URL)
scripts/install-device.sh "iPhone de Roberto"  # one device, by name or UDID
scripts/install-device.sh all Release          # Release config
scripts/install-device.sh --no-launch          # install without opening the app
```

It builds with automatic development signing for team `497964PB6L`, using the App Store Connect API key from `~/.appstoreconnect/rentacuenta.env`. That lets Xcode register a new iPhone and refresh the development profile. Then it installs and launches the app with `xcrun devicectl`. The phone must be connected (by cable the first time), unlocked, trusting this Mac, and have Developer Mode on (Settings > Privacy & Security > Developer Mode).

Avisos (push notifications): `Rentacuenta/Rentacuenta.entitlements` sets `aps-environment` from the `APS_ENVIRONMENT` build setting in `project.yml` (`development` for Debug, `production` for Release), and the app tells the backend which one its token belongs to. The App ID needs the Push Notifications capability; automatic signing adds it to the development profile. The backend sends only once the `APNS_*` backend variables are set (docs/architecture.md, section 11).

## TestFlight (fallback)

Xcode Cloud will deliver to TestFlight later. Until then, `scripts/testflight.sh` archives with automatic signing, exports an IPA and uploads it. Use `--skip-upload` to stop after the export. The App Store Connect app record for `com.rentacuenta.app` must exist first.
