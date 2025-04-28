import { test, expect } from "@playwright/test";
import fs from "fs";
import path from "path";

const API_BASE_URL = "http://localhost:3000";
const TEST_FILES_DIR = "./tests/assets";
const TEST_FILES = ["testfile1.pdf", "testfile2.pdf"];

const META = {
  agent_type: "acra",
  region: "east_africa",
  crop_type: "coffee",
  document_type: "survey",
  topic: "yield, soil",
  certification: "rainforest, organic",
  language: "en",
};

function buildQueryParams() {
  const fileParams = TEST_FILES.map(
    (f) => `files=${encodeURIComponent(f)}:application/pdf`
  ).join("&");

  const metaParams = Object.entries(META)
    .map(([key, value]) => `${key}=${encodeURIComponent(value)}`)
    .join("&");

  return `${fileParams}&${metaParams}`;
}

test.describe("Multi file Upload with Metadata Categorization", () => {
  let uploadedKeys: string[] = [];

  test("Request signed URLs and upload PDFs + metadata JSON", async ({ request }) => {
    const url = `${API_BASE_URL}/api/upload-url?${buildQueryParams()}`;
    const res = await request.get(url);
    expect(res.status()).toBe(200);

    const { signedUrls } = await res.json();
    expect(signedUrls.length).toBe(TEST_FILES.length);

    for (const { fileName, fileKey, signedUrl, metadataUrl } of signedUrls) {
      const filePath = path.join(TEST_FILES_DIR, fileName);
      const fileBuffer = fs.readFileSync(filePath);

      const uploadRes = await request.put(signedUrl, {
        headers: { "Content-Type": "application/pdf" },
        data: fileBuffer,
      });
      expect(uploadRes.status()).toBe(200);

      const metadataBody = JSON.stringify({
        ...META,
        originalFileName: fileName,
        uploadedAt: new Date().toISOString(),
      });

      const metaRes = await request.put(metadataUrl, {
        headers: { "Content-Type": "application/json" },
        data: metadataBody,
      });
      expect(metaRes.status()).toBe(200);

      uploadedKeys.push(fileKey);
    }
  });

  test("Verify uploaded files in MinIO", async ({ request }) => {
    if (!uploadedKeys.length) {
      test.skip(true, "No uploaded keys found");
    }

    for (const fileKey of uploadedKeys) {
      const minioURL = `http://localhost:9001/dbiagents-docs/${fileKey}`;
      console.log("Checking:", minioURL);
      const res = await request.get(minioURL);
      expect(res.status()).toBe(200);
    }
  });

  test("Verify metadata files in MinIO", async ({ request }) => {
    if (!uploadedKeys.length) {
      test.skip(true, "No uploaded keys found");
    }

    for (const fileKey of uploadedKeys) {
      const metadataKey = `${fileKey}.metadata.json`;
      const minioURL = `http://localhost:9001/dbiagents-docs/${metadataKey}`;
      console.log("Checking metadata:", minioURL);
      const res = await request.get(minioURL);
      expect(res.status()).toBe(200);
    }
  });
});
