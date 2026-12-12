import "server-only";
import { createHash } from "node:crypto";
import type { Collection, ObjectId } from "mongodb";
import { getDb } from "../mongodb";
import type {
  AccountStatus,
  PartnerCategory,
  ApplicantType,
  ApplicationStatus,
  InvitationKind,
  InvitationStatus,
  MemberApplicationInput,
  PartnerApplicationInput,
  PartnerTier,
  Role,
} from "../domain";
import type { Attribution, Channel, Device } from "../analytics/classify";

/**
 * Typed accessors for every collection, plus the index definitions.
 *
 * Indexes are created once per process behind a memoised promise. The unique
 * ones are load-bearing, not decoration: they are what actually makes duplicate
 * usernames and re-applications by declined people impossible under
 * concurrency, rather than the read-then-write checks in the callers.
 *
 * Collections for chat, partner profiles, and the assistant arrive with the
 * phases that use them — see docs/ARCHITECTURE.md.
 */

export type Locale = "de" | "en";

/* ========================================================================== *
 * Document shapes
 * ========================================================================== */

export type ApplicationDoc = {
  _id: ObjectId;
  type: ApplicantType;
  status: ApplicationStatus;
  /** Normalised, for lookup and display. */
  email: string;
  phone: string;
  /** Hashed copies, so a declined applicant can be blocked without retaining readable PII. */
  emailHash: string;
  phoneHash: string;
  /** Full name for members, company name for partners — what the admin list shows. */
  displayName: string;
  locale: Locale;
  /** The complete submitted payload, exactly as validated. */
  data: MemberApplicationInput | PartnerApplicationInput;
  invitationId: ObjectId | null;
  inviterAccountId: ObjectId | null;
  /** Assigned by an admin at approval time. Partners only. */
  partnerTier: PartnerTier | null;
  /** The €1 Early Access plan instead of the normal price. Set by an admin. */
  earlyAccess?: boolean;
  /** Free months this applicant will start with (12 for admin invitations). */
  grantedFreeMonths: number;
  reviewedAt: Date | null;
  reviewedByAccountId: ObjectId | null;
  internalReason: string | null;
  /** Where the applicant came from, captured at submit. Absent on older ones. */
  attribution?: (Attribution & { country: string | null; city: string | null }) | null;
  createdAt: Date;
};

export type AccountDoc = {
  _id: ObjectId;
  /** Old welcome marker (12 Dec 2026), no longer written: see welcomeSpokenAt. */
  welcomedAt?: Date;
  /**
   * When James spoke the welcome ("Welcome to TheONE POWER AI. I am James ...").
   * Replaces welcomedAt, which was also set for members who only got the
   * personal greeting: every account hears the welcome once.
   */
  welcomeSpokenAt?: Date;
  /**
   * The last few greetings James spoke when the app opened, newest last, so
   * he never raises the same thing again each time the app is reopened
   * (owner, 12 Dec 2026: the longevity clinic came up eight times).
   */
  recentGreetings?: { text: string; at: Date }[];
  applicationId: ObjectId | null;
  role: Role;
  status: AccountStatus;
  username: string;
  email: string;
  emailHash: string;
  phone: string | null;
  displayName: string;
  locale: Locale;
  passwordHash: string;
  partnerTier: PartnerTier | null;
  /** Billed on the Early Access plan; copied from the application at activation. */
  earlyAccess?: boolean;

  stripeCustomerId: string | null;
  stripeSubscriptionId: string | null;
  currentPeriodEnd: Date | null;

  /** Total free months ever granted, and the resulting paid-from date. */
  freeMonthsGranted: number;
  freeUntil: Date | null;

  /** Referrals that reached `active`, and the reward months already paid out for them. */
  successfulReferrals: number;
  referralFreeMonthsGranted: number;
  invitedByAccountId: ObjectId | null;
  /** Set once this account has earned its referrer a credit, so it counts once. */
  referralCreditedAt: Date | null;
  /**
   * When the "you are live" email with the app login details went out. Claimed
   * atomically, so Stripe replaying or reordering webhooks sends it once.
   */
  welcomeEmailSentAt?: Date | null;

  /**
   * What the member has since edited about themselves.
   *
   * Deliberately not written back onto their `application`: that document is
   * the record an administrator reviewed and approved, and rewriting it would
   * mean the audit trail no longer shows what was actually decided on. Absent
   * until they first edit, at which point these values take precedence over
   * their original enrolment answers.
   */
  profile?: MemberProfile;

  createdAt: Date;
  updatedAt: Date;
  lastLoginAt: Date | null;
  /** TheONE SOS: who to tell and what a doctor may see in an emergency. */
  sos?: SosSettings;
};

