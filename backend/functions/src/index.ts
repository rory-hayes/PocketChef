import cors from "cors";
import express, { Request, Response } from "express";
import { onRequest } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";
import { getAppCheck } from "firebase-admin/app-check";
import { initializeApp } from "firebase-admin/app";
import { ZodError } from "zod";
import { generateWeeklyPlan, computeShoppingList } from "./planner";
import { estimateFoodIntake, generateRecipes, recommendMenuMeal } from "./openaiClient";
import { normalizeReceiptLines } from "./receipt";
import { lookupBarcodeWithFatSecret } from "./fatsecretClient";
import {
  barcodeLookupRequestSchema,
  intakeEstimateRequestSchema,
  menuRecommendationRequestSchema,
  nutritionLookupRequestSchema,
  recipeGenerateRequestSchema,
  receiptNormalizeRequestSchema,
  shelfLifeRequestSchema,
  weeklyPlanRequestSchema,
} from "./schemas";
import { lookupIngredientWithUSDA } from "./usdaClient";
import { MealSlot } from "./types";
import { estimateShelfLifeDays } from "./utils";

const OPENAI_API_KEY = defineSecret("OPENAI_API_KEY");
const USDA_API_KEY = defineSecret("USDA_API_KEY");
const FATSECRET_CLIENT_ID = defineSecret("FATSECRET_CLIENT_ID");
const FATSECRET_CLIENT_SECRET = defineSecret("FATSECRET_CLIENT_SECRET");
const REQUIRE_APP_CHECK = process.env.REQUIRE_APP_CHECK === "true";

initializeApp();

const app = express();
app.use(cors({ origin: true }));
app.use(express.json({ limit: "1mb" }));

app.use("/v1", async (req, res, next) => {
  if (!REQUIRE_APP_CHECK) {
    next();
    return;
  }

  const token = req.header("X-Firebase-AppCheck");
  if (!token) {
    res.status(401).json({ error: "Missing App Check token" });
    return;
  }

  try {
    await getAppCheck().verifyToken(token);
    next();
  } catch {
    res.status(401).json({ error: "Invalid App Check token" });
  }
});

function sendValidationError(error: ZodError, res: Response): void {
  res.status(400).json({
    error: "Invalid request body",
    issues: error.issues.map((issue) => ({
      path: issue.path.join("."),
      message: issue.message,
    })),
  });
}

function asyncHandler(
  handler: (req: Request, res: Response) => Promise<void>,
): express.RequestHandler {
  return (req, res, next) => {
    handler(req, res).catch(next);
  };
}

app.get("/health", (_req: Request, res: Response) => {
  res.json({ status: "ok", service: "pocketchef-functions", timestamp: new Date().toISOString() });
});

app.post("/v1/nutrition/lookup", asyncHandler(async (req: Request, res: Response) => {
  const parsed = nutritionLookupRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const usdaKey = USDA_API_KEY.value();
  const matches = await Promise.all(
    parsed.data.ingredients.map((ingredient) =>
      lookupIngredientWithUSDA({
        apiKey: usdaKey,
        name: ingredient.name,
        quantity: ingredient.quantity,
        unit: ingredient.unit,
      }),
    ),
  );

  res.json({ matches });
}));

app.post("/v1/shelf-life/estimate", (req: Request, res: Response) => {
  const parsed = shelfLifeRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const estimate = estimateShelfLifeDays(parsed.data.ingredientName, parsed.data.storageContext);
  res.json(estimate);
});

app.post("/v1/recipes/generate", asyncHandler(async (req: Request, res: Response) => {
  const parsed = recipeGenerateRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const openAiKey = OPENAI_API_KEY.value();
  const recipes = await generateRecipes({
    apiKey: openAiKey,
    mealSlot: parsed.data.mealSlot,
    macroGoal: parsed.data.macroGoal,
    dietFilters: parsed.data.dietFilters,
    preferredIngredients: parsed.data.preferredIngredients,
    pantrySnapshot: parsed.data.pantrySnapshot,
    excludedIngredients: parsed.data.excludedIngredients,
    count: 6,
  });

  res.json({ recipes });
}));

