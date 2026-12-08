import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import * as z from "zod";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { REPORT_REASONS } from "@/lib/db/collections";
import { reportMember } from "@/lib/safety/service";

const ReportSchema = z.object({
  accountId: z.string().min(1),
  context: z.enum(["match", "chat"]),
  conversationId: z.string().nullable().default(null),
  reason: z.enum(REPORT_REASONS),
  note: z.string().max(1000).nullable().default(null),
});

/** Reports a member to the TheONE team and blocks them in the same step. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }

  const parsed = ReportSchema.safeParse(body);
  if (!parsed.success) return apiError("validation_failed", 422);

  const ok = await reportMember({
    accountId: new ObjectId(auth.account.id),
    targetId: parsed.data.accountId,
    context: parsed.data.context,
    conversationId: parsed.data.conversationId,
    reason: parsed.data.reason,
    note: parsed.data.note,
  });
  if (!ok) return apiError("not_found", 404);
  return NextResponse.json({ reported: true, blocked: true });
}
