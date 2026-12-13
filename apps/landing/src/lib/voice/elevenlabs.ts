import "server-only";
import { createHash } from "node:crypto";
import { fullGerman } from "../ai/language";

/**
 * James' voice, from ElevenLabs. The app sends what James says and plays the
 * audio; when this is not configured or fails, the app speaks with the
 * iPhone's own voice instead, so James is never silent.
 */

const API = "https://api.elevenlabs.io/v1/text-to-speech";
const MAX_CHARS = 2500;

/**
 * The personal secretary in TheONE OFFICE speaks with her own, female voice;
 * TheONE POWER AI everywhere else keeps the owner's voice (owner's choice,
 * 2026-12-10, voice "Joana"). A voice from the ElevenLabs library, overridable per
 * environment with ELEVENLABS_SECRETARY_VOICE_ID.
 */
const SECRETARY_VOICE = "1sMdrffmr4S0A4EXDOXd"; // "Joana", warm, elegant, confident

/**
 * James, the personal assistant: the library voice "Adrian", close to the
 * owner's own voice but clean and studio quality, said softly and warmly
 * with a gentle smile, so he sounds human and caring (owner's choice, sample
 * "L", 2026-12-12). Replaces the clone of the owner's voice, whose recording
 * made it sound scratchy. Overridable with ELEVENLABS_JAMES_VOICE_ID.
 */
const JAMES_VOICE = "X3GmkxFRIWulRy3Eaur7"; // "Adrian"
const JAMES_MODEL = "eleven_v3";
const JAMES_TONE = "[very softly, warmly, with a gentle smile] ";
const JAMES_SETTINGS = { stability: 0.5, similarity_boost: 0.45 };

export type Speaker = "powerai" | "secretary";

export function isVoiceConfigured(): boolean {
  return Boolean(process.env.ELEVENLABS_API_KEY);
}

/** What the voice should say: no markdown, names said the way they sound. */
export function spokenText(text: string): string {
  return fullGerman(text)
    .replace(/\*\*|__|`/g, "")
    // Square brackets are tone directions for James' voice: a link keeps its
    // words, other brackets go, so a reply never steers how he sounds.
    .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
    .replace(/[[\]]/g, "")
    .replace(/^#+\s*/gm, "")
    .replace(/^\s*[-•]\s+/gm, "")
    // Said as words, not letters: "The One", "Power A.I.".
    .replace(/TheONE/g, "The One")
    .replace(/POWER AI/g, "Power A.I.")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, MAX_CHARS);
}

// The same words (an area's opener, a greeting) are said again and again:
// kept for a while, they cost nothing the second time and play at once.
const cache = new Map<string, ArrayBuffer>();
const CACHE_SIZE = 150;

/** The voice, model and settings each speaker uses, and the words as said. */
function voiceFor(words: string, speaker: Speaker) {
  const secretary = speaker === "secretary";
  const voice = secretary
    ? process.env.ELEVENLABS_SECRETARY_VOICE_ID || SECRETARY_VOICE
    : process.env.ELEVENLABS_JAMES_VOICE_ID || JAMES_VOICE;
  const model = secretary ? process.env.ELEVENLABS_MODEL || "eleven_multilingual_v2" : JAMES_MODEL;
  const settings: Record<string, unknown> = secretary
    ? { stability: 0.65, similarity_boost: 0.7, style: 0, use_speaker_boost: true }
    : JAMES_SETTINGS;
  return { voice, model, settings, said: secretary ? words : JAMES_TONE + words };
}

/**
 * The same voice as `synthesize`, streamed while ElevenLabs makes it: raw
 * 16 bit mono PCM at 24 kHz, so the app plays the first words after about a
 * second instead of waiting for the whole recording (owner, 2026-12-13).
 * Null when it cannot start; the app then fetches the whole recording.
 */
export async function synthesizeStream(text: string, speaker: Speaker = "powerai"): Promise<ReadableStream<Uint8Array> | null> {
  if (!isVoiceConfigured()) return null;
  const words = spokenText(text);
  if (!words) return null;
  const { voice, model, settings, said } = voiceFor(words, speaker);
  for (let attempt = 1; attempt <= 2; attempt++) {
    try {
      const response = await fetch(`${API}/${voice}/stream?output_format=pcm_24000`, {
        method: "POST",
        headers: { "xi-api-key": process.env.ELEVENLABS_API_KEY!, "content-type": "application/json" },
        body: JSON.stringify({ text: said, model_id: model, voice_settings: settings }),
        signal: AbortSignal.timeout(40_000),
      });
      if (!response.ok || !response.body) {
        console.error("[voice] ElevenLabs stream answered", response.status, (await response.text()).slice(0, 200));
        if (response.status === 429 || response.status >= 500) continue;
        return null;
      }
      return response.body;
    } catch (error) {
      console.error("[voice] ElevenLabs stream failed:", error);
      if (attempt === 2) return null;
    }
  }
  return null;
}

export async function synthesize(text: string, speaker: Speaker = "powerai"): Promise<ArrayBuffer | null> {
  if (!isVoiceConfigured()) return null;
  const words = spokenText(text);
  if (!words) return null;

  const secretary = speaker === "secretary";
  const voice = secretary
    ? process.env.ELEVENLABS_SECRETARY_VOICE_ID || SECRETARY_VOICE
    : process.env.ELEVENLABS_JAMES_VOICE_ID || JAMES_VOICE;
  const model = secretary ? process.env.ELEVENLABS_MODEL || "eleven_multilingual_v2" : JAMES_MODEL;
  const settings: Record<string, unknown> = secretary
    ? { stability: 0.65, similarity_boost: 0.7, style: 0, use_speaker_boost: true }
    : JAMES_SETTINGS;
  const said = secretary ? words : JAMES_TONE + words;
  // 128 kbit/s: at 64 the voice sounded scratchy and tired; the owner chose
  // the same voice and settings at the higher quality (sample 2, 2026-12-12).
  const format = "mp3_44100_128";
  const key = createHash("sha256")
    .update(`${voice}:${model}:${format}:${JSON.stringify(settings)}:${said}`)
    .digest("hex");
  const hit = cache.get(key);
  if (hit) {
    cache.delete(key);
    cache.set(key, hit);
    return hit;
  }

  // The owner wants James' own voice every time, never the phone's: a busy
  // or failing ElevenLabs is asked once more before giving up.
  for (let attempt = 1; attempt <= 2; attempt++) {
    try {
      const response = await fetch(`${API}/${voice}?output_format=${format}`, {
        method: "POST",
        headers: {
          "xi-api-key": process.env.ELEVENLABS_API_KEY!,
          "content-type": "application/json",
          accept: "audio/mpeg",
        },
        body: JSON.stringify({
          text: said,
          model_id: model,
          voice_settings: settings,
        }),
        // The warm voice takes its time with long replies (about 9 s for 600
        // characters); the app waits up to 45 s.
        signal: AbortSignal.timeout(40_000),
      });
      if (!response.ok) {
        console.error("[voice] ElevenLabs answered", response.status, (await response.text()).slice(0, 200));
        if (response.status === 429 || response.status >= 500) continue;
        return null;
      }
      const audio = await response.arrayBuffer();
      cache.set(key, audio);
      if (cache.size > CACHE_SIZE) cache.delete(cache.keys().next().value!);
      return audio;
    } catch (error) {
      console.error("[voice] ElevenLabs failed:", error);
      if (attempt === 2) return null;
    }
  }
  return null;
}
