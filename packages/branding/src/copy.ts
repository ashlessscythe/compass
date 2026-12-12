import { brand } from "./tokens";

export const siteCopy = {
  brand,
  hero: {
    headline: "Know where everything is.",
    subheadline:
      "Compass is an offline-first asset management platform that maps your digital inventory to real-world locations.",
    primaryCta: "Join the Waitlist",
    secondaryCta: "GitHub",
  },
  features: [
    {
      id: "offline-first",
      title: "Offline First",
      description: "Everything works without internet.",
    },
    {
      id: "nfc-powered",
      title: "NFC Powered",
      description: "Tap a container and instantly open it.",
    },
    {
      id: "find-anything",
      title: "Find Anything",
      description: "Search any item and see exactly where it lives.",
    },
    {
      id: "universal",
      title: "Universal",
      description: "Cards, tools, jewelry, clothing and electronics today. More to come.",
    },
    {
      id: "import",
      title: "Import Existing Collections",
      description: "Import from Deckbox, Moxfield, CSV, and more.",
    },
  ],
  vision: {
    title: "One app for everything you own",
    subtitle: "Five packs ready today. More on the way.",
    items: [
      { id: "cards", packId: "mtg", label: "Cards" },
      { id: "tools", packId: "tools", label: "Tools" },
      { id: "jewelry", packId: "jewelry", label: "Jewelry" },
      { id: "clothing", packId: "clothing", label: "Clothing" },
      { id: "electronics", packId: "electronics", label: "Electronics" },
      { id: "watches", label: "Watches" },
      { id: "lego", label: "LEGO" },
      { id: "home", label: "Home Inventory" },
      { id: "documents", label: "Documents" },
      { id: "camera", label: "Camera Equipment" },
      { id: "collectibles", label: "Collectibles" },
    ],
  },
  waitlist: {
    title: "Be first when Compass launches.",
    description:
      "Join the waitlist for early access. Built for collectors who care where things live.",
    success: "You're on the list. We'll be in touch.",
    placeholder: "you@email.com",
    submit: "Join Waitlist",
  },
  footer: {
    rights: `© ${new Date().getFullYear()} Compass. All rights reserved.`,
  },
} as const;
