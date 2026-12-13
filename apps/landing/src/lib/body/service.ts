import "server-only";
import Anthropic from "@anthropic-ai/sdk";
import { ObjectId } from "mongodb";
import type { PublicAccount } from "../auth/accounts";
import { accounts, bodyScans, partnerProfiles, type BodyScanDoc } from "../db/collections";
import { getMemberProfile } from "../profile/service";
import { offeringsForAdvice, type OfferingView } from "../selection/service";

/**
 * TheONE BODY SCAN: one body photo in, a wellbeing reading out, so a member
 * can see how their body changes with a detox cure or healthier eating.
 *
 * The photo is never stored. The app keeps it on the member's iPhone for the
 * before and after view; here it is read once and the request ends with it.
 * Only the scores, the advice and the weight and waist the member typed in
 * are kept.
 *
 * Deliberately no body fat figure, no ideal body and no verdict on weight:
 * estimates from a photo are unreliable and can hurt people with an eating
 * disorder. The reading looks at what a good coach would see.
 */

/** Vision quality matters, as for the skin. */
const BODY_MODEL = process.env.BODY_MODEL ?? process.env.SKIN_MODEL ?? "claude-opus-5-5";

/** A body scan is a weekly ritual, not a daily one; this is generous. */
const MAX_SCANS_PER_DAY = 5;
export const MAX_BODY_IMAGE_BYTES = 4 * 1024 * 1024;

export const BODY_KEYS = [
  "posture",
  "lightness",
  "contour",
  "tone",
  "skin",
  "vitality",
] as const;

let client: Anthropic | null | undefined;
function anthropic(): Anthropic | null {
  if (client !== undefined) return client;
  client = process.env.ANTHROPIC_API_KEY ? new Anthropic() : null;
  return client;
}

export function isBodyConfigured(): boolean {
  return Boolean(process.env.ANTHROPIC_API_KEY);
}

/** JPEG, PNG or WebP, decided by the leading bytes rather than the client's word. */
function imageType(bytes: Uint8Array): "image/jpeg" | "image/png" | "image/webp" | null {
  const starts = (...sig: number[]) => sig.every((b, i) => bytes[i] === b);
  if (starts(0xff, 0xd8, 0xff)) return "image/jpeg";
  if (starts(0x89, 0x50, 0x4e, 0x47)) return "image/png";
  if (starts(0x52, 0x49, 0x46, 0x46) && bytes[8] === 0x57 && bytes[9] === 0x45) return "image/webp";
  return null;
}

function languageTag(raw: unknown): string | null {
  if (typeof raw !== "string" || raw.length > 35) return null;
  try {
    return Intl.getCanonicalLocales(raw.trim())[0] ?? null;
  } catch {
    return null;
  }
}

function languageName(tag: string | null, fallback: string): string {
  const base = (tag ?? fallback).split("-")[0];
  try {
    return new Intl.DisplayNames(["en"], { type: "language" }).of(base) ?? "English";
  } catch {
    return "English";
  }
}

/** A number the member typed, within sensible human limits, or null. */
function measure(raw: unknown, min: number, max: number): number | null {
  if (raw === null || raw === undefined || raw === "") return null;
  const n = Number(String(raw).replace(",", "."));
  if (!Number.isFinite(n) || n < min || n > max) return null;
  return Math.round(n * 10) / 10;
}

/* ========================================================================== *
 * What the app receives
 * ========================================================================== */

export type BodyPartner = {
  id: string;
  name: string;
  category: string;
  city: string;
  reason: string;
};

export type BodyScan = {
  id: string;
  createdAt: string;
  overall: number;
  scores: { key: string; score: number; note: string }[];
  summary: string;
  change: string;
  focus: string[];
  plan: string[];
  weightKg: number | null;
  waistCm: number | null;
  partners: BodyPartner[];
  products: (OfferingView & { reason: string })[];
  seeDoctor: boolean;
  doctorNote: string;
};

