import { randomUUID } from "node:crypto";
import {
  MacroBreakdown,
  MealPlanDay,
  MealPlanWeek,
  MealSlot,
  PantrySnapshotItem,
  PlannedMeal,
  Recipe,
  ShoppingListItem,
} from "./types";
import { addMacros, categoryForIngredient, formatBaseQuantity } from "./utils";

interface CandidateState {
  days: MealPlanDay[];
  score: number;
  usedRecipeIds: Set<string>;
}

function dayMacroTotal(day: MealPlanDay): MacroBreakdown {
  return day.meals.reduce(
    (acc, meal) => addMacros(acc, scaleMacros(meal.recipe.macrosPerServing, meal.servingMultiplier)),
    { proteinG: 0, carbsG: 0, fatG: 0, calories: 0 },
  );
}

function scaleMacros(macros: MacroBreakdown, factor: number): MacroBreakdown {
  return {
    proteinG: macros.proteinG * factor,
    carbsG: macros.carbsG * factor,
    fatG: macros.fatG * factor,
    calories: macros.calories * factor,
  };
}

function toleranceScore(value: number, target: number, tolerancePercent: number): number {
  if (target <= 0) {
    return 1;
  }
  const tolerance = target * (tolerancePercent / 100);
  const diff = Math.abs(value - target);
  if (diff <= tolerance) {
    return 1;
  }

  const normalized = (diff - tolerance) / target;
  return Math.max(0, 1 - normalized * 2);
}

function macroFitScore(total: MacroBreakdown, target: MacroBreakdown, tolerancePercent: number): number {
  const protein = toleranceScore(total.proteinG, target.proteinG, tolerancePercent);
  const carbs = toleranceScore(total.carbsG, target.carbsG, tolerancePercent);
  const fat = toleranceScore(total.fatG, target.fatG, tolerancePercent);
  const calories = toleranceScore(total.calories, target.calories, tolerancePercent);
  return (protein + carbs + fat + calories) / 4;
}

function withinTolerance(value: number, target: number, tolerancePercent: number): boolean {
  if (target <= 0) {
    return value === 0;
  }
  const tolerance = target * (tolerancePercent / 100);
  return value >= target - tolerance && value <= target + tolerance;
}

function dayWithinMacroTolerance(day: MealPlanDay, target: MacroBreakdown, tolerancePercent: number): boolean {
  const total = dayMacroTotal(day);
  return (
    withinTolerance(total.proteinG, target.proteinG, tolerancePercent) &&
    withinTolerance(total.carbsG, target.carbsG, tolerancePercent) &&
    withinTolerance(total.fatG, target.fatG, tolerancePercent) &&
    withinTolerance(total.calories, target.calories, tolerancePercent)
  );
}

function wasteReductionScore(day: MealPlanDay, pantry: PantrySnapshotItem[]): number {
  if (day.meals.length === 0) {
    return 0;
  }

  const urgencyByIngredient = new Map<string, number>();
  for (const item of pantry) {
    const urgency = Math.min(1, item.daysInKitchen / Math.max(1, item.estimatedShelfLifeDays));
    urgencyByIngredient.set(item.canonicalName, urgency);
  }

  let total = 0;
  let count = 0;
  for (const meal of day.meals) {
    for (const ingredient of meal.recipe.ingredients) {
      total += urgencyByIngredient.get(ingredient.canonicalName) ?? 0;
      count += 1;
    }
  }

  if (count === 0) {
    return 0;
  }

  return Math.min(1, total / count);
}

function pantryCoverageScore(day: MealPlanDay, pantry: PantrySnapshotItem[]): number {
  const pantryKey = new Set(pantry.map((item) => `${item.canonicalName}|${item.baseUnit}`));
  const ingredients = day.meals.flatMap((meal) => meal.recipe.ingredients);
  if (ingredients.length === 0) {
    return 0;
  }

  const matched = ingredients.filter((ingredient) => pantryKey.has(`${ingredient.canonicalName}|${ingredient.baseUnit}`)).length;
  return matched / ingredients.length;
}

function varietyScore(day: MealPlanDay, used: Set<string>): number {
  if (day.meals.length === 0) {
    return 1;
  }

  let novelty = 0;
  for (const meal of day.meals) {
    novelty += used.has(meal.recipe.id) ? 0.3 : 1;
  }

  return novelty / day.meals.length;
}

function weightedDayScore(params: {
  day: MealPlanDay;
  pantry: PantrySnapshotItem[];
  macroTarget: MacroBreakdown;
  tolerancePercent: number;
  usedRecipeIds: Set<string>;
}): number {
  const macroScore = macroFitScore(dayMacroTotal(params.day), params.macroTarget, params.tolerancePercent);
  const wasteScore = wasteReductionScore(params.day, params.pantry);
  const pantryScore = pantryCoverageScore(params.day, params.pantry);
  const variety = varietyScore(params.day, params.usedRecipeIds);

  return macroScore * 0.45 + wasteScore * 0.35 + pantryScore * 0.15 + variety * 0.05;
}

