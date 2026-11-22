import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { startCall } from "@/lib/calls/service";

/** Starts a TheONE CALL in a conversation: `{ conversationId }`. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  let body: { conversationId?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  const result = await startCall(new ObjectId(auth.account.id), String(body.conversationId ?? ""));
  if (!result.ok) {
    const status = result.reason === "not_configured" ? 503 : result.reason === "busy" ? 409 : 404;
    return apiError(result.reason === "not_configured" ? "calls_unavailable" : result.reason, status);
  }
  return NextResponse.json({ call: result.call, pass: result.pass });
}
