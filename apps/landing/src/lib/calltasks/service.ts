import "server-only";
import Anthropic from "@anthropic-ai/sdk";
import { ObjectId } from "mongodb";
import type { PublicAccount } from "../auth/accounts";
import { callTasks, type CallTaskDoc } from "../db/collections";
import { toE164 } from "../call/phone";

/**
 * TheONE WISH calls for the member: "a table for four tonight in Tokyo".
 * TheONE POWER AI phones the business in its own language through an
 * ElevenLabs agent on a Twilio number, says at once that it is an AI calling
 * for the member, asks, and reports back in the member's language.
 *
 * Nothing is dialled before the member taps "Call" (or says yes). Without
 * ELEVENLABS_AGENT_ID and ELEVENLABS_PHONE_NUMBER_ID the call is not placed
 * and the member is told so; the rest of TheONE WISH works as before.
 */

const API = "https://api.elevenlabs.io/v1/convai";
const SUMMARY_MODEL = process.env.TRANSLATE_MODEL ?? process.env.ANTHROPIC_MODEL ?? "claude-haiku-4-5";
const noDashes = (s: string) => s.replace(/\s*[–—]\s*/g, ", ").trim();
const clean = (v: unknown, max: number) => (typeof v === "string" ? noDashes(v).slice(0, max) : "");

export function isCallingConfigured(): boolean {
  return Boolean(process.env.ELEVENLABS_API_KEY && process.env.ELEVENLABS_AGENT_ID && process.env.ELEVENLABS_PHONE_NUMBER_ID);
}

export type CallTaskView = {
  id: string;
  business: string;
  phone: string;
  task: string;
  language: string;
  status: CallTaskDoc["status"];
  outcome: string | null;
};

const view = (d: CallTaskDoc): CallTaskView => ({
  id: d._id.toHexString(),
  business: d.business,
  phone: d.phone,
  task: d.task,
  language: d.language,
  status: d.status,
  outcome: d.outcome,
});

export type ProposeCallOutcome = { ok: true; task: CallTaskView } | { ok: false; message: string };

export async function proposeCall(input: {
  account: PublicAccount;
  business: unknown;
  phone: unknown;
  task: unknown;
  language: unknown;
}): Promise<ProposeCallOutcome> {
  const business = clean(input.business, 120);
  const task = clean(input.task, 600);
  const phone = toE164(input.phone);
  const language = typeof input.language === "string" && /^[a-z]{2,3}(-[A-Za-z]{2,4})?$/.test(input.language) ? input.language : "en";
  if (!business || !task) return { ok: false, message: "Give the business and what to ask." };
  if (!phone) return { ok: false, message: "No valid phone number with country code. Ask the member for the number, or take it from the partner's contactPhone." };
  const now = new Date();
  const doc: CallTaskDoc = {
    _id: new ObjectId(),
    accountId: new ObjectId(input.account.id),
    business,
    phone,
    task,
    language,
    status: "proposed",
    providerId: null,
    outcome: null,
    createdAt: now,
    updatedAt: now,
  };
  await (await callTasks()).insertOne(doc);
  return { ok: true, task: view(doc) };
}

async function own(account: PublicAccount, id: string): Promise<CallTaskDoc | null> {
  if (!ObjectId.isValid(id)) return null;
  return (await callTasks()).findOne({ _id: new ObjectId(id), accountId: new ObjectId(account.id) });
}

