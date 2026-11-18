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

The UI tests launch the app with `-useFakeBackend -fakeSeed <empty|landlord|landlordWithLease>`. The seeded landlord signs in with phone `5512345678` and PIN `123456`.

## TestFlight

`scripts/testflight.sh` archives with automatic signing, exports an IPA and uploads it. Use `--skip-upload` to stop after the export. The App Store Connect app record for `com.rentacuenta.app` must exist first.
