import { NextResponse } from "next/server";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { AgendaPatchSchema, deleteAgendaItem, updateAgendaItem } from "@/lib/agenda/service";

type Context = { params: Promise<{ id: string }> };

/** Changes an appointment or task, or ticks a task off. */
export async function PATCH(request: Request, { params }: Context) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  const { id } = await params;

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_json", 400);
  }

  const parsed = AgendaPatchSchema.safeParse(body);
  if (!parsed.success) return apiError("validation_failed", 422);

  const item = await updateAgendaItem(new ObjectId(auth.account.id), id, parsed.data);
  if (!item) return apiError("not_found", 404);
  return NextResponse.json({ item });
}

export async function DELETE(request: Request, { params }: Context) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;
  const { id } = await params;

  const deleted = await deleteAgendaItem(new ObjectId(auth.account.id), id);
  if (!deleted) return apiError("not_found", 404);
  return NextResponse.json({ deleted: true });
}