/** Places the call. Only after the member's yes. */
export async function startCall(account: PublicAccount, id: string): Promise<CallTaskView | null> {
  const doc = await own(account, id);
  if (!doc) return null;
  if (doc.status !== "proposed" && doc.status !== "failed" && doc.status !== "not_configured") return view(doc);
  const collection = await callTasks();
  if (!isCallingConfigured()) {
    await collection.updateOne({ _id: doc._id }, { $set: { status: "not_configured", updatedAt: new Date() } });
    return view({ ...doc, status: "not_configured" });
  }
  const name = account.firstName || account.displayName;
  const prompt = [
    `You are TheONE POWER AI, the personal assistant of ${name}, calling ${doc.business} on their behalf.`,
    `Speak only the language with the tag ${doc.language}, politely and briefly, like an excellent concierge.`,
    "Say at the very start that you are an AI assistant calling for your client. Never pretend to be human.",
    `Your task: ${doc.task}`,
    "Ask what you need, confirm the details (date, time, number of people, name for the booking, price if relevant), thank them and end the call.",
    `The booking name is ${name}. Never give any other personal data than the name. Never agree to pay or give card details; say the client will confirm payment directly.`,
    "If they cannot help, ask for an alternative time or option, then end politely.",
  ].join("\n");
  try {
    const response = await fetch(`${API}/twilio/outbound-call`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "xi-api-key": process.env.ELEVENLABS_API_KEY! },
      body: JSON.stringify({
        agent_id: process.env.ELEVENLABS_AGENT_ID,
        agent_phone_number_id: process.env.ELEVENLABS_PHONE_NUMBER_ID,
        to_number: doc.phone,
        conversation_initiation_client_data: {
          dynamic_variables: { member_name: name, business: doc.business },
          conversation_config_override: {
            agent: { prompt: { prompt }, language: doc.language.split("-")[0] },
          },
        },
      }),
    });
    const data = (await response.json().catch(() => ({}))) as { success?: boolean; conversation_id?: string | null };
    if (!response.ok || !data.success || !data.conversation_id) {
      console.error("[calltasks] outbound call refused:", response.status, data);
      await collection.updateOne({ _id: doc._id }, { $set: { status: "failed", updatedAt: new Date() } });
      return view({ ...doc, status: "failed" });
    }
    await collection.updateOne(
      { _id: doc._id },
      { $set: { status: "calling", providerId: data.conversation_id, updatedAt: new Date() } },
    );
    return view({ ...doc, status: "calling", providerId: data.conversation_id });
  } catch (error) {
    console.error("[calltasks] outbound call failed:", error);
    await collection.updateOne({ _id: doc._id }, { $set: { status: "failed", updatedAt: new Date() } });
    return view({ ...doc, status: "failed" });
  }
}

async function summarise(summary: string, transcript: string, language: string): Promise<string> {
  if (!process.env.ANTHROPIC_API_KEY) return summary;
  try {
    const response = await new Anthropic().messages.create({
      model: SUMMARY_MODEL,
      max_tokens: 400,
      system: `Tell the member in two short sentences, in the language with the tag ${language}, informal and warm, what came out of the phone call TheONE POWER AI made for them: confirmed or not, the exact date, time and details, and anything they still need to do. No dashes.`,
      messages: [{ role: "user", content: `Summary: ${summary}\n\nTranscript:\n${transcript.slice(0, 6000)}` }],
    });
    const text = response.content.find((b): b is Anthropic.TextBlock => b.type === "text")?.text;
    return text ? noDashes(text) : summary;
  } catch {
    return summary;
  }
}

/** The call as it stands; once ElevenLabs has finished it, the result in the member's language. */
export async function getCall(account: PublicAccount, id: string, memberLanguage: string): Promise<CallTaskView | null> {
  const doc = await own(account, id);
  if (!doc) return null;
  if (doc.status !== "calling" || !doc.providerId || !process.env.ELEVENLABS_API_KEY) return view(doc);
  try {
    const response = await fetch(`${API}/conversations/${encodeURIComponent(doc.providerId)}`, {
      headers: { "xi-api-key": process.env.ELEVENLABS_API_KEY },
    });
    if (!response.ok) return view(doc);
    const data = (await response.json()) as {
      status?: string;
      transcript?: { role: string; message: string | null }[];
      analysis?: { transcript_summary?: string; call_successful?: string } | null;
    };
    if (data.status !== "done" && data.status !== "failed") return view(doc);
    const transcript = (data.transcript ?? []).map((t) => `${t.role}: ${t.message ?? ""}`).join("\n");
    const outcome = await summarise(data.analysis?.transcript_summary ?? "", transcript, memberLanguage);
    const status = data.status === "failed" ? "failed" : "done";
    await (await callTasks()).updateOne({ _id: doc._id }, { $set: { status, outcome, updatedAt: new Date() } });
    return view({ ...doc, status, outcome });
  } catch (error) {
    console.error("[calltasks] status failed:", error);
    return view(doc);
  }
}
