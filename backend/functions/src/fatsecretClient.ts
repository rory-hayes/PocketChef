import { MacroBreakdown } from "./types";
import { canonicalizeIngredient, emptyMacros, safeNumber, toBaseUnit } from "./utils";

interface TokenCacheEntry {
  token: string;
  expiresAtMs: number;
  cacheKey: string;
}

let tokenCache: TokenCacheEntry | null = null;

interface ParsedServing {
  quantityBaseUnit: number;
  baseUnit: string;
  macros: MacroBreakdown;
  servingDescription?: string;
}

export interface BarcodeLookupItem {
  barcode: string;
  name: string;
  canonicalName: string;
  brandName?: string;
  quantityBaseUnit: number;
  baseUnit: string;
  macros: MacroBreakdown;
  servingDescription?: string;
  source: "fatsecret";
}

function parseFoodId(payload: unknown): string | null {
  if (!payload || typeof payload !== "object") {
    return null;
  }

  const candidate = (payload as Record<string, unknown>).food_id;
  if (typeof candidate === "string" || typeof candidate === "number") {
    return String(candidate);
  }
  if (candidate && typeof candidate === "object") {
    const value = (candidate as Record<string, unknown>).value;
    if (typeof value === "string" || typeof value === "number") {
      return String(value);
    }
  }

  return null;
}

function normalizeBaseUnit(metricUnit: string): string | null {
  const normalized = metricUnit.trim().toLowerCase();
  if (["g", "gram", "grams"].includes(normalized)) {
    return "g";
  }
  if (["ml", "milliliter", "milliliters"].includes(normalized)) {
    return "ml";
  }
  return null;
}

function parseServing(raw: unknown): ParsedServing | null {
  if (!raw || typeof raw !== "object") {
    return null;
  }

  const serving = raw as Record<string, unknown>;
  const calories = Math.max(0, safeNumber(serving.calories, 0));
  const protein = Math.max(0, safeNumber(serving.protein, 0));
  const carbs = Math.max(0, safeNumber(serving.carbohydrate, 0));
  const fat = Math.max(0, safeNumber(serving.fat, 0));
  const servingDescription = typeof serving.serving_description === "string"
    ? serving.serving_description
    : undefined;

  const metricAmount = safeNumber(serving.metric_serving_amount, 0);
  const metricUnit = typeof serving.metric_serving_unit === "string"
    ? serving.metric_serving_unit
    : "";
  const mappedMetricBaseUnit = normalizeBaseUnit(metricUnit);

  if (metricAmount > 0 && mappedMetricBaseUnit) {
    return {
      quantityBaseUnit: metricAmount,
      baseUnit: mappedMetricBaseUnit,
      macros: {
        proteinG: protein,
        carbsG: carbs,
        fatG: fat,
        calories,
      },
      servingDescription,
    };
  }

  const numberOfUnits = safeNumber(serving.number_of_units, 1);
  const measurementDescription = typeof serving.measurement_description === "string"
    ? serving.measurement_description
    : "count";

  const converted = toBaseUnit(numberOfUnits > 0 ? numberOfUnits : 1, measurementDescription);
  return {
    quantityBaseUnit: converted.quantity > 0 ? converted.quantity : 1,
    baseUnit: converted.baseUnit,
    macros: {
      proteinG: protein,
      carbsG: carbs,
      fatG: fat,
      calories,
    },
    servingDescription,
  };
}

function extractServings(payload: unknown): ParsedServing[] {
  if (!payload || typeof payload !== "object") {
    return [];
  }

  const food = (payload as Record<string, unknown>).food;
  if (!food || typeof food !== "object") {
    return [];
  }

  const servings = (food as Record<string, unknown>).servings;
  if (!servings || typeof servings !== "object") {
    return [];
  }

  const rawServing = (servings as Record<string, unknown>).serving;
  const candidates = Array.isArray(rawServing) ? rawServing : [rawServing];
  return candidates
    .map(parseServing)
    .filter((candidate): candidate is ParsedServing => candidate !== null);
}

function pickBestServing(servings: ParsedServing[]): ParsedServing | null {
  if (!servings.length) {
    return null;
  }

  const withCalories = servings.filter((serving) => serving.macros.calories > 0);
  const ranked = withCalories.length > 0 ? withCalories : servings;

  const metricServing = ranked.find((serving) => serving.baseUnit === "g" || serving.baseUnit === "ml");
  return metricServing ?? ranked[0];
}

