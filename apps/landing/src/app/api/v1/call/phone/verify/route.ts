import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { accountPayload, apiError, issueAccessToken, issueRefreshToken } from "@/lib/api/auth";
import { accountForPhone, checkCode, proofFor, toE164 } from "@/lib/call/phone";
import { checkRateLimit } from "@/lib/rate-limit";

/**
 * TheONE CALL, step 2: `{ phone, country, code, device }`. A number seen
 * before signs that account in; a fresh one gets a proof to choose a name.
 */
export async function POST(request: Request) {
  let body: { phone?: unknown; country?: unknown; code?: unknown; device?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_body", 400);
  }
  const e164 = toE164(body.phone, body.country);
  if (!e164) return apiError("phone_invalid", 422);
  const limit = await checkRateLimit(`api:call-verify:${e164}`, { limit: 10, windowSeconds: 60 * 60 });
  if (!limit.ok) return apiError("rate_limited", 429);
  if (!(await checkCode(e164, body.code))) return apiError("code_invalid", 401);

  const account = await accountForPhone(e164);
  if (!account) return NextResponse.json({ needsName: true, proof: proofFor(e164) });
  if (account.status !== "active") return apiError("account_inactive", 403);

  const [accessToken, refreshToken] = await Promise.all([
    issueAccessToken(account),
    issueRefreshToken({ accountId: new ObjectId(account.id), device: typeof body.device === "string" ? body.device.slice(0, 120) : null }),
  ]);
  return NextResponse.json({ accessToken, refreshToken, account: accountPayload(account) });
}
