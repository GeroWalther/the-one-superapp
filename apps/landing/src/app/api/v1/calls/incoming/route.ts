import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { authenticateRequest } from "@/lib/api/auth";
import { incomingCall } from "@/lib/calls/service";

/** The TheONE CALL ringing for the member right now, or null. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;
  return NextResponse.json({ call: await incomingCall(new ObjectId(auth.account.id)) });
}
