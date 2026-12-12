import "server-only";
import { ObjectId } from "mongodb";
import { getBirthYear } from "../age/service";
import { matchProfiles, prevention } from "../db/collections";
import { getMemberProfile } from "../profile/service";
import { LONGEVITY_DOCTORS, type LongevityDoctor } from "./doctors";

/**
 * TheONE PREVENTION: the check-ups that matter at the member's age, when each
 * was last done and when the next is due, with longevity doctors in Germany,
 * Austria, Switzerland and Dubai to book with.
 *
 * Built on the usual European screening programmes and longevity practice,
 * as orientation; the member's doctor decides what is right for them.
 */

type Sex = "woman" | "man";

type Screening = {
  key: string;
  title: string;
  note: string;
  sex?: Sex;
  from: number;
  to?: number;
  /** Months until the next one, by age; null: once is enough. */
  interval: (age: number) => number | null;
  /** Which doctors fit (LongevityDoctor.services). */
  services: string[];
};

export const SCREENINGS: Screening[] = [
  {
    key: "checkup",
    title: "Longevity check-up with blood values",
    note: "Blood pressure, heart, blood values (lipids with ApoB and once Lp(a), HbA1c, vitamin D, ferritin, liver, kidneys, thyroid), weight and waist.",
    from: 18,
    interval: () => 12,
    services: ["checkup", "bloodwork", "longevity", "executive"],
  },
  {
    key: "dental",
    title: "Dental check and professional cleaning",
    note: "Healthy gums protect the heart and vessels as well.",
    from: 18,
    interval: () => 6,
    services: [],
  },
  {
    key: "skin",
    title: "Skin cancer screening",
    note: "The whole skin checked by a dermatologist.",
    from: 35,
    interval: () => 24,
    services: ["skin"],
  },
  {
    key: "eyes",
    title: "Eye check with eye pressure",
    note: "Finds glaucoma and other changes early.",
    from: 40,
    interval: () => 24,
    services: [],
  },
  {
    key: "heart",
    title: "Heart check",
    note: "ECG, heart ultrasound and, where useful, an exercise test or a scan of the arteries.",
    from: 40,
    interval: () => 24,
    services: ["cardio", "executive"],
  },
  {
    key: "colon",
    title: "Colonoscopy",
    note: "The most reliable way to prevent colon cancer; every ten years when the result is clear.",
    from: 50,
    to: 75,
    interval: () => 120,
    services: ["colon"],
  },
  {
    key: "gyn",
    title: "Gynaecological check-up",
    note: "Cervical smear (from 35 with HPV test every three years) and a breast examination.",
    sex: "woman",
    from: 20,
    interval: (age) => (age >= 35 ? 36 : 12),
    services: ["women"],
  },
  {
    key: "mammography",
    title: "Mammography",
    note: "Breast screening every two years.",
    sex: "woman",
    from: 50,
    to: 75,
    interval: () => 24,
    services: ["women"],
  },
  {
    key: "prostate",
    title: "Prostate check",
    note: "Examination, and whether a PSA test makes sense, decided with the doctor.",
    sex: "man",
    from: 45,
    interval: () => 12,
    services: ["men"],
  },
  {
    key: "aorta",
    title: "Ultrasound of the abdominal aorta",
    note: "Once, to rule out a widening of the main artery.",
    sex: "man",
    from: 65,
    interval: () => null,
    services: ["cardio"],
  },
  {
    key: "vaccines",
    title: "Vaccinations",
    note: "Tetanus and diphtheria every ten years; from 60 also flu every autumn, shingles and pneumococci.",
    from: 18,
    interval: (age) => (age >= 60 ? 12 : 120),
    services: [],
  },
];

export type PreventionItem = {
  key: string;
  title: string;
  note: string;
  intervalMonths: number | null;
  lastDone: string | null;
  nextDue: string | null;
  /** due: never done or overdue; soon: within two months; ok: done in time; done: once is enough. */
  status: "due" | "soon" | "ok" | "done";
  services: string[];
};

