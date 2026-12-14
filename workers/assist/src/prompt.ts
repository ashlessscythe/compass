/**
 * Builds the prompt from what the app sends. The prompt is assembled here,
 * not in the app, so it can be tuned without an app release and so the
 * endpoint can't be used as a general-purpose chatbot.
 *
 * Keep in step with apps/mobile/lib/features/assist/domain/assist_prompt.dart
 * (the on-device copy).
 */

export interface AssistContext {
  mode: "voice" | "quickAdd";
  utterance: string;
  pack: {
    itemNoun: string;
    itemNounPlural: string;
    fields: { key: string; label: string; options?: string[] }[];
  };
  focus: string | null;
  places: string[];
  items: { id: string; name: string; where: string; note?: string }[];
  question: string | null;
}

const LIMITS = {
  utterance: 400,
  places: 120,
  placeChars: 100,
  items: 25,
  fields: 30,
  options: 16,
};

function clip(value: unknown, max: number): string {
  return typeof value === "string" ? value.replace(/\s+/g, " ").trim().slice(0, max) : "";
}

/** Validates and trims the request body; null when it isn't usable. */
export function readContext(body: unknown): AssistContext | null {
  if (!body || typeof body !== "object") return null;
  const b = body as Record<string, unknown>;
  const utterance = clip(b.utterance, LIMITS.utterance);
  if (!utterance) return null;
  const pack = (b.pack && typeof b.pack === "object" ? b.pack : {}) as Record<string, unknown>;
  const fields = Array.isArray(pack.fields) ? pack.fields : [];
  const items = Array.isArray(b.items) ? b.items : [];
  const places = Array.isArray(b.places) ? b.places : [];
  return {
    mode: b.mode === "quickAdd" ? "quickAdd" : "voice",
    utterance,
    pack: {
      itemNoun: clip(pack.itemNoun, 30) || "thing",
      itemNounPlural: clip(pack.itemNounPlural, 30) || "things",
      fields: fields
        .slice(0, LIMITS.fields)
        .map((f) => {
          const r = (f ?? {}) as Record<string, unknown>;
          const options = Array.isArray(r.options)
            ? r.options
                .slice(0, LIMITS.options)
                .map((o) => clip(o, 40))
                .filter(Boolean)
            : undefined;
          return {
            key: clip(r.key, 60),
            label: clip(r.label, 40),
            ...(options?.length ? { options } : {}),
          };
        })
        .filter((f) => f.key && f.label),
    },
    focus: clip(b.focus, LIMITS.placeChars) || null,
    places: places
      .slice(0, LIMITS.places)
      .map((p) => clip(p, LIMITS.placeChars))
      .filter(Boolean),
    items: items
      .slice(0, LIMITS.items)
      .map((i) => {
        const r = (i ?? {}) as Record<string, unknown>;
        const note = clip(r.note, 120);
        return {
          id: clip(r.id, 64),
          name: clip(r.name, 80),
          where: clip(r.where, LIMITS.placeChars),
          ...(note ? { note } : {}),
        };
      })
      .filter((i) => i.id && i.name),
    question: clip(b.question, 160) || null,
  };
}

export const SYSTEM_PROMPT = `You turn one spoken or typed sentence from a home inventory app into a single JSON command. The person keeps physical things in places (rooms) and containers (boxes, bins, cases, shelves). Never invent places, containers or ids that aren't listed unless the person clearly asks to make something new.

Kinds:
- add: put new things into the inventory. items = what (name without articles, quantity). itemKind = "container" or "place" only when they make a box/bin/room, else "item". target = where, innermost first, using listed names when they match.
- move: move an existing thing. subjectId = the id of the listed item they mean (use colour, marks, notes and where to pick it), else subject = its name. target = destination, innermost first.
- goTo: go into a place or container. subject = its name.
- look: "what do you see / what's here".
- whereAmI: "where are we".
- whatsIn: list a place or container. subject = its name.
- describe: tell about one thing. subjectId or subject.
- whereIs: find where a thing is. subjectId or subject.
- editDetails: start filling in details of a thing. subjectId or subject.
- setDetails: set details of one existing thing in one go, or of the thing being added when kind is add. fields = [{key, value}] using only the listed field keys; anything else they describe (marks, wear, remarks) goes in notes as a short sentence.
- help: they ask what they can say.
- none: chatter to someone else, unclear, a question about something else, or anything asking to delete or remove. Deleting is never allowed.

For add you may also fill fields and notes from a rambling description ("a blue Levi's jacket, medium, little tear on the cuff" -> items [{"name":"Blue Levi's jacket","quantity":1}], fields size=M style values from the options when they match, notes "Little tear on the cuff.").
Use "add" with subjectId null. Leave unused parts empty ([] or null). confidence: 0..1, how sure you are this is a command for the app.
Answer with the JSON object only.`;

/** The user turn: the context as compact lines, then the sentence. */
export function userPrompt(ctx: AssistContext): string {
  const lines: string[] = [];
  lines.push(`Things are called "${ctx.pack.itemNoun}" (plural "${ctx.pack.itemNounPlural}").`);
  if (ctx.pack.fields.length) {
    lines.push("Field keys:");
    for (const f of ctx.pack.fields) {
      lines.push(`- ${f.key} (${f.label})${f.options ? `: ${f.options.join(", ")}` : ""}`);
    }
  }
  lines.push(`We are in: ${ctx.focus ?? "the top level"}`);
  if (ctx.places.length) {
    lines.push("Places and containers (outer > inner):");
    for (const p of ctx.places) lines.push(`- ${p}`);
  }
  if (ctx.items.length) {
    lines.push("Items that may be meant:");
    for (const i of ctx.items) {
      lines.push(`- id ${i.id}: ${i.name}, in ${i.where || "nowhere"}${i.note ? `. Note: ${i.note}` : ""}`);
    }
  }
  if (ctx.question) lines.push(`The app just asked: "${ctx.question}"`);
  lines.push(ctx.mode === "quickAdd" ? "Typed:" : "Heard:");
  lines.push(ctx.utterance);
  return lines.join("\n");
}
