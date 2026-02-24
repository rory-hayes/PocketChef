import OpenAI from "openai";
import { MacroBreakdown, MealSlot, PantrySnapshotItem, Recipe } from "./types";
import { canonicalizeIngredient, emptyMacros } from "./utils";

const DEFAULT_RECIPE_MODELS = ["gpt-5-mini", "gpt-4.1-mini"] as const;
const DEFAULT_INTAKE_MODELS = ["gpt-5-mini", "gpt-4.1-mini"] as const;
const DEFAULT_MENU_MODELS = ["gpt-5-mini", "gpt-4.1-mini"] as const;

interface RecipeGenerationParams {
  apiKey?: string;
  mealSlot: MealSlot;
  macroGoal: MacroBreakdown;
  dietFilters: string[];
  preferredIngredients?: string[];
  pantrySnapshot: PantrySnapshotItem[];
  excludedIngredients: string[];
  count: number;
}

interface FoodIntakeEstimateParams {
  apiKey?: string;
  description: string;
  imageBase64?: string;
}

export interface FoodIntakeEstimate {
  title: string;
  macros: MacroBreakdown;
  confidence: number;
  notes?: string;
}

interface MenuMealRecommendationParams {
  apiKey?: string;
  menuText?: string;
  menuImageBase64?: string;
  macroGoal: MacroBreakdown;
  consumedToday: MacroBreakdown;
  dietFilters: string[];
  excludedIngredients: string[];
}

export interface MenuMealRecommendation {
  recommendedMealName: string;
  estimatedMacros: MacroBreakdown;
  fitScore: number;
  rationale: string;
  alternatives: string[];
  remainingTarget: MacroBreakdown;
  remainingAfterRecommendation: MacroBreakdown;
  notes?: string;
}

interface StructuredOutputParams {
  client: OpenAI;
  models: readonly string[];
  instructions: string;
  input: OpenAI.Responses.ResponseInput | string;
  temperature: number;
  schemaName: string;
  schema: Record<string, unknown>;
}

function modelPreferenceSequence(override: string | undefined, defaults: readonly string[]): string[] {
  const normalizedOverride = override?.trim();
  if (!normalizedOverride) {
    return [...defaults];
  }

  return [normalizedOverride, ...defaults.filter((model) => model !== normalizedOverride)];
}

async function requestStructuredOutput(params: StructuredOutputParams): Promise<string | null> {
  let lastError: unknown;

  for (const model of params.models) {
    try {
      const response = await params.client.responses.create({
        model,
        instructions: params.instructions,
        input: params.input,
        temperature: params.temperature,
        text: {
          format: {
            type: "json_schema",
            name: params.schemaName,
            schema: params.schema,
            strict: true,
          },
        },
      });

      const content = response.output_text?.trim();
      if (content) {
        return content;
      }
    } catch (error) {
      lastError = error;
    }
  }

  if (lastError) {
    throw lastError;
  }

  return null;
}

function pickTopPantryIngredients(pantry: PantrySnapshotItem[], excluded: string[]): string[] {
  const excludedSet = new Set(excluded.map((item) => canonicalizeIngredient(item)));
  return pantry
    .filter((item) => !excludedSet.has(item.canonicalName))
    .sort((a, b) => {
      const urgencyA = Math.min(1, a.daysInKitchen / Math.max(1, a.estimatedShelfLifeDays));
      const urgencyB = Math.min(1, b.daysInKitchen / Math.max(1, b.estimatedShelfLifeDays));
      return urgencyB - urgencyA;
    })
    .map((item) => item.canonicalName)
    .slice(0, 10);
}

function slotMacroTarget(goal: MacroBreakdown, slot: MealSlot): MacroBreakdown {
  const split = {
    breakfast: 0.25,
    lunch: 0.3,
    dinner: 0.35,
    snack: 0.1,
  }[slot];

  return {
    proteinG: goal.proteinG * split,
    carbsG: goal.carbsG * split,
    fatG: goal.fatG * split,
    calories: goal.calories * split,
  };
}

function normalizedMacroDistance(actual: number, target: number): number {
  const safeTarget = Math.max(1, target);
  return Math.abs(actual - target) / safeTarget;
}

