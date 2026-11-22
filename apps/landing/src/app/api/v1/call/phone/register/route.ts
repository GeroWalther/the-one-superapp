import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { accountPayload, apiError, issueAccessToken, issueRefreshToken } from "@/lib/api/auth";
import { accountForPhone, createCallAccount, readProof } from "@/lib/call/phone";

/** TheONE CALL, step 3 for a fresh number: `{ proof, displayName, locale, device }`. Free. */
export async function POST(request: Request) {
  let body: { proof?: unknown; displayName?: unknown; locale?: unknown; device?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_body", 400);
  }
  const e164 = readProof(body.proof);
  if (!e164) return apiError("proof_invalid", 401);
  const displayName = typeof body.displayName === "string" ? body.displayName.trim().slice(0, 60) : "";
  if (displayName.length < 2) return apiError("name_short", 422);
  if (await accountForPhone(e164)) return apiError("phone_taken", 409);

  const account = await createCallAccount({
    e164,
    displayName,
    locale: body.locale === "de" ? "de" : "en",
  });
  const [accessToken, refreshToken] = await Promise.all([
    issueAccessToken(account),
    issueRefreshToken({ accountId: new ObjectId(account.id), device: typeof body.device === "string" ? body.device.slice(0, 120) : null }),
  ]);
  return NextResponse.json({ accessToken, refreshToken, account: accountPayload(account) }, { status: 201 });
}
