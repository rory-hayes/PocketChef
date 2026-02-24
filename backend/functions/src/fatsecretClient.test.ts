import { afterEach, describe, expect, it, vi } from "vitest";
import { lookupBarcodeWithFatSecret } from "./fatsecretClient";

describe("fatsecret barcode lookup", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("returns null when barcode is invalid", async () => {
    const result = await lookupBarcodeWithFatSecret({
      barcode: "abc",
      clientId: "id",
      clientSecret: "secret",
    });
    expect(result).toBeNull();
  });

  it("returns null when credentials are missing", async () => {
    const result = await lookupBarcodeWithFatSecret({
      barcode: "009800800124",
      clientId: undefined,
      clientSecret: undefined,
    });
    expect(result).toBeNull();
  });

  it("maps barcode to product and serving macros", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          access_token: "token-abc",
          expires_in: 3600,
        }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          food_id: "12345",
        }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          food: {
            food_name: "Nutella",
            brand_name: "Ferrero",
            servings: {
              serving: {
                serving_description: "2 tbsp",
                metric_serving_amount: "37",
                metric_serving_unit: "g",
                calories: "200",
                protein: "2",
                carbohydrate: "22",
                fat: "11",
              },
            },
          },
        }),
      } as Response);

    const result = await lookupBarcodeWithFatSecret({
      barcode: "009800800124",
      clientId: "id-a",
      clientSecret: "secret-a",
    });

    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(result).not.toBeNull();
    expect(result?.name).toBe("Nutella");
    expect(result?.baseUnit).toBe("g");
    expect(result?.quantityBaseUnit).toBe(37);
    expect(result?.macros.calories).toBe(200);
    expect(result?.macros.carbsG).toBe(22);
  });

  it("reuses cached token for same credentials", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          access_token: "cached-token",
          expires_in: 3600,
        }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({ food_id: "111" }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          food: {
            food_name: "First",
            servings: {
              serving: {
                number_of_units: "1",
                measurement_description: "count",
                calories: "100",
                protein: "1",
                carbohydrate: "10",
                fat: "4",
              },
            },
          },
        }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({ food_id: "222" }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          food: {
            food_name: "Second",
            servings: {
              serving: {
                number_of_units: "1",
                measurement_description: "count",
                calories: "120",
                protein: "2",
                carbohydrate: "14",
                fat: "5",
              },
            },
          },
        }),
      } as Response);

    await lookupBarcodeWithFatSecret({
      barcode: "11111111",
      clientId: "id-cache",
      clientSecret: "secret-cache",
    });
    await lookupBarcodeWithFatSecret({
      barcode: "22222222",
      clientId: "id-cache",
      clientSecret: "secret-cache",
    });

    // 1 token request + 2 lookup requests + 2 food detail requests
    expect(fetchMock).toHaveBeenCalledTimes(5);
  });

  it("returns null when FatSecret has no barcode match", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          access_token: "token-no-match",
          expires_in: 3600,
        }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          // Explicitly no food_id
        }),
      } as Response);

    const result = await lookupBarcodeWithFatSecret({
      barcode: "009800800124",
      clientId: "id-no-match",
      clientSecret: "secret-no-match",
    });

    expect(result).toBeNull();
    // token request + barcode lookup
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it("returns zero-macro fallback when food has no parsable servings", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          access_token: "token-empty-serving",
          expires_in: 3600,
        }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          food_id: { value: "9988" },
        }),
      } as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: async () => ({
          food: {
            food_name: "Mystery Product",
            brand_name: "Brand X",
            servings: {
              serving: {
                // Missing usable quantity/unit and all macros.
              },
            },
          },
        }),
      } as Response);

    const result = await lookupBarcodeWithFatSecret({
      barcode: "99887766",
      clientId: "id-empty-serving",
      clientSecret: "secret-empty-serving",
    });

    expect(result).not.toBeNull();
    expect(result?.name).toBe("Mystery Product");
    expect(result?.brandName).toBe("Brand X");
    expect(result?.baseUnit).toBe("count");
    expect(result?.quantityBaseUnit).toBe(1);
    expect(result?.macros.calories).toBe(0);
    expect(result?.macros.proteinG).toBe(0);
    expect(result?.macros.carbsG).toBe(0);
    expect(result?.macros.fatG).toBe(0);
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });
});
