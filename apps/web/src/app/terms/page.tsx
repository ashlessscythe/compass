import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";
import { SiteHeader } from "@/components/layout/site-header";
import { SiteFooter } from "@/components/layout/site-footer";

export const metadata: Metadata = {
  title: "Terms of Use",
  description: "Terms of use for the Compass app, Compass Pro and Compass Sync.",
};

const LAST_UPDATED = "December 2, 2026";

const APPLE_EULA = "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="mt-10">
      <h2 className="font-display text-xl font-semibold tracking-tight">{title}</h2>
      <div className="mt-3 space-y-3 text-muted-foreground">{children}</div>
    </section>
  );
}

const linkClass = "text-primary underline-offset-4 hover:underline";

export default function TermsPage() {
  return (
    <>
      <SiteHeader />
      <main id="main" className="mx-auto max-w-3xl px-6 pb-24 pt-32">
        <h1 className="font-display text-4xl font-semibold tracking-tight">Terms of Use</h1>
        <p className="mt-3 text-sm text-muted-foreground">Last updated {LAST_UPDATED}</p>
        <p className="mt-6 text-muted-foreground">
          These terms cover the Compass iPhone app, its in-app purchases and Compass Sync.
          The app is licensed to you under Apple&apos;s{" "}
          <Link href={APPLE_EULA} className={linkClass}>
            Licensed Application End User License Agreement
          </Link>{" "}
          (the Standard EULA). The points below add detail about Compass and do not limit
          the rights that agreement gives you.
        </p>

        <Section title="The free app">
          <p>
            The free app is the complete local inventory. Your places, containers and items
            are stored on your device and stay yours. You can export them to CSV at any time.
          </p>
        </Section>

        <Section title="Compass Pro">
          <p>
            Compass Pro is a one-time, non-consumable purchase that unlocks advanced features
            on every device signed in to the same Apple Account. Use Restore in the app to
            unlock it again after reinstalling.
          </p>
        </Section>

        <Section title="Compass Sync subscription">
          <p>
            Compass Sync is an auto-renewing subscription, offered monthly or yearly at the
            price shown in the app before you buy. Payment is charged to your Apple Account
            when you confirm the purchase.
          </p>
          <p>
            The subscription renews automatically unless it is cancelled at least 24 hours
            before the end of the current period, and your account is charged for renewal
            within the 24 hours before the period ends. You can manage or cancel it in your
            App Store account settings. Refunds are handled by Apple.
          </p>
          <p>
            If Sync ends, the inventory on your device keeps working. You can delete your Sync
            account and the data stored with it at any time in Settings → Sync → Delete Sync
            account. Deleting the account does not cancel an App Store subscription; cancel
            that separately in your App Store account settings.
          </p>
        </Section>

        <Section title="Acceptable use">
          <p>
            Don&apos;t use Compass Sync to store unlawful content or to disrupt the service,
            for example by scripting excessive requests. We may suspend accounts that do.
          </p>
        </Section>

        <Section title="Third-party data">
          <p>
            Card details and images come from Scryfall and other sources and are provided as
            is. Compass is not affiliated with or endorsed by Wizards of the Coast or Scryfall.
          </p>
        </Section>

        <Section title="Changes and contact">
          <p>
            We will update this page when these terms change and show the date above. How we
            handle your data is described in the{" "}
            <Link href="/privacy" className={linkClass}>
              Privacy policy
            </Link>
            . For questions, see{" "}
            <Link href="/support" className={linkClass}>
              Support
            </Link>
            .
          </p>
        </Section>
      </main>
      <SiteFooter />
    </>
  );
}
