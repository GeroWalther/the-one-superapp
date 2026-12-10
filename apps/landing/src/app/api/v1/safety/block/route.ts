import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { blockMember, listBlocked, unblockMember } from "@/lib/safety/service";

/** The members this account has blocked. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  return NextResponse.json({ blocked: await listBlocked(new ObjectId(auth.account.id)) });
}

async function targetFrom(request: Request): Promise<string | null> {
  try {
    const body = (await request.json()) as { accountId?: unknown };
    return typeof body.accountId === "string" ? body.accountId : null;
  } catch {
    return null;
  }
}

/** Blocks a member: no more MATCH suggestions or chats between the two. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  const targetId = await targetFrom(request);
  if (!targetId) return apiError("missing_account", 400);

  const ok = await blockMember({ accountId: new ObjectId(auth.account.id), targetId });
  if (!ok) return apiError("not_found", 404);
  return NextResponse.json({ blocked: true });
}

/** Lifts a block this account made. */
export async function DELETE(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  const targetId = await targetFrom(request);
  if (!targetId) return apiError("missing_account", 400);

  await unblockMember({ accountId: new ObjectId(auth.account.id), targetId });
  return NextResponse.json({ blocked: false });
}
