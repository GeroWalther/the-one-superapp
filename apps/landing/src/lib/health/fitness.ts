import "server-only";
import Anthropic from "@anthropic-ai/sdk";
import { ObjectId } from "mongodb";
import type { PublicAccount } from "../auth/accounts";
import { getBirthYear } from "../age/service";
import { listBodyScans } from "../body/service";
import { fitnessPlans, labReports, matchProfiles, prevention, type FitnessPlanDoc } from "../db/collections";
import { getHealthSummary } from "./summary";

/**
 * TheONE FITNESS: a four week plan to lose weight, build muscle, or
 * both, made by TheONE POWER AI for the member's level, days, place and
 * time, and built on what TheONE knows (age, TheONE BODY SCAN, the TheONE
 * HEALTH overview). Coaching, not medical advice.
 */

const MODEL = process.env.FITNESS_MODEL ?? process.env.LONGEVITY_MODEL ?? "claude-opus-5-5";
const MAX_PLANS_PER_DAY = 5;

export const FITNESS_OPTIONS = {
  goal: ["lose", "muscle", "both"],
  level: ["beginner", "intermediate", "advanced"],
  place: ["gym", "home", "outdoor"],
} as const;

export type FitnessPlan = Omit<FitnessPlanDoc, "_id" | "accountId" | "createdAt" | "language"> & {
  id: string;
  createdAt: string;
};

let client: Anthropic | null | undefined;
function anthropic(): Anthropic | null {
  if (client !== undefined) return client;
  client = process.env.ANTHROPIC_API_KEY ? new Anthropic() : null;
  return client;
}

function languageName(raw: unknown, fallback: string): string {
  let tag = fallback;
  if (typeof raw === "string" && raw.length <= 35) {
    try {
      tag = Intl.getCanonicalLocales(raw.trim())[0] ?? fallback;
    } catch {
      // keep the fallback
    }
  }
  try {
    return new Intl.DisplayNames(["en"], { type: "language" }).of(tag.split("-")[0]) ?? "English";
  } catch {
    return "English";
  }
}

const noDashes = (s: string) => s.replace(/\s*[–—]\s*/g, ", ").trim();

const str = { type: "string" } as const;
const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["title", "summary", "weeks", "nutrition", "safety"],
  properties: {
    title: str,
    summary: str,
    weeks: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["week", "focus", "sessions"],
        properties: {
          week: { type: "integer" },
          focus: str,
          sessions: {
            type: "array",
            items: {
              type: "object",
              additionalProperties: false,
              required: ["day", "title", "exercises", "cardio"],
              properties: {
                day: str,
                title: str,
                exercises: {
                  type: "array",
                  items: {
                    type: "object",
                    additionalProperties: false,
                    required: ["name", "sets", "reps", "rest", "note"],
                    properties: { name: str, sets: str, reps: str, rest: str, note: str },
                  },
                },
                cardio: str,
              },
            },
          },
        },
      },
    },
    nutrition: { type: "array", items: str },
    safety: str,
  },
} as const;

function view(d: FitnessPlanDoc): FitnessPlan {
  return {
    id: d._id.toHexString(),
    createdAt: d.createdAt.toISOString(),
    input: d.input,
    title: d.title,
    summary: d.summary,
    weeks: d.weeks,
    nutrition: d.nutrition,
    safety: d.safety,
  };
}

export async function latestFitnessPlan(accountId: string): Promise<FitnessPlan | null> {
  const doc = await (await fitnessPlans()).find({ accountId: new ObjectId(accountId) }).sort({ createdAt: -1 }).limit(1).next();
  return doc ? view(doc) : null;
}

export type FitnessOutcome =
  | { ok: true; plan: FitnessPlan }
  | { ok: false; reason: "not_configured" | "invalid_input" | "too_many" | "error" };

