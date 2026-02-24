import { canonicalizeIngredient, toBaseUnit } from "./utils";

export interface ParsedReceiptItem {
  name: string;
  canonicalName: string;
  quantity: number;
  unit: string;
  confidence: number;
  needsReview: boolean;
}

export function normalizeReceiptLines(lines: string[]): ParsedReceiptItem[] {
  const parsed: ParsedReceiptItem[] = [];

  const quantityFirstPattern = /([0-9]+(?:\.[0-9]+)?)\s*(kg|g|lb|oz|l|ml|cup|count)?\s+([a-zA-Z][a-zA-Z\s]+)/i;

  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed) {
      continue;
    }

    const qtyMatch = trimmed.match(quantityFirstPattern);
    if (qtyMatch) {
      const quantity = Number(qtyMatch[1]);
      const unit = (qtyMatch[2] ?? "count").toLowerCase();
      const nameRaw = qtyMatch[3].trim();
      const canonicalName = canonicalizeIngredient(nameRaw);
      const normalizedUnit = toBaseUnit(quantity, unit).baseUnit;

      parsed.push({
        name: nameRaw.replace(/\b\w/g, (char) => char.toUpperCase()),
        canonicalName,
        quantity,
        unit: normalizedUnit,
        confidence: qtyMatch[2] ? 0.9 : 0.78,
        needsReview: !qtyMatch[2],
      });
      continue;
    }

    const fallbackName = trimmed.replace(/[^a-zA-Z\s]/g, " ").trim();
    if (!fallbackName) {
      continue;
    }

    parsed.push({
      name: fallbackName.replace(/\b\w/g, (char) => char.toUpperCase()),
      canonicalName: canonicalizeIngredient(fallbackName),
      quantity: 1,
      unit: "count",
      confidence: 0.5,
      needsReview: true,
    });
  }

  return parsed;
}
