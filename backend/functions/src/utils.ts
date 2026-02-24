import { MacroBreakdown } from "./types";

const aliasMap: Record<string, string> = {
  capsicum: "bell pepper",
  "bell peppers": "bell pepper",
  chickpeas: "chickpea",
  "garbanzo beans": "chickpea",
  scallions: "green onion",
  "spring onion": "green onion",
};

const shelfLifeDaysMap: Record<string, number> = {
  milk: 7,
  yogurt: 10,
  "greek yogurt": 10,
  "chicken breast": 3,
  salmon: 3,
  broccoli: 6,
  "bell pepper": 8,
  spinach: 5,
  rice: 365,
  oats: 365,
  quinoa: 365,
  banana: 7,
  "protein powder": 365,
};

const ingredientCategoryMap: Record<string, string> = {
  apple: "Produce",
  banana: "Produce",
  "bell pepper": "Produce",
  broccoli: "Produce",
  carrot: "Produce",
  "green onion": "Produce",
  "mixed berries": "Produce",
  spinach: "Produce",
  tomato: "Produce",
  "chicken breast": "Protein",
  egg: "Protein",
  "ground beef": "Protein",
  "protein powder": "Protein",
  salmon: "Protein",
  tuna: "Protein",
  "greek yogurt": "Dairy",
  milk: "Dairy",
  yogurt: "Dairy",
  oats: "Grains",
  pasta: "Grains",
  quinoa: "Grains",
  rice: "Grains",
  chickpea: "Pantry",
  "olive oil": "Pantry",
  "peanut butter": "Pantry",
};

export function canonicalizeIngredient(name: string): string {
  const cleaned = name.toLowerCase().trim();
  return aliasMap[cleaned] ?? cleaned;
}

export function toBaseUnit(quantity: number, unit?: string): { quantity: number; baseUnit: string } {
  const normalized = (unit ?? "count").toLowerCase();

  switch (normalized) {
    case "g":
    case "gram":
    case "grams":
      return { quantity, baseUnit: "g" };
    case "kg":
    case "kilogram":
    case "kilograms":
      return { quantity: quantity * 1000, baseUnit: "g" };
    case "oz":
    case "ounce":
    case "ounces":
      return { quantity: quantity * 28.3495, baseUnit: "g" };
    case "lb":
    case "lbs":
    case "pound":
    case "pounds":
      return { quantity: quantity * 453.592, baseUnit: "g" };

    case "ml":
      return { quantity, baseUnit: "ml" };
    case "l":
    case "liter":
    case "liters":
      return { quantity: quantity * 1000, baseUnit: "ml" };
    case "cup":
    case "cups":
      return { quantity: quantity * 236.588, baseUnit: "ml" };
    case "tbsp":
    case "tablespoon":
    case "tablespoons":
      return { quantity: quantity * 14.7868, baseUnit: "ml" };
    case "tsp":
    case "teaspoon":
    case "teaspoons":
      return { quantity: quantity * 4.92892, baseUnit: "ml" };

    default:
      return { quantity, baseUnit: "count" };
  }
}

export function formatBaseQuantity(quantity: number, baseUnit: string): string {
  if (baseUnit === "g") {
    if (quantity >= 1000) {
      return `${(quantity / 1000).toFixed(1)} kg`;
    }
    return `${quantity.toFixed(0)} g`;
  }

  if (baseUnit === "ml") {
    if (quantity >= 1000) {
      return `${(quantity / 1000).toFixed(1)} l`;
    }
    return `${quantity.toFixed(0)} ml`;
  }

  return `${quantity.toFixed(0)} count`;
}

export function categoryForIngredient(name: string): string {
  const canonical = canonicalizeIngredient(name);
  return ingredientCategoryMap[canonical] ?? "Other";
}

export function estimateShelfLifeDays(ingredientName: string, storageContext: "pantry" | "fridge" | "freezer"): {
  estimatedShelfLifeDays: number;
  confidence: number;
} {
  const canonical = canonicalizeIngredient(ingredientName);
  const base = shelfLifeDaysMap[canonical] ?? 14;

  let multiplier = 1;
  if (storageContext === "fridge") {
    multiplier = 0.8;
  }
  if (storageContext === "freezer") {
    multiplier = 3.5;
  }

  const estimate = Math.max(1, Math.round(base * multiplier));
  const confidence = shelfLifeDaysMap[canonical] ? 0.9 : 0.65;

  return {
    estimatedShelfLifeDays: estimate,
    confidence,
  };
}

export function safeNumber(value: unknown, fallback = 0): number {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) {
    return fallback;
  }
  return parsed;
}

export function emptyMacros(): MacroBreakdown {
  return { proteinG: 0, carbsG: 0, fatG: 0, calories: 0 };
}

export function addMacros(a: MacroBreakdown, b: MacroBreakdown): MacroBreakdown {
  return {
    proteinG: a.proteinG + b.proteinG,
    carbsG: a.carbsG + b.carbsG,
    fatG: a.fatG + b.fatG,
    calories: a.calories + b.calories,
  };
}