export type SosContact = { name: string; phone: string };

export type SosSettings = {
  contacts: SosContact[];
  /** Shared with the doctor only when `shareHealth` is on. */
  health: {
    allergies: string;
    medications: string;
    conditions: string;
    bloodType: string;
  };
  shareHealth: boolean;
  updatedAt: Date;
};

/** One TheONE SOS: where the member was, who was reached. */
export type SosDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  latitude: number | null;
  longitude: number | null;
  city: string | null;
  country: string | null;
  note: string;
  clinicPartnerId: ObjectId | null;
  conversationIds: ObjectId[];
  notifiedAccountIds: ObjectId[];
  createdAt: Date;
};

export type MemberProfile = {
  city: string | null;
  country: string | null;
  focusAreas: string[];
  goal: string | null;
  /** Free text the member wants the assistant to know about them. */
  context: string | null;
  updatedAt: Date;
};

/** One document per blocked value, so an email and a phone never collide on one key. */
export type BlocklistDoc = {
  _id: ObjectId;
  kind: "email" | "phone";
  hash: string;
  applicationId: ObjectId;
  createdAt: Date;
};

export type InvitationDoc = {
  _id: ObjectId;
  code: string;
  kind: InvitationKind;
  role: "member" | "partner";
  /** Bound to one address: a leaked code cannot be redeemed by someone else. */
  invitedEmail: string;
  inviterAccountId: ObjectId | null;
  inviterName: string | null;
  grantsFreeMonths: number;
  status: InvitationStatus;
  note: string | null;
  applicationId: ObjectId | null;
  redeemedByAccountId: ObjectId | null;
  createdAt: Date;
  expiresAt: Date;
  redeemedAt: Date | null;
};

export type EntitlementGrantDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  freeMonths: number;
  reason: "admin_invite" | "referral_tier" | "manual";
  detail: string | null;
  /** Referral count at the moment of the grant, for reason `referral_tier`. */
  referralCount: number | null;
  createdAt: Date;
};

export type AdminAuditDoc = {
  _id: ObjectId;
  actorAccountId: ObjectId | null;
  actorEmail: string;
  action:
    | "application.approved"
    | "application.declined"
    /* A decline taken back. Lifts the blocklist entries that decline created,
       so it is audited as its own decision rather than folded into the next. */
    | "application.reopened"
    | "application.approvalEmailResent"
    | "application.planChanged"
    /* Reissuing an activation link hands out a credential, so it is audited
       like any other decision — "who let this person in" must stay answerable
       even when the link did not come from the original approval. */
    | "application.activationLinkReissued"
    | "invitation.created"
    | "invitation.revoked"
    | "account.suspended"
    | "entitlement.granted";
  targetType: "application" | "account" | "invitation";
  targetId: ObjectId;
  detail: string | null;
  createdAt: Date;
};

/** Single-use, expiring tokens for activation and password reset. Hashed at rest. */
export type AuthTokenDoc = {
  _id: ObjectId;
  tokenHash: string;
  purpose: "activation" | "password_reset";
  applicationId: ObjectId | null;
  accountId: ObjectId | null;
  usedAt: Date | null;
  createdAt: Date;
  expiresAt: Date;
};


/* ========================================================================== *
 * Mobile app collections
 * ========================================================================== */

