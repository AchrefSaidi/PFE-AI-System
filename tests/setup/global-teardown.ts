import { execSync } from "child_process";

export default async function globalTeardown() {
  console.log("🛑 Stopping MinIO and cleaning up...");
  try {
    execSync("docker compose down", { stdio: "inherit" });
    console.log("✅ MinIO has been stopped.");
  } catch (error) {
    console.error("❌ Failed to stop MinIO:", error);
  }
}
