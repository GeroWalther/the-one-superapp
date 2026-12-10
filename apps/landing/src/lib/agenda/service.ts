import "server-only";
import { ObjectId } from "mongodb";
import * as z from "zod";
import { agenda, type AgendaItemDoc, type AgendaKind } from "../db/collections";

/**
 * TheONE OFFICE: the member's appointments and tasks.
 *
 * The app keeps the iPhone's own calendar and the reminders in step with what
 * is stored here; TheONE POWER AI adds to it while it arranges things, so an
 * appointment it made is never only a sentence in a chat.
 */

export const DEFAULT_TIME_ZONE = "Europe/Berlin";

export function validTimeZone(value: unknown): string {
  if (typeof value !== "string" || !value) return DEFAULT_TIME_ZONE;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: value });
    return value;
  } catch {
    return DEFAULT_TIME_ZONE;
  }
}

/** Minutes `timeZone` is ahead of UTC at `instant`. */
function offsetMinutes(instant: Date, timeZone: string): number {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).formatToParts(instant);
  const get = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
  const asUtc = Date.UTC(get("year"), get("month") - 1, get("day"), get("hour"), get("minute"), get("second"));
  return Math.round((asUtc - instant.getTime()) / 60000);
}

/**
 * "2026-12-11" and "10:00" as the member means them in `timeZone`, as an
 * instant. Two passes, because the offset itself depends on the date (summer
 * time).
 */
export function zonedToUtc(date: string, time: string | null, timeZone: string): Date | null {
  const d = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date);
  if (!d) return null;
  const t = time ? /^(\d{1,2}):(\d{2})$/.exec(time) : null;
  if (time && !t) return null;
  const guess = Date.UTC(Number(d[1]), Number(d[2]) - 1, Number(d[3]), t ? Number(t[1]) : 0, t ? Number(t[2]) : 0);
  if (Number.isNaN(guess)) return null;
  const first = offsetMinutes(new Date(guess), timeZone);
  let result = guess - first * 60000;
  const second = offsetMinutes(new Date(result), timeZone);
  if (second !== first) result = guess - second * 60000;
  return new Date(result);
}

/** "Thursday 11 December 2026, 10:00" in the member's zone, for the assistant. */
export function describeLocal(instant: Date, timeZone: string, allDay: boolean): string {
  return instant.toLocaleString("en-GB", {
    timeZone,
    weekday: "long",
    day: "numeric",
    month: "long",
    year: "numeric",
    ...(allDay ? {} : { hour: "2-digit", minute: "2-digit" }),
  });
}

export type AgendaView = {
  id: string;
  kind: AgendaKind;
  title: string;
  notes: string | null;
  location: string | null;
  startsAt: string | null;
  endsAt: string | null;
  allDay: boolean;
  timeZone: string;
  remindMinutesBefore: number | null;
  done: boolean;
  source: "member" | "assistant";
};

export function agendaView(doc: AgendaItemDoc): AgendaView {
  return {
    id: doc._id.toHexString(),
    kind: doc.kind,
    title: doc.title,
    notes: doc.notes,
    location: doc.location,
    startsAt: doc.startsAt?.toISOString() ?? null,
    endsAt: doc.endsAt?.toISOString() ?? null,
    allDay: doc.allDay,
    timeZone: doc.timeZone,
    remindMinutesBefore: doc.remindMinutesBefore,
    done: doc.done,
    source: doc.source,
  };
}

const text = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .nullish()
    .transform((value) => (value ? value : null));

/** What the app sends to create an item. Times are ISO instants. */
export const AgendaInputSchema = z
  .object({
    kind: z.enum(["event", "task"]),
    title: z.string().trim().min(1).max(200),
    notes: text(2000),
    location: text(200),
    startsAt: z.iso.datetime({ offset: true }).nullish(),
    endsAt: z.iso.datetime({ offset: true }).nullish(),
    allDay: z.boolean().default(false),
    timeZone: z.string().max(64).optional(),
    remindMinutesBefore: z.number().int().min(0).max(60 * 24 * 14).nullish(),
  })
  .refine((v) => v.kind === "task" || Boolean(v.startsAt), { message: "event_needs_start", path: ["startsAt"] });

export type AgendaInput = z.infer<typeof AgendaInputSchema>;

/** What the app may change. Every field optional; null clears it. */
export const AgendaPatchSchema = z.object({
  title: z.string().trim().min(1).max(200).optional(),
  notes: text(2000).optional(),
  location: text(200).optional(),
  startsAt: z.iso.datetime({ offset: true }).nullable().optional(),
  endsAt: z.iso.datetime({ offset: true }).nullable().optional(),
  allDay: z.boolean().optional(),
  timeZone: z.string().max(64).optional(),
  remindMinutesBefore: z.number().int().min(0).max(60 * 24 * 14).nullable().optional(),
  done: z.boolean().optional(),
});

