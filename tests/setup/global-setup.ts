import { execSync } from "child_process";
import { Client } from "pg";

export default async function globalSetup() {
  console.log("🛠️ Starting MinIO using Docker Compose...");
  try {
    execSync("docker compose up -d", { stdio: "inherit" });
    console.log("✅ MinIO is up and running.");
  } catch (error) {
    console.error("❌ Failed to start MinIO:", error);
    process.exit(1);
  }

  console.log("🛠️ Waiting for PostgreSQL to be ready...");
  let retries = 10;
  const client = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  while (retries > 0) {
    try {
      await client.connect();
      await client.query("SELECT 1");
      console.log("✅ PostgreSQL is ready.");
      break;
    } catch (error) {
      console.log("⏳ Waiting for PostgreSQL...");
      retries--;
      if (retries === 0) {
        console.error("❌ PostgreSQL is not ready after several attempts.");
        process.exit(1);
      }
      await new Promise((resolve) => setTimeout(resolve, 5000));
    }
  }

  await client.end();

  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    console.error("❌ DATABASE_URL is not set.");
    process.exit(1);
  }

  console.log("🛠️ Running database migrations...");
  try {
    execSync(`pnpm node-pg-migrate up --database-url=${databaseUrl}`, {
      stdio: "inherit",
    });
    console.log("✅ Database migrations completed.");
  } catch (error) {
    console.error("❌ Failed to run migrations:", error);
    process.exit(1);
  }
}
