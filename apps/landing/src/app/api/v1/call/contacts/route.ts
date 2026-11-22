import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { findContacts, toE164 } from "@/lib/call/phone";
import { checkRateLimit } from "@/lib/rate-limit";

/**
 * Which numbers from the address book have TheONE CALL: `{ numbers, country }`.
 * Numbers are hashed and compared, never stored.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  const limit = await checkRateLimit(`api:call-contacts:${auth.account.id}`, { limit: 30, windowSeconds: 60 * 60 });
  if (!limit.ok) return apiError("rate_limited", 429);

  let body: { numbers?: unknown; country?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_body", 400);
  }
  if (!Array.isArray(body.numbers)) return apiError("invalid_body", 400);
  const numbers = body.numbers
    .slice(0, 2000)
    .flatMap((raw) => {
      const e164 = toE164(raw, body.country);
      return e164 && typeof raw === "string" ? [{ raw, e164 }] : [];
    });
  return NextResponse.json({ contacts: await findContacts(numbers, auth.account.id) });
}
