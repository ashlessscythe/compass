import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";
import { SiteHeader } from "@/components/layout/site-header";
import { SiteFooter } from "@/components/layout/site-footer";
import { siteConfig } from "@/lib/site";

export const metadata: Metadata = {
  title: "Privacy",
  description: "Privacy policy for the Compass app and website.",
};

const LAST_UPDATED = "December 14, 2026";

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="mt-10">
      <h2 className="font-display text-xl font-semibold tracking-tight">{title}</h2>
      <div className="mt-3 space-y-3 text-muted-foreground">{children}</div>
    </section>
  );
}

const linkClass = "text-primary underline-offset-4 hover:underline";

export default function PrivacyPage() {
  return (
    <>
      <SiteHeader />
      <main id="main" className="mx-auto max-w-3xl px-6 pb-24 pt-32">
        <h1 className="font-display text-4xl font-semibold tracking-tight">Privacy</h1>
        <p className="mt-3 text-sm text-muted-foreground">Last updated {LAST_UPDATED}</p>
        <p className="mt-6 text-muted-foreground">
          Compass is built to keep your inventory on your own device. This policy covers
          the Compass iPhone app and this website. We do not sell personal data, show ads,
          or use advertising trackers.
        </p>

        <Section title="Data stored on your device">
          <p>
            The places, containers, items, notes and attributes you add, your settings, and
            any NFC tag IDs you pair are stored only on your device. They are not sent to us
            unless you turn on Compass Sync. CSV files you export go only where you choose to
            share or save them.
          </p>
        </Section>

        <Section title="Compass Sync (optional subscription)">
          <p>
            If you use Compass Sync and sign in with Apple, we receive a stable,
            anonymous Apple account identifier (not your name or email address) and store a
            copy of your inventory (places, containers, items and their details) on our
            servers so it can be backed up and synced. We use it only to provide Sync.
          </p>
          <p>
            You can sign out of Sync at any time in Settings. To delete your Sync account and
            all inventory stored with it, open Settings → Sync → Delete Sync account in the
            app. Deletion is immediate and permanent and does not touch the inventory on your
            device. If you no longer have the app, contact us using the support page and we
            will delete the account within 30 days.
          </p>
        </Section>

        <Section title="Purchases">
          <p>
            Purchases are processed by Apple. We use RevenueCat to check which features you
            have unlocked; it receives an anonymous app user ID and your purchase history,
            never your payment details. See the{" "}
            <Link href="https://www.revenuecat.com/privacy" className={linkClass}>
              RevenueCat privacy policy
            </Link>
            .
          </p>
        </Section>

        <Section title="Card lookups and domain packs">
          <p>
            When you use the Magic: The Gathering catalog, the app requests card details and
            images from{" "}
            <Link href="https://scryfall.com/docs/privacy" className={linkClass}>
              Scryfall
            </Link>
            . Those requests include the card name, set or identifier being looked up and your
            network address, but no information about you or the rest of your inventory.
          </p>
          <p>
            Installing or updating a domain pack downloads it from {siteConfig.url.replace(/^https?:\/\//, "")} or
            the address you enter. Our hosting provider keeps standard server logs, such as IP
            address and request time, for security and reliability.
          </p>
        </Section>

        <Section title="Voice and smart understanding">
          <p>
            Voice mode recognises speech on your phone by default (Settings › Voice › Keep
            voice on this phone). When Compass&apos;s own rules can&apos;t follow a sentence,
            smart understanding uses Apple Intelligence on the phone where it is available, and
            nothing leaves the device.
          </p>
          <p>
            If you turn off &quot;Keep voice on this phone&quot; and your phone has no Apple
            Intelligence, a sentence the rules can&apos;t follow is sent to our language model on
            Cloudflare Workers AI, together with your pack&apos;s field names and the names of
            your places, containers and the few items it may be about. It is used to answer that
            request only and is not stored or logged by us. To enforce daily limits we keep a
            one-way hash of an app install ID and counts of requests. Turn off Smart
            understanding to stop this entirely.
          </p>
          <p>
            If you pick a cloud voice (Settings › Voice › Voice) with &quot;Keep voice on this
            phone&quot; off, the text of each spoken reply from Compass (for example &quot;Got
            it. The black case has seven pieces.&quot;) is sent to our voice service on
            Cloudflare Workers AI, which uses Deepgram&apos;s Aura model, and the audio is sent
            back. Your own voice is never sent. Short replies are cached, keyed by a one-way
            hash of their text, so common ones play instantly. Pick a voice under &quot;On this
            phone&quot; to stop this.
          </p>
          <p>
            If you turn on Share voice stats, the app sends counts and timings every few hours
            (how often the rules missed, which model answered, how long it took). These never
            include what you said or what you own.
          </p>
        </Section>

        <Section title="Website and waitlist">
          <p>
            If you join the waitlist we store your email address only to tell you about
            product updates and early access. You can ask us to remove it at any time. This
            site may use standard hosting analytics and does not embed advertising trackers.
          </p>
        </Section>

        <Section title="Children">
          <p>
            Compass is a general-audience app. We do not knowingly collect personal
            information from children.
          </p>
        </Section>

        <Section title="Changes and contact">
          <p>
            We will update this page when our practices change and show the date above. For
            questions or deletion requests, see{" "}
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
