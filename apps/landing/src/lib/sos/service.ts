import "server-only";
import { ObjectId } from "mongodb";
import type { PublicAccount } from "../auth/accounts";
import { accounts, applications, partnerProfiles, sosEvents, type SosSettings } from "../db/collections";
import { openConversation, sendMessage } from "../api/chat";
import { normalisePhone } from "../domain";

/** "+41 79 123 45 67" or "0041 79…" → "+41791234567"; null without a country code. */
function toE164(raw: unknown): string | null {
  if (typeof raw !== "string" || raw.length > 40) return null;
  const phone = normalisePhone(raw);
  return /^\+[1-9]\d{6,14}$/.test(phone) ? phone : null;
}

/**
 * TheONE SOS: help anywhere in the world, in the member's language.
 *
 * One tap sends where the member is to the right TheONE HEALTH clinic nearby
 * (in a conversation, translated both ways like every TheONE chat), with the
 * health details the member chose to share, and tells the people they named.
 * The local emergency number is shown by the app itself, before anything
 * else and without the network: SOS never stands between a member and 112.
 */

const MAX_CONTACTS = 3;
const FIELD = 300;
const HEALTH_CATEGORIES = ["clinic", "practice"];

const clean = (v: unknown, max = FIELD) =>
  typeof v === "string" ? v.replace(/\s*[–—]\s*/g, ", ").trim().slice(0, max) : "";

export type SosSettingsView = {
  contacts: { name: string; phone: string }[];
  health: SosSettings["health"];
  shareHealth: boolean;
};

const EMPTY: SosSettingsView = {
  contacts: [],
  health: { allergies: "", medications: "", conditions: "", bloodType: "" },
  shareHealth: false,
};

export async function getSosSettings(accountId: string): Promise<SosSettingsView> {
  const doc = await (await accounts()).findOne({ _id: new ObjectId(accountId) }, { projection: { sos: 1 } });
  if (!doc?.sos) return EMPTY;
  return { contacts: doc.sos.contacts, health: doc.sos.health, shareHealth: doc.sos.shareHealth };
}

export type SaveOutcome = { ok: true; settings: SosSettingsView } | { ok: false; code: string };

export async function saveSosSettings(accountId: string, body: Record<string, unknown>): Promise<SaveOutcome> {
  const rawContacts = Array.isArray(body.contacts) ? body.contacts : [];
  if (rawContacts.length > MAX_CONTACTS) return { ok: false, code: "too_many_contacts" };
  const contacts: SosSettings["contacts"] = [];
  for (const c of rawContacts) {
    const entry = (c ?? {}) as Record<string, unknown>;
    const name = clean(entry.name, 80);
    const phone = toE164(entry.phone);
    if (!name && !entry.phone) continue;
    if (!name || !phone) return { ok: false, code: "invalid_contact" };
    contacts.push({ name, phone });
  }
  const h = (body.health ?? {}) as Record<string, unknown>;
  const settings: SosSettings = {
    contacts,
    health: {
      allergies: clean(h.allergies),
      medications: clean(h.medications),
      conditions: clean(h.conditions),
      bloodType: clean(h.bloodType, 12),
    },
    shareHealth: body.shareHealth === true,
    updatedAt: new Date(),
  };
  await (await accounts()).updateOne({ _id: new ObjectId(accountId) }, { $set: { sos: settings, updatedAt: new Date() } });
  return { ok: true, settings: { contacts: settings.contacts, health: settings.health, shareHealth: settings.shareHealth } };
}

/** "Zürich" and "Zurich", "München" and "Munich" are not all caught, but accents and case are. */
const plain = (v: string) => v.normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim().toLowerCase();
const sameText = (a: string | null | undefined, b: string | null | undefined) =>
  !!a && !!b && plain(a) === plain(b);

/** The TheONE HEALTH clinic to reach: in the member's city first, then in the country. */
async function nearestClinic(city: string | null, country: string | null) {
  const docs = await (await partnerProfiles())
    .find({ published: true, category: { $in: HEALTH_CATEGORIES } } as never)
    .project<{ _id: ObjectId; accountId: ObjectId; name: string; city: string; country: string; contactPhone: string; street: string | null }>({
      accountId: 1, name: 1, city: 1, country: 1, contactPhone: 1, street: 1,
    })
    .toArray();
  return (
    docs.find((d) => sameText(d.city, city)) ??
    docs.find((d) => sameText(d.country, country)) ??
    null
  );
}

export type SosOutcome = {
  id: string;
  clinic: { name: string; city: string; phone: string; address: string | null; conversationId: string } | null;
  notified: { name: string; conversationId: string }[];
  /** Contacts who are not on TheONE: the app offers a text message to them. */
  notOnTheONE: { name: string; phone: string }[];
  mapsUrl: string | null;
};