/** The public face of a partner, shown to members in the app. */
export type PartnerProfileDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  name: string;
  category: PartnerCategory;
  /** Which member focus area this partner serves — drives matching. */
  focusArea: string;
  description: string;
  targetClientele: string | null;
  city: string;
  country: string;
  street: string | null;
  postalCode: string | null;
  website: string | null;
  contactEmail: string;
  contactPhone: string;
  /** Place in TheONE MARKETPLACE, lowest first; brands without one follow by name. */
  sortOrder?: number;
  /** A short line on the brand's section head, e.g. an award; English as given. */
  tagline?: string;
  /** Seals shown on the brand's section head (award, quality), transparent PNGs. */
  badges?: string[];
  /** Words on the brand's boutique window, in German and in English ("Wirkstoffpflege", "Active care"). */
  labels?: string[];
  labelsEn?: string[];
  images: string[];
  /** Hidden partners keep their data but disappear from search. */
  published: boolean;
  /**
   * A paying premium partner: shown in TheONE PREMIUM while they pay for it
   * (owner, 2026-12-12: "nur zahlende Partner"). Set with scripts/set-premium.mjs.
   */
  premium?: boolean;
  /** Place in TheONE PREMIUM, lowest first; the rest follow by name. */
  premiumOrder?: number;
  createdAt: Date;
  updatedAt: Date;
};

export type SavedPartnerDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  partnerProfileId: ObjectId;
  createdAt: Date;
};

export type ConversationDoc = {
  _id: ObjectId;
  /** Sorted, so a pair always produces the same lookup key. */
  participantIds: ObjectId[];
  lastMessageAt: Date;
  lastMessagePreview: string;
  createdAt: Date;
};

export type MessageDoc = {
  _id: ObjectId;
  conversationId: ObjectId;
  senderId: ObjectId;
  body: string;
  readBy: ObjectId[];
  createdAt: Date;
  /** The language the message is written in (ISO 639-1), once known. */
  language?: string;
  /** The live interpreter's translations, by ISO 639-1 code. */
  translations?: Record<string, string>;
};

/** A document the member gave the assistant: its text, read on the iPhone. */
export type AiDocument = {
  name: string;
  pages: number | null;
  text: string;
};

export type AiMessage = {
  role: "user" | "assistant";
  content: string;
  /** A contract, letter or other document sent with this message. */
  document?: AiDocument;
  createdAt: Date;
};

export type AiThreadDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  title: string;
  messages: AiMessage[];
  /** The greeting the app spoke before the member's first message. */
  opening?: string;
  /** "wish": the conversation began in TheONE WISH. */
  mode?: "wish" | "office";
  createdAt: Date;
  updatedAt: Date;
};

/** A booking the assistant made on a member's behalf. */
export type AppointmentRequestDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  partnerProfileId: ObjectId;
  summary: string;
  preferredTiming: string | null;
  status: "requested" | "acknowledged" | "declined";
  createdAt: Date;
};

/**
 * A member's TheONE MATCH profile: who they are and who they hope to meet.
 *
 * Kept apart from `accounts.profile` on purpose. Dating details are among the
 * most personal things a member tells us, so they live in one collection that
 * can be shown, paused or erased as a whole, and nothing else reads them.
 */
export type MatchProfileDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  /** Copied from the account at save time; the only name a suggestion shows. */
  firstName: string;
  gender: "woman" | "man";
  seeking: "woman" | "man";
  birthYear: number;
  heightCm: number;
  hairColor: string;
  eyeColor: string;
  figure: string;
  profession: string;
  city: string;
  hobbies: string[];
  intention: string;
  about: string;
  wishes: {
    ageMin: number;
    ageMax: number;
    heightMin: number | null;
    heightMax: number | null;
    /** Empty means "no preference". */
    hairColors: string[];
    eyeColors: string[];
    figures: string[];
  };
  photos: string[];
  /** Paused profiles keep their data but are suggested to no one. */
  visible: boolean;
  /** Seeded test accounts only ever meet each other, never a real member. */
  isTest: boolean;
  createdAt: Date;
  updatedAt: Date;
};

/**
 * One thing a business partner offers in TheONE MARKETPLACE: a product to buy,
 * a treatment or programme to book, a stay to request.
 *
 * `concerns` are the skin analysis keys it helps with, so a reading can point
 * at the exact product or treatment rather than at a brand.
 */
