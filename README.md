# PocketChef

PocketChef is an iPhone-first MVP for reducing home food waste while helping users hit daily macro and calorie goals.

## Repository layout

- `/Users/rory/PocketChef/ios/PocketChef` - SwiftUI + SwiftData iOS app (iOS 17+)
- `/Users/rory/PocketChef/backend/functions` - Firebase Cloud Functions secure proxy (OpenAI + USDA)
- `/Users/rory/PocketChef/shared/schemas` - API JSON schemas
- `/Users/rory/PocketChef/docs` - architecture and delivery docs

## iOS quick start

1. Generate the Xcode project:
   - `cd /Users/rory/PocketChef/ios/PocketChef`
   - `xcodegen generate`
2. Open:
   - `open /Users/rory/PocketChef/ios/PocketChef/PocketChef.xcodeproj`
3. Set `PocketChefAPIBaseURL` in `/Users/rory/PocketChef/ios/PocketChef/PocketChef/Resources/Info.plist`.
4. Run on an iPhone simulator (iOS 17+).

## Backend quick start

1. `cd /Users/rory/PocketChef/backend/functions`
2. `npm install`
3. Set Firebase function secrets:
   - `firebase functions:secrets:set OPENAI_API_KEY`
   - `firebase functions:secrets:set USDA_API_KEY`
   - `firebase functions:secrets:set FATSECRET_CLIENT_ID`
   - `firebase functions:secrets:set FATSECRET_CLIENT_SECRET`
4. Optional model overrides (runtime env):
   - set `OPENAI_RECIPE_MODEL` and/or `OPENAI_INTAKE_MODEL` in your runtime environment (for local emulator, place them in your functions `.env` file).
5. Run tests/build:
   - `npm run test`
   - `npm run build`
6. Deploy:
   - `firebase deploy --only functions:api`

## MVP features in this implementation

- Virtual pantry with quantity tracking, age-based urgency, and waste-state logging.
- Daily macro + calorie goals with tolerance-based evaluation.
- Recipe generation endpoint and in-app fallback recipes.
- Weekly planner generation via beam search with weighted scoring:
  - macro fit 45%, waste reduction 35%, pantry coverage 15%, variety 5%.
- Shopping list generation from pantry gaps.
- Shopping checklist checkoff with same-session reverse behavior.
- Receipt OCR (on-device) with confirmation flow before pantry writes.
- Serving size multiplier `0.5x` to `4.0x` in `0.5` increments.

## Notes

- iOS app is local-first and single-user for MVP.
- Network failures fall back gracefully where possible.
- Receipt parsing and recipe generation degrade to deterministic local behavior when backend is unavailable.
- OpenAI calls use the Responses API with Structured Outputs for schema-safe JSON responses.
