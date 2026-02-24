import { describe, expect, it } from "vitest";
import { normalizeReceiptLines } from "./receipt";

describe("receipt normalization", () => {
  it("parses quantity and unit lines", () => {
    const items = normalizeReceiptLines(["2 lb chicken breast", "1 cup oats"]);
    expect(items).toHaveLength(2);
    expect(items[0].canonicalName).toBe("chicken breast");
    expect(items[0].unit).toBe("g");
  });

  it("marks uncertain lines for review", () => {
    const items = normalizeReceiptLines(["Bananas"]);
    expect(items[0].needsReview).toBe(true);
  });
});
