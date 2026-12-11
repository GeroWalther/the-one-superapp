import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { getImportantDates, saveImportantDates } from "@/lib/foresight/service";

/** The days TheONE POWER AI keeps in mind: `[{ label, date: "MM-DD" | "YYYY-MM-DD" }]`. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  return NextResponse.json({ dates: await getImportantDates(auth.account.id) });
}

export async function PUT(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  let body: { dates?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  const dates = await saveImportantDates(auth.account.id, body.dates);
  if (!dates) return apiError("invalid_dates", 422);
  return NextResponse.json({ dates });
}