export type OfferingDoc = {
  _id: ObjectId;
  partnerProfileId: ObjectId;
  kind: "product" | "treatment" | "program" | "stay" | "flight" | "property" | "service";
  title: string;
  description: string;
  /** In the smallest unit (cents, Rappen); null when priced on request. */
  priceCents: number | null;
  currency: string;
  /** e.g. "from", "per night"; shown next to the price. */
  priceNote: string | null;
  imageUrl: string | null;
  /** The product page in the partner's own shop, where it can be bought. */
  url?: string | null;
  concerns: string[];
  published: boolean;
  isTestAccount?: boolean;
  createdAt: Date;
  updatedAt: Date;
};

/**
 * One TheONE skin analysis: the scores and advice, never the photo.
 *
 * The face photo is read once to write this and then discarded; a member who
 * wants a before and after keeps their own photos on their phone.
 */
export type SkinScanDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  language: string;
  overall: number;
  scores: { key: string; score: number; note: string }[];
  summary: string;
  focus: string[];
  morning: string[];
  evening: string[];
  partners: { partnerProfileId: ObjectId; reason: string }[];
  /** The exact products and treatments chosen for this skin. */
  offerings?: { offeringId: ObjectId; reason: string }[];
  seeDoctor: boolean;
  doctorNote: string;
  createdAt: Date;
};

/**
 * One TheONE BODY SCAN: POWER AI's reading of one body photo, plus the
 * weight and waist the member entered. The photo itself stays on the
 * member's iPhone; TheONE keeps only these values.
 */
export type BodyScanDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  language: string;
  overall: number;
  scores: { key: string; score: number; note: string }[];
  summary: string;
  /** How the body changed since the previous scan; empty on the first. */
  change: string;
  focus: string[];
  plan: string[];
  weightKg: number | null;
  waistCm: number | null;
  partners: { partnerProfileId: ObjectId; reason: string }[];
  offerings?: { offeringId: ObjectId; reason: string }[];
  seeDoctor: boolean;
  doctorNote: string;
  createdAt: Date;
};

/**
 * One TheONE LONGEVITY CHECK: the member's answers and POWER AI's reading.
 * Lifestyle and prevention, never a diagnosis.
 */
export type LongevityCheckDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  language: string;
  answers: Record<string, string>;
  note: string;
  score: number;
  pillars: { key: string; score: number; note: string }[];
  summary: string;
  focus: string[];
  plan: { week: number; steps: string[] }[];
  offerings: { offeringId: ObjectId; reason: string }[];
  seeDoctor: boolean;
  doctorNote: string;
  createdAt: Date;
};

/**
 * TheONE AGE: what the member told us to compute it. Only the birth year; the
 * number itself is always computed fresh from their checks and scans.
 */
export type TheoneAgeDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  birthYear: number;
  updatedAt: Date;
};

/**
 * One sentence, everything arranged: the plan POWER AI put together from a
 * member's wish (flight, stay, treatment, products), sent to every partner
 * with one tap once the member says yes.
 */
export type PlanDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  /** The member's own words. */
  wish: string;
  title: string;
  /** When, as the member reads it. */
  when: string;
  startDate: string | null;
  endDate: string | null;
  guests: number | null;
  partnerNoteEn: string;
  partnerNoteDe: string;
  items: { offeringId: ObjectId; note: string }[];
  status: "proposed" | "sent";
  conversations: { partnerName: string; conversationId: string }[];
  createdAt: Date;
  sentAt: Date | null;
};

/** One value from a lab report, exactly as the lab printed it. */
export type LabMarker = {
  /** A known key (vitaminD, hba1c, ldl, ...) for the trend over time, or "other". */
  key: string;
  name: string;
  value: number | null;
  valueText: string;
  unit: string;
  refLow: number | null;
  refHigh: number | null;
  refText: string;
  status: "low" | "normal" | "high" | "unknown";
  note: string;
};

/**
 * TheONE LAB RESULTS: one lab report the member added in TheONE LONGEVITY.
 * Only the values and the reading are kept, never the report's text, names
 * or addresses. Health data (Art. 9 GDPR), on the member's explicit consent.
 */
