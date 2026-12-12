import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { isLongevityConfigured } from "@/lib/longevity/service";
import { deleteLabReport, listLabReports, readLabReport } from "@/lib/longevity/labs";

/** TheONE LAB RESULTS: the member's reports, newest first, and each value over time. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  return NextResponse.json(await listLabReports(auth.account.id));
}

/** One report, as text read on the iPhone: `{ text, language, consent: true }`. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  if (!isLongevityConfigured()) return apiError("assistant_not_configured", 503);

  let body: { text?: unknown; language?: unknown; consent?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  // Health data is only read on the member's explicit consent (Art. 9 GDPR).
  if (body.consent !== true) return apiError("consent_required", 422);

  const result = await readLabReport({ account: auth.account, text: body.text, language: body.language });
  if (!result.ok) {
    const status =
      result.reason === "too_many" ? 429
      : result.reason === "not_configured" ? 503
      : result.reason === "error" ? 502
      : 422;
    return NextResponse.json({ error: result.reason, code: result.reason }, { status });
  }
  return NextResponse.json({ report: result.report });
}

export async function DELETE(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  const id = new URL(request.url).searchParams.get("id");
  if (!id) return apiError("missing_id", 400);
  if (!(await deleteLabReport(auth.account.id, id))) return apiError("not_found", 404);
  return NextResponse.json({ ok: true });
}
