import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { isAssistantConfigured, languageTag } from "@/lib/ai/assistant";
import { thinkAhead } from "@/lib/foresight/service";

/**
 * What TheONE POWER AI offers before the member asks: `?language=` (the
 * phone's), `&section=` to keep one section's thoughts only.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  if (!isAssistantConfigured()) return apiError("assistant_not_configured", 503);

  const params = new URL(request.url).searchParams;
  const language = languageTag(params.get("language")) ?? auth.account.locale;
  const items = await thinkAhead(auth.account, language);
  if (!items) return apiError("unavailable", 503);
  const section = params.get("section");
  return NextResponse.json({ items: section ? items.filter((i) => i.section === section) : items });
}