export type LabReportDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  language: string;
  /** The day the blood was taken, as printed (YYYY-MM-DD), when found. */
  takenAt: string | null;
  markers: LabMarker[];
  summary: string;
  focus: string[];
  seeDoctor: boolean;
  urgent: boolean;
  doctorNote: string;
  createdAt: Date;
};

/** TheONE PREVENTION: what the plan needs and which check-ups the member has done. */
export type PreventionDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  sex: "woman" | "man" | null;
  /** Check-up key → the day it was last done (YYYY-MM-DD). */
  done: Record<string, string>;
  updatedAt: Date;
};

/**
 * TheONE HEALTH overview: averages the member's iPhone computed from Apple
 * Health, with their permission. Never single measurements.
 */
export type HealthSummaryDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  /** Metric → { avg7, avg30, latest, unit }. */
  metrics: Record<string, { avg7: number | null; avg30: number | null; latest: number | null; unit: string }>;
  updatedAt: Date;
};

/** A fitness plan TheONE POWER AI made for the member. */
export type FitnessPlanDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  language: string;
  input: { goal: string; level: string; days: number; place: string; minutes: number; note: string };
  title: string;
  summary: string;
  weeks: {
    week: number;
    focus: string;
    sessions: {
      day: string;
      title: string;
      exercises: { name: string; sets: string; reps: string; rest: string; note: string }[];
      cardio: string;
    }[];
  }[];
  nutrition: string[];
  safety: string;
  createdAt: Date;
};

/** How far a member is in TheONE LONGEVITY COURSE: lesson keys done. */
export type LongevityCourseDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  completed: string[];
  updatedAt: Date;
};

/**
 * A member's home for sale through TheONE REAL ESTATE: what they told us, and
 * the two or three brokers it went to, each with the conversation it opened.
 */
export type PropertySaleDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  propertyType: string;
  city: string;
  country: string;
  rooms: number | null;
  livingArea: number | null;
  plotArea: number | null;
  priceIdeaCents: number | null;
  currency: string;
  description: string;
  timing: "now" | "months" | "exploring";
  offMarket: boolean;
  brokers: { partnerProfileId: ObjectId; name: string; city: string; conversationId: string }[];
  createdAt: Date;
};

/**
 * What a member is looking for through TheONE REAL ESTATE, sent to the two or
 * three best brokers for that place, who answer from their portfolio.
 */
export type PropertySearchDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  propertyTypes: string[];
  city: string;
  country: string;
  minRooms: number | null;
  minLivingArea: number | null;
  budgetCents: number | null;
  currency: string;
  description: string;
  timing: "now" | "months" | "exploring";
  brokers: { partnerProfileId: ObjectId; name: string; city: string; conversationId: string }[];
  createdAt: Date;
};

/** One member's yes or no to one suggestion. A yes both ways is a match. */
export type MatchDecisionDoc = {
  _id: ObjectId;
  fromId: ObjectId;
  toId: ObjectId;
  decision: "like" | "pass";
  createdAt: Date;
};

/**
 * One page view on the public site. Cookieless: `visitorId` is a hash of IP,
 * user agent and the day, salted with HASH_SECRET, so it counts unique
 * visitors per day without storing an IP or recognising anyone tomorrow.
 */
export type PageViewDoc = {
  _id: ObjectId;
  at: Date;
  /** Calendar day in Europe/Vienna, for daily grouping. */
  day: string;
  path: string;
  locale: string;
  visitorId: string;
  /** First view of a visit — sources, countries and devices count these. */
  entry: boolean;
  channel: Channel;
  source: string;
  referrerHost: string | null;
  utmSource: string | null;
  utmMedium: string | null;
  utmCampaign: string | null;
  utmContent: string | null;
  country: string | null;
  city: string | null;
  device: Device;
};

/**
 * One member blocking another. Works both ways once it exists: neither side is
 * suggested to the other in MATCH, and neither can open or write in a chat.
 */
