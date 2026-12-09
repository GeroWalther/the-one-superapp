import { NextResponse } from "next/server";
import * as z from "zod";
import { apiError } from "@/lib/api/auth";
import { geoOf } from "@/lib/analytics/track";
import { submitApplication } from "@/lib/applications/service";
import { ApplicationSchema } from "@/lib/domain";
import { RATE_LIMITS, checkRateLimit } from "@/lib/rate-limit";
import type { Locale } from "@/lib/db/collections";

/**
 * Applications sent from the iOS app.
 *
 * The same submission the website's enrolment form makes, through the same
 * service: the admin reviews it in the same queue, and the applicant gets the
 * same confirmation and decision emails. The app never mentions a price or a
 * payment; that only happens after approval, outside the app.
 */
export async function POST(request: Request) {
  let body: Record<string, unknown>;
  try {
    const raw = await request.json();
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
      return apiError("invalid_json", 400);
    }
    body = raw as Record<string, unknown>;
  } catch {
    return apiError("invalid_json", 400);
  }

  const locale: Locale = body.locale === "de" ? "de" : "en";

  /* The website sends a checkbox ("on"); the app sends a boolean. */
  const parsed = ApplicationSchema.safeParse({
    ...body,
    consent: body.consent === true || body.consent === "on" ? "on" : undefined,
  });
  if (!parsed.success) {
    return NextResponse.json(
      {
        error: "validation_failed",
        code: "validation_failed",
        fields: Object.keys(z.flattenError(parsed.error).fieldErrors),
      },
      { status: 422 },
    );
  }

  const ip =
    request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? "unknown";
  const [byIp, byEmail] = await Promise.all([
    checkRateLimit(`application:ip:${ip}`, RATE_LIMITS.application),
    checkRateLimit(`application:email:${parsed.data.email}`, RATE_LIMITS.application),
  ]);
  if (!byIp.ok || !byEmail.ok) return apiError("rate_limited", 429);

  const result = await submitApplication({
    application: parsed.data,
    locale,
    attribution: {
      channel: "direct",
      source: "iOS App",
      referrerHost: null,
      landingPath: "ios-app",
      utmSource: null,
      utmMedium: null,
      utmCampaign: null,
      utmContent: null,
      utmTerm: null,
      ...geoOf(request.headers),
    },
  });

  if (!result.ok) {
    switch (result.reason) {
      // Blocked reads exactly like a duplicate, as on the website: telling
      // someone they are blocklisted invites a retry under another identity.
      case "blocked":
      case "duplicate":
        return apiError("already_on_record", 409);
      case "invalid_invite":
        return apiError("invite_invalid", 422);
      default:
        return apiError("server_error", 500);
    }
  }

  return NextResponse.json({ submitted: true, approved: result.autoApproved });
}
