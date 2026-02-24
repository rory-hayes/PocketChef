import { describe, expect, it } from "vitest";
import {
  addMacros,
  canonicalizeIngredient,
  categoryForIngredient,
  emptyMacros,
  estimateShelfLifeDays,
  formatBaseQuantity,
  safeNumber,
  toBaseUnit,
} from "./utils";

describe("utils", () => {
  it("canonicalizes aliases", () => {
    expect(canonicalizeIngredient("Capsicum")).toBe("bell pepper");
    expect(canonicalizeIngredient(" rice ")).toBe("rice");
  });

  it("converts to base units", () => {
    expect(toBaseUnit(1, "kg")).toEqual({ quantity: 1000, baseUnit: "g" });
    expect(toBaseUnit(2, "l")).toEqual({ quantity: 2000, baseUnit: "ml" });
    expect(toBaseUnit(3, "unknown")).toEqual({ quantity: 3, baseUnit: "count" });
  });

  it("formats base quantities", () => {
    expect(formatBaseQuantity(1500, "g")).toContain("kg");
    expect(formatBaseQuantity(800, "ml")).toContain("ml");
    expect(formatBaseQuantity(4, "count")).toContain("count");
  });

  it("estimates shelf life by storage context", () => {
    const pantry = estimateShelfLifeDays("milk", "pantry");
    const freezer = estimateShelfLifeDays("milk", "freezer");
    const unknown = estimateShelfLifeDays("mystery item", "pantry");

    expect(freezer.estimatedShelfLifeDays).toBeGreaterThan(pantry.estimatedShelfLifeDays);
    expect(unknown.confidence).toBeLessThan(0.9);
  });

  it("maps categories", () => {
    expect(categoryForIngredient("chicken breast")).toBe("Protein");
    expect(categoryForIngredient("mystery ingredient")).toBe("Other");
  });

  it("handles numeric safety and macro arithmetic", () => {
    expect(safeNumber("not-a-number", 3)).toBe(3);
    expect(emptyMacros()).toEqual({ proteinG: 0, carbsG: 0, fatG: 0, calories: 0 });
    expect(addMacros({ proteinG: 1, carbsG: 2, fatG: 3, calories: 4 }, { proteinG: 2, carbsG: 3, fatG: 4, calories: 5 })).toEqual({
      proteinG: 3,
      carbsG: 5,
      fatG: 7,
      calories: 9,
    });
  });
});