/**
 * TheONE OFFICE: an appointment ("event") or a task with an optional due
 * time ("task"). Times are stored as instants; `timeZone` is where the member
 * meant them, so "10:00" stays 10:00 for them wherever the server runs.
 */
/**
 * James's memory: one thing a member told him that still matters later (a
 * preference, a person, an allergy, a date). He keeps it, uses it in every
 * conversation, and forgets it when they ask.
 */
export type MemoryCategory =
  | "preference"
  | "person"
  | "health"
  | "date"
  | "place"
  | "goal"
  | "other";

export type MemberMemoryDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  /** The fact in one short sentence, in the member's language. */
  text: string;
  category: MemoryCategory;
  createdAt: Date;
  updatedAt: Date;
};

export type AgendaKind = "event" | "task";

export type AgendaItemDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  kind: AgendaKind;
  title: string;
  notes: string | null;
  location: string | null;
  /** Event start, or a task's due time. Null for a task without a date. */
  startsAt: Date | null;
  endsAt: Date | null;
  allDay: boolean;
  timeZone: string;
  /** Minutes before `startsAt` to remind; null for no reminder. */
  remindMinutesBefore: number | null;
  done: boolean;
  doneAt: Date | null;
  source: "member" | "assistant";
  createdAt: Date;
  updatedAt: Date;
};

export type BlockDoc = {
  _id: ObjectId;
  blockerId: ObjectId;
  blockedId: ObjectId;
  createdAt: Date;
};

export const REPORT_REASONS = [
  "harassment",
  "inappropriate",
  "fake_profile",
  "spam",
  "underage",
  "other",
] as const;
export type ReportReason = (typeof REPORT_REASONS)[number];

/** A member reporting another, for the TheONE team to review. */
export type ReportDoc = {
  _id: ObjectId;
  reporterId: ObjectId;
  reportedId: ObjectId;
  context: "match" | "chat";
  conversationId: ObjectId | null;
  reason: ReportReason;
  note: string | null;
  status: "open" | "reviewed";
  createdAt: Date;
};

/** Long-lived, revocable iOS sessions. Only the hash is stored. */
export type RefreshTokenDoc = {
  _id: ObjectId;
  accountId: ObjectId;
  tokenHash: string;
  device: string | null;
  revokedAt: Date | null;
  createdAt: Date;
  expiresAt: Date;
};

/* ========================================================================== *
 * Hashing
 * ========================================================================== */

/**
 * Blocklist and token hashing.
 *
 * Keyed rather than a bare SHA-256: an unsalted hash of an email address is
 * trivially reversible with a dictionary, which would turn the blocklist into a
 * readable list of everyone we rejected.
 *
 * ⚠ Rotating this secret silently invalidates the entire blocklist and every
 * outstanding activation/reset token — previously blocked addresses would hash
 * differently and could apply again. `HASH_SECRET` exists so it can be pinned
 * separately from `SESSION_SECRET`, which you may well want to rotate.
 */
export function keyedHash(value: string): string {
  const secret = process.env.HASH_SECRET ?? process.env.SESSION_SECRET ?? "";
  return createHash("sha256").update(`${secret}:${value}`).digest("hex");
}

/* ========================================================================== *
 * Accessors
 * ========================================================================== */

let indexesReady: Promise<void> | undefined;