export type PreventionPlan = {
  birthYear: number | null;
  sex: Sex | null;
  country: LongevityDoctor["country"] | null;
  items: PreventionItem[];
  doctors: LongevityDoctor[];
};

const COUNTRIES: [LongevityDoctor["country"], RegExp][] = [
  ["DE", /deutschland|germany|allemagne|alemania|germania/i],
  ["AT", /österreich|oesterreich|austria|autriche/i],
  ["CH", /schweiz|switzerland|suisse|svizzera|suiza/i],
  ["AE", /dubai|emirate|uae|abu dhabi/i],
];

function countryOf(country: string, city: string): LongevityDoctor["country"] | null {
  const text = `${country} ${city}`;
  return COUNTRIES.find(([, pattern]) => pattern.test(text))?.[0] ?? null;
}

const addMonths = (date: string, months: number) => {
  const d = new Date(`${date}T12:00:00Z`);
  d.setUTCMonth(d.getUTCMonth() + months);
  return d.toISOString().slice(0, 10);
};

export async function getPreventionPlan(accountId: string): Promise<PreventionPlan> {
  const id = new ObjectId(accountId);
  const [doc, birthYear, match, profile] = await Promise.all([
    (await prevention()).findOne({ accountId: id }),
    getBirthYear(accountId),
    (await matchProfiles()).findOne({ accountId: id }, { projection: { gender: 1 } }),
    getMemberProfile(accountId),
  ]);
  const sex: Sex | null = doc?.sex ?? match?.gender ?? null;
  const done = doc?.done ?? {};
  const today = new Date().toISOString().slice(0, 10);
  const soon = addMonths(today, 2);
  const age = birthYear === null ? null : new Date().getUTCFullYear() - birthYear;

  const items: PreventionItem[] =
    age === null
      ? []
      : SCREENINGS.filter(
          (s) => age >= s.from && (s.to === undefined || age <= s.to) && (!s.sex || (sex !== null && s.sex === sex)),
        ).map((s) => {
          const interval = s.interval(age);
          const lastDone = done[s.key] ?? null;
          const nextDue = lastDone === null ? today : interval === null ? null : addMonths(lastDone, interval);
          const status: PreventionItem["status"] =
            nextDue === null ? "done" : nextDue <= today ? "due" : nextDue <= soon ? "soon" : "ok";
          return { key: s.key, title: s.title, note: s.note, intervalMonths: interval, lastDone, nextDue, status, services: s.services };
        });

  const country = profile ? countryOf(profile.country, profile.city) : null;
  // The member's own country first, then the others.
  const doctors = [...LONGEVITY_DOCTORS].sort(
    (a, b) => Number(b.country === country) - Number(a.country === country),
  );
  return { birthYear, sex, country, items, doctors };
}

export async function setPreventionSex(accountId: string, sex: Sex): Promise<void> {
  await (await prevention()).updateOne(
    { accountId: new ObjectId(accountId) },
    { $set: { sex, updatedAt: new Date() }, $setOnInsert: { _id: new ObjectId(), accountId: new ObjectId(accountId), done: {} } },
    { upsert: true },
  );
}

/** Marks a check-up as done on a day (YYYY-MM-DD, not in the future), or clears it with null. */
export async function setPreventionDone(accountId: string, key: string, date: string | null): Promise<boolean> {
  if (!SCREENINGS.some((s) => s.key === key)) return false;
  if (date !== null) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(Date.parse(date))) return false;
    if (date > new Date().toISOString().slice(0, 10) || date < "1950-01-01") return false;
  }
  await (await prevention()).updateOne(
    { accountId: new ObjectId(accountId) },
    {
      ...(date === null ? { $unset: { [`done.${key}`]: "" } } : { $set: { [`done.${key}`]: date } }),
      $currentDate: { updatedAt: true },
      $setOnInsert: { _id: new ObjectId(), accountId: new ObjectId(accountId), sex: null },
    },
    { upsert: true },
  );
  return true;
}
