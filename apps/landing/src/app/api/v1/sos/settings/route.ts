import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { getSosSettings, saveSosSettings } from "@/lib/sos/service";

/** The member's TheONE SOS contacts and health card. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  return NextResponse.json({ settings: await getSosSettings(auth.account.id) });
}

/** `{ contacts: [{ name, phone }], health: { allergies, medications, conditions, bloodType }, shareHealth }` */
export async function PUT(request: Request) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;

  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  const outcome = await saveSosSettings(auth.account.id, body);
  if (!outcome.ok) return apiError(outcome.code, 422);
  return NextResponse.json({ settings: outcome.settings });
}