async function ensureIndexes(): Promise<void> {
  const db = await getDb();

  await Promise.all([
    db.collection<ApplicationDoc>("applications").createIndexes([
      { key: { status: 1, createdAt: -1 } },
      { key: { email: 1 } },
      { key: { emailHash: 1 } },
      { key: { type: 1, status: 1 } },
    ]),

    db.collection<AccountDoc>("accounts").createIndexes([
      { key: { username: 1 }, unique: true },
      { key: { email: 1 }, unique: true },
      { key: { status: 1 } },
      { key: { invitedByAccountId: 1 } },
      { key: { stripeCustomerId: 1 }, sparse: true },
      { key: { stripeSubscriptionId: 1 }, sparse: true },
    ]),

    db
      .collection<BlocklistDoc>("blocklist")
      .createIndex({ kind: 1, hash: 1 }, { unique: true }),

    db.collection<InvitationDoc>("invitations").createIndexes([
      { key: { code: 1 }, unique: true },
      { key: { inviterAccountId: 1, createdAt: -1 } },
      { key: { invitedEmail: 1 } },
    ]),

    db
      .collection<EntitlementGrantDoc>("entitlementGrants")
      .createIndex({ accountId: 1, createdAt: -1 }),

    db
      .collection<AdminAuditDoc>("adminAuditLog")
      .createIndex({ createdAt: -1 }),

    db.collection<AuthTokenDoc>("authTokens").createIndexes([
      { key: { tokenHash: 1 }, unique: true },
      // Mongo reaps expired tokens on its own; no cleanup job to forget about.
      { key: { expiresAt: 1 }, expireAfterSeconds: 0 },
    ]),

    db.collection<PartnerProfileDoc>("partnerProfiles").createIndexes([
      { key: { accountId: 1 }, unique: true },
      { key: { published: 1, category: 1 } },
      { key: { published: 1, focusArea: 1 } },
      { key: { name: "text", description: "text", city: "text" } },
    ]),

    db
      .collection<SavedPartnerDoc>("savedPartners")
      .createIndex({ accountId: 1, partnerProfileId: 1 }, { unique: true }),

    db
      .collection<ConversationDoc>("conversations")
      .createIndexes([
        { key: { participantIds: 1, lastMessageAt: -1 } },
      ]),

    db
      .collection<MessageDoc>("messages")
      .createIndex({ conversationId: 1, createdAt: 1 }),

    db.collection<AiThreadDoc>("aiThreads").createIndex({ accountId: 1, updatedAt: -1 }),

    db
      .collection<AppointmentRequestDoc>("appointmentRequests")
      .createIndexes([{ key: { accountId: 1, createdAt: -1 } }, { key: { partnerProfileId: 1 } }]),

    db.collection<PageViewDoc>("pageViews").createIndexes([
      { key: { at: -1 } },
      { key: { entry: 1, at: -1 } },
      // Thirteen months, then gone: enough for a year-on-year look, no longer.
      { key: { at: 1 }, expireAfterSeconds: 60 * 60 * 24 * 395, name: "at_ttl" },
    ]),

    db.collection<MatchProfileDoc>("matchProfiles").createIndexes([
      { key: { accountId: 1 }, unique: true },
      { key: { gender: 1, seeking: 1, visible: 1, isTest: 1, birthYear: 1 } },
    ]),

    db.collection<MatchDecisionDoc>("matchDecisions").createIndexes([
      { key: { fromId: 1, toId: 1 }, unique: true },
      { key: { toId: 1, decision: 1 } },
    ]),

    db.collection<SkinScanDoc>("skinScans").createIndex({ accountId: 1, createdAt: -1 }),
    db.collection<BodyScanDoc>("bodyScans").createIndex({ accountId: 1, createdAt: -1 }),
    db.collection<SosDoc>("sosEvents").createIndex({ accountId: 1, createdAt: -1 }),

    db.collection<LongevityCheckDoc>("longevityChecks").createIndex({ accountId: 1, createdAt: -1 }),

    db.collection<LongevityCourseDoc>("longevityCourse").createIndex({ accountId: 1 }, { unique: true }),

    db.collection<TheoneAgeDoc>("theoneAge").createIndex({ accountId: 1 }, { unique: true }),
    db.collection<LabReportDoc>("labReports").createIndex({ accountId: 1, createdAt: -1 }),
    db.collection<PreventionDoc>("prevention").createIndex({ accountId: 1 }, { unique: true }),
    db.collection<HealthSummaryDoc>("healthSummaries").createIndex({ accountId: 1 }, { unique: true }),
    db.collection<FitnessPlanDoc>("fitnessPlans").createIndex({ accountId: 1, createdAt: -1 }),
    db.collection<PlanDoc>("plans").createIndex({ accountId: 1, createdAt: -1 }),

    db.collection<PropertySaleDoc>("propertySales").createIndex({ accountId: 1, createdAt: -1 }),
    db.collection<PropertySearchDoc>("propertySearches").createIndex({ accountId: 1, createdAt: -1 }),

    db.collection<OfferingDoc>("offerings").createIndexes([
      { key: { partnerProfileId: 1, published: 1 } },
      { key: { published: 1, concerns: 1 } },
    ]),

    db.collection<MemberMemoryDoc>("memberMemories").createIndex({ accountId: 1, updatedAt: -1 }),

    db.collection<AgendaItemDoc>("agenda").createIndexes([
      { key: { accountId: 1, kind: 1, startsAt: 1 } },
      { key: { accountId: 1, done: 1 } },
    ]),

    db.collection<BlockDoc>("blocks").createIndexes([
      { key: { blockerId: 1, blockedId: 1 }, unique: true },
      { key: { blockedId: 1 } },
    ]),

    db.collection<ReportDoc>("reports").createIndexes([
      { key: { status: 1, createdAt: -1 } },
      { key: { reportedId: 1 } },
      { key: { reporterId: 1 } },
    ]),

    db.collection<RefreshTokenDoc>("refreshTokens").createIndexes([
      { key: { tokenHash: 1 }, unique: true },
      { key: { accountId: 1 } },
      { key: { expiresAt: 1 }, expireAfterSeconds: 0 },
    ]),
  ]);
}

