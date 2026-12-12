import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { isValidBirthYear, setBirthYear } from "@/lib/age/service";
import { getPreventionPlan, setPreventionDone, setPreventionSex } from "@/lib/longevity/prevention";

/** TheONE PREVENTION: the member's check-ups with due dates, and the longevity doctors. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  return NextResponse.json(await getPreventionPlan(auth.account.id));
}

/**
 * What the plan needs or what was done: `{ sex }`, `{ birthYear }`, or
 * `{ key, done: "YYYY-MM-DD" | null }`.
 */
export async function PUT(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  let body: { sex?: unknown; birthYear?: unknown; key?: unknown; done?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }

  if (body.sex !== undefined) {
    if (body.sex !== "woman" && body.sex !== "man") return apiError("invalid_sex", 422);
    await setPreventionSex(auth.account.id, body.sex);
  }
  if (body.birthYear !== undefined) {
    if (!isValidBirthYear(body.birthYear)) return apiError("invalid_birth_year", 422);
    await setBirthYear(auth.account.id, body.birthYear);
  }
  if (body.key !== undefined) {
    const done = body.done === null ? null : typeof body.done === "string" ? body.done : undefined;
    if (typeof body.key !== "string" || done === undefined) return apiError("invalid_check", 422);
    if (!(await setPreventionDone(auth.account.id, body.key, done))) return apiError("invalid_check", 422);
  }
  return NextResponse.json(await getPreventionPlan(auth.account.id));
}
