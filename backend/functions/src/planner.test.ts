import { describe, expect, it } from "vitest";
import { computeShoppingList, generateWeeklyPlan } from "./planner";
import { MealSlot, Recipe } from "./types";

const sampleRecipe: Recipe = {
  id: "r1",
  title: "Chicken Rice Bowl",
  mealSlot: "lunch",
  baseServings: 1,
  ingredients: [
    { name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 200, baseUnit: "g" },
    { name: "Rice", canonicalName: "rice", quantityBaseUnit: 150, baseUnit: "g" },
  ],
  macrosPerServing: { proteinG: 45, carbsG: 50, fatG: 10, calories: 480 },
  instructions: ["Cook and combine"],
  dietTags: ["high-protein"],
};

describe("planner", () => {
  it("generates 7 days", () => {
    const week = generateWeeklyPlan({
      weekStartDateISO: "2026-02-16T00:00:00.000Z",
      mealSlots: ["lunch" as MealSlot],
      recipesBySlot: { lunch: [sampleRecipe] },
      pantrySnapshot: [],
      macroGoals: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      tolerancePercent: 10,
    });

    expect(week.days).toHaveLength(7);
  });

  it("prefers macro-tolerance-valid day combinations when available", () => {
    const highMacroRecipe: Recipe = {
      ...sampleRecipe,
      id: "r-high",
      macrosPerServing: { proteinG: 400, carbsG: 20, fatG: 5, calories: 1900 },
    };

    const fitRecipe: Recipe = {
      ...sampleRecipe,
      id: "r-fit",
      macrosPerServing: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
    };

    const week = generateWeeklyPlan({
      weekStartDateISO: "2026-02-16T00:00:00.000Z",
      mealSlots: ["lunch" as MealSlot],
      recipesBySlot: { lunch: [highMacroRecipe, fitRecipe] },
      pantrySnapshot: [],
      macroGoals: { proteinG: 140, carbsG: 180, fatG: 60, calories: 2100 },
      tolerancePercent: 10,
      beamWidth: 3,
    });

    expect(week.days).toHaveLength(7);
    expect(week.days.every((day) => day.meals[0]?.recipe.id === "r-fit")).toBe(true);
  });

  it("builds shopping list gaps", () => {
    const week = {
      weekStartDate: "2026-02-16",
      days: Array.from({ length: 7 }, (_unused, index) => ({
        id: `d-${index}`,
        date: `2026-02-${16 + index}`,
        meals: [
          {
            id: `m-${index}`,
            slot: "lunch" as MealSlot,
            recipe: sampleRecipe,
            servingMultiplier: 1,
          },
        ],
      })),
    };

    const shopping = computeShoppingList(week, [
      {
        canonicalName: "chicken breast",
        quantityBaseUnit: 500,
        baseUnit: "g",
        daysInKitchen: 0,
        estimatedShelfLifeDays: 3,
      },
    ]);

    const chicken = shopping.find((item) => item.ingredientKey === "chicken breast|g");
    expect(chicken?.missingQtyBaseUnit).toBeGreaterThan(0);
    expect(chicken?.category).toBe("Protein");
  });
});
