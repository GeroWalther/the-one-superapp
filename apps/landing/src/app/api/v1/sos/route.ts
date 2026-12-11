import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { triggerSos } from "@/lib/sos/service";

/**
 * TheONE SOS: `{ latitude, longitude, city, country, note }`. Reaches the right
 * TheONE HEALTH clinic nearby and the member's chosen contacts.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  const sos = await triggerSos({
    account: auth.account,
    latitude: body.latitude,
    longitude: body.longitude,
    city: body.city,
    country: body.country,
    note: body.note,
  });
  return NextResponse.json({ sos });
}