function recipeMacroDistance(recipe: Recipe, target: MacroBreakdown): number {
  return (
    normalizedMacroDistance(recipe.macrosPerServing.proteinG, target.proteinG) * 0.3
    + normalizedMacroDistance(recipe.macrosPerServing.carbsG, target.carbsG) * 0.25
    + normalizedMacroDistance(recipe.macrosPerServing.fatG, target.fatG) * 0.2
    + normalizedMacroDistance(recipe.macrosPerServing.calories, target.calories) * 0.25
  );
}

function rankRecipesByMacroFit(recipes: Recipe[], target: MacroBreakdown): Recipe[] {
  return [...recipes].sort((left, right) => {
    const distanceDelta = recipeMacroDistance(left, target) - recipeMacroDistance(right, target);
    if (Math.abs(distanceDelta) > 0.0001) {
      return distanceDelta;
    }
    return left.title.localeCompare(right.title);
  });
}

function normalizeDietFilters(filters: string[]): Set<string> {
  return new Set(filters.map((filter) => filter.trim().toLowerCase()));
}

function fallbackRecipes(params: RecipeGenerationParams): Recipe[] {
  const normalizedFilters = normalizeDietFilters(params.dietFilters);
  const isCeliac = normalizedFilters.has("celiac") || normalizedFilters.has("gluten-free");
  const isDiabetic = normalizedFilters.has("diabetic");

  const preferredIngredients = (params.preferredIngredients ?? []).map(canonicalizeIngredient).filter(Boolean);
  const preferredSet = new Set(preferredIngredients);
  const pantryHits = pickTopPantryIngredients(params.pantrySnapshot, params.excludedIngredients);
  const target = slotMacroTarget(params.macroGoal, params.mealSlot);
  const constrainedTarget: MacroBreakdown = {
    proteinG: target.proteinG,
    carbsG: isDiabetic ? Math.min(target.carbsG, 45) : target.carbsG,
    fatG: target.fatG,
    calories: target.calories,
  };

  const starter = pantryHits.find((name) => preferredSet.has(name))
    ?? preferredIngredients[0]
    ?? pantryHits[0]
    ?? (params.mealSlot === "breakfast" ? "oats" : "chicken breast");
  const veggie = pantryHits.find((name) => preferredSet.has(name) && ["broccoli", "bell pepper", "spinach"].includes(name))
    ?? preferredIngredients.find((name) => ["broccoli", "bell pepper", "spinach"].includes(name))
    ?? pantryHits.find((name) => ["broccoli", "bell pepper", "spinach"].includes(name))
    ?? "bell pepper";
  const preferredCarbs = isDiabetic ? ["quinoa", "sweet potato", "oats"] : ["rice", "quinoa", "oats", "banana"];
  const carb = pantryHits.find((name) => preferredSet.has(name) && preferredCarbs.includes(name))
    ?? preferredIngredients.find((name) => preferredCarbs.includes(name))
    ?? pantryHits.find((name) => preferredCarbs.includes(name))
    ?? (isDiabetic ? "quinoa" : "rice");
  const dietTags = [...params.dietFilters];
  if (isCeliac && !dietTags.some((tag) => ["gluten-free", "celiac", "celiac-friendly"].includes(tag.toLowerCase()))) {
    dietTags.push("gluten-free", "celiac-friendly");
  }
  if (isDiabetic && !dietTags.some((tag) => ["diabetic", "diabetic-friendly", "low-glycemic"].includes(tag.toLowerCase()))) {
    dietTags.push("diabetic-friendly");
  }

  const generated = Array.from({ length: params.count }, (_, index) => {
    const id = `${params.mealSlot}-fallback-${index + 1}`;
    const proteinBoost = index * 2;

    return {
      id,
      title: `${starter.replace(/\b\w/g, (char) => char.toUpperCase())} ${params.mealSlot} Bowl ${index + 1}`,
      mealSlot: params.mealSlot,
      baseServings: 1,
      ingredients: [
        {
          name: starter.replace(/\b\w/g, (char) => char.toUpperCase()),
          canonicalName: starter,
          quantityBaseUnit: 170,
          baseUnit: "g",
        },
        {
          name: carb.replace(/\b\w/g, (char) => char.toUpperCase()),
          canonicalName: carb,
          quantityBaseUnit: 140,
          baseUnit: "g",
        },
        {
          name: veggie.replace(/\b\w/g, (char) => char.toUpperCase()),
          canonicalName: veggie,
          quantityBaseUnit: 110,
          baseUnit: "g",
        },
      ],
      macrosPerServing: {
        proteinG: Math.max(10, constrainedTarget.proteinG + proteinBoost),
        carbsG: Math.max(10, constrainedTarget.carbsG),
        fatG: Math.max(5, constrainedTarget.fatG),
        calories: Math.max(150, constrainedTarget.calories + proteinBoost * 4),
      },
      instructions: [
        "Cook the protein ingredient until done.",
        "Prepare the carb base and chop vegetables.",
        "Combine and season to taste.",
      ],
      dietTags,
    } satisfies Recipe;
  });

  return rankRecipesByMacroFit(generated, constrainedTarget).slice(0, params.count);
}

