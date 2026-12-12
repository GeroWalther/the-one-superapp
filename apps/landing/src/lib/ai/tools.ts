import "server-only";
import { ObjectId } from "mongodb";
import type Anthropic from "@anthropic-ai/sdk";
import { appointmentRequests, partnerProfiles } from "../db/collections";
import type { PublicAccount } from "../auth/accounts";
import { getPartner, searchPartners, setSaved } from "../api/partners";
import { getMemberProfile, updateMemberProfile } from "../profile/service";
import { listConversations, listMessages, openConversation, sendMessage } from "../api/chat";
import { matchesFor, suggestionsFor, getOwnMatchProfile } from "../match/service";
import { describe as describeWeather, forecast } from "../weather/service";
import { listSkinScans } from "../skin/service";
import { listBodyScans } from "../body/service";
import { offeringsForAdvice } from "../selection/service";
import { startPropertySale, listPropertySales, startPropertySearch, PROPERTY_TYPES } from "../realestate/service";
import { COURSE, completeLesson, courseProgress, listLongevityChecks } from "../longevity/service";
import { listLabReports } from "../longevity/labs";
import { SCREENINGS, getPreventionPlan, setPreventionDone, setPreventionSex } from "../longevity/prevention";
import { getHealthSummary } from "../health/summary";
import { createFitnessPlan, latestFitnessPlan } from "../health/fitness";
import { getTheoneAge, isValidBirthYear, setBirthYear } from "../age/service";
import { forget, listMemories, MEMORY_CATEGORIES, remember } from "./memory";
import { legalResearch } from "./legal";
import { confirmPlan, proposePlan, type PlanView } from "../plans/service";
import {
  createAgendaItem,
  describeLocal,
  listAgenda,
  updateAgendaItem,
  deleteAgendaItem,
  zonedToUtc,
  type AgendaView,
} from "../agenda/service";

/**
 * The assistant's tools.
 *
 * These are what separate a chatbot from something useful: every answer is
 * grounded in the real partner directory and the member's own enrolment
 * answers, and it can act — save a partner, or actually request an appointment
 * — rather than telling the member to go and do it.
 *
 * Descriptions state *when* to call, not only what the tool does. Recent models
 * are conservative about reaching for tools, and trigger conditions in the
 * description measurably raise the should-call rate.
 */

/** TheONE's areas James opens in the app; the start screen no longer lists them. */
export const APP_AREAS = {
  office: "TheONE OFFICE",
  skin_scan: "TheONE SKIN SCAN",
  body_scan: "TheONE BODY SCAN",
  age: "TheONE AGE",
  marketplace: "TheONE MARKETPLACE",
  match: "TheONE MATCH",
  longevity: "TheONE LONGEVITY",
  health: "TheONE HEALTH",
  hotels: "TheONE HOTEL & RESORTS",
  travel: "TheONE TRAVEL",
  real_estate: "TheONE REAL ESTATE",
  premium: "TheONE PREMIUM",
  sos: "TheONE SOS",
  messages: "Messages",
  profile: "Profile",
} as const;
export type AppArea = keyof typeof APP_AREAS;

