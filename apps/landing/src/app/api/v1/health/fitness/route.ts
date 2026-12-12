import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { isLongevityConfigured } from "@/lib/longevity/service";
import { createFitnessPlan, latestFitnessPlan } from "@/lib/health/fitness";

/** The member's latest TheONE FITNESS, or null. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  return NextResponse.json({ plan: await latestFitnessPlan(auth.account.id) });
}

/** A plan: `{ goal, level, days, place, minutes, note, language }`. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  if (!isLongevityConfigured()) return apiError("assistant_not_configured", 503);
  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  const result = await createFitnessPlan({
    account: auth.account,
    goal: body.goal,
    level: body.level,
    days: body.days,
    place: body.place,
    minutes: body.minutes,
    note: body.note,
    language: body.language,
  });
  if (!result.ok) {
    const status =
      result.reason === "too_many" ? 429 : result.reason === "not_configured" ? 503 : result.reason === "error" ? 502 : 422;
    return NextResponse.json({ error: result.reason, code: result.reason }, { status });
  }
  return NextResponse.json({ plan: result.plan });
}