function parseRecipesFromOpenAIResponse(content: string): Recipe[] {
  const parsed = JSON.parse(content) as { recipes?: Recipe[] };
  if (!parsed.recipes || !Array.isArray(parsed.recipes)) {
    return [];
  }
  return parsed.recipes.map((recipe, index) => ({
    ...recipe,
    id: recipe.id || `ai-${index + 1}`,
    mealSlot: recipe.mealSlot,
    baseServings: Number.isFinite(recipe.baseServings) ? recipe.baseServings : 1,
    ingredients: recipe.ingredients ?? [],
    macrosPerServing: recipe.macrosPerServing ?? emptyMacros(),
    instructions: recipe.instructions ?? [],
    dietTags: recipe.dietTags ?? [],
  }));
}

function safeMacro(value: unknown): number {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) {
    return 0;
  }
  return Math.max(0, parsed);
}

function parseFoodEstimateFromResponse(content: string): FoodIntakeEstimate | null {
  try {
    const parsed = JSON.parse(content) as Partial<FoodIntakeEstimate> & {
      macros?: Partial<MacroBreakdown>;
    };
    if (!parsed.title || !parsed.macros) {
      return null;
    }

    return {
      title: String(parsed.title).trim().slice(0, 120) || "Estimated meal",
      macros: {
        proteinG: safeMacro(parsed.macros.proteinG),
        carbsG: safeMacro(parsed.macros.carbsG),
        fatG: safeMacro(parsed.macros.fatG),
        calories: safeMacro(parsed.macros.calories),
      },
      confidence: Math.max(0, Math.min(1, Number(parsed.confidence ?? 0.65))),
      notes: parsed.notes ? String(parsed.notes).slice(0, 180) : undefined,
    };
  } catch {
    return null;
  }
}

function fallbackFoodIntakeEstimate(params: FoodIntakeEstimateParams): FoodIntakeEstimate {
  const text = params.description.toLowerCase();
  const hasImage = Boolean(params.imageBase64);
  const hits: MacroBreakdown[] = [];

  const lookup: Array<{ keywords: string[]; macros: MacroBreakdown }> = [
    { keywords: ["chicken", "breast"], macros: { proteinG: 31, carbsG: 0, fatG: 4, calories: 165 } },
    { keywords: ["rice"], macros: { proteinG: 4, carbsG: 45, fatG: 1, calories: 205 } },
    { keywords: ["egg", "eggs"], macros: { proteinG: 6, carbsG: 0.5, fatG: 5, calories: 70 } },
    { keywords: ["salmon"], macros: { proteinG: 22, carbsG: 0, fatG: 12, calories: 250 } },
    { keywords: ["avocado"], macros: { proteinG: 2, carbsG: 6, fatG: 12, calories: 120 } },
    { keywords: ["oatmeal", "oats"], macros: { proteinG: 6, carbsG: 28, fatG: 3, calories: 170 } },
    { keywords: ["protein shake", "protein smoothie"], macros: { proteinG: 25, carbsG: 8, fatG: 4, calories: 180 } },
    { keywords: ["pizza"], macros: { proteinG: 12, carbsG: 35, fatG: 12, calories: 300 } },
    { keywords: ["burger"], macros: { proteinG: 25, carbsG: 30, fatG: 20, calories: 420 } },
    { keywords: ["pasta"], macros: { proteinG: 11, carbsG: 52, fatG: 4, calories: 290 } },
  ];

  for (const item of lookup) {
    if (item.keywords.some((keyword) => text.includes(keyword))) {
      hits.push(item.macros);
    }
  }

  const combined = hits.reduce<MacroBreakdown>(
    (acc, current) => ({
      proteinG: acc.proteinG + current.proteinG,
      carbsG: acc.carbsG + current.carbsG,
      fatG: acc.fatG + current.fatG,
      calories: acc.calories + current.calories,
    }),
    { proteinG: 0, carbsG: 0, fatG: 0, calories: 0 },
  );

  const macros = combined.calories > 0
    ? combined
    : { proteinG: 20, carbsG: 30, fatG: 12, calories: 300 };

  const confidenceBase = hits.length === 0 ? 0.45 : (hits.length >= 2 ? 0.75 : 0.62);
  const confidence = Math.min(0.95, confidenceBase + (hasImage ? 0.08 : 0));

  return {
    title: "Estimated meal intake",
    macros: {
      proteinG: Number(macros.proteinG.toFixed(1)),
      carbsG: Number(macros.carbsG.toFixed(1)),
      fatG: Number(macros.fatG.toFixed(1)),
      calories: Number(macros.calories.toFixed(1)),
    },
    confidence,
    notes: hasImage ? "Estimated using text and photo context." : "Estimated from text description.",
  };
}

