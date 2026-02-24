import request from "supertest";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";

const mockGenerateRecipes = vi.fn();
const mockEstimateFoodIntake = vi.fn();
const mockRecommendMenuMeal = vi.fn();
const mockLookupIngredientWithUSDA = vi.fn();
const mockGenerateWeeklyPlan = vi.fn();
const mockComputeShoppingList = vi.fn();
const mockNormalizeReceiptLines = vi.fn();
const mockLookupBarcodeWithFatSecret = vi.fn();

vi.mock("./openaiClient", () => ({
  generateRecipes: mockGenerateRecipes,
  estimateFoodIntake: mockEstimateFoodIntake,
  recommendMenuMeal: mockRecommendMenuMeal,
}));

vi.mock("./usdaClient", () => ({
  lookupIngredientWithUSDA: mockLookupIngredientWithUSDA,
}));

vi.mock("./planner", () => ({
  generateWeeklyPlan: mockGenerateWeeklyPlan,
  computeShoppingList: mockComputeShoppingList,
}));

vi.mock("./receipt", () => ({
  normalizeReceiptLines: mockNormalizeReceiptLines,
}));

vi.mock("./fatsecretClient", () => ({
  lookupBarcodeWithFatSecret: mockLookupBarcodeWithFatSecret,
}));

vi.mock("firebase-admin/app", () => ({
  initializeApp: () => ({}),
}));

process.env.REQUIRE_APP_CHECK = "false";
let app: import("express").Express;

