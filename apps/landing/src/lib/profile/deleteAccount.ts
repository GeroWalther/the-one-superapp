import "server-only";
import { ObjectId } from "mongodb";
import {
  accounts,
  aiThreads,
  applications,
  appointmentRequests,
  authTokens,
  agenda,
  blocks,
  conversations,
  entitlementGrants,
  longevityChecks,
  longevityCourse,
  memberMemories,
  messages,
  plans,
  propertySales,
  propertySearches,
  refreshTokens,
  reports,
  savedPartners,
  skinScans,
  bodyScans,
  sosEvents,
  theoneAge,
  labReports,
  prevention,
  healthSummaries,
  fitnessPlans,
} from "../db/collections";
import { stripe } from "../billing/stripe";
import { deleteMatchProfile } from "../match/service";

/**
 * A member deleting their own account from inside the app (App Store guideline
 * 5.1.1(v)). Everything that belongs to them goes: profile, POWER AI chats,
 * skin scans, longevity data, plans, real estate, MATCH profile and photos,
 * chats and messages, blocks and reports, sessions, and the application they
 * signed up with.
 *
 * Invoices stay with Stripe, which keeps them for the statutory retention
 * period; only the running subscription is cancelled here.
 */
export type DeleteAccountResult =
  | { ok: true }
  | { ok: false; reason: "not_found" | "billing_failed" };

export async function deleteMemberAccount(accountId: string): Promise<DeleteAccountResult> {
  if (!ObjectId.isValid(accountId)) return { ok: false, reason: "not_found" };
  const id = new ObjectId(accountId);

  const account = await (await accounts()).findOne({ _id: id });
  if (!account) return { ok: false, reason: "not_found" };

  // Billing first: if the subscription cannot be cancelled, stop before any
  // data is gone, so a deleted member is never charged again.
  if (account.stripeSubscriptionId) {
    const client = stripe();
    if (client) {
      try {
        await client.subscriptions.cancel(account.stripeSubscriptionId);
      } catch (error) {
        const code = (error as { code?: string }).code;
        // Already cancelled or gone at Stripe: nothing left to stop.
        if (code !== "resource_missing") {
          console.error("[delete-account] subscription cancel failed:", error);
          return { ok: false, reason: "billing_failed" };
        }
      }
    }
  }

  // Sessions next, so nothing can be written while the rest is removed.
  await (await refreshTokens()).deleteMany({ accountId: id });

  await deleteMatchProfile(accountId);

  const chats = await (await conversations())
    .find({ participantIds: id }, { projection: { _id: 1 } })
    .toArray();
  const chatIds = chats.map((chat) => chat._id);
  if (chatIds.length > 0) {
    await (await messages()).deleteMany({ conversationId: { $in: chatIds } });
    await (await conversations()).deleteMany({ _id: { $in: chatIds } });
  }

  await Promise.all([
    (await savedPartners()).deleteMany({ accountId: id }),
    (await aiThreads()).deleteMany({ accountId: id }),
    (await appointmentRequests()).deleteMany({ accountId: id }),
    (await skinScans()).deleteMany({ accountId: id }),
    (await bodyScans()).deleteMany({ accountId: id }),
    (await sosEvents()).deleteMany({ accountId: id }),
    (await longevityChecks()).deleteMany({ accountId: id }),
    (await longevityCourse()).deleteMany({ accountId: id }),
    (await theoneAge()).deleteMany({ accountId: id }),
    (await labReports()).deleteMany({ accountId: id }),
    (await prevention()).deleteMany({ accountId: id }),
    (await healthSummaries()).deleteMany({ accountId: id }),
    (await fitnessPlans()).deleteMany({ accountId: id }),
    (await plans()).deleteMany({ accountId: id }),
    (await propertySales()).deleteMany({ accountId: id }),
    (await propertySearches()).deleteMany({ accountId: id }),
    (await entitlementGrants()).deleteMany({ accountId: id }),
    (await agenda()).deleteMany({ accountId: id }),
    (await memberMemories()).deleteMany({ accountId: id }),
    (await blocks()).deleteMany({ $or: [{ blockerId: id }, { blockedId: id }] }),
    (await reports()).deleteMany({ $or: [{ reporterId: id }, { reportedId: id }] }),
    (await authTokens()).deleteMany({
      $or: [
        { accountId: id },
        ...(account.applicationId ? [{ applicationId: account.applicationId }] : []),
      ],
    }),
  ]);

  if (account.applicationId) {
    await (await applications()).deleteOne({ _id: account.applicationId });
  }
  await (await accounts()).deleteOne({ _id: id });

  console.info(`[delete-account] account ${accountId} deleted by its owner`);
  return { ok: true };
}