function remainingMacroTarget(goal: MacroBreakdown, consumed: MacroBreakdown): MacroBreakdown {
  return {
    proteinG: Math.max(0, goal.proteinG - consumed.proteinG),
    carbsG: Math.max(0, goal.carbsG - consumed.carbsG),
    fatG: Math.max(0, goal.fatG - consumed.fatG),
    calories: Math.max(0, goal.calories - consumed.calories),
  };
}

function remainingAfterMeal(remaining: MacroBreakdown, meal: MacroBreakdown): MacroBreakdown {
  return {
    proteinG: Math.max(0, remaining.proteinG - meal.proteinG),
    carbsG: Math.max(0, remaining.carbsG - meal.carbsG),
    fatG: Math.max(0, remaining.fatG - meal.fatG),
    calories: Math.max(0, remaining.calories - meal.calories),
  };
}

function menuMacroDistance(actual: MacroBreakdown, target: MacroBreakdown): number {
  return (
    normalizedMacroDistance(actual.proteinG, target.proteinG) * 0.35
    + normalizedMacroDistance(actual.carbsG, target.carbsG) * 0.25
    + normalizedMacroDistance(actual.fatG, target.fatG) * 0.15
    + normalizedMacroDistance(actual.calories, target.calories) * 0.25
  );
}

function fitScoreFromDistance(distance: number): number {
  const normalized = Math.min(2, Math.max(0, distance));
  return Math.max(0, Math.min(1, 1 - (normalized / 2)));
}

function formatMacroShort(value: number): string {
  return Number(value.toFixed(0)).toString();
}

function parseMenuRecommendationFromResponse(
  content: string,
  remainingTarget: MacroBreakdown,
): MenuMealRecommendation | null {
  try {
    const parsed = JSON.parse(content) as {
      recommendedMealName?: string;
      estimatedMacros?: Partial<MacroBreakdown>;
      fitScore?: number;
      rationale?: string;
      alternatives?: unknown[];
      notes?: string;
    };

    if (!parsed.recommendedMealName || !parsed.estimatedMacros) {
      return null;
    }

    const estimatedMacros: MacroBreakdown = {
      proteinG: safeMacro(parsed.estimatedMacros.proteinG),
      carbsG: safeMacro(parsed.estimatedMacros.carbsG),
      fatG: safeMacro(parsed.estimatedMacros.fatG),
      calories: safeMacro(parsed.estimatedMacros.calories),
    };
    const distance = menuMacroDistance(estimatedMacros, remainingTarget);
    const fitScore = Math.max(0, Math.min(1, Number(parsed.fitScore ?? fitScoreFromDistance(distance))));
    const alternatives = Array.isArray(parsed.alternatives)
      ? parsed.alternatives
        .map((item) => String(item).trim())
        .filter(Boolean)
        .slice(0, 3)
      : [];

    return {
      recommendedMealName: String(parsed.recommendedMealName).trim().slice(0, 120) || "Recommended menu option",
      estimatedMacros,
      fitScore,
      rationale: String(parsed.rationale ?? "").trim().slice(0, 220) || "Chosen for the closest fit to your remaining macros today.",
      alternatives,
      remainingTarget,
      remainingAfterRecommendation: remainingAfterMeal(remainingTarget, estimatedMacros),
      notes: parsed.notes ? String(parsed.notes).trim().slice(0, 200) : undefined,
    };
  } catch {
    return null;
  }
}

