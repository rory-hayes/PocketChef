import { z } from "zod";

export const macroBreakdownSchema = z.object({
  proteinG: z.number().nonnegative(),
  carbsG: z.number().nonnegative(),
  fatG: z.number().nonnegative(),
  calories: z.number().nonnegative(),
});

export const pantrySnapshotItemSchema = z.object({
  canonicalName: z.string().min(1),
  quantityBaseUnit: z.number(),
  baseUnit: z.string().min(1),
  daysInKitchen: z.number().int().nonnegative(),
  estimatedShelfLifeDays: z.number().int().positive(),
});

export const nutritionLookupRequestSchema = z.object({
  ingredients: z
    .array(
      z.object({
        name: z.string().min(1),
        quantity: z.number().positive().optional(),
        unit: z.string().min(1).optional(),
      }),
    )
    .min(1),
});

export const shelfLifeRequestSchema = z.object({
  ingredientName: z.string().min(1),
  storageContext: z.enum(["pantry", "fridge", "freezer"]),
});

export const recipeGenerateRequestSchema = z.object({
  macroGoal: macroBreakdownSchema,
  dietFilters: z.array(z.string()),
  pantrySnapshot: z.array(pantrySnapshotItemSchema),
  mealSlot: z.enum(["breakfast", "lunch", "dinner", "snack"]),
  excludedIngredients: z.array(z.string()).default([]),
  preferredIngredients: z.array(z.string()).default([]),
});

export const weeklyPlanRequestSchema = z.object({
  weekStartDateISO: z.string().datetime(),
  mealSlots: z.array(z.enum(["breakfast", "lunch", "dinner", "snack"])).min(1),
  pantrySnapshot: z.array(pantrySnapshotItemSchema),
  macroGoals: macroBreakdownSchema,
  preferences: z.object({
    dietFilters: z.array(z.string()),
    dislikedIngredients: z.array(z.string()),
    preferredIngredients: z.array(z.string()).default([]),
    tolerancePercent: z.number().int().min(5).max(25),
  }),
});

export const receiptNormalizeRequestSchema = z.object({
  lines: z.array(z.string().min(1)).min(1),
});

export const intakeEstimateRequestSchema = z.object({
  description: z.string().min(1),
  imageBase64: z.string().min(1).optional(),
});

export const menuRecommendationRequestSchema = z.object({
  menuText: z.string().min(1).optional(),
  menuImageBase64: z.string().min(1).optional(),
  macroGoal: macroBreakdownSchema,
  consumedToday: macroBreakdownSchema,
  dietFilters: z.array(z.string()).default([]),
  excludedIngredients: z.array(z.string()).default([]),
}).refine(
  (payload) => Boolean(payload.menuText?.trim()) || Boolean(payload.menuImageBase64?.trim()),
  {
    message: "Provide menuText or menuImageBase64",
    path: ["menuText"],
  },
);

export const barcodeLookupRequestSchema = z.object({
  barcode: z.string().min(8).max(32),
});
