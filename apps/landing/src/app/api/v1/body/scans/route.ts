import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import {
  analyseBody,
  deleteBodyScan,
  isBodyConfigured,
  listBodyScans,
} from "@/lib/body/service";

/** The member's TheONE BODY SCANS, newest first. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  return NextResponse.json({ scans: await listBodyScans(auth.account.id) });
}

/**
 * One scan: multipart with the photo as `image`, the phone's language as
 * `language`, and optionally a side photo as `side`, `weightKg`, `waistCm`
 * and a `note`. The photo is
 * analysed and dropped; it stays only on the member's iPhone.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  if (!isBodyConfigured()) return apiError("assistant_not_configured", 503);

  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    return apiError("invalid_form", 400);
  }

  const file = form.get("image");
  if (!(file instanceof File) || file.size === 0) return apiError("no_file", 400);

  const sideFile = form.get("side");
  const result = await analyseBody({
    account: auth.account,
    bytes: new Uint8Array(await file.arrayBuffer()),
    sideBytes: sideFile instanceof File && sideFile.size > 0 ? new Uint8Array(await sideFile.arrayBuffer()) : null,
    language: form.get("language"),
    weightKg: form.get("weightKg"),
    waistCm: form.get("waistCm"),
    note: form.get("note"),
  });

  if (!result.ok) {
    const status =
      result.reason === "too_many" ? 429
      : result.reason === "not_configured" ? 503
      : result.reason === "error" ? 502
      : 422;
    return NextResponse.json(
      { error: result.reason, code: result.reason, message: result.message ?? null },
      { status },
    );
  }

  return NextResponse.json({ scan: result.scan });
}

/** Removes one analysis from the member's history: `?id=`. */
export async function DELETE(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  const id = new URL(request.url).searchParams.get("id");
  if (!id) return apiError("missing_id", 400);
  if (!(await deleteBodyScan(auth.account.id, id))) return apiError("not_found", 404);
  return NextResponse.json({ ok: true });
}
