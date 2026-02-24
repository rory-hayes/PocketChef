import { afterEach, describe, expect, it, vi } from "vitest";
import { lookupIngredientWithUSDA } from "./usdaClient";

describe("usda lookup", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("returns converted quantity with empty macros when api key is missing", async () => {
    const result = await lookupIngredientWithUSDA({
      name: "Capsicum",
      quantity: 2,
      unit: "lb",
    });

    expect(result.canonicalName).toBe("bell pepper");
    expect(result.baseUnit).toBe("g");
    expect(result.quantityBaseUnit).toBeGreaterThan(900);
    expect(result.macros.calories).toBe(0);
  });

  it("maps nutrient values from USDA", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue({
      ok: true,
      json: async () => ({
        foods: [
          {
            description: "Chicken breast",
            foodNutrients: [
              { nutrientName: "Protein", value: 31 },
              { nutrientName: "Carbohydrate, by difference", value: 0 },
              { nutrientName: "Total lipid (fat)", value: 3.6 },
              { nutrientName: "Energy", value: 165 },
            ],
          },
        ],
      }),
    } as Response);

    const result = await lookupIngredientWithUSDA({
      apiKey: "k",
      name: "Chicken Breast",
      quantity: 200,
      unit: "g",
    });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(result.macros.proteinG).toBeCloseTo(62, 1);
    expect(result.macros.calories).toBeCloseTo(330, 1);
  });

  it("falls back when USDA returns non-OK response", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue({
      ok: false,
      status: 500,
      json: async () => ({}),
    } as Response);

    const result = await lookupIngredientWithUSDA({
      apiKey: "k",
      name: "Rice",
      quantity: 100,
      unit: "g",
    });

    expect(result.macros).toEqual({ proteinG: 0, carbsG: 0, fatG: 0, calories: 0 });
  });

  it("falls back when fetch throws", async () => {
    vi.spyOn(globalThis, "fetch").mockRejectedValue(new Error("network"));

    const result = await lookupIngredientWithUSDA({
      apiKey: "k",
      name: "Milk",
      quantity: 1,
      unit: "l",
    });

    expect(result.baseUnit).toBe("ml");
    expect(result.macros.calories).toBe(0);
  });
});
