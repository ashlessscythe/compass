import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";
import { SiteHeader } from "@/components/layout/site-header";
import { SiteFooter } from "@/components/layout/site-footer";
import { siteConfig } from "@/lib/site";

export const metadata: Metadata = {
  title: "Support",
  description: "Get help with the Compass app.",
};

const linkClass = "text-primary underline-offset-4 hover:underline";

function Question({ q, children }: { q: string; children: ReactNode }) {
  return (
    <div className="mt-8">
      <h3 className="font-medium text-foreground">{q}</h3>
      <div className="mt-2 text-muted-foreground">{children}</div>
    </div>
  );
}

export default function SupportPage() {
  const issues = `${siteConfig.github}/issues/new`;

  return (
    <>
      <SiteHeader />
      <main id="main" className="mx-auto max-w-3xl px-6 pb-24 pt-32">
        <h1 className="font-display text-4xl font-semibold tracking-tight">Support</h1>
        <p className="mt-6 text-muted-foreground">
          Found a bug, have a question, or want your Sync data deleted?{" "}
          <Link href={issues} className={linkClass}>
            Open an issue on GitHub
          </Link>{" "}
          and we will get back to you. Please do not include private details about your
          inventory in a public issue.
        </p>

        <h2 className="mt-12 font-display text-xl font-semibold tracking-tight">
          Common questions
        </h2>

        <Question q="Do I need an account?">
          No. Compass works fully offline and stores everything on your device. An account
          (Sign in with Apple) is only used for the optional Compass Sync subscription.
        </Question>

        <Question q="How do I back up or move my inventory?">
          Use Settings → Export CSV to save a copy at any time, and Import CSV to bring it
          back. Export is free.
        </Question>

        <Question q="How do NFC tags work?">
          Open a container and tap the NFC button to pair a sticker. Later, tap Scan NFC on
          the home screen and hold your iPhone near the sticker to open that container.
        </Question>

        <Question q="I bought Compass Pro. How do I restore it?">
          Open Settings → Themes and tap Restore. Purchases are tied to your Apple ID.
        </Question>

        <Question q="How do I cancel Compass Sync?">
          Subscriptions are managed by Apple: open the Settings app → your name →
          Subscriptions → Compass Sync.
        </Question>

        <Question q="How do I delete my Sync account?">
          In the app, open Settings → Sync → Delete Sync account. This permanently deletes
          the account and the inventory stored with it on our servers; the inventory on your
          device stays. It does not cancel an App Store subscription, so cancel that too if
          you subscribed. If you no longer have the app, open a GitHub issue asking for
          deletion (no need to share any inventory details) and we will delete it within 30
          days. See the{" "}
          <Link href="/privacy" className={linkClass}>
            privacy policy
          </Link>
          .
        </Question>
      </main>
      <SiteFooter />
    </>
  );
}