interface FallbackMenuCandidate {
  name: string;
  macros: MacroBreakdown;
  penalty: number;
}

function fallbackMenuMacrosForText(line: string): MacroBreakdown {
  const value = line.toLowerCase();
  const profiles: Array<{ keywords: string[]; macros: MacroBreakdown }> = [
    { keywords: ["grilled chicken salad", "chicken salad"], macros: { proteinG: 42, carbsG: 18, fatG: 14, calories: 410 } },
    { keywords: ["salmon salad", "grilled salmon"], macros: { proteinG: 36, carbsG: 16, fatG: 22, calories: 450 } },
    { keywords: ["steak bowl", "steak plate"], macros: { proteinG: 38, carbsG: 28, fatG: 24, calories: 530 } },
    { keywords: ["turkey sandwich", "turkey wrap"], macros: { proteinG: 30, carbsG: 42, fatG: 14, calories: 430 } },
    { keywords: ["sushi"], macros: { proteinG: 26, carbsG: 55, fatG: 8, calories: 410 } },
    { keywords: ["omelette", "omelet"], macros: { proteinG: 24, carbsG: 8, fatG: 20, calories: 320 } },
    { keywords: ["caesar salad"], macros: { proteinG: 20, carbsG: 18, fatG: 24, calories: 380 } },
    { keywords: ["burger"], macros: { proteinG: 30, carbsG: 45, fatG: 28, calories: 620 } },
    { keywords: ["pasta"], macros: { proteinG: 18, carbsG: 75, fatG: 16, calories: 560 } },
    { keywords: ["pizza"], macros: { proteinG: 24, carbsG: 70, fatG: 20, calories: 680 } },
    { keywords: ["fries"], macros: { proteinG: 5, carbsG: 50, fatG: 17, calories: 380 } },
    { keywords: ["fried chicken"], macros: { proteinG: 32, carbsG: 28, fatG: 30, calories: 610 } },
  ];

  for (const profile of profiles) {
    if (profile.keywords.some((keyword) => value.includes(keyword))) {
      return profile.macros;
    }
  }

  return { proteinG: 26, carbsG: 34, fatG: 15, calories: 430 };
}

function menuPenaltyForCandidate(
  name: string,
  macros: MacroBreakdown,
  filters: Set<string>,
  excludedSet: Set<string>,
): number {
  const lowered = canonicalizeIngredient(name);
  let penalty = 0;

  for (const excluded of excludedSet) {
    if (excluded.length > 2 && lowered.includes(excluded)) {
      penalty += 1.2;
    }
  }

  const glutenRiskTerms = ["pasta", "pizza", "burger", "bread", "bun", "wrap", "naan"];
  if ((filters.has("celiac") || filters.has("gluten-free"))
    && glutenRiskTerms.some((term) => lowered.includes(term))
    && !lowered.includes("gluten free")
  ) {
    penalty += 0.6;
  }

  if (filters.has("diabetic") && macros.carbsG > 45) {
    penalty += 0.35;
  }

  return penalty;
}

