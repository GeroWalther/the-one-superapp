import "server-only";
import Anthropic from "@anthropic-ai/sdk";
import { ObjectId } from "mongodb";
import type { PublicAccount } from "../auth/accounts";
import { labReports, type LabMarker, type LabReportDoc } from "../db/collections";

/**
 * TheONE LAB RESULTS: the member photographs or picks their lab report in
 * TheONE LONGEVITY, the iPhone reads its text, and TheONE POWER AI explains
 * every value in plain words, with the trend over the years.
 *
 * Only the values and the reading are stored, never the report's text, the
 * names, addresses or the lab. Orientation only: it never diagnoses, and
 * anything that belongs with a doctor is sent there clearly.
 */

const MODEL = process.env.LAB_MODEL ?? process.env.LONGEVITY_MODEL ?? "claude-opus-5-5";
const MAX_REPORTS_PER_DAY = 10;
export const LAB_TEXT_LIMIT = 60_000;

/** Values worth following over the years; everything else is kept as "other". */
export const MARKER_KEYS = [
  "vitaminD", "hba1c", "glucose", "insulin", "homaIr",
  "totalCholesterol", "ldl", "hdl", "triglycerides", "apoB", "lpa",
  "crp", "homocysteine", "ferritin", "iron", "transferrinSaturation",
  "hemoglobin", "hematocrit", "leukocytes", "platelets", "erythrocytes",
  "b12", "holoTC", "folate", "magnesium", "zinc", "selenium", "omega3Index",
  "tsh", "ft3", "ft4", "testosterone", "estradiol", "progesterone", "dheas", "cortisol", "igf1", "shbg",
  "creatinine", "egfr", "cystatinC", "uricAcid", "alt", "ast", "ggt", "alkalinePhosphatase", "bilirubin",
  "sodium", "potassium", "calcium", "albumin", "psa",
] as const;

export type LabReport = {
  id: string;
  createdAt: string;
  takenAt: string | null;
  markers: LabMarker[];
  summary: string;
  focus: string[];
  seeDoctor: boolean;
  urgent: boolean;
  doctorNote: string;
};

export type LabTrend = {
  key: string;
  name: string;
  unit: string;
  points: { at: string; value: number; status: LabMarker["status"] }[];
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
const day = (s: string | null) => (s && /^\d{4}-\d{2}-\d{2}$/.test(s) ? s : null);
const num = (n: unknown) => (typeof n === "number" && Number.isFinite(n) ? n : null);

const nullable = (type: string) => ({ anyOf: [{ type }, { type: "null" }] });

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["isLabReport", "takenAt", "markers", "summary", "focus", "seeDoctor", "urgent", "doctorNote"],
  properties: {
    isLabReport: { type: "boolean" },
    takenAt: nullable("string"),
    markers: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["key", "name", "value", "valueText", "unit", "refLow", "refHigh", "refText", "status", "note"],
        properties: {
          key: { type: "string", enum: [...MARKER_KEYS, "other"] },
          name: { type: "string" },
          value: nullable("number"),
          valueText: { type: "string" },
          unit: { type: "string" },
          refLow: nullable("number"),
          refHigh: nullable("number"),
          refText: { type: "string" },
          status: { type: "string", enum: ["low", "normal", "high", "unknown"] },
          note: { type: "string" },
        },
      },
    },
    summary: { type: "string" },
    focus: { type: "array", items: { type: "string" } },
    seeDoctor: { type: "boolean" },
    urgent: { type: "boolean" },
    doctorNote: { type: "string" },
  },
} as const;

type Output = {
  isLabReport: boolean;
  takenAt: string | null;
  markers: LabMarker[];
  summary: string;
  focus: string[];
  seeDoctor: boolean;
  urgent: boolean;
  doctorNote: string;
};

function view(d: LabReportDoc): LabReport {
  return {
    id: d._id.toHexString(),
    createdAt: d.createdAt.toISOString(),
    takenAt: d.takenAt,
    markers: d.markers,
    summary: d.summary,
    focus: d.focus,
    seeDoctor: d.seeDoctor,
    urgent: d.urgent,
    doctorNote: d.doctorNote,
  };
}

const when = (d: LabReportDoc) => d.takenAt ?? d.createdAt.toISOString().slice(0, 10);

/** The member's lab reports, newest blood draw first, and each known value over time. */
export async function listLabReports(accountId: string): Promise<{ reports: LabReport[]; trends: LabTrend[] }> {
  const docs = await (await labReports())
    .find({ accountId: new ObjectId(accountId) })
    .sort({ createdAt: -1 })
    .limit(40)
    .toArray();
  docs.sort((a, b) => when(b).localeCompare(when(a)));

  // A trend follows one value in one unit: a lab that reports in another
  // unit starts no false jump.
  const trends = new Map<string, LabTrend>();
  for (const doc of [...docs].reverse()) {
    for (const m of doc.markers) {
      if (m.key === "other" || m.value === null) continue;
      const trend = trends.get(m.key);
      if (!trend) {
        trends.set(m.key, { key: m.key, name: m.name, unit: m.unit, points: [{ at: when(doc), value: m.value, status: m.status }] });
      } else if (trend.unit.toLowerCase() === m.unit.toLowerCase()) {
        trend.points.push({ at: when(doc), value: m.value, status: m.status });
        trend.name = m.name;
      }
    }
  }
  return { reports: docs.map(view), trends: [...trends.values()] };
}

export async function deleteLabReport(accountId: string, id: string): Promise<boolean> {
  if (!ObjectId.isValid(id)) return false;
  const result = await (await labReports()).deleteOne({ _id: new ObjectId(id), accountId: new ObjectId(accountId) });
  return result.deletedCount === 1;
}

