import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { acceptCall } from "@/lib/calls/service";

/** The callee picks up: the call becomes active and they get their pass. */
export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  const { id } = await params;
  const result = await acceptCall(new ObjectId(auth.account.id), id);
  if (!result) return apiError("not_found", 404);
  return NextResponse.json(result);
}
