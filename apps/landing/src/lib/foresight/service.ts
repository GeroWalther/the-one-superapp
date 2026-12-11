import "server-only";
import Anthropic from "@anthropic-ai/sdk";
import { ObjectId } from "mongodb";
import type { PublicAccount } from "../auth/accounts";
import { accounts, foresight, longevityChecks, plans, skinScans, type ImportantDate } from "../db/collections";
import { getMemberProfile } from "../profile/service";
import { getTheoneAge } from "../age/service";

/**
 * TheONE POWER AI thinks ahead, in every section.
 *
 * Once a day, per member and language, it looks at what TheONE knows (the
 * profile, the days the member keeps, TheONE AGE, the last skin scan and
 * longevity check, the last plan) and offers a few things before the member
 * asks: "Your anniversary is in ten days. Shall I book your favourite table?"
 * Each thought carries the sentence the member would say to make it happen,
 * so one tap hands it to TheONE POWER AI.
 */

export const FORESIGHT_SECTIONS = [
  "WISH", "HEALTH", "LONGEVITY", "AGE", "SKIN SCAN", "MATCH", "MARKETPLACE", "REAL ESTATE", "TRAVEL", "LIFESTYLE", "BUSINESS",
] as const;

const MODEL = process.env.FORESIGHT_MODEL ?? process.env.ANTHROPIC_MODEL ?? "claude-haiku-4-5";
const MAX_DATES = 12;
const noDashes = (s: string) => s.replace(/\s*[–—]\s*/g, ", ").trim();

let client: Anthropic | null | undefined;
function anthropic(): Anthropic | null {
  if (client === undefined) client = process.env.ANTHROPIC_API_KEY ? new Anthropic() : null;
  return client;
}

/* ---------- Important days ---------- */

const DATE_RE = /^(\d{4}-)?(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/;

export async function getImportantDates(accountId: string): Promise<ImportantDate[]> {
  const doc = await (await accounts()).findOne({ _id: new ObjectId(accountId) }, { projection: { importantDates: 1 } });
  return doc?.importantDates ?? [];
}

export async function saveImportantDates(accountId: string, raw: unknown): Promise<ImportantDate[] | null> {
  if (!Array.isArray(raw) || raw.length > MAX_DATES) return null;
  const dates: ImportantDate[] = [];
  for (const item of raw) {
    const e = (item ?? {}) as Record<string, unknown>;
    const label = typeof e.label === "string" ? noDashes(e.label).slice(0, 80) : "";
    const date = typeof e.date === "string" ? e.date.trim() : "";
    if (!label && !date) continue;
    if (!label || !DATE_RE.test(date)) return null;
    dates.push({ label, date });
  }
  await (await accounts()).updateOne({ _id: new ObjectId(accountId) }, { $set: { importantDates: dates, updatedAt: new Date() } });
  // New days change what is ahead: think again.
  await (await foresight()).deleteMany({ accountId: new ObjectId(accountId) });
  return dates;
}

/** Days from today until the next time `date` comes round (once-only dates in the past: null). */
function daysUntil(date: string, today: Date): number | null {
  const [y, m, d] = date.length === 10 ? date.split("-").map(Number) : [null, ...date.split("-").map(Number)];
  const base = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate()));
  let next = new Date(Date.UTC(y ?? base.getUTCFullYear(), (m as number) - 1, d as number));
  if (y === null && next < base) next = new Date(Date.UTC(base.getUTCFullYear() + 1, (m as number) - 1, d as number));
  const days = Math.round((next.getTime() - base.getTime()) / 86_400_000);
  return days < 0 ? null : days;
}

/* ---------- Thinking ahead ---------- */

export type ForesightItem = { section: string; text: string; prompt: string };

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["items"],
  properties: {
    items: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["section", "text", "prompt"],
        properties: {
          section: { type: "string", enum: [...FORESIGHT_SECTIONS] },
          text: { type: "string", description: "What TheONE POWER AI offers, in the member's language, one or two short sentences, ending in a question that offers to do it." },
          prompt: { type: "string", description: "The sentence the member would say to TheONE POWER AI to make it happen, in the member's language, first person." },
        },
      },
    },
  },
} as const;

