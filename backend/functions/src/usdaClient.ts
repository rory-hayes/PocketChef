import { MacroBreakdown } from "./types";
import { canonicalizeIngredient, emptyMacros, safeNumber, toBaseUnit } from "./utils";

interface USDAFood {
  description: string;
  foodNutrients?: Array<{
    nutrientName: string;
    value: number;
  }>;
}

interface USDAResponse {
  foods?: USDAFood[];
}

function nutrientValue(food: USDAFood | undefined, name: string): number {
  if (!food?.foodNutrients?.length) {
    return 0;
  }
  const nutrient = food.foodNutrients.find((entry) => entry.nutrientName.toLowerCase() === name.toLowerCase());
  return safeNumber(nutrient?.value, 0);
}

function scaleMacrosPer100g(macrosPer100g: MacroBreakdown, quantityBaseUnit: number, baseUnit: string): MacroBreakdown {
  if (baseUnit !== "g") {
    return macrosPer100g;
  }

  const factor = quantityBaseUnit / 100;
  return {
    proteinG: macrosPer100g.proteinG * factor,
    carbsG: macrosPer100g.carbsG * factor,
    fatG: macrosPer100g.fatG * factor,
    calories: macrosPer100g.calories * factor,
  };
}

export async function lookupIngredientWithUSDA(params: {
  apiKey?: string;
  name: string;
  quantity?: number;
  unit?: string;
}): Promise<{
  inputName: string;
  canonicalName: string;
  quantityBaseUnit?: number;
  baseUnit?: string;
  macros: MacroBreakdown;
}> {
  const canonicalName = canonicalizeIngredient(params.name);
  const quantity = params.quantity;
  const unit = params.unit;

  if (!params.apiKey) {
    const conversion = quantity && unit ? toBaseUnit(quantity, unit) : undefined;
    return {
      inputName: params.name,
      canonicalName,
      quantityBaseUnit: conversion?.quantity,
      baseUnit: conversion?.baseUnit,
      macros: emptyMacros(),
    };
  }

  const url = new URL("https://api.nal.usda.gov/fdc/v1/foods/search");
  url.searchParams.set("api_key", params.apiKey);

  const body = {
    query: canonicalName,
    pageSize: 1,
  };

  try {
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });

    if (!response.ok) {
      throw new Error(`USDA error ${response.status}`);
    }

    const payload = (await response.json()) as USDAResponse;
    const topFood = payload.foods?.[0];

    const macrosPer100g: MacroBreakdown = {
      proteinG: nutrientValue(topFood, "Protein"),
      carbsG: nutrientValue(topFood, "Carbohydrate, by difference"),
      fatG: nutrientValue(topFood, "Total lipid (fat)"),
      calories: nutrientValue(topFood, "Energy"),
    };

    const conversion = quantity && unit ? toBaseUnit(quantity, unit) : undefined;
    const scaled = conversion
      ? scaleMacrosPer100g(macrosPer100g, conversion.quantity, conversion.baseUnit)
      : macrosPer100g;

    return {
      inputName: params.name,
      canonicalName,
      quantityBaseUnit: conversion?.quantity,
      baseUnit: conversion?.baseUnit,
      macros: scaled,
    };
  } catch {
    const conversion = quantity && unit ? toBaseUnit(quantity, unit) : undefined;
    return {
      inputName: params.name,
      canonicalName,
      quantityBaseUnit: conversion?.quantity,
      baseUnit: conversion?.baseUnit,
      macros: emptyMacros(),
    };
  }
}
