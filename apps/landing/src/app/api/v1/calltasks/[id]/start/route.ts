import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { startCall } from "@/lib/calltasks/service";

/** The member tapped "Call": TheONE POWER AI phones the business. */
export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  const { id } = await params;
  const task = await startCall(auth.account, id);
  if (!task) return apiError("not_found", 404);
  return NextResponse.json({ task });
}