export async function createFitnessPlan(input: {
  account: PublicAccount;
  goal: unknown;
  level: unknown;
  days: unknown;
  place: unknown;
  minutes: unknown;
  note: unknown;
  language: unknown;
}): Promise<FitnessOutcome> {
  const api = anthropic();
  if (!api) return { ok: false, reason: "not_configured" };

  const goal = FITNESS_OPTIONS.goal.find((g) => g === input.goal);
  const level = FITNESS_OPTIONS.level.find((l) => l === input.level);
  const place = FITNESS_OPTIONS.place.find((p) => p === input.place);
  const days = Number(input.days);
  const minutes = Number(input.minutes);
  if (!goal || !level || !place || !Number.isInteger(days) || days < 2 || days > 6) return { ok: false, reason: "invalid_input" };
  if (!Number.isInteger(minutes) || minutes < 20 || minutes > 120) return { ok: false, reason: "invalid_input" };
  const note = typeof input.note === "string" ? input.note.trim().slice(0, 400) : "";

  const accountId = new ObjectId(input.account.id);
  const plans = await fitnessPlans();
  const today = await plans.countDocuments({ accountId, createdAt: { $gte: new Date(Date.now() - 86_400_000) } });
  if (today >= MAX_PLANS_PER_DAY) return { ok: false, reason: "too_many" };

  // What TheONE already knows, so the member never has to repeat it.
  const [birthYear, prev, match, scans, health, lab] = await Promise.all([
    getBirthYear(input.account.id),
    (await prevention()).findOne({ accountId }, { projection: { sex: 1 } }),
    (await matchProfiles()).findOne({ accountId }, { projection: { gender: 1 } }),
    listBodyScans(input.account.id, 1),
    getHealthSummary(input.account.id),
    (await labReports()).findOne({ accountId }, { sort: { takenAt: -1 }, projection: { takenAt: 1, markers: 1 } }),
  ]);
  const about = {
    age: birthYear ? new Date().getUTCFullYear() - birthYear : null,
    sex: prev?.sex ?? match?.gender ?? null,
    weightKg: scans[0]?.weightKg ?? health?.metrics.weight?.latest ?? null,
    waistCm: scans[0]?.waistCm ?? null,
    stepsPerDay: health?.metrics.steps?.avg7 ?? null,
    sleepHours: health?.metrics.sleepHours?.avg7 ?? null,
    restingHeartRate: health?.metrics.restingHeartRate?.avg7 ?? null,
    // Blood values outside the lab's range from TheONE LAB RESULTS, so the
    // training and food fit them (e.g. more zone 2 and fewer sugars for a
    // high HbA1c).
    labValuesOutsideRange: (lab?.markers ?? [])
      .filter((m) => m.status === "low" || m.status === "high")
      .map((m) => ({ name: m.name, value: m.valueText, unit: m.unit, status: m.status })),
  };

  const spoken = languageName(input.language, input.account.locale);
  const informal =
    { German: ' informally as "du"', French: ' as "tu"', Italian: ' as "tu"', Spanish: ' as "tú"',
      Croatian: ' as "ti"', Russian: ' as "ты"', Turkish: ' as "sen"', Chinese: " as 你" }[spoken] ?? " warmly and directly";

  const system = `You are an experienced personal trainer for TheONE, a private membership app, writing a member's TheONE FITNESS. Write in ${spoken}, addressing the member${informal}.

Make a four week plan that truly fits them:
- goal "lose": lose fat while keeping muscle: full body strength training plus daily steps and zone 2 cardio, a moderate calorie deficit. "muscle": build muscle with progressive strength training (main lifts, 6 to 12 reps, 2 to 3 reps in reserve) and enough protein. "both": strength training first, plus zone 2 cardio and steps.
- Exactly the number of training days per week they chose, each session within their minutes, for their place: gym (machines, barbells, dumbbells), home (body weight, dumbbells or bands only), outdoor (body weight, running, park equipment). Match their level: beginners learn the movements with simple exercises and fewer sets.
- Progress over the four weeks (more reps, weight or sets; week 4 may be lighter for recovery). Each session: a short title, the exercises with sets, reps (or time), rest and one short technique note, and cardio (or "" if none). day: "Day 1", "Day 2", ... in ${spoken}.
- nutrition: four to six concrete points (protein around 1.6 to 2 g per kg body weight per day, vegetables, enough water, for losing weight a moderate deficit of about 300 to 500 kcal, sleep). No supplements beyond protein and creatine as optional, no crash diets, no fasting for days.
- safety: one short sentence: warm up, stop on pain, and see a doctor before starting if they have heart, joint or other health problems or have not trained for years. If their note mentions pain, an injury, pregnancy or an illness, adapt the plan carefully and say to clear it with their doctor first.
- If "What TheONE knows" lists labValuesOutsideRange (blood values outside the lab's range from TheONE LAB RESULTS), let them shape the plan gently: for example more zone 2 cardio, steps after meals and fewer sugars for high blood sugar or HbA1c; more fibre and less saturated fat for high LDL. Mention it in one sentence in the summary or nutrition, never diagnose, never name a disease, no medication or doses, and say to talk it through with their doctor.
- title: short and motivating. summary: two or three warm sentences on why this plan fits them.
- Never use dashes; use a comma or a colon. Write TheONE exactly like this.`;

  let response: Anthropic.Beta.BetaMessage;
  try {
    response = await api.beta.messages.create({
      model: MODEL,
      max_tokens: 20000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: {
        effort: "medium",
        format: { type: "json_schema", schema: SCHEMA as unknown as Record<string, unknown> },
      },
      system,
      messages: [
        {
          role: "user",
          content: `My choices: ${JSON.stringify({ goal, level, daysPerWeek: days, place, minutesPerSession: minutes })}${note ? `\nIn my own words: ${note}` : ""}\nWhat TheONE knows about me: ${JSON.stringify(about)}`,
        },
      ],
    });
  } catch (error) {
    console.error("[fitness] plan failed:", error);
    return { ok: false, reason: "error" };
  }
  if (response.stop_reason === "refusal") return { ok: false, reason: "error" };
  const raw = response.content.find((b): b is Anthropic.Beta.BetaTextBlock => b.type === "text")?.text;
  let out: Omit<FitnessPlanDoc, "_id" | "accountId" | "createdAt" | "language" | "input">;
  try {
    out = JSON.parse(raw ?? "");
  } catch {
    return { ok: false, reason: "error" };
  }

  const doc: FitnessPlanDoc = {
    _id: new ObjectId(),
    accountId,
    language: spoken,
    input: { goal, level, days, place, minutes, note },
    title: noDashes(out.title),
    summary: noDashes(out.summary),
    weeks: out.weeks.slice(0, 4).map((w, i) => ({
      week: i + 1,
      focus: noDashes(w.focus),
      sessions: w.sessions.slice(0, 7).map((s) => ({
        day: noDashes(s.day),
        title: noDashes(s.title),
        exercises: s.exercises.slice(0, 12).map((e) => ({
          name: noDashes(e.name),
          // Ranges like 8 to 12 keep a plain hyphen, never a dash.
          sets: e.sets.replace(/[–—]/g, "-").slice(0, 20),
          reps: e.reps.replace(/[–—]/g, "-").slice(0, 30),
          rest: e.rest.replace(/[–—]/g, "-").slice(0, 30),
          note: noDashes(e.note),
        })),
        cardio: noDashes(s.cardio),
      })),
    })),
    nutrition: out.nutrition.slice(0, 8).map(noDashes),
    safety: noDashes(out.safety),
    createdAt: new Date(),
  };
  await plans.insertOne(doc);
  return { ok: true, plan: view(doc) };
}
