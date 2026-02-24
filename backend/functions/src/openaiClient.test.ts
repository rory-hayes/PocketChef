import { beforeEach, describe, expect, it, vi } from "vitest";

const mockCreate = vi.fn();

vi.mock("openai", () => ({
  default: class MockOpenAI {
    responses = {
      create: mockCreate,
    };
    chat = {
      completions: {
        create: mockCreate,
      },
    };
  },
}));

const baseParams = {
  mealSlot: "lunch" as const,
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
    {
      canonicalName: "rice",
      quantityBaseUnit: 200,
      baseUnit: "g",
      daysInKitchen: 4,
      estimatedShelfLifeDays: 365,
    },
  ],
  excludedIngredients: [],
  count: 2,
};

describe("openai recipe generation", () => {
  beforeEach(() => {
    mockCreate.mockReset();
  });

  it("falls back when api key is missing", async () => {
    const { generateRecipes } = await import("./openaiClient");
    const recipes = await generateRecipes({ ...baseParams, apiKey: undefined });
    expect(recipes).toHaveLength(2);
    expect(recipes[0].mealSlot).toBe("lunch");
  });

  it("biases fallback recipes toward preferred ingredients", async () => {
    const { generateRecipes } = await import("./openaiClient");
    const recipes = await generateRecipes({
      ...baseParams,
      apiKey: undefined,
      preferredIngredients: ["salmon"],
    });

    expect(recipes).toHaveLength(2);
    expect(recipes[0].ingredients.some((ingredient) => ingredient.canonicalName === "salmon")).toBe(true);
  });

  it("uses OpenAI JSON when available", async () => {
    const { generateRecipes } = await import("./openaiClient");

    mockCreate.mockResolvedValue({
      output_text: JSON.stringify({
        recipes: [
          {
            id: "ai-1",
            title: "AI Bowl",
            mealSlot: "lunch",
            baseServings: 1,
            ingredients: [{ name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 160, baseUnit: "g" }],
            macrosPerServing: { proteinG: 50, carbsG: 45, fatG: 12, calories: 500 },
            instructions: ["Cook and serve"],
            dietTags: ["high-protein"],
          },
          {
            id: "ai-2",
            title: "AI Rice Dish",
            mealSlot: "lunch",
            baseServings: 1,
            ingredients: [{ name: "Rice", canonicalName: "rice", quantityBaseUnit: 140, baseUnit: "g" }],
            macrosPerServing: { proteinG: 20, carbsG: 70, fatG: 8, calories: 450 },
            instructions: ["Cook rice"],
            dietTags: ["high-protein"],
          },
        ],
      }),
    });

    const recipes = await generateRecipes({ ...baseParams, apiKey: "k" });
    expect(recipes).toHaveLength(2);
    expect(recipes[0].id).toBe("ai-1");
    expect(mockCreate).toHaveBeenCalledTimes(1);
  });

  it("sorts generated recipes by macro closeness to slot targets", async () => {
    const { generateRecipes } = await import("./openaiClient");

    mockCreate.mockResolvedValue({
      output_text: JSON.stringify({
        recipes: [
          {
            id: "far",
            title: "Far Match",
            mealSlot: "lunch",
            baseServings: 1,
            ingredients: [{ name: "Rice", canonicalName: "rice", quantityBaseUnit: 140, baseUnit: "g" }],
            macrosPerServing: { proteinG: 10, carbsG: 95, fatG: 4, calories: 520 },
            instructions: ["Cook rice"],
            dietTags: ["high-protein"],
          },
          {
            id: "close",
            title: "Close Match",
            mealSlot: "lunch",
            baseServings: 1,
            ingredients: [{ name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 160, baseUnit: "g" }],
            macrosPerServing: { proteinG: 43, carbsG: 50, fatG: 17, calories: 620 },
            instructions: ["Cook and serve"],
            dietTags: ["high-protein"],
          },
        ],
      }),
    });

    const recipes = await generateRecipes({ ...baseParams, apiKey: "k" });
    expect(recipes).toHaveLength(2);
    expect(recipes[0].id).toBe("close");
    expect(recipes[1].id).toBe("far");
  });

  it("falls back when OpenAI returns invalid payload", async () => {
    const { generateRecipes } = await import("./openaiClient");
    mockCreate.mockResolvedValue({
      output_text: JSON.stringify({ nope: [] }),
    });

    const recipes = await generateRecipes({ ...baseParams, apiKey: "k" });
    expect(recipes).toHaveLength(2);
    expect(recipes[0].id).toContain("fallback");
  });

  it("falls back on provider errors", async () => {
    const { generateRecipes } = await import("./openaiClient");
    mockCreate.mockRejectedValue(new Error("provider down"));
    const recipes = await generateRecipes({ ...baseParams, apiKey: "k" });
    expect(recipes).toHaveLength(2);
  });

  it("retries with fallback model when primary model fails", async () => {
    const { generateRecipes } = await import("./openaiClient");

    mockCreate
      .mockRejectedValueOnce(new Error("primary model unavailable"))
      .mockResolvedValueOnce({
        output_text: JSON.stringify({
          recipes: [
            {
              id: "ai-fallback-1",
              title: "Fallback Model Bowl",
              mealSlot: "lunch",
              baseServings: 1,
              ingredients: [{ name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 160, baseUnit: "g" }],
              macrosPerServing: { proteinG: 48, carbsG: 42, fatG: 11, calories: 490 },
              instructions: ["Cook and serve"],
              dietTags: ["high-protein"],
            },
            {
              id: "ai-fallback-2",
              title: "Fallback Model Plate",
              mealSlot: "lunch",
              baseServings: 1,
              ingredients: [{ name: "Rice", canonicalName: "rice", quantityBaseUnit: 140, baseUnit: "g" }],
              macrosPerServing: { proteinG: 22, carbsG: 68, fatG: 8, calories: 460 },
              instructions: ["Cook rice"],
              dietTags: ["high-protein"],
            },
          ],
        }),
      });

    const recipes = await generateRecipes({ ...baseParams, apiKey: "k" });
    expect(recipes).toHaveLength(2);
    expect(recipes[0].id).toBe("ai-fallback-1");
    expect(mockCreate).toHaveBeenCalledTimes(2);
  });
});