function fallbackMenuMealRecommendation(params: MenuMealRecommendationParams): MenuMealRecommendation {
  const remainingTarget = remainingMacroTarget(params.macroGoal, params.consumedToday);
  const filters = normalizeDietFilters(params.dietFilters);
  const excludedSet = new Set(params.excludedIngredients.map(canonicalizeIngredient));
  const hasImage = Boolean(params.menuImageBase64);

  const lines = (params.menuText ?? "")
    .split(/\r?\n|[|]/g)
    .map((line) => line
      .replace(/[$£€]\s*\d+(?:[.,]\d{1,2})?/g, " ")
      .replace(/\b\d+(?:[.,]\d{1,2})?\b/g, " ")
      .replace(/\s+/g, " ")
      .trim())
    .filter((line) => line.length >= 4);

  const uniqueLines = Array.from(new Set(lines.map((line) => line.slice(0, 100)))).slice(0, 14);
  const defaultCandidates = [
    "Grilled chicken salad",
    "Salmon rice bowl",
    "Veggie omelette",
    "Turkey wrap",
    "Steak and vegetables",
  ];

  const candidateNames = uniqueLines.length > 0 ? uniqueLines : defaultCandidates;
  const candidates: FallbackMenuCandidate[] = candidateNames.map((name) => {
    const macros = fallbackMenuMacrosForText(name);
    return {
      name,
      macros,
      penalty: menuPenaltyForCandidate(name, macros, filters, excludedSet),
    };
  });

  const ranked = candidates
    .map((candidate) => {
      const distance = menuMacroDistance(candidate.macros, remainingTarget) + candidate.penalty;
      return { candidate, distance };
    })
    .sort((a, b) => a.distance - b.distance);

  const best = ranked[0];
  const estimatedMacros = best?.candidate.macros ?? { proteinG: 30, carbsG: 30, fatG: 14, calories: 390 };
  const fitScore = fitScoreFromDistance(best?.distance ?? menuMacroDistance(estimatedMacros, remainingTarget));
  const alternatives = ranked
    .slice(1, 4)
    .map((entry) => entry.candidate.name)
    .filter((name) => name !== best?.candidate.name);

  return {
    recommendedMealName: best?.candidate.name ?? "Grilled chicken salad",
    estimatedMacros: {
      proteinG: Number(estimatedMacros.proteinG.toFixed(1)),
      carbsG: Number(estimatedMacros.carbsG.toFixed(1)),
      fatG: Number(estimatedMacros.fatG.toFixed(1)),
      calories: Number(estimatedMacros.calories.toFixed(1)),
    },
    fitScore: Number(fitScore.toFixed(2)),
    rationale: `Chosen for your remaining target today (P ${formatMacroShort(remainingTarget.proteinG)}g, C ${formatMacroShort(remainingTarget.carbsG)}g, F ${formatMacroShort(remainingTarget.fatG)}g, ${formatMacroShort(remainingTarget.calories)} kcal).`,
    alternatives,
    remainingTarget,
    remainingAfterRecommendation: remainingAfterMeal(remainingTarget, estimatedMacros),
    notes: hasImage
      ? "Fallback estimate used from menu photo/text context."
      : "Fallback estimate used from menu text context.",
  };
}