function cartesianMealCombinations(
  mealSlots: MealSlot[],
  recipesBySlot: Record<string, Recipe[]>,
): PlannedMeal[][] {
  let combinations: PlannedMeal[][] = [[]];

  for (const slot of mealSlots) {
    const recipes = (recipesBySlot[slot] ?? []).slice(0, 3);
    if (recipes.length === 0) {
      continue;
    }

    const next: PlannedMeal[][] = [];
    for (const base of combinations) {
      for (const recipe of recipes) {
        next.push([
          ...base,
          {
            id: randomUUID(),
            slot,
            recipe,
            servingMultiplier: 1,
          },
        ]);
      }
    }
    combinations = next;
  }

  return combinations;
}

function makeISODate(date: Date): string {
  return date.toISOString().slice(0, 10);
}

export function generateWeeklyPlan(params: {
  weekStartDateISO: string;
  mealSlots: MealSlot[];
  recipesBySlot: Record<string, Recipe[]>;
  pantrySnapshot: PantrySnapshotItem[];
  macroGoals: MacroBreakdown;
  tolerancePercent: number;
  beamWidth?: number;
}): MealPlanWeek {
  const beamWidth = params.beamWidth ?? 6;
  const startDate = new Date(params.weekStartDateISO);

  const dayCombinations = cartesianMealCombinations(params.mealSlots, params.recipesBySlot);
  const validDayCombinations = dayCombinations.length ? dayCombinations : [[]];

  let candidates: CandidateState[] = [{ days: [], score: 0, usedRecipeIds: new Set<string>() }];

  for (let dayOffset = 0; dayOffset < 7; dayOffset += 1) {
    const date = new Date(startDate);
    date.setUTCDate(startDate.getUTCDate() + dayOffset);

    const nextStates: CandidateState[] = [];

    for (const candidate of candidates) {
      const allCandidateStates: CandidateState[] = [];
      const strictCandidateStates: CandidateState[] = [];

      for (const meals of validDayCombinations) {
        const day: MealPlanDay = {
          id: randomUUID(),
          date: makeISODate(date),
          meals,
        };

        const dayScore = weightedDayScore({
          day,
          pantry: params.pantrySnapshot,
          macroTarget: params.macroGoals,
          tolerancePercent: params.tolerancePercent,
          usedRecipeIds: candidate.usedRecipeIds,
        });

        const used = new Set(candidate.usedRecipeIds);
        for (const meal of meals) {
          used.add(meal.recipe.id);
        }

        const nextState = {
          days: [...candidate.days, day],
          score: candidate.score + dayScore,
          usedRecipeIds: used,
        };

        allCandidateStates.push(nextState);
        if (dayWithinMacroTolerance(day, params.macroGoals, params.tolerancePercent)) {
          strictCandidateStates.push(nextState);
        }
      }

      nextStates.push(...(strictCandidateStates.length ? strictCandidateStates : allCandidateStates));
    }

    nextStates.sort((a, b) => b.score - a.score);
    candidates = nextStates.slice(0, beamWidth);
  }

  const best = candidates[0] ?? { days: [], score: 0, usedRecipeIds: new Set<string>() };

  return {
    weekStartDate: makeISODate(startDate),
    days: best.days,
  };
}

export function computeShoppingList(week: MealPlanWeek, pantrySnapshot: PantrySnapshotItem[]): ShoppingListItem[] {
  const required = new Map<string, { displayName: string; qty: number; unit: string }>();

  for (const day of week.days) {
    for (const meal of day.meals) {
      for (const ingredient of meal.recipe.ingredients) {
        const scaledQty = ingredient.quantityBaseUnit * meal.servingMultiplier;
        const key = `${ingredient.canonicalName}|${ingredient.baseUnit}`;
        const bucket = required.get(key) ?? {
          displayName: ingredient.name,
          qty: 0,
          unit: ingredient.baseUnit,
        };

        bucket.qty += scaledQty;
        required.set(key, bucket);
      }
    }
  }

  const available = new Map<string, number>();
  for (const pantryItem of pantrySnapshot) {
    const key = `${pantryItem.canonicalName}|${pantryItem.baseUnit}`;
    available.set(key, (available.get(key) ?? 0) + pantryItem.quantityBaseUnit);
  }

  const shoppingList: ShoppingListItem[] = [];
  for (const [ingredientKey, req] of required.entries()) {
    const missing = Math.max(0, req.qty - (available.get(ingredientKey) ?? 0));
    if (missing <= 0) {
      continue;
    }

    shoppingList.push({
      ingredientKey,
      displayName: req.displayName,
      category: categoryForIngredient(ingredientKey.split("|")[0] ?? req.displayName),
      missingQtyBaseUnit: missing,
      baseUnit: req.unit,
      displayQty: formatBaseQuantity(missing, req.unit),
      checked: false,
    });
  }

  shoppingList.sort((a, b) => a.displayName.localeCompare(b.displayName));
  return shoppingList;
}
