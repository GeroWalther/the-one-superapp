import "server-only";
import { createHash } from "node:crypto";
import { fullGerman } from "../ai/language";

/**
 * POWER AI's own voice, from ElevenLabs: the owner's voice, cloned with
 * consent (ELEVENLABS_VOICE_ID). The app sends what POWER AI says and plays
 * the audio; when this is not configured or fails, the app speaks with the
 * iPhone's own voice instead, so POWER AI is never silent.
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

export type Speaker = "powerai" | "secretary";

export function isVoiceConfigured(): boolean {
  return Boolean(process.env.ELEVENLABS_API_KEY && process.env.ELEVENLABS_VOICE_ID);
}

/** What the voice should say: no markdown, names said the way they sound. */
export function spokenText(text: string): string {
  return fullGerman(text)
    .replace(/\*\*|__|`/g, "")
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

export async function synthesize(text: string, speaker: Speaker = "powerai"): Promise<ArrayBuffer | null> {
  if (!isVoiceConfigured()) return null;
  const words = spokenText(text);
  if (!words) return null;

  const voice =
    speaker === "secretary"
      ? process.env.ELEVENLABS_SECRETARY_VOICE_ID || SECRETARY_VOICE
      : process.env.ELEVENLABS_VOICE_ID!;
  const model = process.env.ELEVENLABS_MODEL || "eleven_multilingual_v2";
  // The owner chose version "B": the original recording, set calmer, so
  // breath and microphone pops are copied less (2026-11-18).
  const settings = { stability: 0.65, similarity_boost: 0.7, style: 0, use_speaker_boost: true };
  // 128 kbit/s: at 64 the voice sounded scratchy and tired; the owner chose
  // the same voice and settings at the higher quality (sample 2, 2026-12-12).
  const format = "mp3_44100_128";
  const key = createHash("sha256")
    .update(`${voice}:${model}:${format}:${JSON.stringify(settings)}:${words}`)
    .digest("hex");
  const hit = cache.get(key);
  if (hit) {
    cache.delete(key);
    cache.set(key, hit);
    return hit;
  }

  // Long replies are said in short parts of whole sentences: in one long
  // take the cloned voice drifts and gets scratchy after a few sentences
  // (owner, 2026-12-12). Each part hears its neighbours so the joins sound
  // like one breath; parts are made a few at a time and played as one file.
  const parts = sentenceParts(words);
  const audio: (ArrayBuffer | null)[] = new Array(parts.length).fill(null);
  let next = 0;
  async function worker() {
    while (next < parts.length) {
      const i = next++;
      audio[i] = await speakPart(voice, model, format, settings, parts[i], parts[i - 1], parts[i + 1]);
    }
  }
  await Promise.all(Array.from({ length: Math.min(PARALLEL, parts.length) }, worker));
  if (audio.some((a) => !a)) return null;

  // Every part comes with its own tag and a header frame naming its own
  // length; joined as they are, the iPhone would stop after the first part.
  const frames = audio.map((a) => bareFrames(new Uint8Array(a!)));
  const joined = new Uint8Array(frames.reduce((n, f) => n + f.byteLength, 0));
  let at = 0;
  for (const f of frames) {
    joined.set(f, at);
    at += f.byteLength;
  }
  const result = joined.buffer as ArrayBuffer;
  cache.set(key, result);
  if (cache.size > CACHE_SIZE) cache.delete(cache.keys().next().value!);
  return result;
}

const BITRATES = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
const SAMPLE_RATES = [44100, 48000, 32000];

/** The MP3's audio frames alone: without the ID3 tag and the Info/Xing header frame. */
export function bareFrames(mp3: Uint8Array): Uint8Array {
  let i = 0;
  if (mp3[0] === 0x49 && mp3[1] === 0x44 && mp3[2] === 0x33) {
    i = 10 + (((mp3[6] & 127) << 21) | ((mp3[7] & 127) << 14) | ((mp3[8] & 127) << 7) | (mp3[9] & 127));
  }
  const mpeg1Layer3 = mp3[i] === 0xff && (mp3[i + 1] & 0xe0) === 0xe0 && ((mp3[i + 1] >> 3) & 3) === 3 && ((mp3[i + 1] >> 1) & 3) === 1;
  if (mpeg1Layer3) {
    const head = new TextDecoder("latin1").decode(mp3.subarray(i, i + 60));
    const bitrate = BITRATES[mp3[i + 2] >> 4];
    const rate = SAMPLE_RATES[(mp3[i + 2] >> 2) & 3];
    if ((head.includes("Info") || head.includes("Xing")) && bitrate && rate) {
      i += Math.floor((144000 * bitrate) / rate) + ((mp3[i + 2] >> 1) & 1);
    }
  }
  return mp3.subarray(i);
}

/** At most this many characters per part, always cut after a whole sentence. */
const PART_CHARS = 280;
/** Parts made at the same time (the ElevenLabs plan allows a few at once). */
const PARALLEL = 3;

export function sentenceParts(text: string): string[] {
  const pieces = text.match(/[^.!?…]+(?:[.!?…]+["“”»«)]*|$)\s*/g)?.map((s) => s.trim()).filter(Boolean) ?? [text];
  // "Dr. Ourian", "z. B.", "12. Dezember": a full stop that ends no sentence.
  const sentences: string[] = [];
  for (const piece of pieces) {
    const last = sentences[sentences.length - 1];
    if (last && /(?:\b(?:Dr|Prof|Nr|St|ca|bzw|vgl|z|B|u|a|Mr|Mrs|Ms|Hr|Fr)|\d)\.$/.test(last)) {
      sentences[sentences.length - 1] = `${last} ${piece}`;
    } else {
      sentences.push(piece);
    }
  }
  const parts: string[] = [];
  let current = "";
  for (const sentence of sentences) {
    if (current && current.length + 1 + sentence.length > PART_CHARS) {
      parts.push(current);
      current = sentence;
    } else {
      current = current ? `${current} ${sentence}` : sentence;
    }
  }
  if (current) parts.push(current);
  return parts;
}

async function speakPart(
  voice: string,
  model: string,
  format: string,
  settings: Record<string, unknown>,
  text: string,
  previous?: string,
  following?: string,
): Promise<ArrayBuffer | null> {
  try {
    const response = await fetch(`${API}/${voice}?output_format=${format}`, {
      method: "POST",
      headers: {
        "xi-api-key": process.env.ELEVENLABS_API_KEY!,
        "content-type": "application/json",
        accept: "audio/mpeg",
      },
      body: JSON.stringify({
        text,
        model_id: model,
        voice_settings: settings,
        ...(previous ? { previous_text: previous } : {}),
        ...(following ? { next_text: following } : {}),
      }),
      signal: AbortSignal.timeout(20_000),
    });
    if (!response.ok) {
      console.error("[voice] ElevenLabs answered", response.status, (await response.text()).slice(0, 200));
      return null;
    }
    return await response.arrayBuffer();
  } catch (error) {
    console.error("[voice] ElevenLabs failed:", error);
    return null;
  }
}
