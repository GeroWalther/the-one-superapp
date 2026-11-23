import type { Metadata } from "next";
import { CallApp } from "@/components/call/CallApp";
import { NO_INDEX } from "@/lib/seo";

/**
 * TheONE CALL in the browser: free calls and messages, with translation, on
 * any phone or computer with a current browser, old Android phones included.
 */
export const metadata: Metadata = {
  title: "TheONE CALL",
  description: "Free calls and messages with translation, on any phone. TheONE CALL.",
  ...NO_INDEX,
};

export default async function CallPage({ params }: { params: Promise<{ locale: string }> }) {
  const { locale } = await params;
  return <CallApp locale={locale === "de" ? "de" : "en"} />;
}
