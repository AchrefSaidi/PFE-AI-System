import { test, expect } from "@playwright/test";

const API_URL = "/api/requests";

test.describe("Request Processing API", () => {
  test("should successfully create a request", async ({ request }) => {
    const requestData = { input: "Test request" };

    const response = await request.post(API_URL, {
      data: requestData,
      headers: { "Content-Type": "application/json" },
    });

    expect(response.status()).toBe(204);
  });

  test("should fetch request history", async ({ request }) => {
    const response = await request.get(API_URL);
    expect(response.status()).toBe(200);

    const data = await response.json();
    expect(Array.isArray(data)).toBeTruthy();
  });

  test("should handle missing input when creating a request", async ({
    request,
  }) => {
    const response = await request.post(API_URL, {
      data: {},
      headers: { "Content-Type": "application/json" },
    });

    expect(response.status()).toBe(400);
  });

  test("should return 404 when deleting a non-existent request", async ({
    request,
  }) => {
    const fakeId = "00000000-0000-0000-0000-000000000000";
    const response = await request.delete(`${API_URL}/${fakeId}`);

    expect(response.status()).toBe(404);
  });
});
