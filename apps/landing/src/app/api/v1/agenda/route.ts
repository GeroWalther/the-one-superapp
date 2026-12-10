import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { AgendaInputSchema, createAgendaItem, listAgenda } from "@/lib/agenda/service";

/** TheONE OFFICE: the member's appointments and tasks. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  const url = new URL(request.url);
  const date = (key: string) => {
    const value = url.searchParams.get(key);
    const parsed = value ? new Date(value) : null;
    return parsed && !Number.isNaN(parsed.getTime()) ? parsed : undefined;
  };

  const items = await listAgenda(new ObjectId(auth.account.id), { from: date("from"), to: date("to") });
  return NextResponse.json({ items });
}

/** Adds an appointment or a task the member entered themselves. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }

  const parsed = AgendaInputSchema.safeParse(body);
  if (!parsed.success) return apiError("validation_failed", 422);

  const item = await createAgendaItem(new ObjectId(auth.account.id), parsed.data, "member");
  return NextResponse.json({ item });
}
