import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { endCall } from "@/lib/calls/service";

/** Hang up, or turn down a call that is ringing. */
export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  const { id } = await params;
  const call = await endCall(new ObjectId(auth.account.id), id);
  if (!call) return apiError("not_found", 404);
  return NextResponse.json({ call });
}