export async function generateRecipes(params: RecipeGenerationParams): Promise<Recipe[]> {
  if (!params.apiKey) {
    return fallbackRecipes(params);
  }

  const client = new OpenAI({ apiKey: params.apiKey });
  const recipeModels = modelPreferenceSequence(process.env.OPENAI_RECIPE_MODEL, DEFAULT_RECIPE_MODELS);
  const pantryIngredients = pickTopPantryIngredients(params.pantrySnapshot, params.excludedIngredients);
  const preferredIngredients = (params.preferredIngredients ?? [])
    .map(canonicalizeIngredient)
    .filter(Boolean);
  const target = slotMacroTarget(params.macroGoal, params.mealSlot);
  const normalizedFilters = normalizeDietFilters(params.dietFilters);
  const conditionRules: string[] = [];
  if (normalizedFilters.has("celiac") || normalizedFilters.has("gluten-free")) {
    conditionRules.push("Celiac-safe: recipes must be strictly gluten-free and avoid wheat, barley, rye, and regular pasta/bread.");
  }
  if (normalizedFilters.has("diabetic")) {
    conditionRules.push("Diabetic-friendly: prefer low-glycemic ingredients and moderate carbohydrate load per serving.");
  }

  const schema = {
    type: "object",
    properties: {
      recipes: {
        type: "array",
        minItems: params.count,
        maxItems: params.count,
        items: {
          type: "object",
          properties: {
            id: { type: "string" },
            title: { type: "string" },
            mealSlot: {
              type: "string",
              enum: ["breakfast", "lunch", "dinner", "snack"],
            },
            baseServings: { type: "number" },
            ingredients: {
              type: "array",
              minItems: 1,
              items: {
                type: "object",
                properties: {
                  name: { type: "string" },
                  canonicalName: { type: "string" },
                  quantityBaseUnit: { type: "number" },
                  baseUnit: { type: "string" },
                },
                required: ["name", "canonicalName", "quantityBaseUnit", "baseUnit"],
                additionalProperties: false,
              },
            },
            macrosPerServing: {
              type: "object",
              properties: {
                proteinG: { type: "number" },
                carbsG: { type: "number" },
                fatG: { type: "number" },
                calories: { type: "number" },
              },
              required: ["proteinG", "carbsG", "fatG", "calories"],
              additionalProperties: false,
            },
            instructions: {
              type: "array",
              minItems: 1,
              items: { type: "string" },
            },
            dietTags: {
              type: "array",
              items: { type: "string" },
            },
          },
          required: ["id", "title", "mealSlot", "baseServings", "ingredients", "macrosPerServing", "instructions", "dietTags"],
          additionalProperties: false,
        },
      },
    },
    required: ["recipes"],
    additionalProperties: false,
  };

  const userPrompt = [
    `Generate ${params.count} ${params.mealSlot} recipes for a fitness-focused meal planning app.`,
    `Macro target per recipe (primary priority): protein ${target.proteinG.toFixed(0)}g, carbs ${target.carbsG.toFixed(0)}g, fat ${target.fatG.toFixed(0)}g, calories ${target.calories.toFixed(0)}.`,
    "Keep each macro and calories as close as possible to target. Aim for about +/-10% when feasible.",
    `User liked ingredients (bias toward these when compatible): ${preferredIngredients.join(", ") || "none"}.`,
    `Prioritize using these pantry ingredients first: ${pantryIngredients.join(", ") || "none"}.`,
    `Do not include: ${params.excludedIngredients.join(", ") || "none"}.`,
    `Diet filters: ${params.dietFilters.join(", ") || "none"}.`,
    conditionRules.length > 0 ? `Condition requirements: ${conditionRules.join(" ")}` : "Condition requirements: none.",
    `Use base units g/ml/count only for ingredient quantities.`,
  ].join("\n");

  try {
    const content = await requestStructuredOutput({
      client,
      models: recipeModels,
      instructions: "You generate high-protein, waste-aware recipes. Macro-target accuracy is the first priority. Return only JSON that matches the schema.",
      input: userPrompt,
      temperature: 0.35,
      schemaName: "recipe_list",
      schema,
    });
    if (!content) {
      return fallbackRecipes(params);
    }

    const recipes = parseRecipesFromOpenAIResponse(content);
    if (recipes.length === 0) {
      return fallbackRecipes(params);
    }

    return rankRecipesByMacroFit(recipes, target).slice(0, params.count);
  } catch {
    return fallbackRecipes(params);
  }
}

export async function estimateFoodIntake(params: FoodIntakeEstimateParams): Promise<FoodIntakeEstimate> {
  if (!params.apiKey) {
    return fallbackFoodIntakeEstimate(params);
  }

  const client = new OpenAI({ apiKey: params.apiKey });
  const intakeModels = modelPreferenceSequence(process.env.OPENAI_INTAKE_MODEL, DEFAULT_INTAKE_MODELS);

  const schema = {
    type: "object",
    properties: {
      title: { type: "string" },
      macros: {
        type: "object",
        properties: {
          proteinG: { type: "number" },
          carbsG: { type: "number" },
          fatG: { type: "number" },
          calories: { type: "number" },
        },
        required: ["proteinG", "carbsG", "fatG", "calories"],
        additionalProperties: false,
      },
      confidence: { type: "number" },
      notes: { type: "string" },
    },
    required: ["title", "macros", "confidence", "notes"],
    additionalProperties: false,
  };

  const userParts: OpenAI.Responses.ResponseInputContent[] = [
    {
      type: "input_text",
      text: [
        "Estimate macros for this eaten meal.",
        `Description: ${params.description}`,
        "Return realistic protein/carbs/fat/calories for the consumed portion, not the whole recipe.",
      ].join("\n"),
    },
  ];

  if (params.imageBase64) {
    userParts.push({
      type: "input_image",
      detail: "auto",
      image_url: `data:image/jpeg;base64,${params.imageBase64}`,
    });
  }

  try {
    const content = await requestStructuredOutput({
      client,
      models: intakeModels,
      instructions: "You estimate meal macros for fitness logging. Be conservative, realistic, and avoid extreme values.",
      input: [{ role: "user", content: userParts }],
      temperature: 0.2,
      schemaName: "intake_estimate",
      schema,
    });
    if (!content) {
      return fallbackFoodIntakeEstimate(params);
    }

    return parseFoodEstimateFromResponse(content) ?? fallbackFoodIntakeEstimate(params);
  } catch {
    return fallbackFoodIntakeEstimate(params);
  }
}