export type AgendaPatch = z.infer<typeof AgendaPatchSchema>;

/** Ends never before starts: an end before the start becomes start + 1 hour. */
function sensibleEnd(start: Date | null, end: Date | null, allDay: boolean): Date | null {
  if (!start) return null;
  const fallback = new Date(start.getTime() + (allDay ? 24 * 60 : 60) * 60000);
  if (!end || end.getTime() <= start.getTime()) return fallback;
  return end;
}

export async function createAgendaItem(
  accountId: ObjectId,
  input: AgendaInput,
  source: "member" | "assistant",
): Promise<AgendaView> {
  const now = new Date();
  const startsAt = input.startsAt ? new Date(input.startsAt) : null;
  const doc: AgendaItemDoc = {
    _id: new ObjectId(),
    accountId,
    kind: input.kind,
    title: input.title,
    notes: input.notes ?? null,
    location: input.location ?? null,
    startsAt,
    endsAt:
      input.kind === "event"
        ? sensibleEnd(startsAt, input.endsAt ? new Date(input.endsAt) : null, input.allDay)
        : null,
    allDay: input.allDay,
    timeZone: validTimeZone(input.timeZone),
    remindMinutesBefore:
      input.remindMinutesBefore === undefined
        ? startsAt
          ? input.kind === "event" && !input.allDay
            ? 60
            : 0
          : null
        : input.remindMinutesBefore,
    done: false,
    doneAt: null,
    source,
    createdAt: now,
    updatedAt: now,
  };
  await (await agenda()).insertOne(doc);
  return agendaView(doc);
}

/**
 * Upcoming and recent appointments, and every open task plus those finished
 * in the last week, so the list a member sees still shows what they ticked off.
 */
export async function listAgenda(
  accountId: ObjectId,
  range: { from?: Date; to?: Date } = {},
): Promise<AgendaView[]> {
  const from = range.from ?? new Date(Date.now() - 7 * 24 * 3600 * 1000);
  const to = range.to ?? new Date(Date.now() + 400 * 24 * 3600 * 1000);
  const weekAgo = new Date(Date.now() - 7 * 24 * 3600 * 1000);
  const docs = await (await agenda())
    .find({
      accountId,
      $or: [
        { kind: "event", startsAt: { $gte: from, $lte: to } },
        { kind: "task", $or: [{ done: false }, { doneAt: { $gte: weekAgo } }] },
      ],
    })
    .sort({ startsAt: 1, createdAt: 1 })
    .limit(500)
    .toArray();
  return docs.map(agendaView);
}

export async function updateAgendaItem(
  accountId: ObjectId,
  id: string,
  patch: AgendaPatch,
): Promise<AgendaView | null> {
  if (!ObjectId.isValid(id)) return null;
  const collection = await agenda();
  const current = await collection.findOne({ _id: new ObjectId(id), accountId });
  if (!current) return null;

  const set: Partial<AgendaItemDoc> = { updatedAt: new Date() };
  if (patch.title !== undefined) set.title = patch.title;
  if (patch.notes !== undefined) set.notes = patch.notes ?? null;
  if (patch.location !== undefined) set.location = patch.location ?? null;
  if (patch.allDay !== undefined) set.allDay = patch.allDay;
  if (patch.timeZone !== undefined) set.timeZone = validTimeZone(patch.timeZone);
  if (patch.remindMinutesBefore !== undefined) set.remindMinutesBefore = patch.remindMinutesBefore;
  if (patch.startsAt !== undefined) {
    if (current.kind === "event" && patch.startsAt === null) return null;
    set.startsAt = patch.startsAt ? new Date(patch.startsAt) : null;
  }
  if (current.kind === "event" && (patch.startsAt !== undefined || patch.endsAt !== undefined || patch.allDay !== undefined)) {
    const start = set.startsAt ?? current.startsAt;
    const end = patch.endsAt !== undefined ? (patch.endsAt ? new Date(patch.endsAt) : null) : current.endsAt;
    set.endsAt = sensibleEnd(start, end, set.allDay ?? current.allDay);
  }
  if (patch.done !== undefined) {
    set.done = patch.done;
    set.doneAt = patch.done ? new Date() : null;
  }

  const updated = await collection.findOneAndUpdate(
    { _id: current._id, accountId },
    { $set: set },
    { returnDocument: "after" },
  );
  return updated ? agendaView(updated) : null;
}

export async function deleteAgendaItem(accountId: ObjectId, id: string): Promise<boolean> {
  if (!ObjectId.isValid(id)) return false;
  const result = await (await agenda()).deleteOne({ _id: new ObjectId(id), accountId });
  return result.deletedCount === 1;
}
