import "server-only";
import { ObjectId } from "mongodb";
import { memberMemories, type MemoryCategory } from "../db/collections";

/** What James keeps about a member, at most this many facts. */
export const MEMORY_LIMIT = 80;
const MAX_TEXT = 300;

export const MEMORY_CATEGORIES: MemoryCategory[] = [
  "preference",
  "person",
  "health",
  "date",
  "place",
  "goal",
  "other",
];

export type MemoryView = {
  id: string;
  text: string;
  category: MemoryCategory;
  updatedAt: string;
};

export async function listMemories(accountId: string): Promise<MemoryView[]> {
  const docs = await (await memberMemories())
    .find({ accountId: new ObjectId(accountId) })
    .sort({ updatedAt: -1 })
    .limit(MEMORY_LIMIT)
    .toArray();
  return docs.map((doc) => ({
    id: doc._id.toHexString(),
    text: doc.text,
    category: doc.category,
    updatedAt: doc.updatedAt.toISOString(),
  }));
}

/**
 * Keeps one fact. `replaces` updates a fact that has changed (she moved, he
 * no longer eats meat) instead of keeping both. The oldest facts give way
 * once a member has more than MEMORY_LIMIT.
 */
export async function remember(
  accountId: string,
  input: { text: string; category?: string; replaces?: string },
): Promise<MemoryView | null> {
  const text = input.text.trim().slice(0, MAX_TEXT);
  if (!text) return null;
  const category: MemoryCategory = MEMORY_CATEGORIES.includes(input.category as MemoryCategory)
    ? (input.category as MemoryCategory)
    : "other";
  const owner = new ObjectId(accountId);
  const col = await memberMemories();
  const now = new Date();

  if (input.replaces && ObjectId.isValid(input.replaces)) {
    const updated = await col.findOneAndUpdate(
      { _id: new ObjectId(input.replaces), accountId: owner },
      { $set: { text, category, updatedAt: now } },
      { returnDocument: "after" },
    );
    if (updated) {
      return { id: updated._id.toHexString(), text, category, updatedAt: now.toISOString() };
    }
  }

  // The same fact told twice is kept once.
  const same = await col.findOne({ accountId: owner, text });
  if (same) {
    await col.updateOne({ _id: same._id }, { $set: { category, updatedAt: now } });
    return { id: same._id.toHexString(), text, category, updatedAt: now.toISOString() };
  }

  const _id = new ObjectId();
  await col.insertOne({ _id, accountId: owner, text, category, createdAt: now, updatedAt: now });

  const overflow = await col
    .find({ accountId: owner }, { projection: { _id: 1 } })
    .sort({ updatedAt: -1 })
    .skip(MEMORY_LIMIT)
    .toArray();
  if (overflow.length > 0) {
    await col.deleteMany({ _id: { $in: overflow.map((doc) => doc._id) } });
  }

  return { id: _id.toHexString(), text, category, updatedAt: now.toISOString() };
}

/** Forgets one fact, or everything when `all` is set. Returns how many went. */
export async function forget(
  accountId: string,
  input: { id?: string; all?: boolean },
): Promise<number> {
  const owner = new ObjectId(accountId);
  const col = await memberMemories();
  if (input.all) {
    return (await col.deleteMany({ accountId: owner })).deletedCount;
  }
  if (!input.id || !ObjectId.isValid(input.id)) return 0;
  return (await col.deleteOne({ _id: new ObjectId(input.id), accountId: owner })).deletedCount;
}

/** The memories as James reads them at the start of every conversation. */
export function memoryBlock(memories: MemoryView[]): string {
  if (memories.length === 0) {
    return "# What you remember about the member\nNothing yet. When they tell you something about themselves that will still matter another day, keep it with remember.";
  }
  const lines = memories.map(
    (memory) => `- [${memory.id}] (${memory.category}, ${memory.updatedAt.slice(0, 10)}) ${memory.text}`,
  );
  return `# What you remember about the member\nThings they told you in earlier conversations, newest first. Use them the way a friend who knows them would: without being asked, and without reciting them back. The id in brackets is for remember (replaces) and forget.\n${lines.join("\n")}`;
}