export async function recommendMenuMeal(params: MenuMealRecommendationParams): Promise<MenuMealRecommendation> {
  const remainingTarget = remainingMacroTarget(params.macroGoal, params.consumedToday);
  if (!params.apiKey) {
    return fallbackMenuMealRecommendation(params);
  }

  const client = new OpenAI({ apiKey: params.apiKey });
  const menuModels = modelPreferenceSequence(process.env.OPENAI_MENU_MODEL, DEFAULT_MENU_MODELS);

  const schema = {
    type: "object",
    properties: {
      recommendedMealName: { type: "string" },
      estimatedMacros: {
        type: "object",
        properties: {
          proteinG: { type: "number" },
          carbsG: { type: "number" },
          fatG: { type: "number" },
          calories: { type: "number" },
        },
        required: ["proteinG", "carbsG", "fatG", "calories"],
        additionalProperties: false,
      },
      fitScore: { type: "number" },
      rationale: { type: "string" },
      alternatives: {
        type: "array",
        items: { type: "string" },
        maxItems: 3,
      },
      notes: { type: "string" },
    },
    required: ["recommendedMealName", "estimatedMacros", "fitScore", "rationale", "alternatives", "notes"],
    additionalProperties: false,
  };

  const userParts: OpenAI.Responses.ResponseInputContent[] = [
    {
      type: "input_text",
      text: [
        "Pick the best single menu meal for this user right now.",
        `Daily target: P ${params.macroGoal.proteinG.toFixed(1)}g, C ${params.macroGoal.carbsG.toFixed(1)}g, F ${params.macroGoal.fatG.toFixed(1)}g, kcal ${params.macroGoal.calories.toFixed(1)}.`,
        `Consumed today: P ${params.consumedToday.proteinG.toFixed(1)}g, C ${params.consumedToday.carbsG.toFixed(1)}g, F ${params.consumedToday.fatG.toFixed(1)}g, kcal ${params.consumedToday.calories.toFixed(1)}.`,
        `Remaining target now: P ${remainingTarget.proteinG.toFixed(1)}g, C ${remainingTarget.carbsG.toFixed(1)}g, F ${remainingTarget.fatG.toFixed(1)}g, kcal ${remainingTarget.calories.toFixed(1)}.`,
        `Diet filters: ${params.dietFilters.join(", ") || "none"}.`,
        `Avoid ingredients: ${params.excludedIngredients.join(", ") || "none"}.`,
        params.menuText?.trim() ? `Menu text:\n${params.menuText}` : "Menu text: unavailable, use image if provided.",
      ].join("\n"),
    },
  ];

  if (params.menuImageBase64) {
    userParts.push({
      type: "input_image",
      detail: "auto",
      image_url: `data:image/jpeg;base64,${params.menuImageBase64}`,
    });
  }

  try {
    const content = await requestStructuredOutput({
      client,
      models: menuModels,
      instructions: "You are a sports nutrition coach. Choose one realistic menu item that best fits remaining macros for today while respecting diet restrictions. Use concise rationale.",
      input: [{ role: "user", content: userParts }],
      temperature: 0.2,
      schemaName: "menu_meal_recommendation",
      schema,
    });
    if (!content) {
      return fallbackMenuMealRecommendation(params);
    }

    return parseMenuRecommendationFromResponse(content, remainingTarget) ?? fallbackMenuMealRecommendation(params);
  } catch {
    return fallbackMenuMealRecommendation(params);
  }
}
