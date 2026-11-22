import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { getCall } from "@/lib/calls/service";

/** Where a TheONE CALL stands: ringing, active, declined, missed or ended. */
export async function GET(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  const { id } = await params;
  const call = await getCall(new ObjectId(auth.account.id), id);
  if (!call) return apiError("not_found", 404);
  return NextResponse.json({ call });
}
