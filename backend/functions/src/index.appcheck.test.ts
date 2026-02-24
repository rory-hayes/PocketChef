import request from "supertest";
import { beforeEach, describe, expect, it, vi } from "vitest";

describe("app check middleware", () => {
  beforeEach(() => {
    vi.resetModules();
  });

  it("rejects missing App Check token when required", async () => {
    process.env.REQUIRE_APP_CHECK = "true";

    vi.doMock("firebase-admin/app", () => ({
      initializeApp: () => ({}),
    }));
    const verifyToken = vi.fn().mockResolvedValue({});
    vi.doMock("firebase-admin/app-check", () => ({
      getAppCheck: () => ({ verifyToken }),
    }));
    vi.doMock("./receipt", () => ({
      normalizeReceiptLines: () => [],
    }));

    const { app } = await import("./index");
    const response = await request(app).post("/v1/receipt/normalize").send({ lines: ["1 milk"] });

    expect(response.status).toBe(401);
    expect(response.body.error).toBe("Missing App Check token");
    expect(verifyToken).not.toHaveBeenCalled();
  });

  it("rejects invalid App Check token", async () => {
    process.env.REQUIRE_APP_CHECK = "true";

    vi.doMock("firebase-admin/app", () => ({
      initializeApp: () => ({}),
    }));
    const verifyToken = vi.fn().mockRejectedValue(new Error("invalid"));
    vi.doMock("firebase-admin/app-check", () => ({
      getAppCheck: () => ({ verifyToken }),
    }));
    vi.doMock("./receipt", () => ({
      normalizeReceiptLines: () => [],
    }));

    const { app } = await import("./index");
    const response = await request(app)
      .post("/v1/receipt/normalize")
      .set("X-Firebase-AppCheck", "bad-token")
      .send({ lines: ["1 milk"] });

    expect(response.status).toBe(401);
    expect(response.body.error).toBe("Invalid App Check token");
    expect(verifyToken).toHaveBeenCalledTimes(1);
  });
});
