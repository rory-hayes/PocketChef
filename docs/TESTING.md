# Testing

## iOS tests

1. Generate project:
- `cd /Users/rory/PocketChef/ios/PocketChef`
- `xcodegen generate`

2. Run unit tests:
- `xcodebuild test -project /Users/rory/PocketChef/ios/PocketChef/PocketChef.xcodeproj -scheme PocketChef -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PocketChefTests`

3. Run UI tests (deterministic fallback mode):
- `xcodebuild test -project /Users/rory/PocketChef/ios/PocketChef/PocketChef.xcodeproj -scheme PocketChef -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PocketChefUITests`

4. Optional live API smoke run (requires real Firebase base URL + deployed backend):
- `POCKETCHEF_UI_LIVE_API=1 xcodebuild test -project /Users/rory/PocketChef/ios/PocketChef/PocketChef.xcodeproj -scheme PocketChef -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PocketChefUITests/testRecipeSuggestAndDetailFlow`

## Backend tests

1. `cd /Users/rory/PocketChef/backend/functions`
2. `npm install`
3. `npm run test -- --coverage`
4. `npm run build`

## Acceptance checks

- Empty pantry yields full shopping list after plan generation.
- Pantry with high-age items influences recipe selection.
- Serving multiplier updates ingredient quantities and shopping deltas.
- Shopping checkoff adds missing quantity to pantry.
- Same-session uncheck reverses shopping addition if untouched.
- Receipt OCR flow requires confirmation before pantry update.
- App should clearly indicate when AI calls are running in fallback mode (misconfigured/missing API base URL).
