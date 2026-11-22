import "server-only";
import { createHmac, randomBytes, timingSafeEqual } from "node:crypto";
import { parsePhoneNumberFromString, type CountryCode } from "libphonenumber-js";
import { ObjectId } from "mongodb";
import { accounts, keyedHash } from "../db/collections";
import { createAccount, findAccountById, type PublicAccount } from "../auth/accounts";

/**
 * TheONE CALL signs people in with their mobile number, like WhatsApp: a code
 * by SMS (Twilio Verify) proves the number, and the number is how friends
 * find each other. Only a keyed hash of the number is used to look people up.
 *
 * Without Twilio configured, a local development server accepts the code
 * 000000 so the flow can be tried; production never does.
 */

const PROOF_MINUTES = 15;

export function isSmsConfigured(): boolean {
  return Boolean(
    process.env.TWILIO_ACCOUNT_SID && process.env.TWILIO_AUTH_TOKEN && process.env.TWILIO_VERIFY_SERVICE_SID,
  );
}

const devCodes = () => !isSmsConfigured() && process.env.NODE_ENV !== "production";

/** "+41 79 123 45 67", "0791234567" with country CH … → "+41791234567", or null. */
export function toE164(raw: unknown, country?: unknown): string | null {
  if (typeof raw !== "string" || raw.length > 40) return null;
  const region = typeof country === "string" && /^[A-Z]{2}$/.test(country) ? (country as CountryCode) : undefined;
  const parsed = parsePhoneNumberFromString(raw, region);
  return parsed?.isValid() ? parsed.number : null;
}

export const phoneHash = (e164: string) => keyedHash(`phone:${e164}`);

async function twilio(path: string, form: Record<string, string>): Promise<Record<string, unknown> | null> {
  const auth = Buffer.from(`${process.env.TWILIO_ACCOUNT_SID}:${process.env.TWILIO_AUTH_TOKEN}`).toString("base64");
  try {
    const response = await fetch(
      `https://verify.twilio.com/v2/Services/${process.env.TWILIO_VERIFY_SERVICE_SID}/${path}`,
      {
        method: "POST",
        headers: { authorization: `Basic ${auth}`, "content-type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams(form),
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!response.ok) {
      console.error("[call] Twilio answered", response.status);
      return null;
    }
    return (await response.json()) as Record<string, unknown>;
  } catch (error) {
    console.error("[call] Twilio failed:", error);
    return null;
  }
}

/** Sends the code by SMS, in the member's language when Twilio knows it. */
export async function sendCode(e164: string, locale: string): Promise<"sent" | "not_configured" | "failed"> {
  if (devCodes()) return "sent";
  if (!isSmsConfigured()) return "not_configured";
  const out = await twilio("Verifications", { To: e164, Channel: "sms", Locale: locale.slice(0, 2) });
  return out ? "sent" : "failed";
}

export async function checkCode(e164: string, code: unknown): Promise<boolean> {
  if (typeof code !== "string" || !/^\d{4,10}$/.test(code)) return false;
  if (devCodes()) return code === "000000";
  if (!isSmsConfigured()) return false;
  const out = await twilio("VerificationCheck", { To: e164, Code: code });
  return out?.status === "approved";
}

/* A proven number, for the next step (choosing a name), signed so it cannot be made up. */
function sign(value: string): string {
  const secret = process.env.SESSION_SECRET ?? process.env.HASH_SECRET ?? "";
  return createHmac("sha256", secret).update(value).digest("hex");
}

export function proofFor(e164: string): string {
  const expires = Date.now() + PROOF_MINUTES * 60 * 1000;
  const body = `${e164}.${expires}`;
  return `${body}.${sign(body)}`;
}

export function readProof(proof: unknown): string | null {
  if (typeof proof !== "string") return null;
  const parts = proof.split(".");
  if (parts.length !== 3) return null;
  const [e164, expires, signature] = parts;
  if (Number(expires) < Date.now()) return null;
  const expected = Buffer.from(sign(`${e164}.${expires}`));
  const given = Buffer.from(signature);
  if (expected.length !== given.length || !timingSafeEqual(expected, given)) return null;
  return e164;
}

/** The account that proved this number before, if any. */
export async function accountForPhone(e164: string): Promise<PublicAccount | null> {
  const doc = await (await accounts()).findOne({ phoneHash: phoneHash(e164) }, { projection: { _id: 1 } });
  return doc ? findAccountById(doc._id.toHexString()) : null;
}

/** A free TheONE CALL account for a proven number. */
export async function createCallAccount(input: {
  e164: string;
  displayName: string;
  locale: "de" | "en";
}): Promise<PublicAccount> {
  const id = new ObjectId();
  const account = await createAccount({
    applicationId: null,
    role: "caller",
    status: "active",
    // Usernames are unique and needed by the account model; a person can
    // still be found by their number, which is what TheONE CALL uses.
    username: `call_${id.toHexString().slice(-10)}`,
    // Never mailed: TheONE CALL accounts are reached in the app.
    email: `${id.toHexString()}@call.invalid`,
    password: randomBytes(24).toString("base64url"),
    displayName: input.displayName,
    locale: input.locale,
  });
  await (await accounts()).updateOne(
    { _id: new ObjectId(account.id) },
    { $set: { phone: input.e164, phoneHash: phoneHash(input.e164), phoneVerifiedAt: new Date() } },
  );
  return account;
}

/** A member proves their number so friends find them in TheONE CALL too. */
export async function linkPhone(accountId: string, e164: string): Promise<"linked" | "taken"> {
  const hash = phoneHash(e164);
  const owner = await (await accounts()).findOne({ phoneHash: hash }, { projection: { _id: 1 } });
  if (owner && owner._id.toHexString() !== accountId) return "taken";
  await (await accounts()).updateOne(
    { _id: new ObjectId(accountId) },
    { $set: { phone: e164, phoneHash: hash, phoneVerifiedAt: new Date() } },
  );
  return "linked";
}

/**
 * Which of these numbers (from the member's address book) have TheONE CALL.
 * The numbers are only hashed and compared, never stored.
 */
export async function findContacts(
  numbers: { raw: string; e164: string }[],
  selfId: string,
): Promise<{ number: string; id: string; displayName: string }[]> {
  const byHash = new Map(numbers.map((n) => [phoneHash(n.e164), n.raw]));
  const docs = await (await accounts())
    .find(
      { phoneHash: { $in: [...byHash.keys()] }, status: "active" },
      { projection: { phoneHash: 1, displayName: 1 } },
    )
    .toArray();
  return docs
    .filter((d) => d._id.toHexString() !== selfId)
    .map((d) => ({ number: byHash.get(d.phoneHash!) ?? "", id: d._id.toHexString(), displayName: d.displayName }));
}
