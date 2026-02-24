export type BaseUnit = "g" | "ml" | "count";

export interface MacroBreakdown {
  proteinG: number;
  carbsG: number;
  fatG: number;
  calories: number;
}

export interface PantrySnapshotItem {
  canonicalName: string;
  quantityBaseUnit: number;
  baseUnit: BaseUnit | string;
  daysInKitchen: number;
  estimatedShelfLifeDays: number;
}

export type MealSlot = "breakfast" | "lunch" | "dinner" | "snack";

export interface RecipeIngredient {
  name: string;
  canonicalName: string;
  quantityBaseUnit: number;
  baseUnit: BaseUnit | string;
}

export interface Recipe {
  id: string;
  title: string;
  mealSlot: MealSlot;
  baseServings: number;
  ingredients: RecipeIngredient[];
  macrosPerServing: MacroBreakdown;
  instructions: string[];
  dietTags: string[];
}

export interface PlannedMeal {
  id: string;
  slot: MealSlot;
  recipe: Recipe;
  servingMultiplier: number;
}

export interface MealPlanDay {
  id: string;
  date: string;
  meals: PlannedMeal[];
}

export interface MealPlanWeek {
  weekStartDate: string;
  days: MealPlanDay[];
}

export interface ShoppingListItem {
  ingredientKey: string;
  displayName: string;
  category: string;
  missingQtyBaseUnit: number;
  baseUnit: string;
  displayQty: string;
  checked: boolean;
}