async function collection<T extends { _id: ObjectId }>(
  name: string,
): Promise<Collection<T>> {
  const db = await getDb();
  indexesReady ??= ensureIndexes();
  await indexesReady;
  return db.collection<T>(name);
}

export const applications = () =>
  collection<ApplicationDoc>("applications");
export const accounts = () => collection<AccountDoc>("accounts");
export const blocklist = () => collection<BlocklistDoc>("blocklist");
export const invitations = () => collection<InvitationDoc>("invitations");
export const entitlementGrants = () =>
  collection<EntitlementGrantDoc>("entitlementGrants");
export const adminAuditLog = () => collection<AdminAuditDoc>("adminAuditLog");
export const authTokens = () => collection<AuthTokenDoc>("authTokens");
export const partnerProfiles = () =>
  collection<PartnerProfileDoc>("partnerProfiles");
export const savedPartners = () => collection<SavedPartnerDoc>("savedPartners");
export const conversations = () => collection<ConversationDoc>("conversations");
export const messages = () => collection<MessageDoc>("messages");
export const aiThreads = () => collection<AiThreadDoc>("aiThreads");
export const skinScans = () => collection<SkinScanDoc>("skinScans");
export const bodyScans = () => collection<BodyScanDoc>("bodyScans");
export const sosEvents = () => collection<SosDoc>("sosEvents");
export const offerings = () => collection<OfferingDoc>("offerings");
export const longevityChecks = () => collection<LongevityCheckDoc>("longevityChecks");
export const longevityCourse = () => collection<LongevityCourseDoc>("longevityCourse");
export const theoneAge = () => collection<TheoneAgeDoc>("theoneAge");
export const labReports = () => collection<LabReportDoc>("labReports");
export const prevention = () => collection<PreventionDoc>("prevention");
export const healthSummaries = () => collection<HealthSummaryDoc>("healthSummaries");
export const fitnessPlans = () => collection<FitnessPlanDoc>("fitnessPlans");
export const plans = () => collection<PlanDoc>("plans");
export const propertySales = () => collection<PropertySaleDoc>("propertySales");
export const propertySearches = () => collection<PropertySearchDoc>("propertySearches");
export const matchProfiles = () => collection<MatchProfileDoc>("matchProfiles");
export const matchDecisions = () => collection<MatchDecisionDoc>("matchDecisions");
export const appointmentRequests = () =>
  collection<AppointmentRequestDoc>("appointmentRequests");
export const refreshTokens = () => collection<RefreshTokenDoc>("refreshTokens");
export const pageViews = () => collection<PageViewDoc>("pageViews");
export const agenda = () => collection<AgendaItemDoc>("agenda");
export const memberMemories = () => collection<MemberMemoryDoc>("memberMemories");
export const blocks = () => collection<BlockDoc>("blocks");
export const reports = () => collection<ReportDoc>("reports");
