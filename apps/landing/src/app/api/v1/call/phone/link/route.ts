import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { linkPhone, readProof } from "@/lib/call/phone";

/** A signed-in member adds their proven number, so friends find them in TheONE CALL: `{ proof }`. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  let body: { proof?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_body", 400);
  }
  const e164 = readProof(body.proof);
  if (!e164) return apiError("proof_invalid", 401);
  if ((await linkPhone(auth.account.id, e164)) === "taken") return apiError("phone_taken", 409);
  return NextResponse.json({ phone: e164 });
}
