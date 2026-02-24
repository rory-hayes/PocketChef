# API Endpoints

Base URL: `https://<region>-<project-id>.cloudfunctions.net/api`

## `POST /v1/nutrition/lookup`
- Request schema: `/Users/rory/PocketChef/shared/schemas/nutrition.lookup.request.json`
- Response schema: `/Users/rory/PocketChef/shared/schemas/nutrition.lookup.response.json`

## `POST /v1/shelf-life/estimate`
- Request schema: `/Users/rory/PocketChef/shared/schemas/shelf-life.estimate.request.json`
- Response schema: `/Users/rory/PocketChef/shared/schemas/shelf-life.estimate.response.json`

## `POST /v1/recipes/generate`
- Request schema: `/Users/rory/PocketChef/shared/schemas/recipes.generate.request.json`
- Response schema: `/Users/rory/PocketChef/shared/schemas/recipes.generate.response.json`

## `POST /v1/plan/weekly`
- Request schema: `/Users/rory/PocketChef/shared/schemas/plan.weekly.request.json`
- Response schema: `/Users/rory/PocketChef/shared/schemas/plan.weekly.response.json`

## `POST /v1/receipt/normalize`
- Request schema: `/Users/rory/PocketChef/shared/schemas/receipt.normalize.request.json`
- Response schema: `/Users/rory/PocketChef/shared/schemas/receipt.normalize.response.json`

## `POST /v1/barcode/lookup`
- Request schema: `/Users/rory/PocketChef/shared/schemas/barcode.lookup.request.json`
- Response schema: `/Users/rory/PocketChef/shared/schemas/barcode.lookup.response.json`

## `GET /health`
- Liveness endpoint for monitoring and local verification.