app.post("/v1/plan/weekly", asyncHandler(async (req: Request, res: Response) => {
  const parsed = weeklyPlanRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const openAiKey = OPENAI_API_KEY.value();
  const recipesBySlot: Record<string, Awaited<ReturnType<typeof generateRecipes>>> = {};

  for (const slot of parsed.data.mealSlots) {
    const recipes = await generateRecipes({
      apiKey: openAiKey,
      mealSlot: slot,
      macroGoal: parsed.data.macroGoals,
      dietFilters: parsed.data.preferences.dietFilters,
      preferredIngredients: parsed.data.preferences.preferredIngredients,
      pantrySnapshot: parsed.data.pantrySnapshot,
      excludedIngredients: parsed.data.preferences.dislikedIngredients,
      count: 6,
    });

    recipesBySlot[slot] = recipes;
  }

  const week = generateWeeklyPlan({
    weekStartDateISO: parsed.data.weekStartDateISO,
    mealSlots: parsed.data.mealSlots as MealSlot[],
    recipesBySlot,
    pantrySnapshot: parsed.data.pantrySnapshot,
    macroGoals: parsed.data.macroGoals,
    tolerancePercent: parsed.data.preferences.tolerancePercent,
    beamWidth: 6,
  });

  const shoppingList = computeShoppingList(week, parsed.data.pantrySnapshot);
  res.json({ week, shoppingList });
}));

app.post("/v1/receipt/normalize", (req: Request, res: Response) => {
  const parsed = receiptNormalizeRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const items = normalizeReceiptLines(parsed.data.lines);
  res.json({ items });
});

app.post("/v1/intake/estimate", asyncHandler(async (req: Request, res: Response) => {
  const parsed = intakeEstimateRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const openAiKey = OPENAI_API_KEY.value();
  const estimate = await estimateFoodIntake({
    apiKey: openAiKey,
    description: parsed.data.description,
    imageBase64: parsed.data.imageBase64,
  });

  res.json(estimate);
}));

app.post("/v1/menu/recommend", asyncHandler(async (req: Request, res: Response) => {
  const parsed = menuRecommendationRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const openAiKey = OPENAI_API_KEY.value();
  const recommendation = await recommendMenuMeal({
    apiKey: openAiKey,
    menuText: parsed.data.menuText,
    menuImageBase64: parsed.data.menuImageBase64,
    macroGoal: parsed.data.macroGoal,
    consumedToday: parsed.data.consumedToday,
    dietFilters: parsed.data.dietFilters,
    excludedIngredients: parsed.data.excludedIngredients,
  });

  res.json(recommendation);
}));

app.post("/v1/barcode/lookup", asyncHandler(async (req: Request, res: Response) => {
  const parsed = barcodeLookupRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    sendValidationError(parsed.error, res);
    return;
  }

  const sanitizedBarcode = parsed.data.barcode.replace(/\D/g, "");
  if (sanitizedBarcode.length < 8) {
    res.status(400).json({ error: "Invalid barcode format" });
    return;
  }

  const item = await lookupBarcodeWithFatSecret({
    barcode: sanitizedBarcode,
    clientId: FATSECRET_CLIENT_ID.value(),
    clientSecret: FATSECRET_CLIENT_SECRET.value(),
  });

  res.json({
    barcode: sanitizedBarcode,
    found: item !== null,
    item,
  });
}));

app.use((error: unknown, _req: Request, res: Response, _next: express.NextFunction) => {
  const message = error instanceof Error ? error.message : "Internal error";
  res.status(500).json({ error: message });
});

export { app };

export const api = onRequest(
  {
    region: "us-central1",
    secrets: [OPENAI_API_KEY, USDA_API_KEY, FATSECRET_CLIENT_ID, FATSECRET_CLIENT_SECRET],
    timeoutSeconds: 120,
  },
  app,
);
