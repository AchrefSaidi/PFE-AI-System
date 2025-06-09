import { NextResponse } from "next/server";
import {
  BedrockAgentRuntimeClient,
  InvokeAgentCommand,
} from "@aws-sdk/client-bedrock-agent-runtime";

const client = new BedrockAgentRuntimeClient({
  region: process.env.AWS_REGION!,
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID!,
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY!,
    sessionToken: process.env.AWS_SESSION_TOKEN!,
  },
});

export async function POST(req: Request) {
  try {
    const { message } = await req.json();

    const command = new InvokeAgentCommand({
      agentId: process.env.BEDROCK_ACRA_AGENT_ID!,
      agentAliasId: process.env.BEDROCK_ACRA_AGENT_ALIAS_ID!,
      sessionId: `acra-session-${Date.now()}`,
      inputText: message,
    });

    const response = await client.send(command);

    let outputText = "";
    for await (const chunk of response.completion!) {
      if (chunk.chunk?.bytes) {
        outputText += Buffer.from(chunk.chunk.bytes).toString("utf-8");
      }
    }

    return NextResponse.json({ response: outputText });
  } catch (err) {
    console.error("Agent error:", err);
    return NextResponse.json(
      { error: "Failed to get agent response." },
      { status: 500 }
    );
  }
}
