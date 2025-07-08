import { NextResponse } from "next/server";
import {
  BedrockAgentRuntimeClient,
  InvokeAgentCommand,
} from "@aws-sdk/client-bedrock-agent-runtime";

const client = new BedrockAgentRuntimeClient({
  region: process.env.AWS_REGION!,
});

export async function POST(req: Request) {
  try {
    const { message } = await req.json();

    const sessionId = `acra-session-${Date.now()}`;
    console.log("Processing request for session:", sessionId);

    const command = new InvokeAgentCommand({
      agentId: process.env.BEDROCK_ACRA_AGENT_ID!,
      agentAliasId: process.env.BEDROCK_ACRA_AGENT_ALIAS_ID!,
      sessionId: sessionId,
      inputText: message,
    });

    const response = await client.send(command);

    if (!response.completion) {
      console.error("No completion received from agent");
      return NextResponse.json(
        { error: "No completion received" },
        { status: 500 }
      );
    }

    let outputText = "";
    try {
      for await (const chunk of response.completion) {
        if (chunk.chunk?.bytes) {
          outputText += Buffer.from(chunk.chunk.bytes).toString("utf-8");
        }
      }
    } catch (streamError) {
      console.error("Error processing stream:", streamError);
      return NextResponse.json(
        { error: "Stream processing failed" },
        { status: 500 }
      );
    }

    if (!outputText) {
      console.warn("No output text generated");
      return NextResponse.json({
        response: "Agent responded but no text was generated",
      });
    }

    console.log("Request completed successfully for session:", sessionId);
    return NextResponse.json({ response: outputText });
  } catch (err: any) {
    console.error("Agent error:", err);

    if (
      err.name === "AccessDeniedException" ||
      err.name === "UnauthorizedOperation"
    ) {
      return NextResponse.json(
        {
          error: "Permission denied accessing Bedrock Agent",
          details:
            "IAM permissions for bedrock-agent-runtime:InvokeAgent are required.",
        },
        { status: 403 }
      );
    }

    return NextResponse.json(
      {
        error: "Failed to get agent response",
        details: err instanceof Error ? err.message : String(err),
      },
      { status: 500 }
    );
  }
}
