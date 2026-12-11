import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { languageTag } from "@/lib/ai/assistant";
import { getCall } from "@/lib/calltasks/service";

/** A call TheONE POWER AI makes for the member, and its result once done. `?language=` */
export async function GET(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  const { id } = await params;
  const language = languageTag(new URL(request.url).searchParams.get("language")) ?? auth.account.locale;
  const task = await getCall(auth.account, id, language);
  if (!task) return apiError("not_found", 404);
  return NextResponse.json({ task });
}
