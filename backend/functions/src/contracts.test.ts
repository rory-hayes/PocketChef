import { describe, expect, it } from "vitest";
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
import { generateRecipes } from "./openaiClient";
import { lookupIngredientWithUSDA } from "./usdaClient";
import { normalizeReceiptLines } from "./receipt";

describe("request schemas", () => {
  it("validates nutrition lookup body", () => {
    const valid = nutritionLookupRequestSchema.safeParse({
      ingredients: [{ name: "Chicken Breast", quantity: 200, unit: "g" }],
    });
    expect(valid.success).toBe(true);

    const invalid = nutritionLookupRequestSchema.safeParse({ ingredients: [] });
    expect(invalid.success).toBe(false);
  });

  it("validates shelf-life body", () => {
    const valid = shelfLifeRequestSchema.safeParse({
      ingredientName: "milk",
      storageContext: "fridge",
    });
    expect(valid.success).toBe(true);

    const invalid = shelfLifeRequestSchema.safeParse({
      ingredientName: "milk",
      storageContext: "cellar",
    });
    expect(invalid.success).toBe(false);
  });

  it("validates recipe generation body", () => {
    const valid = recipeGenerateRequestSchema.safeParse({
      macroGoal: { proteinG: 40, carbsG: 50, fatG: 12, calories: 500 },
      dietFilters: [],
      pantrySnapshot: [],
      mealSlot: "lunch",
      excludedIngredients: ["peanut"],
      preferredIngredients: ["salmon"],
    });
    expect(valid.success).toBe(true);

    const defaulted = recipeGenerateRequestSchema.parse({
      macroGoal: { proteinG: 40, carbsG: 50, fatG: 12, calories: 500 },
      dietFilters: [],
      pantrySnapshot: [],
      mealSlot: "lunch",
      excludedIngredients: [],
    });
    expect(defaulted.preferredIngredients).toEqual([]);

    const invalid = recipeGenerateRequestSchema.safeParse({
      macroGoal: { proteinG: 40, carbsG: 50, fatG: 12, calories: 500 },
      dietFilters: [],
      pantrySnapshot: [],
      mealSlot: "brunch",
      excludedIngredients: [],
    });
    expect(invalid.success).toBe(false);
  });

  it("validates weekly plan body", () => {
    const valid = weeklyPlanRequestSchema.safeParse({
      weekStartDateISO: "2026-02-16T00:00:00.000Z",
      mealSlots: ["breakfast", "lunch", "dinner"],
      pantrySnapshot: [],
      macroGoals: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      preferences: {
        dietFilters: [],
        dislikedIngredients: [],
        preferredIngredients: ["chicken breast"],
        tolerancePercent: 10,
      },
    });
    expect(valid.success).toBe(true);

    const weeklyDefaulted = weeklyPlanRequestSchema.parse({
      weekStartDateISO: "2026-02-16T00:00:00.000Z",
      mealSlots: ["lunch"],
      pantrySnapshot: [],
      macroGoals: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      preferences: {
        dietFilters: [],
        dislikedIngredients: [],
        tolerancePercent: 10,
      },
    });
    expect(weeklyDefaulted.preferences.preferredIngredients).toEqual([]);

    const invalid = weeklyPlanRequestSchema.safeParse({
      weekStartDateISO: "2026-02-16",
      mealSlots: ["lunch"],
      pantrySnapshot: [],
      macroGoals: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      preferences: {
        dietFilters: [],
        dislikedIngredients: [],
        tolerancePercent: 10,
      },
    });
    expect(invalid.success).toBe(false);
  });

  it("validates receipt normalize body", () => {
    const valid = receiptNormalizeRequestSchema.safeParse({
      lines: ["2 lb chicken breast"],
    });
    expect(valid.success).toBe(true);

    const invalid = receiptNormalizeRequestSchema.safeParse({
      lines: [""],
    });
    expect(invalid.success).toBe(false);
  });

  it("validates intake estimate body", () => {
    const valid = intakeEstimateRequestSchema.safeParse({
      description: "Chicken salad bowl with dressing",
      imageBase64: "aGVsbG8gd29ybGQ=",
    });
    expect(valid.success).toBe(true);

    const invalid = intakeEstimateRequestSchema.safeParse({
      description: "",
    });
    expect(invalid.success).toBe(false);
  });

  it("validates menu recommendation body", () => {
    const valid = menuRecommendationRequestSchema.safeParse({
      menuText: "Grilled salmon\nChicken bowl",
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      consumedToday: { proteinG: 70, carbsG: 80, fatG: 25, calories: 1100 },
      dietFilters: ["diabetic"],
      excludedIngredients: ["peanut"],
    });
    expect(valid.success).toBe(true);

    const imageOnly = menuRecommendationRequestSchema.safeParse({
      menuImageBase64: "aGVsbG8=",
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      consumedToday: { proteinG: 70, carbsG: 80, fatG: 25, calories: 1100 },
      dietFilters: [],
      excludedIngredients: [],
    });
    expect(imageOnly.success).toBe(true);

    const invalid = menuRecommendationRequestSchema.safeParse({
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      consumedToday: { proteinG: 70, carbsG: 80, fatG: 25, calories: 1100 },
      dietFilters: [],
      excludedIngredients: [],
    });
    expect(invalid.success).toBe(false);
  });

  it("validates barcode lookup body", () => {
    const valid = barcodeLookupRequestSchema.safeParse({
      barcode: "009800800124",
    });
    expect(valid.success).toBe(true);

    const invalid = barcodeLookupRequestSchema.safeParse({
      barcode: "",
    });
    expect(invalid.success).toBe(false);
  });
});

describe("backend fallbacks and normalization", () => {
  it("returns local fallback recipes when OpenAI key is missing", async () => {
    const recipes = await generateRecipes({
      apiKey: undefined,
      mealSlot: "lunch",
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      dietFilters: ["high-protein"],
      pantrySnapshot: [
        {
          canonicalName: "chicken breast",
          quantityBaseUnit: 300,
          baseUnit: "g",
          daysInKitchen: 2,
          estimatedShelfLifeDays: 3,
        },
      ],
      excludedIngredients: [],
      count: 3,
    });

    expect(recipes).toHaveLength(3);
    expect(recipes[0].mealSlot).toBe("lunch");
    expect(recipes[0].ingredients.length).toBeGreaterThan(0);
  });

  it("returns converted quantities and canonical names when USDA key is missing", async () => {
    const match = await lookupIngredientWithUSDA({
      apiKey: undefined,
      name: "Capsicum",
      quantity: 2,
      unit: "lb",
    });

    expect(match.canonicalName).toBe("bell pepper");
    expect(match.baseUnit).toBe("g");
    expect(match.quantityBaseUnit).toBeGreaterThan(900);
  });

  it("marks uncertain receipt lines for review", () => {
    const items = normalizeReceiptLines(["Bananas"]);
    expect(items[0].confidence).toBeLessThan(0.75);
    expect(items[0].needsReview).toBe(true);
  });
});
