import { NextResponse } from "next/server";
import { authenticateRequest } from "@/lib/api/auth";
import { accounts } from "@/lib/db/collections";
import { UsernameSchema } from "@/lib/domain";

/**
 * Finds someone for TheONE CALL by their exact username. Exact only, never a
 * search: nobody can browse TheONE's members by typing letters.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request, { allowCaller: true });
  if (!auth.ok) return auth.response;

  const parsed = UsernameSchema.safeParse(new URL(request.url).searchParams.get("username") ?? "");
  if (!parsed.success) return NextResponse.json({ person: null });

  const doc = await (await accounts()).findOne(
    { username: parsed.data, status: "active", role: { $in: ["member", "caller", "partner"] } },
    { projection: { displayName: 1, username: 1 } },
  );
  if (!doc || doc._id.toHexString() === auth.account.id) return NextResponse.json({ person: null });
  return NextResponse.json({
    person: { id: doc._id.toHexString(), displayName: doc.displayName, username: doc.username },
  });
}