export async function triggerSos(input: {
  account: PublicAccount;
  latitude: unknown;
  longitude: unknown;
  city: unknown;
  country: unknown;
  note: unknown;
}): Promise<SosOutcome> {
  const accountId = new ObjectId(input.account.id);
  const lat = typeof input.latitude === "number" && Math.abs(input.latitude) <= 90 ? input.latitude : null;
  const lng = typeof input.longitude === "number" && Math.abs(input.longitude) <= 180 ? input.longitude : null;
  const city = clean(input.city, 80) || null;
  const country = clean(input.country, 80) || null;
  const note = clean(input.note, 500);
  const mapsUrl = lat !== null && lng !== null ? `https://maps.apple.com/?ll=${lat.toFixed(5)},${lng.toFixed(5)}&q=TheONE%20SOS` : null;
  const settings = await getSosSettings(input.account.id);
  const name = input.account.displayName || input.account.firstName;

  const where = [city, country].filter(Boolean).join(", ");
  const lines = [
    `TheONE SOS: ${name} needs medical help${where ? ` in ${where}` : ""} and asks to be seen as soon as possible.`,
    note ? `What happened: ${note}` : "",
    mapsUrl ? `Location: ${mapsUrl}` : "",
  ];
  if (settings.shareHealth) {
    const h = settings.health;
    const health = [
      h.allergies && `Allergies: ${h.allergies}`,
      h.medications && `Medication: ${h.medications}`,
      h.conditions && `Conditions: ${h.conditions}`,
      h.bloodType && `Blood type: ${h.bloodType}`,
    ].filter(Boolean);
    if (health.length) lines.push(`Health details shared by ${name}: ${health.join(". ")}.`);
  }
  lines.push("Please reply here. Every message is translated into the patient's language by TheONE POWER AI.");
  const clinicMessage = lines.filter(Boolean).join("\n");

  const conversationIds: ObjectId[] = [];
  let clinic: SosOutcome["clinic"] = null;
  const found = await nearestClinic(city, country);
  if (found) {
    const conversationId = await openConversation({ accountId, counterpartId: found.accountId.toHexString() });
    if (conversationId && (await sendMessage({ conversationId, accountId, body: clinicMessage }))) {
      conversationIds.push(new ObjectId(conversationId));
      clinic = {
        name: found.name,
        city: found.city,
        phone: found.contactPhone,
        address: found.street ? `${found.street}, ${found.city}` : found.city,
        conversationId,
      };
    }
  }

  // The people the member named: on TheONE, a message in TheONE; otherwise
  // the app offers a text message from the member's own phone.
  const notified: SosOutcome["notified"] = [];
  const notOnTheONE: SosOutcome["notOnTheONE"] = [];
  const notifiedIds: ObjectId[] = [];
  const familyMessage = [
    `TheONE SOS: ${name} has asked for medical help${where ? ` in ${where}` : ""}.`,
    clinic ? `TheONE has connected ${name} with ${clinic.name}, ${clinic.city}.` : "",
    note ? `What happened: ${note}` : "",
    mapsUrl ? `Location: ${mapsUrl}` : "",
  ].filter(Boolean).join("\n");
  if (settings.contacts.length) {
    // Members are found by the mobile number they applied with.
    const apps = await (await applications())
      .find({ phone: { $in: settings.contacts.map((c) => c.phone) } }, { projection: { phone: 1 } })
      .toArray();
    const members = apps.length
      ? await (await accounts())
          .find({ applicationId: { $in: apps.map((a) => a._id) }, status: "active" }, { projection: { applicationId: 1 } })
          .toArray()
      : [];
    const byPhone = new Map<string, ObjectId>();
    for (const member of members) {
      const app = apps.find((a) => member.applicationId && a._id.equals(member.applicationId));
      if (app) byPhone.set(app.phone, member._id);
    }
    for (const contact of settings.contacts) {
      const id = byPhone.get(contact.phone);
      if (id && !id.equals(accountId)) {
        const conversationId = await openConversation({ accountId, counterpartId: id.toHexString() });
        if (conversationId && (await sendMessage({ conversationId, accountId, body: familyMessage }))) {
          notified.push({ name: contact.name, conversationId });
          conversationIds.push(new ObjectId(conversationId));
          notifiedIds.push(id);
          continue;
        }
      }
      notOnTheONE.push(contact);
    }
  }

  const doc = {
    _id: new ObjectId(),
    accountId,
    latitude: lat,
    longitude: lng,
    city,
    country,
    note,
    clinicPartnerId: found?._id ?? null,
    conversationIds,
    notifiedAccountIds: notifiedIds,
    createdAt: new Date(),
  };
  await (await sosEvents()).insertOne(doc);

  return { id: doc._id.toHexString(), clinic, notified, notOnTheONE, mapsUrl };
}