export type LabOutcome =
  | { ok: true; report: LabReport }
  | { ok: false; reason: "not_configured" | "invalid_text" | "not_lab_report" | "too_many" | "error" };

export async function readLabReport(input: {
  account: PublicAccount;
  text: unknown;
  language: unknown;
}): Promise<LabOutcome> {
  const api = anthropic();
  if (!api) return { ok: false, reason: "not_configured" };
  if (typeof input.text !== "string") return { ok: false, reason: "invalid_text" };
  const text = input.text.trim().slice(0, LAB_TEXT_LIMIT);
  if (text.length < 20) return { ok: false, reason: "invalid_text" };

  const accountId = new ObjectId(input.account.id);
  const reports = await labReports();
  const today = await reports.countDocuments({
    accountId,
    createdAt: { $gte: new Date(Date.now() - 24 * 60 * 60 * 1000) },
  });
  if (today >= MAX_REPORTS_PER_DAY) return { ok: false, reason: "too_many" };

  const spoken = languageName(input.language, input.account.locale);
  const informal =
    { German: ' informally as "du"', French: ' as "tu"', Italian: ' as "tu"', Spanish: ' as "tú"',
      Croatian: ' as "ti"', Russian: ' as "ты"', Turkish: ' as "sen"', Chinese: " as 你" }[spoken] ?? " warmly and directly";

  const system = `You read a member's medical lab report for TheONE LONGEVITY, inside TheONE, a private membership app. The text comes from their iPhone's text recognition, so columns may be shuffled: read carefully which value, unit and reference range belong together.

Accuracy comes first:
- isLabReport: false if this is not a lab report with measured values (then leave markers empty).
- Take every measured value exactly as printed: value as a number (decimal comma becomes a point; "<0.5" gives value null and valueText "<0.5"), valueText as printed, the unit as printed, the lab's own reference range as refLow/refHigh and refText as printed. Never invent, round, convert or guess a value, unit or range. If you cannot tell which number belongs to a value, leave that value out.
- status compares the value with the lab's printed range only (low, normal, high); unknown when there is no range. Respect the lab's own flags (H, L, +, *).
- key: the matching known key (vitaminD for 25-OH vitamin D, hba1c, crp also for hs-CRP, egfr, alt for GPT, ast for GOT, ggt for gamma-GT, ...), otherwise "other". Use each known key only once.
- takenAt: the day the sample was taken (Entnahme, Eingang, collection date) as YYYY-MM-DD, or null.
- Never copy names, birth dates, addresses, patient or order numbers, doctors or the lab's name into any field.

How you explain, in ${spoken}, addressing the member${informal}:
- name: the value's usual name in ${spoken}. note: one or two plain sentences: what it shows, what this result means against the range, and, where it fits longevity, the range longevity medicine aims for and the everyday levers (food, movement, sleep, sun, alcohol). No supplement doses, never medication advice.
- summary: three or four warm, clear sentences: strengths first, then what stands out. focus: the two or three things that matter most, each concrete.
- Never diagnose and never name a disease the member may have. If values lie outside the range in a way a doctor should look at, set seeDoctor and say in doctorNote, calmly, which values to discuss with their doctor. If a value is far outside the range in a way that can be dangerous now (for example potassium, sodium, glucose, haemoglobin or platelets far off), set urgent and say clearly in doctorNote to contact their doctor today.
- Never use dashes; use a comma or a colon. Write TheONE, TheONE LONGEVITY and TheONE POWER AI exactly like this.`;

  let response: Anthropic.Beta.BetaMessage;
  try {
    response = await api.beta.messages.create({
      model: MODEL,
      max_tokens: 16000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: {
        effort: "medium",
        format: { type: "json_schema", schema: SCHEMA as unknown as Record<string, unknown> },
      },
      system,
      messages: [{ role: "user", content: `My lab report (text read by my iPhone):\n\n${text}` }],
    });
  } catch (error) {
    console.error("[labs] reading failed:", error);
    return { ok: false, reason: "error" };
  }
  if (response.stop_reason === "refusal") return { ok: false, reason: "error" };

  const raw = response.content.find((b): b is Anthropic.Beta.BetaTextBlock => b.type === "text")?.text;
  let out: Output;
  try {
    out = JSON.parse(raw ?? "") as Output;
  } catch {
    return { ok: false, reason: "error" };
  }
  if (!out.isLabReport || out.markers.length === 0) return { ok: false, reason: "not_lab_report" };

  const seen = new Set<string>();
  const markers = out.markers.slice(0, 120).map((m) => {
    const key = m.key !== "other" && !seen.has(m.key) ? m.key : "other";
    seen.add(key);
    return {
      key,
      name: noDashes(m.name).slice(0, 80),
      value: num(m.value),
      valueText: m.valueText.slice(0, 30),
      unit: m.unit.slice(0, 20),
      refLow: num(m.refLow),
      refHigh: num(m.refHigh),
      refText: m.refText.slice(0, 40),
      status: m.status,
      note: noDashes(m.note).slice(0, 600),
    };
  });

  const doc: LabReportDoc = {
    _id: new ObjectId(),
    accountId,
    language: spoken,
    takenAt: day(out.takenAt),
    markers,
    summary: noDashes(out.summary),
    focus: out.focus.slice(0, 3).map(noDashes),
    seeDoctor: Boolean(out.seeDoctor || out.urgent),
    urgent: Boolean(out.urgent),
    doctorNote: noDashes(out.doctorNote || ""),
    createdAt: new Date(),
  };
  await reports.insertOne(doc);
  return { ok: true, report: view(doc) };
}
