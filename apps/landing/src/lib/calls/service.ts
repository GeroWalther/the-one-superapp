import "server-only";
import { AccessToken } from "livekit-server-sdk";
import { ObjectId } from "mongodb";
import { calls, conversations, type CallDoc } from "../db/collections";
import { displayNamesFor, sendMessage } from "../api/chat";

/**
 * TheONE CALL: voice calls between the two people of a TheONE conversation,
 * a member and a business partner, or two members after a MATCH.
 *
 * The audio itself runs through LiveKit; TheONE only decides who may join
 * which room and hands each side a short-lived pass for it. A call rings for
 * RING_SECONDS, then counts as missed.
 */

const RING_SECONDS = 45;

export function isCallConfigured(): boolean {
  return Boolean(process.env.LIVEKIT_URL && process.env.LIVEKIT_API_KEY && process.env.LIVEKIT_API_SECRET);
}

export type CallView = {
  id: string;
  conversationId: string;
  status: CallDoc["status"];
  /** The other person, as the reader sees them. */
  counterpartName: string;
  incoming: boolean;
  createdAt: string;
  answeredAt: string | null;
};

/** What a side needs to join the call's audio. */
export type CallPass = { url: string; token: string };

async function pass(call: CallDoc, accountId: ObjectId): Promise<CallPass> {
  const names = await displayNamesFor([accountId]);
  const token = new AccessToken(process.env.LIVEKIT_API_KEY, process.env.LIVEKIT_API_SECRET, {
    identity: accountId.toHexString(),
    name: names.get(accountId.toHexString()) ?? "",
    ttl: "2h",
  });
  token.addGrant({ roomJoin: true, room: call.room, canPublish: true, canSubscribe: true });
  return { url: process.env.LIVEKIT_URL!, token: await token.toJwt() };
}

async function view(call: CallDoc, reader: ObjectId): Promise<CallView> {
  const incoming = call.calleeId.equals(reader);
  const other = incoming ? call.callerId : call.calleeId;
  const names = await displayNamesFor([other]);
  return {
    id: call._id.toHexString(),
    conversationId: call.conversationId.toHexString(),
    status: call.status,
    counterpartName: names.get(other.toHexString()) ?? "",
    incoming,
    createdAt: call.createdAt.toISOString(),
    answeredAt: call.answeredAt?.toISOString() ?? null,
  };
}

/** A ringing call that has rung too long is missed. */
async function expire(): Promise<void> {
  await (await calls()).updateMany(
    { status: "ringing", createdAt: { $lt: new Date(Date.now() - RING_SECONDS * 1000) } },
    { $set: { status: "missed", endedAt: new Date() } },
  );
}

async function findOwn(accountId: ObjectId, callId: string): Promise<CallDoc | null> {
  if (!ObjectId.isValid(callId)) return null;
  return (await calls()).findOne({
    _id: new ObjectId(callId),
    $or: [{ callerId: accountId }, { calleeId: accountId }],
  });
}

export type StartOutcome =
  | { ok: true; call: CallView; pass: CallPass }
  | { ok: false; reason: "not_configured" | "not_found" | "busy" };

export async function startCall(accountId: ObjectId, conversationId: string): Promise<StartOutcome> {
  if (!isCallConfigured()) return { ok: false, reason: "not_configured" };
  if (!ObjectId.isValid(conversationId)) return { ok: false, reason: "not_found" };
  const conversation = await (await conversations()).findOne({
    _id: new ObjectId(conversationId),
    participantIds: accountId,
  });
  const calleeId = conversation?.participantIds.find((id) => !id.equals(accountId));
  if (!conversation || !calleeId) return { ok: false, reason: "not_found" };

  await expire();
  const collection = await calls();
  // The other side is already on a call: say so instead of ringing twice.
  const busy = await collection.findOne({
    status: { $in: ["ringing", "active"] },
    $or: [{ callerId: calleeId }, { calleeId }],
  });
  if (busy) return { ok: false, reason: "busy" };
  // Anything of the caller's own still open ends with this one.
  await collection.updateMany(
    { status: { $in: ["ringing", "active"] }, $or: [{ callerId: accountId }, { calleeId: accountId }] },
    { $set: { status: "ended", endedAt: new Date() } },
  );

  const id = new ObjectId();
  const call: CallDoc = {
    _id: id,
    conversationId: conversation._id,
    callerId: accountId,
    calleeId,
    room: `theone-call-${id.toHexString()}`,
    status: "ringing",
    createdAt: new Date(),
    answeredAt: null,
    endedAt: null,
  };
  await collection.insertOne(call);
  return { ok: true, call: await view(call, accountId), pass: await pass(call, accountId) };
}

/** The call ringing for this member right now, if any. */
export async function incomingCall(accountId: ObjectId): Promise<CallView | null> {
  await expire();
  const call = await (await calls()).findOne(
    { calleeId: accountId, status: "ringing" },
    { sort: { createdAt: -1 } },
  );
  return call ? view(call, accountId) : null;
}

export async function getCall(accountId: ObjectId, callId: string): Promise<CallView | null> {
  await expire();
  const call = await findOwn(accountId, callId);
  return call ? view(call, accountId) : null;
}

export async function acceptCall(
  accountId: ObjectId,
  callId: string,
): Promise<{ call: CallView; pass: CallPass } | null> {
  if (!isCallConfigured() || !ObjectId.isValid(callId)) return null;
  await expire();
  const collection = await calls();
  const call = await collection.findOneAndUpdate(
    { _id: new ObjectId(callId), calleeId: accountId, status: "ringing" },
    { $set: { status: "active", answeredAt: new Date() } },
    { returnDocument: "after" },
  );
  if (!call) return null;
  return { call: await view(call, accountId), pass: await pass(call, accountId) };
}

/**
 * Hangs up: a ringing call the callee turns down is declined, everything
 * else ends. The conversation gets a line about it, like a phone's call log.
 */
export async function endCall(accountId: ObjectId, callId: string): Promise<CallView | null> {
  const collection = await calls();
  const call = await findOwn(accountId, callId);
  if (!call) return null;
  if (call.status === "ringing" || call.status === "active") {
    const status: CallDoc["status"] =
      call.status === "ringing" ? (call.calleeId.equals(accountId) ? "declined" : "missed") : "ended";
    const endedAt = new Date();
    await collection.updateOne({ _id: call._id, status: call.status }, { $set: { status, endedAt } });
    const updated = { ...call, status, endedAt };

    const seconds = call.answeredAt ? Math.round((endedAt.getTime() - call.answeredAt.getTime()) / 1000) : 0;
    const length = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
    await sendMessage({
      conversationId: call.conversationId.toHexString(),
      accountId: call.callerId,
      body: status === "ended" ? `📞 TheONE CALL · ${length}` : "📞 TheONE CALL",
    }).catch(() => null);
    return view(updated, accountId);
  }
  return view(call, accountId);
}