describe("api routes", () => {
  beforeAll(async () => {
    const imported = await import("./index");
    app = imported.app;
  });

  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("serves health", async () => {
    const response = await request(app).get("/health");
    expect(response.status).toBe(200);
    expect(response.body.status).toBe("ok");
  });

  it("validates nutrition request", async () => {
    const response = await request(app).post("/v1/nutrition/lookup").send({ ingredients: [] });
    expect(response.status).toBe(400);
    expect(response.body.error).toBe("Invalid request body");
  });

  it("returns nutrition lookup results", async () => {
    mockLookupIngredientWithUSDA.mockResolvedValue({
      inputName: "Rice",
      canonicalName: "rice",
      quantityBaseUnit: 100,
      baseUnit: "g",
      macros: { proteinG: 2, carbsG: 28, fatG: 0.2, calories: 130 },
    });

    const response = await request(app)
      .post("/v1/nutrition/lookup")
      .send({ ingredients: [{ name: "Rice", quantity: 100, unit: "g" }] });

    expect(response.status).toBe(200);
    expect(response.body.matches).toHaveLength(1);
    expect(mockLookupIngredientWithUSDA).toHaveBeenCalledTimes(1);
  });

  it("returns shelf life estimate", async () => {
    const response = await request(app)
      .post("/v1/shelf-life/estimate")
      .send({ ingredientName: "milk", storageContext: "fridge" });

    expect(response.status).toBe(200);
    expect(response.body.estimatedShelfLifeDays).toBeTypeOf("number");
    expect(response.body.confidence).toBeTypeOf("number");
  });

  it("validates recipe generation request", async () => {
    const response = await request(app)
      .post("/v1/recipes/generate")
      .send({ macroGoal: { proteinG: 10, carbsG: 10, fatG: 10, calories: 300 }, dietFilters: [], pantrySnapshot: [], mealSlot: "brunch", excludedIngredients: [] });

    expect(response.status).toBe(400);
  });

  it("returns generated recipes", async () => {
    mockGenerateRecipes.mockResolvedValue([
      {
        id: "r1",
        title: "Test Lunch",
        mealSlot: "lunch",
        baseServings: 1,
        ingredients: [{ name: "Rice", canonicalName: "rice", quantityBaseUnit: 150, baseUnit: "g" }],
        macrosPerServing: { proteinG: 10, carbsG: 50, fatG: 3, calories: 270 },
        instructions: ["Cook rice"],
        dietTags: [],
      },
    ]);

    const response = await request(app).post("/v1/recipes/generate").send({
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      dietFilters: [],
      pantrySnapshot: [],
      mealSlot: "lunch",
      excludedIngredients: [],
      preferredIngredients: ["salmon", "avocado"],
    });

    expect(response.status).toBe(200);
    expect(response.body.recipes[0].id).toBe("r1");
    expect(mockGenerateRecipes).toHaveBeenCalledTimes(1);
    expect(mockGenerateRecipes).toHaveBeenCalledWith(expect.objectContaining({
      preferredIngredients: ["salmon", "avocado"],
    }));
  });

  it("returns weekly plan with shopping list", async () => {
    mockGenerateRecipes.mockResolvedValue([
      {
        id: "r1",
        title: "Week Meal",
        mealSlot: "lunch",
        baseServings: 1,
        ingredients: [{ name: "Rice", canonicalName: "rice", quantityBaseUnit: 150, baseUnit: "g" }],
        macrosPerServing: { proteinG: 20, carbsG: 60, fatG: 10, calories: 410 },
        instructions: ["Cook"],
        dietTags: [],
      },
    ]);

    mockGenerateWeeklyPlan.mockReturnValue({
      weekStartDate: "2026-02-16",
      days: [],
    });
    mockComputeShoppingList.mockReturnValue([
      {
        ingredientKey: "rice|g",
        displayName: "Rice",
        category: "Grains",
        missingQtyBaseUnit: 300,
        baseUnit: "g",
        displayQty: "300 g",
        checked: false,
      },
    ]);

    const response = await request(app).post("/v1/plan/weekly").send({
      weekStartDateISO: "2026-02-16T00:00:00.000Z",
      mealSlots: ["lunch"],
      pantrySnapshot: [],
      macroGoals: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      preferences: { dietFilters: [], dislikedIngredients: [], preferredIngredients: ["chicken breast"], tolerancePercent: 10 },
    });

    expect(response.status).toBe(200);
    expect(response.body.week.weekStartDate).toBe("2026-02-16");
    expect(response.body.shoppingList[0].category).toBe("Grains");
    expect(mockGenerateRecipes).toHaveBeenCalledWith(expect.objectContaining({
      preferredIngredients: ["chicken breast"],
    }));
  });

  it("normalizes receipt lines", async () => {
    mockNormalizeReceiptLines.mockReturnValue([
      { name: "Milk", canonicalName: "milk", quantity: 1, unit: "ml", confidence: 0.9, needsReview: false },
    ]);

    const response = await request(app).post("/v1/receipt/normalize").send({ lines: ["1 l milk"] });
    expect(response.status).toBe(200);
    expect(response.body.items[0].canonicalName).toBe("milk");
  });

  it("validates intake estimate request", async () => {
    const response = await request(app).post("/v1/intake/estimate").send({ description: "" });
    expect(response.status).toBe(400);
    expect(response.body.error).toBe("Invalid request body");
  });

  it("returns intake macro estimate", async () => {
    mockEstimateFoodIntake.mockResolvedValue({
      title: "Chicken rice bowl",
      macros: { proteinG: 42, carbsG: 55, fatG: 14, calories: 520 },
      confidence: 0.82,
      notes: "Estimated from text and photo context.",
    });

    const response = await request(app).post("/v1/intake/estimate").send({
      description: "I ate a chicken rice bowl",
      imageBase64: "aGVsbG8gd29ybGQ=",
    });

    expect(response.status).toBe(200);
    expect(response.body.title).toBe("Chicken rice bowl");
    expect(mockEstimateFoodIntake).toHaveBeenCalledTimes(1);
  });

  it("validates menu recommendation request", async () => {
    const response = await request(app).post("/v1/menu/recommend").send({
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      consumedToday: { proteinG: 70, carbsG: 80, fatG: 25, calories: 1100 },
      dietFilters: [],
      excludedIngredients: [],
    });
    expect(response.status).toBe(400);
    expect(response.body.error).toBe("Invalid request body");
  });

  it("returns menu recommendation", async () => {
    mockRecommendMenuMeal.mockResolvedValue({
      recommendedMealName: "Grilled Salmon Salad",
      estimatedMacros: { proteinG: 36, carbsG: 16, fatG: 22, calories: 450 },
      fitScore: 0.87,
      rationale: "Best fit for remaining macros.",
      alternatives: ["Chicken Bowl", "Veggie Omelette"],
      remainingTarget: { proteinG: 70, carbsG: 100, fatG: 35, calories: 1000 },
      remainingAfterRecommendation: { proteinG: 34, carbsG: 84, fatG: 13, calories: 550 },
      notes: "Used menu image and text context.",
    });

    const response = await request(app).post("/v1/menu/recommend").send({
      menuText: "Grilled Salmon Salad\nChicken Bowl",
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      consumedToday: { proteinG: 70, carbsG: 80, fatG: 25, calories: 1100 },
      dietFilters: ["diabetic"],
      excludedIngredients: ["peanut"],
    });

    expect(response.status).toBe(200);
    expect(response.body.recommendedMealName).toBe("Grilled Salmon Salad");
    expect(mockRecommendMenuMeal).toHaveBeenCalledTimes(1);
    expect(mockRecommendMenuMeal).toHaveBeenCalledWith(expect.objectContaining({
      menuText: "Grilled Salmon Salad\nChicken Bowl",
      dietFilters: ["diabetic"],
      excludedIngredients: ["peanut"],
    }));
  });

  it("validates barcode lookup request", async () => {
    const response = await request(app).post("/v1/barcode/lookup").send({ barcode: "" });
    expect(response.status).toBe(400);
    expect(response.body.error).toBe("Invalid request body");
  });

  it("returns barcode lookup result when found", async () => {
    mockLookupBarcodeWithFatSecret.mockResolvedValue({
      barcode: "009800800124",
      name: "NUTELLA FERRERO WITH BREADSTICKS",
      canonicalName: "nutella ferrero with breadsticks",
      brandName: "NUTELLA FERRERO",
      quantityBaseUnit: 39,
      baseUnit: "g",
      macros: { proteinG: 3, carbsG: 23, fatG: 9, calories: 180 },
      servingDescription: "1 package",
      source: "fatsecret",
    });

    const response = await request(app).post("/v1/barcode/lookup").send({
      barcode: "009800800124",
    });

    expect(response.status).toBe(200);
    expect(response.body.found).toBe(true);
    expect(response.body.item.name).toContain("NUTELLA");
    expect(mockLookupBarcodeWithFatSecret).toHaveBeenCalledTimes(1);
  });

  it("returns barcode lookup not-found payload", async () => {
    mockLookupBarcodeWithFatSecret.mockResolvedValue(null);

    const response = await request(app).post("/v1/barcode/lookup").send({
      barcode: "000000000000",
    });

    expect(response.status).toBe(200);
    expect(response.body.found).toBe(false);
    expect(response.body.item).toBeNull();
  });

  it("surfaces internal errors as 500", async () => {
    mockGenerateRecipes.mockRejectedValue(new Error("boom"));

    const response = await request(app).post("/v1/recipes/generate").send({
      macroGoal: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      dietFilters: [],
      pantrySnapshot: [],
      mealSlot: "lunch",
      excludedIngredients: [],
    });

    expect(response.status).toBe(500);
    expect(response.body.error).toBe("boom");
  });
});