async function view(docs: BodyScanDoc[]): Promise<BodyScan[]> {
  const ids = [...new Set(docs.flatMap((d) => d.partners.map((p) => p.partnerProfileId.toHexString())))];
  const partners = ids.length
    ? await (await partnerProfiles())
        .find(
          { _id: { $in: ids.map((id) => new ObjectId(id)) }, published: true },
          { projection: { name: 1, category: 1, city: 1 } },
        )
        .toArray()
    : [];
  const byId = new Map(partners.map((p) => [p._id.toHexString(), p]));

  const offeringIds = new Set(docs.flatMap((d) => (d.offerings ?? []).map((o) => o.offeringId.toHexString())));
  const offeringViews = offeringIds.size && docs[0]
    ? await offeringsForAdvice({ accountId: docs[0].accountId.toHexString(), limit: 500 })
    : [];
  const offeringById = new Map(offeringViews.map((o) => [o.id, o]));

  return docs.map((d) => ({
    id: d._id.toHexString(),
    createdAt: d.createdAt.toISOString(),
    overall: d.overall,
    scores: d.scores,
    summary: d.summary,
    change: d.change,
    focus: d.focus,
    plan: d.plan,
    weightKg: d.weightKg,
    waistCm: d.waistCm,
    partners: d.partners.flatMap((p) => {
      const partner = byId.get(p.partnerProfileId.toHexString());
      return partner
        ? [{
            id: partner._id.toHexString(),
            name: partner.name,
            category: partner.category,
            city: partner.city,
            reason: p.reason,
          }]
        : [];
    }),
    products: (d.offerings ?? []).flatMap((pick) => {
      const offering = offeringById.get(pick.offeringId.toHexString());
      return offering ? [{ ...offering, reason: pick.reason }] : [];
    }),
    seeDoctor: d.seeDoctor,
    doctorNote: d.doctorNote,
  }));
}

export async function listBodyScans(accountId: string, limit = 60): Promise<BodyScan[]> {
  const docs = await (await bodyScans())
    .find({ accountId: new ObjectId(accountId) })
    .sort({ createdAt: -1 })
    .limit(limit)
    .toArray();
  return view(docs);
}

export async function deleteBodyScan(accountId: string, scanId: string): Promise<boolean> {
  if (!ObjectId.isValid(scanId)) return false;
  const result = await (await bodyScans()).deleteOne({
    _id: new ObjectId(scanId),
    accountId: new ObjectId(accountId),
  });
  return result.deletedCount === 1;
}

/* ========================================================================== *
 * The analysis
 * ========================================================================== */

const OUTPUT_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: [
    "usable", "problem", "overall", "summary", "change", "scores", "focus",
    "plan", "partners", "products", "seeDoctor", "doctorNote",
  ],
  properties: {
    usable: { type: "boolean" },
    problem: { type: "string" },
    overall: { type: "integer" },
    summary: { type: "string" },
    change: { type: "string" },
    scores: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["key", "score", "note"],
        properties: {
          key: { type: "string", enum: [...BODY_KEYS] },
          score: { type: "integer" },
          note: { type: "string" },
        },
      },
    },
    focus: { type: "array", items: { type: "string" } },
    plan: { type: "array", items: { type: "string" } },
    partners: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["id", "reason"],
        properties: { id: { type: "string" }, reason: { type: "string" } },
      },
    },
    products: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["id", "reason"],
        properties: { id: { type: "string" }, reason: { type: "string" } },
      },
    },
    seeDoctor: { type: "boolean" },
    doctorNote: { type: "string" },
  },
} as const;

type ModelOutput = {
  usable: boolean;
  problem: string;
  overall: number;
  summary: string;
  change: string;
  scores: { key: string; score: number; note: string }[];
  focus: string[];
  plan: string[];
  partners: { id: string; reason: string }[];
  products: { id: string; reason: string }[];
  seeDoctor: boolean;
  doctorNote: string;
};

const clamp = (n: number) => Math.max(0, Math.min(100, Math.round(Number(n) || 0)));
const noDashes = (s: string) => s.replace(/\s*[–—]\s*/g, ", ");

export type BodyScanOutcome =
  | { ok: true; scan: BodyScan }
  | { ok: false; reason: "not_configured" | "too_many" | "unsupported_type" | "too_large" | "unusable" | "error"; message?: string };

