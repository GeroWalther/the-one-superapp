import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import * as z from "zod";
import { createAccount, isUsernameAvailable, UsernameTakenError } from "@/lib/auth/accounts";
import { accountPayload, apiError, issueAccessToken, issueRefreshToken } from "@/lib/api/auth";
import { PasswordSchema, UsernameSchema } from "@/lib/domain";
import { RATE_LIMITS, checkRateLimit } from "@/lib/rate-limit";

/**
 * Free sign-up for TheONE CALL: no membership, no payment. The account can
 * call and write messages and nothing else (role `caller`).
 */
const Schema = z.object({
  username: UsernameSchema,
  displayName: z.string().trim().min(2).max(60),
  email: z.email().trim().toLowerCase(),
  password: PasswordSchema,
  locale: z.enum(["de", "en"]).default("en"),
  device: z.string().max(120).optional(),
});

export async function POST(request: Request) {
  const ip = request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? "unknown";
  const limit = await checkRateLimit(`api:call-register:${ip}`, RATE_LIMITS.application);
  if (!limit.ok) return apiError("rate_limited", 429);

  let raw: unknown;
  try {
    raw = await request.json();
  } catch {
    return apiError("invalid_body", 400);
  }
  const parsed = Schema.safeParse(raw);
  if (!parsed.success) {
    return apiError(parsed.error.issues[0]?.message ?? "invalid_body", 422);
  }
  const input = parsed.data;
  if (!(await isUsernameAvailable(input.username))) return apiError("username_taken", 409);

  let account;
  try {
    account = await createAccount({
      applicationId: null,
      role: "caller",
      status: "active",
      username: input.username,
      email: input.email,
      password: input.password,
      displayName: input.displayName,
      locale: input.locale,
    });
  } catch (error) {
    if (error instanceof UsernameTakenError) return apiError("username_taken", 409);
    throw error;
  }

  const [accessToken, refreshToken] = await Promise.all([
    issueAccessToken(account),
    issueRefreshToken({ accountId: new ObjectId(account.id), device: input.device ?? null }),
  ]);
  return NextResponse.json({ accessToken, refreshToken, account: accountPayload(account) }, { status: 201 });
}