describe("food intake estimation", () => {
  beforeEach(() => {
    mockCreate.mockReset();
  });

  it("falls back when api key is missing", async () => {
    const { estimateFoodIntake } = await import("./openaiClient");
    const estimate = await estimateFoodIntake({
      apiKey: undefined,
      description: "chicken and rice bowl",
    });

    expect(estimate.title).toContain("Estimated");
    expect(estimate.macros.proteinG).toBeGreaterThan(0);
  });

  it("uses OpenAI JSON when available", async () => {
    const { estimateFoodIntake } = await import("./openaiClient");

    mockCreate.mockResolvedValue({
      output_text: JSON.stringify({
        title: "Chicken rice bowl",
        macros: { proteinG: 42, carbsG: 55, fatG: 14, calories: 520 },
        confidence: 0.82,
        notes: "Contains lean protein and starchy carbs.",
      }),
    });

    const estimate = await estimateFoodIntake({
      apiKey: "k",
      description: "chicken rice bowl",
      imageBase64: "aGVsbG8=",
    });

    expect(estimate.title).toBe("Chicken rice bowl");
    expect(estimate.macros.calories).toBe(520);
    expect(mockCreate).toHaveBeenCalledTimes(1);
  });

  it("falls back when payload is invalid", async () => {
    const { estimateFoodIntake } = await import("./openaiClient");

    mockCreate.mockResolvedValue({
      output_text: JSON.stringify({ nope: true }),
    });

    const estimate = await estimateFoodIntake({
      apiKey: "k",
      description: "meal",
    });

    expect(estimate.title).toContain("Estimated");
    expect(estimate.macros.calories).toBeGreaterThan(0);
  });
});

describe("menu meal recommendation", () => {
  beforeEach(() => {
    mockCreate.mockReset();
  });

  it("falls back when api key is missing", async () => {
    const { recommendMenuMeal } = await import("./openaiClient");
    const recommendation = await recommendMenuMeal({
      apiKey: undefined,
      menuText: "Burger\nGrilled chicken salad\nPasta",
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      consumedToday: { proteinG: 90, carbsG: 120, fatG: 40, calories: 1500 },
      dietFilters: ["diabetic"],
      excludedIngredients: [],
    });

    expect(recommendation.recommendedMealName.length).toBeGreaterThan(0);
    expect(recommendation.fitScore).toBeGreaterThanOrEqual(0);
    expect(recommendation.remainingTarget.calories).toBe(600);
  });

  it("uses OpenAI JSON when available", async () => {
    const { recommendMenuMeal } = await import("./openaiClient");

    mockCreate.mockResolvedValue({
      output_text: JSON.stringify({
        recommendedMealName: "Grilled Salmon Salad",
        estimatedMacros: { proteinG: 36, carbsG: 16, fatG: 22, calories: 450 },
        fitScore: 0.86,
        rationale: "High protein and moderate calories for remaining target.",
        alternatives: ["Chicken Bowl", "Veggie Omelette"],
        notes: "Used menu text and photo context.",
      }),
    });

    const recommendation = await recommendMenuMeal({
      apiKey: "k",
      menuText: "Grilled Salmon Salad",
      menuImageBase64: "aGVsbG8=",
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      consumedToday: { proteinG: 70, carbsG: 90, fatG: 20, calories: 1200 },
      dietFilters: [],
      excludedIngredients: [],
    });

    expect(recommendation.recommendedMealName).toBe("Grilled Salmon Salad");
    expect(recommendation.estimatedMacros.calories).toBe(450);
    expect(mockCreate).toHaveBeenCalledTimes(1);
  });
});
