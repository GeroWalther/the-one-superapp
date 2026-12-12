/**
 * Puts a paying partner into TheONE PREMIUM, or takes them out again when
 * they stop paying. Only paying partners appear there (owner, 2026-12-12).
 *
 *   node --env-file=.env.local scripts/set-premium.mjs "Partner Name" on [order]
 *   node --env-file=.env.local scripts/set-premium.mjs "Partner Name" off
 */
import { MongoClient } from "mongodb";

const [name, state = "on", order] = process.argv.slice(2);
if (!name || !["on", "off"].includes(state)) {
  throw new Error('Usage: set-premium.mjs "Partner Name" on|off [order]');
}
const client = new MongoClient(process.env.MONGODB_URI);
await client.connect();
const db = client.db(process.env.MONGODB_DB || undefined);
const profiles = db.collection("partnerProfiles");
const profile = await profiles.findOne({ name });
if (!profile) throw new Error(`No partner called ${name}`);
const update =
  state === "on"
    ? { $set: { premium: true, ...(order ? { premiumOrder: Number(order) } : {}), updatedAt: new Date() } }
    : { $unset: { premium: "", premiumOrder: "" }, $set: { updatedAt: new Date() } };
await profiles.updateOne({ _id: profile._id }, update);
console.log(`${name}: ${state === "on" ? "now in TheONE PREMIUM" : "no longer in TheONE PREMIUM"}`);
await client.close();
