import { validTimeZone } from "@/lib/agenda/service";
import { ObjectId } from "mongodb";
import { apiError, authenticateRequest } from "@/lib/api/auth";
import { aiThreads, type AiDocument } from "@/lib/db/collections";
import {
  DOCUMENT_LIMIT,
  withDocument,
  isAssistantConfigured,
  languageTag,
  runAssistant,
  type AssistantTurn,
} from "@/lib/ai/assistant";

/**
 * Streams an assistant turn as Server-Sent Events.
 *
 * SSE rather than a single JSON response because a grounded answer can involve
 * several tool round-trips; without streaming the app shows a spinner for many
 * seconds with no idea whether anything is happening.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth.ok) return auth.response;

  if (!isAssistantConfigured()) {
    return apiError("assistant_not_configured", 503);
  }

  let body: { message?: string; threadId?: string; opening?: string; language?: unknown; mode?: unknown; timeZone?: unknown; document?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError("invalid_body", 400);
  }

  // A contract, letter or other document: its text, read on the iPhone
  // (PDF text, or the scanned pages read by the phone's own text recognition).
  let document: AiDocument | undefined;
  if (body.document && typeof body.document === "object") {
    const raw = body.document as { name?: unknown; pages?: unknown; text?: unknown };
    const text = typeof raw.text === "string" ? raw.text.trim() : "";
    if (!text) return apiError("empty_document", 400);
    if (text.length > DOCUMENT_LIMIT) return apiError("document_too_long", 413);
    const pages = Number(raw.pages);
    document = {
      name: (typeof raw.name === "string" && raw.name.trim() ? raw.name.trim() : "Dokument").slice(0, 120),
      pages: Number.isInteger(pages) && pages > 0 && pages < 1000 ? pages : null,
      text,
    };
  }

  const message = body.message?.trim() || (document ? "Please look at this document." : "");
  if (!message) return apiError("empty_message", 400);
  if (message.length > 4000) return apiError("message_too_long", 400);

  const accountId = new ObjectId(auth.account.id);
  const threads = await aiThreads();

  const thread =
    body.threadId && ObjectId.isValid(body.threadId)
      ? await threads.findOne({ _id: new ObjectId(body.threadId), accountId })
      : null;

  // A new conversation still knows the last ones: what was said in the past
  // week, newest conversations first, so James remembers what has already
  // been talked about after the app was closed (owner, 2026-12-13).
  let earlier: string | undefined;
  if (!thread) {
    const since = new Date(Date.now() - 7 * 86_400_000);
    const recent = await threads
      .find({ accountId, updatedAt: { $gte: since } }, { projection: { messages: 1, updatedAt: 1 } })
      .sort({ updatedAt: -1 })
      .limit(3)
      .toArray();
    const lines = recent
      .reverse()
      .flatMap((t) =>
        (t.messages ?? []).slice(-12).map(
          (entry) =>
            `${entry.createdAt ? new Date(entry.createdAt).toISOString().slice(0, 16).replace("T", " ") + " UTC " : ""}${entry.role === "user" ? "Member" : "You"}: ${entry.content.replace(/\s+/g, " ").slice(0, 400)}`,
        ),
      )
      .slice(-30);
    earlier = lines.length ? lines.join("\n") : undefined;
  }

  const history: AssistantTurn[] = (thread?.messages ?? []).map((entry) => ({
    role: entry.role,
    content: withDocument(entry.content, entry.document),
  }));

  // The greeting is kept on the thread, so every later turn still knows how
  // the conversation began.
  const opening =
    thread?.opening ??
    (typeof body.opening === "string"
      ? body.opening.trim().slice(0, 400) || undefined
      : undefined);

  // TheONE WISH: the conversation began with the member's wish, and stays so.
  const wish = thread?.mode === "wish" || (!thread && body.mode === "wish");
  // TheONE OFFICE: the personal secretary, likewise for the whole conversation.
  const office = thread?.mode === "office" || (!thread && body.mode === "office");

  const threadId = thread?._id ?? new ObjectId();
  const encoder = new TextEncoder();

  const stream = new ReadableStream({
    async start(controller) {
      const send = (event: unknown) =>
        controller.enqueue(
          encoder.encode(`data: ${JSON.stringify(event)}\n\n`),
        );

      send({ type: "thread", threadId: threadId.toHexString() });

      let finalText = "";
      // The email card is not part of the reply text, but the next turn has to
      // know what was drafted ("make it warmer"), so it is kept in the history.
      let drafted = "";
      // Likewise the plan card: a "yes" in the next turn needs its id.
      let planned = "";
      // And what went into TheONE OFFICE, so "move it to Friday" finds its id.
      const noted: string[] = [];

      try {
        for await (const event of runAssistant({
          account: auth.account,
          history,
          message: withDocument(message, document),
          opening,
          wish,
          office,
          language: languageTag(body.language),
          timeZone: validTimeZone(body.timeZone),
          earlier,
        })) {
          if (event.type === "done") finalText = event.text;
          if (event.type === "email") {
            const d = event.draft;
            drafted = `\n\n[Email draft shown to the member as a card]\nTo: ${d.toName ?? ""}${d.toEmail ? ` <${d.toEmail}>` : ""}\nSubject: ${d.subject}\n\n${d.body}`;
          }
          if (event.type === "plan") {
            planned = `\n\n[Plan shown to the member as a card: planId ${event.plan.id}, status ${event.plan.status}]`;
          }
          if (event.type === "agenda") {
            noted.push(`[Added to TheONE OFFICE: id ${event.item.id}, ${event.item.kind}, ${event.item.title}, ${event.item.startsAt ?? "no date"}]`);
          }
          send(event);
        }
      } catch (error) {
        console.error("[assistant] stream aborted:", error);
        send({ type: "error", code: "upstream_error" });
      }

      // Persist only a completed turn: half a reply in the history would be
      // replayed as though the assistant had actually said it.
      if (finalText) {
        const now = new Date();
        await threads.updateOne(
          { _id: threadId, accountId },
          {
            $setOnInsert: {
              accountId,
              title: (document ? document.name : message).slice(0, 60),
              createdAt: now,
              ...(opening ? { opening } : {}),
              ...(wish ? { mode: "wish" as const } : office ? { mode: "office" as const } : {}),
            },
            $push: {
              messages: {
                $each: [
                  { role: "user" as const, content: message, ...(document ? { document } : {}), createdAt: now },
                  {
                    role: "assistant" as const,
                    content: finalText + drafted + planned + (noted.length ? `\n\n${noted.join("\n")}` : ""),
                    createdAt: new Date(),
                  },
                ],
              },
            },
            $set: { updatedAt: new Date() },
          },
          { upsert: true },
        );
      }

      controller.close();
    },
  });

  return new Response(stream, {
    headers: {
      "content-type": "text/event-stream; charset=utf-8",
      "cache-control": "no-cache, no-transform",
      connection: "keep-alive",
      // Without this some proxies buffer the whole response and the stream
      // arrives as one lump at the end, defeating the point.
      "x-accel-buffering": "no",
    },
  });
}
