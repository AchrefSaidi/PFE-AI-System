import { test, expect } from "@playwright/test";
import fs from "fs";
import path from "path";

const API_BASE_URL = "http://localhost:3000";
const TEST_FILES_DIR = "./tests/assets";
const TEST_FILES = ["testfile1.pdf", "testfile2.pdf"];

TEST_FILES.forEach((file) => {
  if (!fs.existsSync(path.join(TEST_FILES_DIR, file))) {
    throw new Error(`Test file not found: ${file}`);
  }
});

test.describe("Multiple File Upload API", () => {
  let uploadedFileNames: string[] = [];

  test("Generate Signed URLs and Upload Multiple Files", async ({
    request,
  }) => {
    const queryParams = TEST_FILES.map(
      (file) => `files=${encodeURIComponent(file)}:application/pdf`
    ).join("&");
    const signedUrlResponse = await request.get(
      `${API_BASE_URL}/api/upload-url?${queryParams}`
    );

    expect(signedUrlResponse.status()).toBe(200);

    const { signedUrls } = await signedUrlResponse.json();
    expect(signedUrls).toBeTruthy();
    expect(signedUrls.length).toBe(TEST_FILES.length);

    for (const { fileName, signedUrl } of signedUrls) {
      const match = signedUrl.match(/uploads\/(\d+-.*\.pdf)/);
      expect(match).not.toBeNull();

      const extractedFileName = match ? match[1] : "";
      uploadedFileNames.push(extractedFileName);
      console.log("Extracted Filename:", extractedFileName);

      const fileBuffer = fs.readFileSync(path.join(TEST_FILES_DIR, fileName));
      const uploadResponse = await request.put(signedUrl, {
        headers: { "Content-Type": "application/pdf" },
        data: fileBuffer,
      });

      expect(uploadResponse.status()).toBe(200);
    }
  });

  test("Verify Files in MinIO", async ({ request }) => {
    if (uploadedFileNames.length === 0) {
      test.skip(
        true,
        "No uploaded filenames available, skipping verification."
      );
    }

    for (const fileName of uploadedFileNames) {
      const minioURL = `http://localhost:9001/dbiagents-docs/uploads/${fileName}`;
      console.log("Verifying file at:", minioURL);

      const response = await request.get(minioURL);
      expect(response.status()).toBe(200);
    }
  });
});
