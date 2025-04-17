import { NextRequest, NextResponse } from "next/server";
import { Pool } from "pg";

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
});

export async function POST(req: NextRequest) {
  try {
    const { input } = await req.json();
    if (!input) {
      return NextResponse.json({ error: "Input is required" }, { status: 400 });
    }

    await pool.query("INSERT INTO requests (input) VALUES ($1)", [input]);

    return new NextResponse(null, { status: 204 });
  } catch (error) {
    console.error("Error saving request:", error);
    return NextResponse.json(
      { error: "Internal server error" },
      { status: 500 }
    );
  }
}
export async function GET() {
  try {
    const result = await pool.query(
      "SELECT * FROM requests ORDER BY created_at DESC"
    );

    return NextResponse.json(result.rows, { status: 200 });
  } catch (error) {
    console.error("Error retrieving requests:", error);
    return NextResponse.json(
      { error: "Internal server error" },
      { status: 500 }
    );
  }
}
