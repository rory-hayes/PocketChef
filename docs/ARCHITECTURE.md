# Architecture

## iOS app

- Stack: SwiftUI + SwiftData + async/await.
- Source of truth: local SwiftData models.
- Core entities:
  - `PantryItem`
  - `MacroGoal`
  - `AppSettings`
  - `MealPlanWeekRecord`
  - `ShoppingPurchaseEvent`
  - `WasteLogEntry`
- App state and orchestration lives in `AppViewModel`.

## Backend

- Stack: Firebase Functions v2 + Express + Zod + OpenAI SDK.
- Functions endpoint: `api` (single HTTP app with route handlers).
- Secrets:
  - `OPENAI_API_KEY`
  - `USDA_API_KEY`
  - `FATSECRET_CLIENT_ID`
  - `FATSECRET_CLIENT_SECRET`
- OpenAI integration standard:
  - Uses `responses.create` (Responses API) for recipe generation and meal-intake estimation.
  - Uses Structured Outputs (`json_schema`) for schema-safe JSON payloads.
  - Default model tier: `gpt-5-mini`, with automatic fallback to `gpt-4.1-mini`.
  - Optional runtime overrides: `OPENAI_RECIPE_MODEL`, `OPENAI_INTAKE_MODEL`.

## Data flow highlights

1. Recipe generation:
- iOS sends pantry/macro/preferences to `/v1/recipes/generate`.
- Backend uses OpenAI Responses API with structured JSON schema output.
- Fallback recipe templates are used on provider/API failures.

2. Weekly plan:
- iOS requests plan generation through `/v1/plan/weekly`.
- Backend builds candidate recipes by slot and runs beam search.
- Shopping list deltas are computed from planned needs minus pantry snapshot.

3. Receipt OCR:
- iOS extracts raw text with Vision OCR.
- Backend normalizes text lines to ingredient candidates.
- User confirms edits before pantry writes.

4. Barcode ingredient lookup:
- iOS scans UPC/EAN barcode in Create Meal flow.
- Backend resolves product details and serving macros via FatSecret API.
- App adds scanned product as a meal ingredient draft for macro calculation.

## Security model

- API keys stay server-side only.
- iOS app calls only backend endpoints.
- Request bodies validated with Zod at every endpoint.
