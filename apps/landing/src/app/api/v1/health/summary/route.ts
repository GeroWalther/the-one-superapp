import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { deleteHealthSummary, getHealthSummary, saveHealthSummary } from "@/lib/health/summary";

/** The averages from Apple Health TheONE keeps for the member. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  return NextResponse.json({ summary: await getHealthSummary(auth.account.id) });
}

/** `{ metrics: { steps: { avg7, avg30, latest }, ... } }`, computed on the iPhone. */
export async function PUT(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  let body: { metrics?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  if (!(await saveHealthSummary(auth.account.id, body.metrics))) return apiError("invalid_metrics", 422);
  return NextResponse.json({ summary: await getHealthSummary(auth.account.id) });
}

export async function DELETE(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  await deleteHealthSummary(auth.account.id);
  return NextResponse.json({ ok: true });
}
