import "server-only";
import { ObjectId } from "mongodb";
import { healthSummaries, type HealthSummaryDoc } from "../db/collections";

/**
 * TheONE HEALTH values in TheONE LONGEVITY: the averages the member's iPhone computed from
 * Apple Health (sleep, steps, resting heart rate, heart rate variability,
 * VO2max, active energy, weight), so TheONE POWER AI can coach with real
 * values. Single measurements never leave the iPhone.
 */

export const HEALTH_METRICS = {
  steps: "steps",
  sleepHours: "h",
  restingHeartRate: "bpm",
  hrv: "ms",
  vo2max: "ml/kg/min",
  activeEnergy: "kcal",
  weight: "kg",
} as const;

export type HealthSummary = { metrics: HealthSummaryDoc["metrics"]; updatedAt: string } | null;

const value = (n: unknown) => (typeof n === "number" && Number.isFinite(n) && n >= 0 && n < 100_000 ? Math.round(n * 10) / 10 : null);

export async function getHealthSummary(accountId: string): Promise<HealthSummary> {
  const doc = await (await healthSummaries()).findOne({ accountId: new ObjectId(accountId) });
  return doc ? { metrics: doc.metrics, updatedAt: doc.updatedAt.toISOString() } : null;
}

/** Keeps only the known metrics with plausible numbers; false when nothing is left. */
export async function saveHealthSummary(accountId: string, raw: unknown): Promise<boolean> {
  if (!raw || typeof raw !== "object") return false;
  const metrics: HealthSummaryDoc["metrics"] = {};
  for (const [key, unit] of Object.entries(HEALTH_METRICS)) {
    const m = (raw as Record<string, unknown>)[key];
    if (!m || typeof m !== "object") continue;
    const entry = m as Record<string, unknown>;
    const row = { avg7: value(entry.avg7), avg30: value(entry.avg30), latest: value(entry.latest), unit };
    if (row.avg7 !== null || row.avg30 !== null || row.latest !== null) metrics[key] = row;
  }
  if (Object.keys(metrics).length === 0) return false;
  await (await healthSummaries()).updateOne(
    { accountId: new ObjectId(accountId) },
    { $set: { metrics, updatedAt: new Date() }, $setOnInsert: { _id: new ObjectId(), accountId: new ObjectId(accountId) } },
    { upsert: true },
  );
  return true;
}

export async function deleteHealthSummary(accountId: string): Promise<void> {
  await (await healthSummaries()).deleteOne({ accountId: new ObjectId(accountId) });
}
