# Daylark

A yearly planner for iPhone, iPad and Mac. Needs Xcode 16 or later and iOS 17.5 or later.

## Make the Mac app
`bash make-app.sh` builds `Daylark.app` into this folder and opens it.

## See it on every device
`./run-on-devices.sh` builds the app, opens it on each installed iPhone and iPad simulator, photographs seven screens and opens the results. `./run-on-devices.sh "iPhone"` limits it to iPhones. Add devices in Xcode > Window > Devices and Simulators.

For one device: open `Daylark.xcodeproj`, choose a simulator, press Run. To start with sample data, tick `-demo YES` under Product > Scheme > Edit Scheme > Run > Arguments.

To run on your own phone, choose your team under Signing & Capabilities and change the bundle identifier from `com.example.daylark`.

## Files
- `Daylark/index.html`: every screen and all planner logic
- `Daylark/PlannerView.swift`, `PlannerBridge.swift`: the native shell with saving, speech and reminders
- `preview/`: the browser device preview. After editing the app, copy `Daylark/index.html` over `preview/app.html`.

Font: Figtree (SIL Open Font License). Icons: Lucide (ISC License).