async function getAccessToken(clientId: string, clientSecret: string): Promise<string> {
  const cacheKey = `${clientId}:${clientSecret}`;
  const now = Date.now();
  if (tokenCache && tokenCache.cacheKey === cacheKey && now < tokenCache.expiresAtMs) {
    return tokenCache.token;
  }

  const credentials = Buffer.from(`${clientId}:${clientSecret}`).toString("base64");
  const body = new URLSearchParams({
    grant_type: "client_credentials",
    scope: "basic",
  });

  const response = await fetch("https://oauth.fatsecret.com/connect/token", {
    method: "POST",
    headers: {
      Authorization: `Basic ${credentials}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: body.toString(),
  });

  if (!response.ok) {
    throw new Error(`FatSecret OAuth failed (${response.status})`);
  }

  const payload = (await response.json()) as {
    access_token?: unknown;
    expires_in?: unknown;
  };
  const accessToken = typeof payload.access_token === "string" ? payload.access_token : "";
  if (!accessToken) {
    throw new Error("FatSecret OAuth token missing");
  }

  const expiresInSeconds = Math.max(60, safeNumber(payload.expires_in, 3600));
  tokenCache = {
    token: accessToken,
    cacheKey,
    expiresAtMs: now + ((expiresInSeconds - 30) * 1000),
  };

  return accessToken;
}

async function fatSecretGET(
  method: string,
  token: string,
  query: Record<string, string>,
): Promise<unknown> {
  const url = new URL("https://platform.fatsecret.com/rest/server.api");
  url.searchParams.set("method", method);
  url.searchParams.set("format", "json");

  for (const [key, value] of Object.entries(query)) {
    url.searchParams.set(key, value);
  }

  const response = await fetch(url, {
    method: "GET",
    headers: {
      Authorization: `Bearer ${token}`,
    },
  });

  if (!response.ok) {
    throw new Error(`FatSecret API failed (${response.status})`);
  }

  return response.json();
}

function extractFoodMetadata(payload: unknown): { name: string; canonicalName: string; brandName?: string } {
  if (!payload || typeof payload !== "object") {
    return { name: "Scanned product", canonicalName: "scanned product" };
  }

  const food = (payload as Record<string, unknown>).food;
  if (!food || typeof food !== "object") {
    return { name: "Scanned product", canonicalName: "scanned product" };
  }

  const foodObject = food as Record<string, unknown>;
  const nameCandidate = typeof foodObject.food_name === "string" ? foodObject.food_name : "Scanned product";
  const brandCandidate = typeof foodObject.brand_name === "string" ? foodObject.brand_name : undefined;

  return {
    name: nameCandidate,
    canonicalName: canonicalizeIngredient(nameCandidate),
    brandName: brandCandidate,
  };
}

export async function lookupBarcodeWithFatSecret(params: {
  barcode: string;
  clientId?: string;
  clientSecret?: string;
}): Promise<BarcodeLookupItem | null> {
  const barcode = params.barcode.replace(/\D/g, "");
  if (barcode.length < 8) {
    return null;
  }

  if (!params.clientId || !params.clientSecret) {
    return null;
  }

  const token = await getAccessToken(params.clientId, params.clientSecret);
  const idPayload = await fatSecretGET("food.find_id_for_barcode", token, { barcode });
  const foodId = parseFoodId(idPayload);

  if (!foodId) {
    return null;
  }

  const foodPayload = await fatSecretGET("food.get.v4", token, { food_id: foodId });
  const metadata = extractFoodMetadata(foodPayload);
  const serving = pickBestServing(extractServings(foodPayload));

  if (!serving) {
    return {
      barcode,
      name: metadata.name,
      canonicalName: metadata.canonicalName,
      brandName: metadata.brandName,
      quantityBaseUnit: 1,
      baseUnit: "count",
      macros: emptyMacros(),
      source: "fatsecret",
    };
  }

  return {
    barcode,
    name: metadata.name,
    canonicalName: metadata.canonicalName,
    brandName: metadata.brandName,
    quantityBaseUnit: serving.quantityBaseUnit,
    baseUnit: serving.baseUnit,
    macros: serving.macros,
    servingDescription: serving.servingDescription,
    source: "fatsecret",
  };
}
