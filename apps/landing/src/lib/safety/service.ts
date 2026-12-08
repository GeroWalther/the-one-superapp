import "server-only";
import { ObjectId } from "mongodb";
import {
  accounts,
  blocks,
  matchProfiles,
  reports,
  type ReportReason,
} from "../db/collections";
import { sendMailSafely } from "../mail/mailer";

/**
 * Blocking and reporting between members (App Store guideline 1.2: an app with
 * user-to-user contact must let people block abusive users and report them).
 *
 * A block is one-sided to create but two-sided in effect: once either member
 * has blocked the other, they are not suggested to each other in MATCH and
 * neither can open or write in a chat with the other.
 */

/** Everyone this member has blocked or been blocked by. */
export async function blockedIdsFor(accountId: ObjectId): Promise<ObjectId[]> {
  const rows = await (await blocks())
    .find(
      { $or: [{ blockerId: accountId }, { blockedId: accountId }] },
      { projection: { blockerId: 1, blockedId: 1 } },
    )
    .toArray();
  return rows.map((row) => (row.blockerId.equals(accountId) ? row.blockedId : row.blockerId));
}

/** True when either of the two has blocked the other. */
export async function isBlockedBetween(a: ObjectId, b: ObjectId): Promise<boolean> {
  const row = await (await blocks()).findOne(
    {
      $or: [
        { blockerId: a, blockedId: b },
        { blockerId: b, blockedId: a },
      ],
    },
    { projection: { _id: 1 } },
  );
  return row !== null;
}

async function accountExists(id: ObjectId): Promise<boolean> {
  const row = await (await accounts()).findOne({ _id: id }, { projection: { _id: 1 } });
  return row !== null;
}

export async function blockMember(input: {
  accountId: ObjectId;
  targetId: string;
}): Promise<boolean> {
  if (!ObjectId.isValid(input.targetId)) return false;
  const target = new ObjectId(input.targetId);
  if (target.equals(input.accountId)) return false;
  if (!(await accountExists(target))) return false;

  await (await blocks()).updateOne(
    { blockerId: input.accountId, blockedId: target },
    { $setOnInsert: { _id: new ObjectId(), createdAt: new Date() } },
    { upsert: true },
  );
  return true;
}

export async function unblockMember(input: {
  accountId: ObjectId;
  targetId: string;
}): Promise<void> {
  if (!ObjectId.isValid(input.targetId)) return;
  await (await blocks()).deleteOne({
    blockerId: input.accountId,
    blockedId: new ObjectId(input.targetId),
  });
}

export type BlockedMember = { id: string; name: string; blockedAt: string };

/** The members this account has blocked itself, for an "unblock" list. */
export async function listBlocked(accountId: ObjectId): Promise<BlockedMember[]> {
  const rows = await (await blocks())
    .find({ blockerId: accountId })
    .sort({ createdAt: -1 })
    .limit(500)
    .toArray();
  if (rows.length === 0) return [];

  const ids = rows.map((row) => row.blockedId);
  const [accountDocs, matchDocs] = await Promise.all([
    (await accounts()).find({ _id: { $in: ids } }, { projection: { displayName: 1 } }).toArray(),
    (await matchProfiles())
      .find({ accountId: { $in: ids } }, { projection: { accountId: 1, firstName: 1 } })
      .toArray(),
  ]);

  // MATCH only ever shows a first name, so a block made there must not reveal
  // the full name now.
  const names = new Map<string, string>();
  for (const doc of accountDocs) names.set(doc._id.toHexString(), doc.displayName);
  for (const doc of matchDocs) names.set(doc.accountId.toHexString(), doc.firstName);

  return rows
    .filter((row) => names.has(row.blockedId.toHexString()))
    .map((row) => ({
      id: row.blockedId.toHexString(),
      name: names.get(row.blockedId.toHexString()) ?? "",
      blockedAt: row.createdAt.toISOString(),
    }));
}

const REASON_LABEL: Record<ReportReason, string> = {
  harassment: "Belästigung oder Beleidigung",
  inappropriate: "Unangemessene Inhalte oder Fotos",
  fake_profile: "Falsches Profil",
  spam: "Spam oder Werbung",
  underage: "Vermutlich unter 18",
  other: "Anderer Grund",
};

/**
 * Files a report and blocks the reported member in the same step, so the
 * person who reported never has to see them again while the team reviews it.
 * The team is told by email at once; reports are meant to be acted on within
 * 24 hours.
 */
export async function reportMember(input: {
  accountId: ObjectId;
  targetId: string;
  context: "match" | "chat";
  conversationId: string | null;
  reason: ReportReason;
  note: string | null;
}): Promise<boolean> {
  if (!ObjectId.isValid(input.targetId)) return false;
  const target = new ObjectId(input.targetId);
  if (target.equals(input.accountId)) return false;
  if (!(await accountExists(target))) return false;

  const conversationId =
    input.conversationId && ObjectId.isValid(input.conversationId)
      ? new ObjectId(input.conversationId)
      : null;
  const note = input.note?.trim().slice(0, 1000) || null;

  const report = {
    _id: new ObjectId(),
    reporterId: input.accountId,
    reportedId: target,
    context: input.context,
    conversationId,
    reason: input.reason,
    note,
    status: "open" as const,
    createdAt: new Date(),
  };
  await (await reports()).insertOne(report);
  await blockMember({ accountId: input.accountId, targetId: input.targetId });

  const people = await (await accounts())
    .find(
      { _id: { $in: [target, input.accountId] } },
      { projection: { displayName: 1, username: 1 } },
    )
    .toArray();
  const who = (id: ObjectId) => {
    const doc = people.find((p) => p._id.equals(id));
    return doc ? `${doc.displayName} (@${doc.username}, ${id.toHexString()})` : id.toHexString();
  };

  const to = process.env.REPORTS_EMAIL || "info@theone-superapp.com";
  const lines = [
    `Meldung ${report._id.toHexString()}`,
    `Bereich: ${input.context === "match" ? "TheONE MATCH" : "Nachrichten"}`,
    `Grund: ${REASON_LABEL[input.reason]}`,
    `Gemeldetes Mitglied: ${who(target)}`,
    `Gemeldet von: ${who(input.accountId)}`,
    conversationId ? `Unterhaltung: ${conversationId.toHexString()}` : null,
    note ? `Hinweis: ${note}` : null,
    "",
    "Bitte innerhalb von 24 Stunden prüfen und das Konto bei Bedarf sperren.",
  ].filter((line): line is string => line !== null);

  await sendMailSafely({
    to,
    subject: `TheONE Meldung: ${REASON_LABEL[input.reason]}`,
    text: lines.join("\n"),
    html: lines.map((line) => line.replace(/[&<>]/g, (c) => `&#${c.charCodeAt(0)};`)).join("<br>"),
    tag: "report",
  });

  return true;
}
