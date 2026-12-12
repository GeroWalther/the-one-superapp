import { NextResponse } from "next/server";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { ObjectId } from "mongodb";
import { greeting, isAssistantConfigured, languageTag } from "@/lib/ai/assistant";
import { accounts } from "@/lib/db/collections";

/**
 * The personal greeting the app speaks when a signed-in member opens it.
 * The body carries `hour`, the member's local hour (0 to 23); `language`, the
 * phone's language tag the greeting is spoken in; and `matches`, first names
 * of MATCH matches the member has not been told about yet.
 *
 * At the member's very first sign-in it answers `{ first: true }` instead:
 * the app then says the one welcome ("Welcome to TheONE POWER AI ...") in
 * the phone's language, once per account.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  if (!isAssistantConfigured()) {
    return apiError("assistant_not_configured", 503);
  }

  let body: { hour?: unknown; language?: unknown; matches?: unknown } = {};
  try {
    body = await request.json();
  } catch {
    // No body: midday, the account's language, no matches.
  }
  const raw = Number(body.hour);
  const hour = Number.isInteger(raw) && raw >= 0 && raw <= 23 ? raw : 12;
  const matches = Array.isArray(body.matches)
    ? body.matches
        .filter((name): name is string => typeof name === "string")
        .map((name) => name.trim().slice(0, 40))
        .filter(Boolean)
        .slice(0, 5)
    : [];

  // Every account hears the welcome exactly once: the first time the app
  // greets it after this was introduced, whether or not they already talked
  // with James. welcomeSpokenAt is set atomically, so it never comes twice.
  const accountId = new ObjectId(auth.account.id);
  const marked = await accounts().then((c) =>
    c.updateOne(
      { _id: accountId, welcomeSpokenAt: { $exists: false } },
      { $set: { welcomeSpokenAt: new Date() } },
    ),
  );
  if (marked.modifiedCount === 1) {
    return NextResponse.json({ first: true });
  }

  // What James already said at the last openings, so a reopened app does not
  // bring up the same clinic, appointment or question again.
  const earlier = await accounts()
    .then((c) => c.findOne({ _id: accountId }, { projection: { recentGreetings: 1 } }))
    .then((doc) => (doc?.recentGreetings ?? []).filter((g) => Date.now() - g.at.getTime() < 48 * 3600 * 1000))
    .catch(() => [] as { text: string; at: Date }[]);

  const text = await greeting(auth.account, hour, languageTag(body.language), matches, earlier);
  if (!text) return apiError("unavailable", 503);

  await accounts()
    .then((c) =>
      c.updateOne(
        { _id: accountId },
        { $push: { recentGreetings: { $each: [{ text, at: new Date() }], $slice: -4 } } },
      ),
    )
    .catch((error) => console.error("[greeting] not remembered:", error));

  return NextResponse.json({ greeting: text });
}