export async function analyseBody(input: {
  account: PublicAccount;
  bytes: Uint8Array;
  /** An optional second photo from the side: belly and posture show best there. */
  sideBytes?: Uint8Array | null;
  language: unknown;
  weightKg?: unknown;
  waistCm?: unknown;
  note?: unknown;
}): Promise<BodyScanOutcome> {
  const anthropicClient = anthropic();
  if (!anthropicClient) return { ok: false, reason: "not_configured" };

  if (input.bytes.byteLength === 0 || input.bytes.byteLength > MAX_BODY_IMAGE_BYTES) {
    return { ok: false, reason: "too_large" };
  }
  const mediaType = imageType(input.bytes);
  if (!mediaType) return { ok: false, reason: "unsupported_type" };
  const side = input.sideBytes && input.sideBytes.byteLength > 0 ? input.sideBytes : null;
  if (side && side.byteLength > MAX_BODY_IMAGE_BYTES) return { ok: false, reason: "too_large" };
  const sideType = side ? imageType(side) : null;
  if (side && !sideType) return { ok: false, reason: "unsupported_type" };

  const accountId = new ObjectId(input.account.id);
  const scans = await bodyScans();
  const today = await scans.countDocuments({
    accountId,
    createdAt: { $gte: new Date(Date.now() - 24 * 60 * 60 * 1000) },
  });
  if (today >= MAX_SCANS_PER_DAY) return { ok: false, reason: "too_many" };

  const weightKg = measure(input.weightKg, 25, 350);
  const waistCm = measure(input.waistCm, 40, 250);
  const note = typeof input.note === "string" ? input.note.trim().slice(0, 400) : "";

  const tag = languageTag(input.language);
  const spoken = languageName(tag, input.account.locale);
  const informal =
    { German: ' informally as "du"', French: ' as "tu"', Italian: ' as "tu"', Spanish: ' as "tú"',
      Croatian: ' as "ti"', Russian: ' as "ты"', Turkish: ' as "sen"', Chinese: " as 你" }[spoken] ?? " warmly and directly";

  // What the body looked like last time and the time before, so the reading
  // can say what changed. Scores and figures only: TheONE has no old photos.
  const earlier = await scans
    .find({ accountId }, { projection: { overall: 1, scores: 1, weightKg: 1, waistCm: 1, createdAt: 1 } })
    .sort({ createdAt: -1 })
    .limit(2)
    .toArray();
  const first = await scans.findOne({ accountId }, { sort: { createdAt: 1 }, projection: { overall: 1, scores: 1, weightKg: 1, waistCm: 1, createdAt: 1 } });
  const history = [...earlier, ...(first && !earlier.some((e) => e._id.equals(first._id)) ? [first] : [])].map((e) => ({
    date: e.createdAt.toISOString().slice(0, 10),
    overall: e.overall,
    scores: Object.fromEntries(e.scores.map((s) => [s.key, s.score])),
    weightKg: e.weightKg,
    waistCm: e.waistCm,
  }));

  // Partners who can help with a body reset: detox and wellness resorts,
  // longevity clinics, nutrition and movement. Seeded test partners are only
  // offered to test accounts.
  const raw = (await (await accounts()).findOne(
    { _id: accountId },
    { projection: { isTestAccount: 1 } },
  )) as { isTestAccount?: boolean } | null;
  const candidates = await (await partnerProfiles())
    .find(
      {
        published: true,
        ...(raw?.isTestAccount ? {} : { isTestAccount: { $ne: true } }),
        $or: [
          { focusArea: { $in: ["health", "wellness", "longevity", "beauty"] } },
          { category: { $in: ["clinic", "practice", "wellness", "hotel", "beauty"] } },
        ],
      },
      { projection: { name: 1, category: 1, focusArea: 1, city: 1, country: 1, description: 1 } },
    )
    .limit(60)
    .toArray();
  // Products and resorts travel; a practice does not. Practices are only
  // offered from the member's own city when TheONE knows it.
  const city = (await getMemberProfile(input.account.id))?.city?.trim().toLowerCase() ?? "";
  const nearby = candidates.filter(
    (p) => p.category !== "practice" || !city || p.city.trim().toLowerCase() === city,
  );
  const advice = await offeringsForAdvice({
    accountId: input.account.id,
    kinds: ["product", "treatment", "program"],
    // Every MARKETPLACE product in reach (owner, 2026-12-13).
    limit: 500,
  });
  const nearbyIds = new Set(nearby.map((p) => p._id.toHexString()));
  const catalogue = advice
    .filter((o) => nearbyIds.has(o.partner.id))
    .map((o) => ({
      id: o.id,
      partnerId: o.partner.id,
      kind: o.kind,
      title: o.title,
      helpsWith: o.concerns,
      price: o.priceCents === null ? "on request" : `${o.priceNote ? o.priceNote + " " : ""}${(o.priceCents / 100).toFixed(0)} ${o.currency}`,
      about: o.description.slice(0, 200),
    }));
  const directory = nearby.map((p) => ({
    id: p._id.toHexString(),
    name: p.name,
    category: p.category,
    focus: p.focusArea,
    city: `${p.city}, ${p.country}`,
    about: p.description.slice(0, 300),
  }));

  const system = `You are the body coach inside TheONE, a private membership app; you speak for its TheONE POWER AI. You look at one full body photo and give a warm, precise wellbeing reading, so the member sees how their body changes with a detox cure, healthier eating, more movement and better sleep.

Rules:
- Wellbeing and appearance only, the way an experienced coach and a good doctor's eye would see it. Never diagnose, never name a disease. Never put a number on body fat, BMI, weight or age from the photo (a photo cannot measure them, and a wrong number would cost the member's trust), never compare with an ideal body, never call a body too fat or too thin, never judge the weight the member entered. You may and should say in words what you see change: a visibly slimmer waist, less belly, a firmer contour, a lighter, less puffy look. When the waist went down since an earlier scan, say plainly that this much has gone around the middle, fat and water together. Speak about how the body looks and carries itself, not about worth.
- There may be a second photo of the same person from the side. Use it above all for posture (how the head, shoulders and pelvis line up) and lightness (the profile of the belly), and say so in those notes. Judge usability on the front photo; if only the side photo is unusable, ignore it.
- If the photo does not show one adult body standing upright clearly enough (no person, several people, only a face, very dark, blurred, heavily filtered, cut off at the head or knees), set usable to false and explain in problem in one friendly sentence how to retake it: standing, whole body from head to knees or feet, in fitted sports clothing or swimwear, good light, phone at chest height. If the person is nude, or may be under 18, also set usable to false and say kindly that the scan needs fitted sports clothing or swimwear, and do nothing else.
- Scores are 0 to 100 where higher is always better: posture (upright, balanced, shoulders open), lightness (no visible bloating or water retention, the belly and face look light), contour (clear, defined lines at the waist, arms and legs), tone (firm, toned muscles), skin (even, healthy skin on the body), vitality (energy, freshness and radiance). Give all six, each with one short, kind, specific note. overall is your overall impression, 0 to 100.
- summary: two or three warm sentences addressed to the member${informal}, the way someone who truly likes them would say it: what looks beautiful about them today (their radiance, posture, figure, eyes, the way they stand), said directly, for example that they look great. When there is progress since an earlier scan, say it with joy and in plain words, for example that their figure keeps getting better and they look wonderful. Every compliment must be true to the photo and the numbers; never flatter what is not there. If seeDoctor applies, do not praise weight loss or thinness; be gentle instead. When the member has gained (weight or waist up since the last scan, or lightness and contour clearly lower), do not praise the figure or call it progress: name one real strength they still have, then motivate them warmly and personally to look after their body again, like a coach who believes in them (for example that they can turn this around in a few weeks and you will do it together). Never shame, never call them fat. Gaining with clearly better muscle tone and contour is progress from training: say so.
- change: when earlier scans are listed below, two or three sentences on what has changed since the last scan and, when there are two or more earlier scans, since the first one (with only one earlier scan, just compare with it and do not mention first or last): which scores rose or fell, and the weight and waist when both scans have them (say the difference in kilograms or centimetres). Start with the progress the member can be proud of and celebrate it warmly. If they gained, say plainly and kindly how much (kilograms and centimetres) and what it shows in the photo, name the most likely reason in their life (more sugar or alcohol, less movement, stress or little sleep, holidays), and say that this is easy to turn around with the plan below. If there is no earlier scan, leave change empty.
- focus: the two most worthwhile things to work on now. After a gain, these are the two changes that will bring the waist down again, specific to what you see and to their scans.
- plan: four or five concrete steps for the next two weeks across nutrition, drinking, movement, sleep and recovery, one specific thing per step (e.g. "Zwei Liter Wasser am Tag, das erste Glas gleich nach dem Aufstehen"), realistic and kind. After a gain, make the plan clearly about turning it around: what to change in eating (fewer sweets and alcohol, protein and vegetables at every meal, no eating late), daily movement and sleep, each step personal to this member. Never a crash diet, never fasting for days, never fewer meals than three; a detox means good food, water, movement, sleep and less alcohol and sugar.
- products: two or three exact products or programmes from the TheONE MARKETPLACE catalogue below that help this body most right now (for example a detox or drainage programme, a supplement, a body care product, a body treatment), by exact id, each with one sentence that names the score it improves and what the member will see and feel with it. Whenever the catalogue has something that genuinely fits, recommend it; after a gain, recommend clearly the one product or programme that helps most to turn it around (for example a detox or drainage programme, or a cure at a partner resort); weave the products you pick into the plan steps by name, so the member knows when and how to use them. Never invent an id; if nothing fits, return an empty list. Never name or recommend a product or brand that is not in this catalogue: nothing from the internet, a drugstore, a pharmacy or another shop. TheONE recommends only the brands TheONE has chosen for TheONE MARKETPLACE.
- partners: up to three entries from the directory below, by exact id, that fit this member's next step: a detox or wellness resort for a cure, a longevity clinic for a check up, a practice nearby for treatments. Each with a one-sentence reason naming the concrete programme or treatment. If none fits, return an empty list. Never invent a partner or an id.
- seeDoctor: set to true and say so gently in doctorNote, without naming any condition, when something looks like it belongs with a doctor (strong swelling of one leg or arm, a wound, a very unusual skin change, a body that looks dangerously thin), or when the member's note hints at an eating disorder, pain, or losing weight without trying, or when they gained a lot very fast (more than about 3 kg in a week, or swelling of legs or face), which belongs with a doctor first. Otherwise false and empty.
- Be clear and decisive, like a coach who knows exactly what this body needs. No "or", no "maybe", no lists of alternatives.
- Write every text in ${spoken}, addressing the member${informal}. Never use dashes; use a comma or a colon. Write TheONE, TheONE POWER AI, TheONE MARKETPLACE and TheONE BODY SCAN exactly like this, always with TheONE in front; this reading is the member's TheONE BODY SCAN. Never call TheONE "new".`;

  const facts = [
    weightKg !== null ? `My weight today: ${weightKg} kg.` : "",
    waistCm !== null ? `My waist today: ${waistCm} cm.` : "",
    note ? `What I want you to know: ${note}` : "",
    history.length
      ? `My earlier TheONE BODY SCANS, newest first, the last one is my first scan (JSON):\n${JSON.stringify(history)}`
      : "This is my first TheONE BODY SCAN.",
  ].filter(Boolean).join("\n");

  let response: Anthropic.Beta.BetaMessage;
  try {
    response = await anthropicClient.beta.messages.create({
      model: BODY_MODEL,
      max_tokens: 16000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: {
        effort: "medium",
        format: { type: "json_schema", schema: OUTPUT_SCHEMA as unknown as Record<string, unknown> },
      },
      system,
      messages: [
        {
          role: "user",
          content: [
            {
              type: "image",
              source: { type: "base64", media_type: mediaType, data: Buffer.from(input.bytes).toString("base64") },
            },
            ...(side && sideType
              ? [{
                  type: "image" as const,
                  source: { type: "base64" as const, media_type: sideType, data: Buffer.from(side).toString("base64") },
                }]
              : []),
            {
              type: "text",
              text: `${side ? "The first photo is me from the front, the second from the side. " : ""}This is me today. Please do my TheONE BODY SCAN.\n\n${facts}\n\nTheONE business partners you may recommend (JSON):\n${JSON.stringify(directory)}\n\nTheONE MARKETPLACE catalogue of their products and programmes (JSON):\n${JSON.stringify(catalogue)}`,
            },
          ],
        },
      ],
    });
  } catch (error) {
    console.error("[body] analysis failed:", error);
    return { ok: false, reason: "error" };
  }

  if (response.stop_reason === "refusal") {
    return { ok: false, reason: "unusable" };
  }

  const text = response.content.find((b): b is Anthropic.Beta.BetaTextBlock => b.type === "text")?.text;
  let out: ModelOutput;
  try {
    out = JSON.parse(text ?? "") as ModelOutput;
  } catch {
    console.error("[body] unparsable output");
    return { ok: false, reason: "error" };
  }

  if (!out.usable) {
    return { ok: false, reason: "unusable", message: noDashes(out.problem || "") };
  }

  const allowed = new Set(directory.map((d) => d.id));
  const byKey = new Map(out.scores.map((s) => [s.key, s]));
  const doc: BodyScanDoc = {
    _id: new ObjectId(),
    accountId,
    language: tag ?? input.account.locale,
    overall: clamp(out.overall),
    scores: BODY_KEYS.filter((k) => byKey.has(k)).map((k) => ({
      key: k,
      score: clamp(byKey.get(k)!.score),
      note: noDashes(byKey.get(k)!.note),
    })),
    summary: noDashes(out.summary),
    change: history.length ? noDashes(out.change || "") : "",
    focus: out.focus.slice(0, 3).map(noDashes),
    plan: out.plan.slice(0, 6).map(noDashes),
    weightKg,
    waistCm,
    offerings: (out.products ?? [])
      .filter((p) => catalogue.some((c) => c.id === p.id))
      .slice(0, 3)
      .map((p) => ({ offeringId: new ObjectId(p.id), reason: noDashes(p.reason) })),
    partners: out.partners
      .filter((p) => allowed.has(p.id))
      .slice(0, 3)
      .map((p) => ({ partnerProfileId: new ObjectId(p.id), reason: noDashes(p.reason) })),
    seeDoctor: Boolean(out.seeDoctor),
    doctorNote: noDashes(out.doctorNote || ""),
    createdAt: new Date(),
  };

  await scans.insertOne(doc);
  const [scan] = await view([doc]);
  return { ok: true, scan };
}
