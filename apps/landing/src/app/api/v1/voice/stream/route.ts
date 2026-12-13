import { apiError, authenticateRequest } from "@/lib/api/auth";
import { checkRateLimit } from "@/lib/rate-limit";
import { isVoiceConfigured, synthesizeStream } from "@/lib/voice/elevenlabs";

// The longest replies take up to half a minute to make; they stream meanwhile.
export const maxDuration = 90;

/**
 * POWER AI's words in POWER AI's voice, streamed as they are made: raw 16 bit
 * mono PCM at 24 kHz, so the app starts speaking after about a second.
 * 503 when it cannot start; the app then fetches /voice/speak instead.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  if (!isVoiceConfigured()) return apiError("voice_unavailable", 503);

  const limit = await checkRateLimit(`api:voice:${auth.account.id}`, { limit: 150, windowSeconds: 60 * 60 });
  if (!limit.ok) return apiError("rate_limited", 429);

  let body: { text?: unknown; speaker?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }
  if (typeof body.text !== "string" || !body.text.trim()) return apiError("missing_text", 400);

  const audio = await synthesizeStream(body.text, body.speaker === "secretary" ? "secretary" : "powerai");
  if (!audio) return apiError("voice_unavailable", 503);

  return new Response(audio, {
    headers: { "content-type": "audio/pcm; rate=24000", "cache-control": "no-store" },
  });
}