async function context(account: PublicAccount) {
  const id = new ObjectId(account.id);
  const today = new Date();
  const [profile, dates, age, skin, check, plan] = await Promise.all([
    getMemberProfile(account.id),
    getImportantDates(account.id),
    getTheoneAge(account.id).catch(() => null),
    (await skinScans()).find({ accountId: id }).sort({ createdAt: -1 }).limit(1).project({ overall: 1, focus: 1, createdAt: 1 }).next(),
    (await longevityChecks()).find({ accountId: id }).sort({ createdAt: -1 }).limit(1).project({ score: 1, summary: 1, createdAt: 1 }).next(),
    (await plans()).find({ accountId: id }).sort({ createdAt: -1 }).limit(1).project({ title: 1, when: 1, status: 1, createdAt: 1 }).next(),
  ]);
  const ahead = dates
    .map((d) => ({ ...d, inDays: daysUntil(d.date, today) }))
    .filter((d) => d.inDays !== null && d.inDays <= 45)
    .sort((a, b) => (a.inDays ?? 0) - (b.inDays ?? 0));
  return {
    today: today.toLocaleDateString("en-GB", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Berlin" }),
    name: profile?.displayName ?? account.displayName,
    city: profile?.city ?? null,
    country: profile?.country ?? null,
    focusAreas: profile?.focusAreas ?? [],
    goal: profile?.goal ?? null,
    aboutMe: profile?.context ?? null,
    importantDaysAhead: ahead,
    theoneAge: age,
    lastSkinScan: skin ? { overall: skin.overall, focus: skin.focus, daysAgo: Math.round((today.getTime() - new Date(skin.createdAt).getTime()) / 86_400_000) } : null,
    lastLongevityCheck: check ? { score: check.score, summary: check.summary, daysAgo: Math.round((today.getTime() - new Date(check.createdAt).getTime()) / 86_400_000) } : null,
    lastPlan: plan ? { title: plan.title, when: plan.when, status: plan.status } : null,
  };
}

export async function thinkAhead(account: PublicAccount, language: string): Promise<ForesightItem[] | null> {
  const id = new ObjectId(account.id);
  const day = new Date().toLocaleDateString("sv-SE", { timeZone: "Europe/Berlin" });
  const cache = await foresight();
  const cached = await cache.findOne({ accountId: id, language, day });
  if (cached) return cached.items;

  const ai = anthropic();
  if (!ai) return null;
  try {
    const facts = await context(account);
    const response = await ai.messages.create({
      model: MODEL,
      max_tokens: 1500,
      output_config: { format: { type: "json_schema", schema: SCHEMA as unknown as Record<string, unknown> } },
      system: `You are TheONE POWER AI, the member's personal POWER AI in the TheONE SUPER APP. You think ahead: you offer what the member will want before they ask. Write in the language with the tag ${language}, informal and warm (in German use "du"). Give two to four offers from different sections, the most timely first. Ground every offer in the facts: an important day coming up (say how many days), a scan or check that is due again (after about 30 days), TheONE AGE levers, the last plan, the city, the goals. Each offer is specific and ends in a question offering to do it, for example "Your anniversary is in ten days. Shall I book your favourite table?". Never give a medical diagnosis; for health, offer a check-up or a doctor. Never invent facts about the member. Never use dashes. The names "TheONE", "POWER AI" and section names stay as they are in every language.`,
      messages: [{ role: "user", content: JSON.stringify(facts) }],
    });
    const text = response.content.find((b): b is Anthropic.TextBlock => b.type === "text")?.text ?? "";
    const parsed = JSON.parse(text) as { items: ForesightItem[] };
    const items = parsed.items
      .filter((i) => FORESIGHT_SECTIONS.includes(i.section as never) && i.text && i.prompt)
      .slice(0, 4)
      .map((i) => ({ section: i.section, text: noDashes(i.text).slice(0, 300), prompt: noDashes(i.prompt).slice(0, 300) }));
    await cache.updateOne(
      { accountId: id, language, day },
      { $set: { items, createdAt: new Date() }, $setOnInsert: { _id: new ObjectId() } },
      { upsert: true },
    );
    return items;
  } catch (error) {
    console.error("[foresight] failed:", error);
    return null;
  }
}
