import { NextResponse } from "next/server";
import { apiError } from "@/lib/api/auth";
import { sendCode, toE164 } from "@/lib/call/phone";
import { checkRateLimit } from "@/lib/rate-limit";

/** TheONE CALL, step 1: `{ phone, country, locale }`; a code goes out by SMS. */
export async function POST(request: Request) {
  let body: { phone?: unknown; country?: unknown; locale?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_body", 400);
  }
  const e164 = toE164(body.phone, body.country);
  if (!e164) return apiError("phone_invalid", 422);

  const ip = request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? "unknown";
  const [byIp, byPhone] = await Promise.all([
    checkRateLimit(`api:call-sms:ip:${ip}`, { limit: 10, windowSeconds: 60 * 60 }),
    checkRateLimit(`api:call-sms:phone:${e164}`, { limit: 5, windowSeconds: 60 * 60 }),
  ]);
  if (!byIp.ok || !byPhone.ok) return apiError("rate_limited", 429);

  const result = await sendCode(e164, typeof body.locale === "string" ? body.locale : "en");
  if (result === "not_configured") return apiError("sms_unavailable", 503);
  if (result === "failed") return apiError("sms_failed", 502);
  return NextResponse.json({ phone: e164 });
}