export const ASSISTANT_TOOLS: Anthropic.Tool[] = [
  {
    name: "get_messages",
    description:
      "The member's conversations with business partners and TheONE MATCH matches: without conversationId the list (who, last message, unread); with conversationId the latest messages of that conversation, translated into the member's language. Call it when they ask whether someone answered, what a partner wrote, or what is new.",
    input_schema: {
      type: "object",
      properties: { conversationId: { type: "string", description: "From the list, to read one conversation." } },
      additionalProperties: false,
    },
  },
  {
    name: "send_reply",
    description:
      "Sends a message in one of the member's conversations, in their name. Only after the member told you what to answer or said yes to the exact text you proposed in this conversation; never on your own. Write it in their voice, short, in the language the other side reads.",
    input_schema: {
      type: "object",
      properties: {
        conversationId: { type: "string" },
        text: { type: "string", description: "The message as the member will send it." },
      },
      required: ["conversationId", "text"],
      additionalProperties: false,
    },
  },
  {
    name: "get_match",
    description:
      "TheONE MATCH: whether the member has a MATCH profile, how many 100 % fits wait for them, and their mutual matches with the conversation to write in. Call it when they talk about dating, a partner, love, loneliness or MATCH. Never decide for them who to like; open MATCH with open_in_app so they choose themselves.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "get_weather",
    description:
      "Weather now and for the next seven days in a city (the member's city when they name none). Call it when they ask about the weather, what to wear, or plan something outdoors or a trip; then advise briefly what to wear and take along.",
    input_schema: {
      type: "object",
      properties: { city: { type: "string", description: "City, optionally with country. Leave out for the member's own city." } },
      additionalProperties: false,
    },
  },
  {
    name: "update_profile",
    description:
      "Changes the member's own profile when they ask you to: the city and country they live in, and what matters to them in their own words (context). Only what they asked for; confirm in one sentence.",
    input_schema: {
      type: "object",
      properties: {
        city: { type: "string" },
        country: { type: "string" },
        context: { type: "string", description: "What matters to them, their situation and wishes, in their words. Replaces the old text, so keep what still holds." },
      },
      additionalProperties: false,
    },
  },
  {
    name: "legal_research",
    description:
      "Answers a legal question thoroughly: a legal expert looks up the law that applies today (the statute and its sections, current amounts, limits and deadlines, leading court decisions) on the web and explains it. Use it for every legal question that goes beyond the obvious, in any area (rent and property, employment, contracts and clauses in a document they gave you, inheritance, family, companies, consumer rights, travel and flight compensation, health and insurance, fines and authorities), and before you name a provision, a figure or a deadline. Pass the question in full with the facts that matter, and the country. Then give the member the answer in your own words, briefly when spoken; offer the details and the sources if they want them.",
    input_schema: {
      type: "object",
      properties: {
        question: { type: "string", description: "The legal question with the facts that matter, in the member's language." },
        country: { type: "string", description: "The country whose law applies, e.g. Germany, Spain, Switzerland." },
        context: { type: "string", description: "What else matters: their role (tenant, buyer, employee), dates, amounts, the clause in question." },
      },
      required: ["question"],
      additionalProperties: false,
    },
  },
  {
    name: "legal_letter",
    description:
      "Has a legal expert draft a letter the way a lawyer would, for the member to send in their own name: an objection, a notice of termination, a demand with a deadline, a claim (for example flight compensation), a withdrawal, a complaint, a reply to a landlord, an employer, a company or an authority. The expert checks the law that applies today and writes the letter with subject line, the declaration, the legal basis, a deadline as a date and a request for confirmation. Use it whenever the member wants a letter or email with legal weight; call it directly, it checks the law itself, so no legal_research before it. Then put the letter into draft_email unchanged (subject and body), tell them in one or two sentences what it says and how to send it, and offer to put the deadline into TheONE OFFICE.",
    input_schema: {
      type: "object",
      properties: {
        purpose: { type: "string", description: "What the letter must achieve, with all facts: who writes to whom, dates, amounts, contract or reference numbers, what happened." },
        country: { type: "string", description: "The country whose law applies." },
        recipient: { type: "string", description: "Who receives it (name, company, authority), if known." },
        language: { type: "string", description: "The language the letter is written in, if not the recipient's country's." },
      },
      required: ["purpose"],
      additionalProperties: false,
    },
  },
  {
    name: "remember",
    description:
      "Keeps one thing the member told you that will still matter on another day: what they like and dislike, the people in their life (partner, children, parents, assistant, friends, pets) with names, allergies, diet and health matters they shared, birthdays and anniversaries, where they live and travel, their favourite hotels, restaurants and brands, their goals, their schedule and habits. One fact per call, in one short sentence in their language, written so you understand it months later (\"Ihre Tochter Sofia hat am 3. März Geburtstag.\"). Call it quietly whenever they tell you such a thing; do not ask first. When a fact you already have has changed, pass its id in replaces instead of keeping both. Never keep passwords, card or bank numbers, codes, or what they tell you about someone else in confidence.",
    input_schema: {
      type: "object",
      properties: {
        fact: { type: "string", description: "The fact in one short sentence, in the member's language." },
        category: { type: "string", enum: MEMORY_CATEGORIES },
        replaces: { type: "string", description: "The id of a fact you remember that this one updates. The new sentence replaces the old one, so keep in it everything that still holds (\"Ihre Tochter Sofia hat am 5. März Geburtstag.\", not only the date)." },
      },
      required: ["fact", "category"],
      additionalProperties: false,
    },
  },
  {
    name: "forget",
    description:
      "Forgets what the member asks you to forget: one fact by its id, or everything you remember about them when they ask for that (all: true). Confirm in one sentence.",
    input_schema: {
      type: "object",
      properties: {
        id: { type: "string" },
        all: { type: "boolean" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "open_in_app",
    description:
      "Opens one of TheONE's areas in the app for the member: the app opens it as soon as you finish speaking and shows a button under your reply to open it again. The start screen shows only TheONE POWER AI and TheONE SOS, so members reach every area through you. Call it at once when the member wants to go to, start, see or use an area (\"Hautscan\", \"mein Büro\", \"zeig mir MATCH\", \"ich möchte etwas kaufen\"), and when you suggest a scan or a check and they say yes. One area per turn.",
    input_schema: {
      type: "object",
      properties: {
        area: {
          type: "string",
          enum: Object.keys(APP_AREAS),
          description:
            "office: diary, tasks, documents, Joana. skin_scan and body_scan: the camera scans. age: biological age. marketplace: products from the brands TheONE chose. match: TheONE MATCH. longevity: clinics, TheONE LONGEVITY CHECK, TheONE LAB RESULTS (blood values), TheONE PREVENTION (check-ups and longevity doctors), TheONE HEALTH values (sleep, steps, heart from their iPhone and Watch), TheONE FITNESS and the course. health: prevention and health, doctors and clinics. hotels: hotels and resorts. travel: flights and travel. real_estate: buy or sell property. premium: TheONE PREMIUM, TheONE's premium partners from every area. sos: emergency help. messages: their conversations with partners and matches. profile: their profile and settings.",
        },
      },
      required: ["area"],
      additionalProperties: false,
    },
  },
  {
    name: "get_member_profile",
    description:
      "Retrieve this member's own profile: the focus areas, goal, timing, and free-text context they gave when they applied, plus their city and country. Call this at the start of any conversation where personal fit matters — recommendations, health or lifestyle advice, or anything phrased as 'for me'. Do not ask the member to repeat information this returns.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "search_partners",
    description:
      "Search TheONE's verified partner directory. Call this whenever the member needs a service, professional, clinic, hotel, resort, or property — including implicit needs like 'my teeth hurt' or 'I need somewhere to stay in Zurich'. Never recommend a provider from general knowledge: only partners returned by this tool are verified and contactable through the platform.",
    input_schema: {
      type: "object",
      properties: {
        query: {
          type: "string",
          description:
            "Free text describing the need, always in English whatever language the member speaks, e.g. 'dentist', 'longevity clinic', 'spa'. The directory is written in English and German.",
        },
        focusArea: {
          type: "string",
          enum: [
            "health",
            "hotels",
            "property",
            "lifestyle",
            "beauty",
            "wellness",
            "insurance",
          ],
          description: "Narrow to one vertical when the need clearly fits one.",
        },
        city: {
          type: "string",
          description:
            "Restrict to a city, spelled in Latin letters as locals write it (Zurich, Munich, Vienna). Use the member's own city for 'near me' requests.",
        },
      },
      additionalProperties: false,
    },
  },
  {
    name: "get_partner_details",
    description:
      "Full details for one partner, including phone, email, website, and address. Call this before giving a member contact details or proposing an appointment, so the details you pass on are the current ones.",
    input_schema: {
      type: "object",
      properties: {
        partnerId: { type: "string", description: "The partner's id from search_partners." },
      },
      required: ["partnerId"],
      additionalProperties: false,
    },
  },
  {
    name: "save_partner",
    description:
      "Bookmark a partner to the member's saved list. Call this when the member says to save, keep, or remember one.",
    input_schema: {
      type: "object",
      properties: {
        partnerId: { type: "string" },
      },
      required: ["partnerId"],
      additionalProperties: false,
    },
  },
  {
    name: "search_selection",
    description:
      "TheONE MARKETPLACE: the exact products, treatments, programmes and stays that TheONE's business partners offer, with prices. Use it to recommend one specific item rather than a brand. Filter by kind and by the TheONE SKIN SCAN keys an item helps with (hydration, lines, pigmentation, redness, pores, evenness, radiance).",
    input_schema: {
      type: "object",
      properties: {
        kinds: {
          type: "array",
          items: { type: "string", enum: ["product", "treatment", "program", "stay", "flight", "property", "service"] },
        },
        concerns: {
          type: "array",
          items: {
            type: "string",
            enum: ["hydration", "lines", "pigmentation", "redness", "pores", "evenness", "radiance"],
          },
        },
      },
      additionalProperties: false,
    },
  },
  {
    name: "sell_property",
    description:
      "TheONE REAL ESTATE: sends the member's home for sale to the two or three best TheONE brokers for its city, each in a conversation of its own, written in the broker's language. Call it once the member has said they want to sell and you know at least the type, city and country; ask for rooms, living area, plot, price idea and timing in one natural question, but never insist. Read the details back in one sentence and get their yes before you call it.",
    input_schema: {
      type: "object",
      properties: {
        propertyType: { type: "string", enum: [...PROPERTY_TYPES] },
        city: { type: "string" },
        country: { type: "string", description: "In English, e.g. Switzerland, Spain, United Arab Emirates." },
        rooms: { type: "number" },
        livingArea: { type: "number", description: "Square metres." },
        plotArea: { type: "number", description: "Square metres." },
        priceIdea: { type: "number", description: "Whole currency units, e.g. 4500000." },
        currency: { type: "string", description: "ISO code, e.g. CHF, EUR, GBP, AED." },
        description: { type: "string", description: "What makes the home special, in the member's words, translated to English." },
        timing: { type: "string", enum: ["now", "months", "exploring"] },
        offMarket: { type: "boolean", description: "True when the member wants a discreet sale." },
      },
      required: ["propertyType", "city", "country"],
      additionalProperties: false,
    },
  },
  {
    name: "find_property",
    description:
      "TheONE REAL ESTATE, buying: sends what the member is looking for to the two or three best TheONE brokers for that place, who answer in the member's Messages with matching properties from their portfolio, off market ones too. Call it when the member wants a home and the estates shown by search_selection do not already fit, once you know at least the place and country; ask in one natural question for type, rooms, size, budget and what matters most, never insist. Read it back in one sentence and get their yes first.",
    input_schema: {
      type: "object",
      properties: {
        propertyTypes: { type: "array", items: { type: "string", enum: [...PROPERTY_TYPES] } },
        city: { type: "string", description: "City or area, e.g. Küsnacht, Mayfair, Palm Jumeirah." },
        country: { type: "string", description: "In English, e.g. Switzerland, United Kingdom." },
        minRooms: { type: "number" },
        minLivingArea: { type: "number", description: "Square metres." },
        budget: { type: "number", description: "Upper limit in whole currency units." },
        currency: { type: "string", description: "ISO code, e.g. CHF, EUR, GBP, AED." },
        description: { type: "string", description: "What matters to the member, in their words, translated to English." },
        timing: { type: "string", enum: ["now", "months", "exploring"] },
      },
      required: ["city", "country"],
      additionalProperties: false,
    },
  },
  {
    name: "get_property_sales",
    description:
      "The member's homes for sale through TheONE REAL ESTATE and which brokers each went to. Call it when they ask how their sale is going or mention selling again.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "complete_course_lesson",
    description:
      "Marks one TheONE LONGEVITY COURSE lesson as done for the member, after you have taught it and given its task. Lessons: mindset, sleep, nutrition, movement, stress, supplements, connection, prevention.",
    input_schema: {
      type: "object",
      properties: {
        lesson: {
          type: "string",
          enum: ["mindset", "sleep", "nutrition", "movement", "stress", "supplements", "connection", "prevention"],
        },
      },
      required: ["lesson"],
      additionalProperties: false,
    },
  },
  {
    name: "get_longevity_check",
    description:
      "The member's latest TheONE LONGEVITY CHECK results: longevity score and six pillars (sleep, stress, movement, nutrition, connection, prevention) 0 to 100 where higher is better, focus, a four week plan, and the exact clinic programmes and products picked for them. Call this whenever the member talks about energy, sleep, stress, ageing, health or living longer, or has just done the check.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "get_lab_results",
    description:
      "The member's TheONE LAB RESULTS: the lab reports they added in TheONE LONGEVITY, newest first, each value exactly as the lab printed it with its range, status and a plain explanation, and every known value over time (trends). Call this whenever the member asks about their blood values, a lab result, vitamin D, cholesterol, blood sugar, iron, thyroid or similar, or what their values mean.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "get_prevention_plan",
    description:
      "The member's TheONE PREVENTION plan: the check-ups that matter at their age and sex (longevity check-up with blood values, dentist, skin, eyes, heart, colonoscopy, gynaecology, mammography, prostate, vaccinations), when each was last done, when the next is due, and longevity doctors and clinics TheONE recommends in Germany, Austria, Switzerland and Dubai, the member's own country first. Call this whenever the member talks about check-ups, screenings, prevention, a doctor for a check-up, or what they should have examined.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "update_prevention",
    description:
      "Updates the member's TheONE PREVENTION when they tell you about it in conversation: a check-up they had (key and the date it was done, YYYY-MM-DD; if they only say the month, use the 1st; never a date in the future), whether they are a woman or a man, or their birth year. Only what they told you; ask the date if you do not know it. Afterwards call get_prevention_plan and tell them when that check-up is due next.",
    input_schema: {
      type: "object",
      properties: {
        key: {
          type: "string",
          enum: ["checkup", "dental", "skin", "eyes", "heart", "colon", "gyn", "mammography", "prostate", "aorta", "vaccines"],
          description: "checkup: longevity check-up with blood values; dental: dentist and cleaning; skin: skin cancer screening; eyes: eye check with eye pressure; heart: heart check with ECG and ultrasound; colon: colonoscopy; gyn: gynaecology; mammography; prostate; aorta: abdominal aorta ultrasound; vaccines: vaccination status.",
        },
        done: { type: "string", description: "The date the check-up was done, YYYY-MM-DD." },
        sex: { type: "string", enum: ["woman", "man"] },
        birth_year: { type: "integer" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "get_health_overview",
    description:
      "The member's TheONE HEALTH values in TheONE LONGEVITY, read from their iPhone and Watch (only if they connected it): 7 and 30 day averages and the latest value of steps, sleep hours, resting heart rate, heart rate variability (HRV), VO2max, active energy and weight. Call it whenever the member talks about sleep, energy, fitness, steps, heart, stress, recovery, weight or training, so your advice uses their real values.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "get_fitness_plan",
    description:
      "The member's latest TheONE FITNESS: goal, four weeks of sessions with exercises, sets, reps and rest, cardio, nutrition points. Call it when they ask about their training, today's workout, or want to change the plan.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "create_fitness_plan",
    description:
      "Makes the member a TheONE FITNESS (four weeks, to lose weight, build muscle or both), personal to their age, TheONE BODY SCAN, TheONE HEALTH values and blood values, and shows it in TheONE LONGEVITY. Takes about a minute. Call it when the member wants a training or fitness plan, to lose weight with exercise or to build muscle. Ask only what you do not know yet, in one natural question: the goal, how many days a week and where they train (gym, home, outdoor); assume intermediate level and 45 minutes unless they say otherwise. Then call it, and afterwards tell them the plan in two or three sentences and offer to open it with open_in_app (longevity).",
    input_schema: {
      type: "object",
      properties: {
        goal: { type: "string", enum: ["lose", "muscle", "both"] },
        level: { type: "string", enum: ["beginner", "intermediate", "advanced"] },
        days: { type: "integer", minimum: 2, maximum: 6 },
        place: { type: "string", enum: ["gym", "home", "outdoor"] },
        minutes: { type: "integer", minimum: 20, maximum: 120 },
        note: { type: "string", description: "Anything else that matters: injuries, pain, preferences, equipment, in the member's words." },
        language: { type: "string", description: "The language the member speaks, e.g. de, en, ja." },
      },
      required: ["goal", "level", "days", "place", "minutes"],
      additionalProperties: false,
    },
  },
  {
    name: "get_theone_age",
    description:
      "The member's TheONE AGE: their biological age as one number, computed from their calendar age, their latest TheONE LONGEVITY CHECK and their latest TheONE SKIN SCAN, with how many years younger or older that is, the levers (pillars or skin) that would win back the most years, the target TheONE AGE once those are pulled, and the history over time. Call this whenever the member asks how old they really are, about their biological age, about ageing or looking or feeling younger, or after they have done a check or scan.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "get_skin_analysis",
    description:
      "The member's latest TheONE SKIN SCAN results (face scans): scores 0 to 100 where higher is better, focus areas, routine, and the business partners suggested with them. Call this whenever the member talks about their skin, looking younger or more radiant, or has just done a scan.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "get_body_scans",
    description:
      "The member's TheONE BODY SCANS (body photos read by TheONE POWER AI, photos stay on their iPhone): newest first, with scores 0 to 100 where higher is better (posture, lightness, contour, tone, skin, vitality), what changed since the last scan, weight and waist when they entered them, their plan, and suggested products and partners. Call this whenever the member talks about their body, a detox cure, losing weight, eating healthier, bloating, fitness or how they look, or has just done a body scan.",
    input_schema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "request_appointment",
    description:
      "Request an appointment with a partner on the member's behalf. This opens an in-app conversation and messages the partner directly. Only call this after the member has clearly agreed to being put in touch — never speculatively, and never without naming which partner you are contacting.",
    input_schema: {
      type: "object",
      properties: {
        partnerId: { type: "string" },
        summary: {
          type: "string",
          description:
            "What the member needs, in one or two sentences, written for the partner to read. Write it in the partner's language (German for a partner in a German-speaking country, otherwise English), never in the member's language if that differs, and if the member speaks another language, say which, so the partner can prepare.",
        },
        preferredTiming: {
          type: "string",
          description:
            "The member's stated availability, if they gave any, in the partner's language (German or English), like the summary.",
        },
        memberLanguage: {
          type: "string",
          description:
            "The language the member speaks with you, named in English (\"Japanese\"), so the partner can prepare.",
        },
      },
      required: ["partnerId", "summary"],
      additionalProperties: false,
    },
  },
  {
    name: "propose_plan",
    description:
      "TheONE WISH: shows the member one complete plan as a card: everything their wish needs from TheONE's business partners at once (for example flight, hotel or resort stay, spa treatment or programme, and products), with one button to request it all. Call it whenever the member states a wish that needs more than one partner, such as a trip, a weekend to recover, a getaway, an event: first find the exact items with search_selection (one per need), then call this right away instead of describing the options. Nothing is sent to anyone by this tool.",
    input_schema: {
      type: "object",
      properties: {
        wish: { type: "string", description: "The member's wish in their own words." },
        title: { type: "string", description: "A short, warm title for the plan in the member's language (\"Dein Erholungswochenende am Meer\")." },
        when: { type: "string", description: "When, as the member reads it, in their language (\"12. bis 14. Dezember\")." },
        startDate: { type: "string", description: "First day, YYYY-MM-DD, if known." },
        endDate: { type: "string", description: "Last day, YYYY-MM-DD, if known." },
        guests: { type: "integer", description: "How many people, if known." },
        partnerNoteEn: { type: "string", description: "One or two sentences for the partners in English: what the member wants and anything they should prepare." },
        partnerNoteDe: { type: "string", description: "The same note in German, for partners in German-speaking countries." },
        items: {
          type: "array",
          description: "Up to six exact items from search_selection, in the order they happen.",
          items: {
            type: "object",
            properties: {
              offeringId: { type: "string" },
              note: { type: "string", description: "One short line in the member's language on why it fits or when it happens." },
            },
            required: ["offeringId", "note"],
            additionalProperties: false,
          },
        },
      },
      required: ["wish", "title", "when", "partnerNoteEn", "partnerNoteDe", "items"],
      additionalProperties: false,
    },
  },
  {
    name: "confirm_plan",
    description:
      "Sends the plan from propose_plan to every partner in it at once, each in their own conversation. Only call this after the member has clearly said yes to that plan in this conversation (\"ja, mach das\", \"book it all\"); the member can also tap the button on the card, which does the same.",
    input_schema: {
      type: "object",
      properties: { planId: { type: "string" } },
      required: ["planId"],
      additionalProperties: false,
    },
  },
  {
    name: "add_to_calendar",
    description:
      "TheONE OFFICE: puts an appointment (kind event) or a task or reminder (kind task) into the member's calendar, which the app also writes to their iPhone calendar and reminders. Call it right away, without asking first, whenever the member asks you to note, remember, schedule or remind them of something (\"trag mir ein\", \"erinnere mich\", \"remind me\", \"put it in my calendar\"), and whenever an appointment with a fixed date and time is agreed in this conversation. For a request to a partner that has no confirmed time yet, offer a task to follow up instead. Read dates from the calendar in your instructions, never work them out. Times are the member's local time.",
    input_schema: {
      type: "object",
      properties: {
        kind: { type: "string", enum: ["event", "task"], description: "event: something at a time (appointment, dinner, call, flight). task: something to do, optionally by a date." },
        title: { type: "string", description: "Short title in the member's language (\"Dr. Weber, Hautarzt\", \"Versicherung kündigen\")." },
        date: { type: "string", description: "YYYY-MM-DD. Required for an event; for a task the day it is due, if any." },
        time: { type: "string", description: "HH:MM, 24 hour, member's local time. Leave out for an all-day event or a task without a time." },
        durationMinutes: { type: "integer", description: "Event length in minutes, if known. Default 60." },
        location: { type: "string", description: "Address or place, if known." },
        notes: { type: "string", description: "Anything worth having at hand: phone number, what to bring, booking reference." },
        remindMinutesBefore: { type: "integer", description: "When to remind, in minutes before. Defaults: 60 for an event with a time, at the due time for a task. Use what the member asks for (\"einen Tag vorher\" is 1440)." },
      },
      required: ["kind", "title"],
      additionalProperties: false,
    },
  },
  {
    name: "get_calendar",
    description:
      "TheONE OFFICE: the member's upcoming appointments and open tasks, with their ids. Call it when the member asks what is coming up, whether they are free, what they still have to do, before suggesting a time, and before changing or ticking off an item.",
    input_schema: {
      type: "object",
      properties: {
        days: { type: "integer", description: "How many days ahead to look. Default 14." },
      },
      additionalProperties: false,
    },
  },
  {
    name: "update_calendar_item",
    description:
      "TheONE OFFICE: changes one item from get_calendar: tick a task off (done true), move it (date, time), or remove it (remove true). Only for what the member asked for in this conversation. The app updates the iPhone calendar too.",
    input_schema: {
      type: "object",
      properties: {
        id: { type: "string", description: "The id from get_calendar." },
        done: { type: "boolean" },
        date: { type: "string", description: "New day, YYYY-MM-DD." },
        time: { type: "string", description: "New time, HH:MM." },
        title: { type: "string" },
        remove: { type: "boolean", description: "Delete the item." },
      },
      required: ["id"],
      additionalProperties: false,
    },
  },
  {
    name: "draft_email",
    description:
      "Show the member an email you wrote for them, as a card they can edit and then send from their own phone with their own email address. Call it whenever the member asks you to write, answer, reply to or send an email to anyone, straight away and without announcing it first. You never send it yourself: the member reads it, changes it if they like, and sends it. Write it in their voice and sign it with their first name. Write it in the language the recipient reads; when you do not know, use the member's language. If the member wants changes, call this tool again with the full revised email.",
    input_schema: {
      type: "object",
      properties: {
        toName: {
          type: "string",
          description: "The recipient's name as the member said it (\"Anna\", \"Dr. Weber\"). The app looks it up in the member's contacts.",
        },
        toEmail: {
          type: "string",
          description:
            "The recipient's email address, only if the member gave it or it is in this conversation. Never guess or invent an address; leave it out instead.",
        },
        subject: { type: "string", description: "A short, natural subject line." },
        body: {
          type: "string",
          description: "The full email text, from greeting to signature, as plain text with line breaks. No markdown.",
        },
      },
      required: ["subject", "body"],
      additionalProperties: false,
    },
  },
];

/** The fields of an email the assistant drafted, as the app receives them. */
export type EmailDraft = { toName?: string; toEmail?: string; subject: string; body: string };

const EMAIL_ADDRESS = /^[^\s@<>(),;:"]+@[^\s@<>(),;:"]+\.[^\s@<>(),;:"]{2,}$/;

/**
 * Cleans the draft_email input. The assistant's own text has dashes swapped
 * for commas while it streams; the email is written for the member to send,
 * so it gets the same treatment, and an address that is not one is dropped
 * rather than prefilled.
 */
export function emailDraftFrom(input: Record<string, unknown>): EmailDraft | null {
  const text = (value: unknown, max: number) =>
    typeof value === "string" ? value.replace(/\s*[–—]\s*/g, ", ").trim().slice(0, max) : "";
  const subject = text(input.subject, 200);
  const body = text(input.body, 6000);
  if (!subject || !body) return null;
  const toName = text(input.toName, 120);
  const toEmail = typeof input.toEmail === "string" ? input.toEmail.trim() : "";
  return {
    subject,
    body,
    ...(toName ? { toName } : {}),
    ...(EMAIL_ADDRESS.test(toEmail) && toEmail.length <= 254 ? { toEmail } : {}),
  };
}

export type ToolResult = {
  content: string;
  isError?: boolean;
  /** A plan for the app to show as a card (propose_plan, confirm_plan). */
  plan?: PlanView;
  /** A calendar item added or changed, for the app to show and to write to the iPhone. */
  agenda?: AgendaView;
  /** A calendar item removed, so the app takes it off the iPhone too. */
  agendaRemoved?: string;
  /** An area of TheONE for the app to open (open_in_app). */
  open?: AppArea;
};

/** Where the member is, for the times they speak in. */
export type ToolContext = { timeZone: string };

function agendaLine(item: AgendaView): string {
  const when = item.startsAt
    ? describeLocal(new Date(item.startsAt), item.timeZone, item.allDay)
    : "no date";
  return `id ${item.id} | ${item.kind}${item.done ? " (done)" : ""} | ${item.title} | ${when}${item.location ? ` | ${item.location}` : ""}`;
}

/** Partner countries whose businesses read German; everyone else gets English. */
const GERMAN_SPEAKING = new Set([
  "germany", "deutschland", "austria", "österreich", "switzerland", "schweiz",
  "liechtenstein", "luxembourg", "luxemburg",
]);

/** Latin letters, digits, punctuation, symbols and spaces only. */
const LATIN_ONLY = /^[\p{Script=Latin}\p{N}\p{P}\p{S}\p{Z}\s]*$/u;

export async function runAssistantTool(
  name: string,
  input: Record<string, unknown>,
  account: PublicAccount,
  context: ToolContext = { timeZone: "Europe/Berlin" },
): Promise<ToolResult> {
  const accountId = new ObjectId(account.id);

  try {
    switch (name) {
      case "get_member_profile": {
        /* Prefers what the member has since edited over what they wrote at
           enrolment. Someone who moves to Munich and updates their profile must
           not keep being sent to clinics in Zurich. */
        const profile = await getMemberProfile(account.id);

        if (!profile) {
          return {
            content: JSON.stringify({
              displayName: account.displayName,
              note: "No profile on file for this account.",
            }),
          };
        }

        return {
          content: JSON.stringify({
            displayName: profile.displayName,
            city: profile.city || null,
            country: profile.country || null,
            focusAreas: profile.focusAreas,
            goal: profile.goal,
            context: profile.context || null,
            source: profile.edited ? "profile" : "enrolment answers",
          }),
        };
      }

      case "search_partners": {
        const partners = await searchPartners({
          accountId,
          query: typeof input.query === "string" ? input.query : undefined,
          focusArea:
            typeof input.focusArea === "string" ? input.focusArea : undefined,
          city: typeof input.city === "string" ? input.city : undefined,
          limit: 12,
        });

        if (partners.length === 0) {
          return {
            content:
              "No verified partners matched. Tell the member plainly that TheONE has no verified partner for this need yet rather than suggesting one from outside the network.",
          };
        }

        return { content: JSON.stringify(partners) };
      }

      case "get_partner_details": {
        const partner = await getPartner({
          accountId,
          partnerId: String(input.partnerId ?? ""),
        });
        if (!partner) {
          return {
            content:
              "No partner with that id. The id may be from an earlier turn, which is not preserved. Call search_partners now and use the exact `id` it returns.",
            isError: true,
          };
        }
        return { content: JSON.stringify(partner) };
      }

      case "save_partner": {
        const ok = await setSaved({
          accountId,
          partnerId: String(input.partnerId ?? ""),
          saved: true,
        });
        return ok
          ? { content: "Saved to the member's list." }
          : { content: "No such partner.", isError: true };
      }

      case "search_selection": {
        const items = await offeringsForAdvice({
          accountId: account.id,
          kinds: Array.isArray(input.kinds) ? (input.kinds as never[]) : undefined,
          concerns: Array.isArray(input.concerns) ? (input.concerns as string[]) : undefined,
          limit: 30,
        });
        if (items.length === 0) return { content: "Nothing in TheONE MARKETPLACE matches yet." };
        return {
          content: JSON.stringify(
            items.map((o) => ({
              id: o.id,
              kind: o.kind,
              title: o.title,
              partner: o.partner,
              helpsWith: o.concerns,
              boughtIn: o.url ? "the brand's own shop, from the product page in TheONE MARKETPLACE" : "a request to the business partner",
              price: o.priceCents === null ? "on request" : `${(o.priceCents / 100).toFixed(0)} ${o.currency}${o.priceNote ? " " + o.priceNote : ""}`,
              about: o.description,
            })),
          ),
        };
      }

      case "sell_property": {
        const result = await startPropertySale({
          accountId: account.id,
          displayName: account.displayName,
          property: input as never,
        });
        if (!result.ok) {
          const why = {
            invalid: "Missing or unclear type, city or country. Ask the member for it.",
            limit: "Five sales a day is the limit; it can be sent again tomorrow.",
            no_brokers: "TheONE has no broker for this place yet. Tell the member plainly and offer to look again soon.",
          }[result.reason];
          return { content: why, isError: result.reason === "invalid" };
        }
        return {
          content: `Sent. Brokers reached, each with its own chat in the member's Messages: ${result.sale.brokers
            .map((b) => `${b.name} (${b.city})`)
            .join(", ")}. Tell the member who they are and that they will reply there.`,
        };
      }

      case "find_property": {
        const result = await startPropertySearch({
          accountId: account.id,
          displayName: account.displayName,
          wish: input as never,
        });
        if (!result.ok) {
          const why = {
            invalid: "Missing place or country. Ask the member for it.",
            limit: "Five searches a day is the limit; it can be sent again tomorrow.",
            no_brokers: "TheONE has no broker for this place yet. Tell the member plainly and offer to look again soon.",
          }[result.reason];
          return { content: why, isError: result.reason === "invalid" };
        }
        return {
          content: `Sent. Brokers reached, each with its own chat in the member's Messages: ${result.search.brokers
            .map((b) => `${b.name} (${b.city})`)
            .join(", ")}. Tell the member they will send matching properties from their portfolio there.`,
        };
      }

      case "get_property_sales": {
        const sales = await listPropertySales(account.id);
        if (sales.length === 0) return { content: "No home for sale yet." };
        return { content: JSON.stringify(sales.slice(0, 5)) };
      }

      case "complete_course_lesson": {
        const done = await completeLesson(account.id, String(input.lesson ?? ""));
        if (!done) return { content: "Unknown lesson.", isError: true };
        return { content: `Recorded. Lessons done: ${done.join(", ")} (of 8).` };
      }

      case "get_longevity_check": {
        const checks = await listLongevityChecks(account.id, 3);
        const course = { lessons: COURSE, completed: await courseProgress(account.id) };
        if (checks.length === 0) {
          return {
            content:
              "No TheONE LONGEVITY CHECK yet. Offer one: the member finds it in TheONE LONGEVITY on the start screen, thirteen quick questions.",
          };
        }
        // TheONE LONGEVITY CHECK is meant to be repeated every three months.
        const nextCheckDue = new Date(Date.parse(checks[0].createdAt) + 90 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
        return { content: JSON.stringify({ checks, course, nextCheckDue }) };
      }

      case "get_lab_results": {
        const { reports, trends } = await listLabReports(account.id);
        if (reports.length === 0) {
          return {
            content:
              "No TheONE LAB RESULTS yet. Offer it: the member adds a lab report (photo, scan or PDF) in TheONE LONGEVITY and gets every value explained, with the trend over the years. Offer to open it with open_in_app (longevity).",
          };
        }
        return {
          content:
            JSON.stringify({ reports: reports.slice(0, 3), trends }) +
            "\nExplain values exactly as given here, never change a number, unit or range. Never diagnose; when seeDoctor or urgent is set, say so clearly.",
        };
      }

      case "get_prevention_plan": {
        const plan = await getPreventionPlan(account.id);
        if (plan.birthYear === null || plan.sex === null) {
          return {
            content:
              "TheONE PREVENTION needs the member's birth year and whether they are a woman or a man. It is in TheONE LONGEVITY: offer to open it with open_in_app (longevity), where they enter both once.",
          };
        }
        return {
          content:
            JSON.stringify(plan) +
            "\nDoctors here are recommendations TheONE researched, not TheONE partners: say \"empfohlen von TheONE\" and give the website; the member books there. Orientation only, the member's own doctor decides.",
        };
      }

      case "update_prevention": {
        const changed: string[] = [];
        if (input.sex === "woman" || input.sex === "man") {
          await setPreventionSex(account.id, input.sex);
          changed.push("sex");
        }
        if (input.birth_year !== undefined) {
          if (!isValidBirthYear(input.birth_year)) return { content: "That birth year is not valid. Ask again.", isError: true };
          await setBirthYear(account.id, input.birth_year);
          changed.push("birth year");
        }
        if (input.key !== undefined) {
          const key = String(input.key);
          if (!SCREENINGS.some((s) => s.key === key) || typeof input.done !== "string") {
            return { content: "Give the check-up and the date it was done (YYYY-MM-DD).", isError: true };
          }
          const ok = await setPreventionDone(account.id, key, input.done);
          if (!ok) return { content: "That date is not valid: it must be a real date, not in the future. Ask the member again.", isError: true };
          changed.push(`${input.key} done on ${input.done}`);
        }
        if (changed.length === 0) return { content: "Nothing to update: give a check-up with its date, the sex or the birth year.", isError: true };
        return { content: `Saved in TheONE PREVENTION: ${changed.join(", ")}. Now call get_prevention_plan and tell the member what is due next.` };
      }

      case "get_health_overview": {
        const summary = await getHealthSummary(account.id);
        if (!summary) {
          return {
            content:
              "The member has not connected TheONE HEALTH yet. Offer it: in TheONE LONGEVITY they connect their iPhone once, then you see their sleep, steps, heart and fitness and can coach with real values. Offer to open it with open_in_app (longevity).",
          };
        }
        return { content: JSON.stringify(summary) };
      }

      case "get_fitness_plan": {
        const plan = await latestFitnessPlan(account.id);
        if (!plan) return { content: "No TheONE FITNESS yet. Offer to make one (create_fitness_plan)." };
        return { content: JSON.stringify(plan) };
      }

      case "create_fitness_plan": {
        const result = await createFitnessPlan({
          account,
          goal: input.goal,
          level: input.level,
          days: input.days,
          place: input.place,
          minutes: input.minutes,
          note: input.note,
          language: input.language,
        });
        if (!result.ok) {
          return {
            content:
              result.reason === "too_many"
                ? "Enough plans for today; offer to adjust the latest one in conversation instead."
                : "The plan could not be made right now. Apologise briefly and offer to try again in a moment.",
            isError: true,
          };
        }
        return {
          content:
            JSON.stringify(result.plan) +
            "\nThe plan is saved and shown in TheONE LONGEVITY. Summarise it in two or three sentences and offer to open it with open_in_app (longevity).",
        };
      }

      case "get_theone_age": {
        const age = await getTheoneAge(account.id);
        if (age.status === "needsBirthYear") {
          return {
            content:
              "TheONE AGE does not know the member's birth year yet. Ask for it, then tell them to open TheONE AGE on the start screen and enter it there.",
          };
        }
        if (age.status === "needsData") {
          return {
            content:
              "TheONE AGE needs a TheONE LONGEVITY CHECK or a TheONE SKIN SCAN first. Offer the check (TheONE LONGEVITY on the start screen) or the scan (the button next to the microphone).",
          };
        }
        return { content: JSON.stringify(age) };
      }

      case "get_skin_analysis": {
        const scans = await listSkinScans(account.id, 3);
        if (scans.length === 0) {
          return {
            content:
              "No TheONE SKIN SCAN yet. Recommend one and offer to open it for them with open_in_app (skin_scan).",
          };
        }
        return { content: JSON.stringify(scans) };
      }

      case "get_body_scans": {
        const scans = await listBodyScans(account.id, 6);
        if (scans.length === 0) {
          return {
            content:
              "No TheONE BODY SCAN yet. Offer one: the member opens TheONE BODY SCAN on the start screen, takes one photo in fitted sports clothing, and can repeat it every week to see the change.",
          };
        }
        return { content: JSON.stringify(scans) };
      }

      case "request_appointment": {
        const partner = await getPartner({
          accountId,
          partnerId: String(input.partnerId ?? ""),
        });
        /* The likeliest cause is an ID carried over from an earlier turn, which
           the thread does not preserve. Say what to do about it — a bare "no
           such partner" reads as "this partner does not exist" and has been
           enough to make the assistant retract a correct recommendation. */
        if (!partner) {
          return {
            content:
              "No partner with that id. The id may be from an earlier turn, which is not preserved. Call search_partners now and use the exact `id` it returns.",
            isError: true,
          };
        }

        const summary = String(input.summary ?? "").trim();
        if (!summary) {
          return { content: "A summary is required.", isError: true };
        }

        const preferredTiming =
          typeof input.preferredTiming === "string" && input.preferredTiming
            ? input.preferredTiming
            : null;

        /* A member abroad may speak no English, but the clinic reading this
           has to understand it. Partners work in German or English, so text
           in another script is turned back to be written again. */
        const partnerLanguage = GERMAN_SPEAKING.has(partner.country.trim().toLowerCase())
          ? "German"
          : "English";
        if (!LATIN_ONLY.test(summary) || (preferredTiming && !LATIN_ONLY.test(preferredTiming))) {
          return {
            content: `Nothing was sent. The partner reads ${partnerLanguage}: write summary and preferredTiming in ${partnerLanguage}, set memberLanguage, and call request_appointment again. Keep talking to the member in their own language.`,
            isError: true,
          };
        }
        const memberLanguage =
          typeof input.memberLanguage === "string" ? input.memberLanguage.trim().slice(0, 40) : "";

        await (
          await appointmentRequests()
        ).insertOne({
          _id: new ObjectId(),
          accountId,
          partnerProfileId: new ObjectId(partner.id),
          summary,
          preferredTiming,
          status: "requested",
          createdAt: new Date(),
        });

        /* Reach the partner where they already are — an in-app message they
           will see, rather than a record only we can read. */
        const conversationId = await openConversation({
          accountId,
          counterpartId: partner.accountId,
        });

        if (conversationId) {
          await sendMessage({
            conversationId,
            accountId,
            body: [
              `Appointment request from ${account.displayName}:`,
              summary,
              preferredTiming ? `Preferred timing: ${preferredTiming}` : null,
              memberLanguage && !/^(english|german|deutsch)$/i.test(memberLanguage)
                ? `The member speaks ${memberLanguage}.`
                : null,
            ]
              .filter(Boolean)
              .join("\n\n"),
          });
        }

        return {
          content: `Request sent to ${partner.name}. They have been messaged in the app and will reply there. Their direct line is ${partner.contactPhone}.`,
        };
      }

      case "propose_plan": {
        const outcome = await proposePlan({
          account,
          wish: input.wish,
          title: input.title,
          when: input.when,
          startDate: input.startDate,
          endDate: input.endDate,
          guests: input.guests,
          partnerNoteEn: input.partnerNoteEn,
          partnerNoteDe: input.partnerNoteDe,
          items: input.items,
        });
        if (!outcome.ok) return { content: outcome.message, isError: true };
        return {
          content: JSON.stringify({
            shown: true,
            planId: outcome.plan.id,
            when: outcome.plan.when,
            note:
              "The member now sees this plan as a card with every item, the prices and one button to request it all. The dates on the card are the field when above; if you mention dates, use exactly these. Do not list the items again. In one or two warm sentences say what you put together and ask whether you should send it to everyone. If they say yes in words, call confirm_plan with this planId.",
          }),
          plan: outcome.plan,
        };
      }

      case "confirm_plan": {
        const plan = await confirmPlan(account, String(input.planId ?? ""));
        if (!plan) return { content: "No such plan. Use the planId from propose_plan.", isError: true };
        return {
          content: `Sent. ${plan.conversations.map((c) => c.partnerName).join(", ") || "No partner"} received the request in the app and will reply there. Products are bought in the brand's shop from the card.`,
          plan,
        };
      }

      case "add_to_calendar": {
        const kind = input.kind === "task" ? "task" : "event";
        const title = typeof input.title === "string" ? input.title.replace(/\s*[–—]\s*/g, ", ").trim().slice(0, 200) : "";
        if (!title) return { content: "A title is required.", isError: true };
        const date = typeof input.date === "string" ? input.date.trim() : "";
        const time = typeof input.time === "string" && input.time.trim() ? input.time.trim() : null;
        if (kind === "event" && !date) {
          return { content: "An event needs a date. Ask the member when, or add it as a task.", isError: true };
        }
        const startsAt = date ? zonedToUtc(date, time, context.timeZone) : null;
        if (date && !startsAt) {
          return { content: "date must be YYYY-MM-DD and time HH:MM.", isError: true };
        }
        const minutes = Number.isInteger(input.durationMinutes) ? Math.min(Math.max(Number(input.durationMinutes), 5), 60 * 24 * 14) : 60;
        const allDay = Boolean(startsAt) && !time;
        const item = await createAgendaItem(
          accountId,
          {
            kind,
            title,
            notes: typeof input.notes === "string" ? input.notes.slice(0, 2000) : null,
            location: typeof input.location === "string" ? input.location.slice(0, 200) : null,
            startsAt: startsAt?.toISOString() ?? null,
            endsAt: startsAt && kind === "event" && !allDay ? new Date(startsAt.getTime() + minutes * 60000).toISOString() : null,
            allDay,
            timeZone: context.timeZone,
            remindMinutesBefore: Number.isInteger(input.remindMinutesBefore)
              ? Math.min(Math.max(Number(input.remindMinutesBefore), 0), 60 * 24 * 14)
              : undefined,
          },
          "assistant",
        );
        return {
          content: `Added to TheONE OFFICE and the member's iPhone: ${agendaLine(item)}. Confirm it in one short sentence with the day and time.`,
          agenda: item,
        };
      }

      case "get_calendar": {
        const days = Number.isInteger(input.days) ? Math.min(Math.max(Number(input.days), 1), 366) : 14;
        const items = await listAgenda(accountId, {
          from: new Date(Date.now() - 12 * 3600 * 1000),
          to: new Date(Date.now() + days * 24 * 3600 * 1000),
        });
        const open = items.filter((item) => !item.done);
        if (open.length === 0) return { content: `Nothing in TheONE OFFICE for the next ${days} days and no open tasks.` };
        return { content: open.map(agendaLine).join("\n") };
      }

      case "update_calendar_item": {
        const id = String(input.id ?? "");
        if (input.remove === true) {
          const removed = await deleteAgendaItem(accountId, id);
          return removed
            ? { content: "Removed from TheONE OFFICE and the iPhone.", agendaRemoved: id }
            : { content: "No such item. Call get_calendar for the ids.", isError: true };
        }
        const current = (await listAgenda(accountId)).find((item) => item.id === id);
        if (!current) return { content: "No such item. Call get_calendar for the ids.", isError: true };
        const patch: Parameters<typeof updateAgendaItem>[2] = {};
        if (typeof input.done === "boolean") patch.done = input.done;
        if (typeof input.title === "string" && input.title.trim()) patch.title = input.title.trim().slice(0, 200);
        if (typeof input.date === "string" || typeof input.time === "string") {
          const zone = current.timeZone;
          const previous = current.startsAt ? new Date(current.startsAt) : null;
          const date =
            typeof input.date === "string" ? input.date.trim() : previous ? previous.toLocaleDateString("sv-SE", { timeZone: zone }) : "";
          const time =
            typeof input.time === "string"
              ? input.time.trim()
              : previous && !current.allDay
                ? previous.toLocaleTimeString("en-GB", { timeZone: zone, hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
                : null;
          const start = date ? zonedToUtc(date, time || null, zone) : null;
          if (!start) return { content: "date must be YYYY-MM-DD and time HH:MM.", isError: true };
          const length =
            current.startsAt && current.endsAt
              ? new Date(current.endsAt).getTime() - new Date(current.startsAt).getTime()
              : 3600000;
          patch.startsAt = start.toISOString();
          patch.allDay = !time;
          if (current.kind === "event") patch.endsAt = new Date(start.getTime() + length).toISOString();
        }
        const item = await updateAgendaItem(accountId, id, patch);
        if (!item) return { content: "That change did not work.", isError: true };
        return { content: `Updated: ${agendaLine(item)}.`, agenda: item };
      }

      case "draft_email": {
        const draft = emailDraftFrom(input);
        if (!draft) {
          return { content: "The email needs a subject and a body.", isError: true };
        }
        return {
          content: JSON.stringify({
            shown: true,
            note:
              "The member now sees this email as a card with buttons to change it or open it in their mail app, where they send it themselves. Do not repeat the email text. Say in one short sentence that it is ready and that they can change it or send it." +
              (draft.toEmail ? "" : " No address was given: the app looks the name up in their contacts, or they type it in."),
          }),
        };
      }

      case "get_messages": {
        const conversationId = typeof input.conversationId === "string" ? input.conversationId : "";
        if (!conversationId) {
          const list = await listConversations(accountId);
          if (list.length === 0) return { content: "No conversations yet." };
          return {
            content: list
              .slice(0, 20)
              .map((c) => `id ${c.id} | ${c.counterpartName}${c.unread ? " (unread)" : ""} | ${c.lastMessageAt.slice(0, 10)} | ${c.lastMessagePreview.slice(0, 160)}`)
              .join("\n"),
          };
        }
        const messages = await listMessages({ conversationId, accountId, language: account.locale });
        if (!messages) return { content: "No such conversation.", isError: true };
        return {
          content: messages
            .slice(-15)
            .map((m) => `${m.mine ? "member" : "them"} ${m.createdAt.slice(0, 16)}: ${(m.translation ?? m.body).slice(0, 600)}`)
            .join("\n") || "No messages yet.",
        };
      }

      case "send_reply": {
        const conversationId = typeof input.conversationId === "string" ? input.conversationId : "";
        const text = typeof input.text === "string" ? input.text.trim().slice(0, 4000) : "";
        if (!conversationId || !text) return { content: "Need conversationId and text.", isError: true };
        const sent = await sendMessage({ conversationId, accountId, body: text });
        if (!sent) return { content: "That conversation is not available.", isError: true };
        return { content: "Sent in the member's name. Confirm in one short sentence." };
      }

      case "get_match": {
        const own = await getOwnMatchProfile(account.id);
        if (!own) {
          return { content: "The member has no TheONE MATCH profile yet. Offer to open MATCH (open_in_app match) so they can create it; it takes a few minutes." };
        }
        const [suggestions, matches] = await Promise.all([suggestionsFor(account.id), matchesFor(account.id)]);
        const waiting = suggestions.ok ? suggestions.cards.length : 0;
        const lines = matches.map((m) => `${m.firstName}, ${m.age}, ${m.city} | matched ${m.matchedAt.slice(0, 10)} | conversation ${m.conversationId ?? "none yet"}`);
        return {
          content: `MATCH profile: yes. Fits waiting to be seen: ${waiting}. Mutual matches: ${matches.length}${lines.length ? "\n" + lines.join("\n") : ""}`,
        };
      }

      case "get_weather": {
        let city = typeof input.city === "string" ? input.city.trim().slice(0, 80) : "";
        if (!city) {
          const profile = await getMemberProfile(account.id);
          city = [profile?.city, profile?.country].filter(Boolean).join(", ");
        }
        if (!city) return { content: "Ask which city." };
        const search = await fetch(
          `https://geocoding-api.open-meteo.com/v1/search?count=1&language=en&name=${encodeURIComponent(city.split(",")[0])}`,
          { signal: AbortSignal.timeout(6000) },
        ).catch(() => null);
        const place = search?.ok
          ? ((await search.json()) as { results?: { name: string; country?: string; latitude: number; longitude: number; timezone?: string }[] }).results?.[0]
          : undefined;
        if (!place) return { content: `No weather found for ${city}.`, isError: true };
        const weather = await forecast(place.latitude, place.longitude, place.timezone || context.timeZone);
        if (!weather) return { content: "The weather service is not answering right now.", isError: true };
        const days = weather.days
          .slice(0, 7)
          .map((d) => `${d.date}: ${Math.round(d.min)} to ${Math.round(d.max)} °C, ${describeWeather(d.symbol)}${d.rainMm >= 1 ? `, ${Math.round(d.rainMm)} mm rain` : ""}`)
          .join("\n");
        return {
          content: `${place.name}${place.country ? `, ${place.country}` : ""}. Now ${Math.round(weather.now.temperature)} °C, ${describeWeather(weather.now.symbol)}, wind ${Math.round(weather.now.windMs)} m/s.\n${days}`,
        };
      }

      case "update_profile": {
        const current = await getMemberProfile(account.id);
        if (!current) return { content: "Only members have this profile.", isError: true };
        const pick = (key: string, max: number) =>
          typeof input[key] === "string" && (input[key] as string).trim() ? (input[key] as string).trim().slice(0, max) : null;
        const city = pick("city", 80);
        const country = pick("country", 80);
        const ctx = pick("context", 1500);
        if (!city && !country && !ctx) return { content: "Nothing to change.", isError: true };
        const ok = await updateMemberProfile(account.id, {
          displayName: current.displayName,
          city: city ?? current.city,
          country: country ?? current.country,
          focusAreas: current.focusAreas,
          goal: current.goal,
          context: ctx ?? current.context,
        });
        return ok ? { content: "Profile updated." } : { content: "The profile could not be changed.", isError: true };
      }

      case "legal_research": {
        const question = typeof input.question === "string" ? input.question.trim().slice(0, 6000) : "";
        if (!question) return { content: "Ask the question.", isError: true };
        const answer = await legalResearch({
          question,
          country: typeof input.country === "string" ? input.country.slice(0, 80) : null,
          context: typeof input.context === "string" ? input.context.slice(0, 20000) : null,
        });
        return answer
          ? { content: `The legal expert's answer (pass it on in your own words; keep the provisions and figures exactly as given; never add amounts, dates or facts the member did not tell you, ask instead; add no legal statement of your own, no consequence, deadline or right the expert did not give):\n\n${answer}` }
          : { content: "The legal research is not available right now. Answer from what you know, carefully, name no provision or figure you are not sure of, and recommend a lawyer.", isError: true };
      }

      case "legal_letter": {
        const purpose = typeof input.purpose === "string" ? input.purpose.trim().slice(0, 8000) : "";
        if (!purpose) return { content: "Say what the letter must achieve.", isError: true };
        const extra = [
          typeof input.recipient === "string" && input.recipient.trim() ? `Recipient: ${input.recipient.trim().slice(0, 300)}` : "",
          typeof input.language === "string" && input.language.trim() ? `Write the letter in: ${input.language.trim().slice(0, 40)}` : "",
          `Sender: ${account.displayName}`,
        ].filter(Boolean).join("\n");
        const letter = await legalResearch({
          question: purpose,
          country: typeof input.country === "string" ? input.country.slice(0, 80) : null,
          context: extra,
          letter: true,
        });
        if (letter && /^\s*MISSING:/i.test(letter)) {
          return {
            content: `The legal expert needs these facts before the letter can be written safely. Ask the member for them briefly, in your own words, then call legal_letter again with everything:\n\n${letter.replace(/^\s*MISSING:\s*/i, "")}`,
          };
        }
        return letter
          ? { content: `The letter, drafted by the legal expert. Put it into draft_email unchanged; the line starting with NOTE is for you, not for the letter:\n\n${letter}` }
          : { content: "The legal expert is not available right now. Write the letter yourself carefully with draft_email, cite no provision you are not sure of, and suggest a lawyer reads it.", isError: true };
      }

      case "remember": {
        const kept = await remember(account.id, {
          text: String(input.fact ?? ""),
          category: typeof input.category === "string" ? input.category : undefined,
          replaces: typeof input.replaces === "string" ? input.replaces : undefined,
        });
        return kept
          ? { content: `Kept [${kept.id}]. Say so at most once per reply, in a few words ("Das merke ich mir."), and only if it fits; never as a list.` }
          : { content: "Nothing to keep.", isError: true };
      }

      case "forget": {
        const gone = await forget(account.id, {
          id: typeof input.id === "string" ? input.id : undefined,
          all: input.all === true,
        });
        if (input.all === true) return { content: `Forgot everything (${gone}).` };
        if (gone === 0) {
          const left = await listMemories(account.id);
          return {
            content: `No fact with that id. What you remember now: ${JSON.stringify(left.map((m) => ({ id: m.id, text: m.text })))}`,
            isError: true,
          };
        }
        return { content: "Forgotten." };
      }

      case "open_in_app": {
        const area = String(input.area ?? "") as AppArea;
        if (!(area in APP_AREAS)) {
          return { content: `Unknown area. Use one of: ${Object.keys(APP_AREAS).join(", ")}.`, isError: true };
        }
        return {
          content: `The app opens ${APP_AREAS[area]} for the member as soon as you finish speaking, and shows a button to open it again. Say in one short sentence what they find there; do not tell them where to tap.`,
          open: area,
        };
      }

      default:
        return { content: `Unknown tool: ${name}`, isError: true };
    }
  } catch (error) {
    console.error(`[assistant] tool ${name} failed:`, error);
    return { content: "That lookup failed. Try again.", isError: true };
  }
}

/** Also used to record partner listings the assistant has verified. */
export async function partnerCount(): Promise<number> {
  return (await partnerProfiles()).countDocuments({ published: true });
}
