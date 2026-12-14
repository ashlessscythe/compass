/**
 * The structured command the model returns. It mirrors what Compass's own
 * rule-based parsers produce, so the app can run it through the same paths
 * (and the same confirm step) as a sentence the rules understood.
 *
 * There is deliberately no "delete" kind: voice and quick add never delete.
 */

export const COMMAND_KINDS = [
  "add",
  "move",
  "goTo",
  "look",
  "whereAmI",
  "whatsIn",
  "describe",
  "whereIs",
  "editDetails",
  "setDetails",
  "help",
  "none",
] as const;

export type CommandKind = (typeof COMMAND_KINDS)[number];

export const ITEM_KINDS = ["item", "container", "place"] as const;
export type ItemKind = (typeof ITEM_KINDS)[number];

export interface AssistItem {
  name: string;
  quantity: number;
}

export interface AssistField {
  key: string;
  value: string;
}

export interface AssistCommand {
  kind: CommandKind;
  itemKind: ItemKind;
  items: AssistItem[];
  /** An id from the context's candidate items, when the sentence is about one. */
  subjectId: string | null;
  /** The thing talked about, in words, when it isn't one of the candidates. */
  subject: string | null;
  /** Where, innermost first: ["Bin", "Garage"]. */
  target: string[];
  fields: AssistField[];
  notes: string | null;
  confidence: number;
}

/** JSON schema handed to Workers AI's structured output. */
export const COMMAND_SCHEMA = {
  type: "object",
  properties: {
    kind: { type: "string", enum: [...COMMAND_KINDS] },
    itemKind: { type: "string", enum: [...ITEM_KINDS] },
    items: {
      type: "array",
      items: {
        type: "object",
        properties: {
          name: { type: "string" },
          quantity: { type: "integer" },
        },
        required: ["name", "quantity"],
      },
    },
    subjectId: { type: ["string", "null"] },
    subject: { type: ["string", "null"] },
    target: { type: "array", items: { type: "string" } },
    fields: {
      type: "array",
      items: {
        type: "object",
        properties: {
          key: { type: "string" },
          value: { type: "string" },
        },
        required: ["key", "value"],
      },
    },
    notes: { type: ["string", "null"] },
    confidence: { type: "number" },
  },
  required: [
    "kind",
    "itemKind",
    "items",
    "subjectId",
    "subject",
    "target",
    "fields",
    "notes",
    "confidence",
  ],
} as const;

const MAX_TEXT = 120;
const MAX_ITEMS = 8;
const MAX_TARGET = 4;
const MAX_FIELDS = 12;

function text(value: unknown, max = MAX_TEXT): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.replace(/\s+/g, " ").trim();
  return trimmed ? trimmed.slice(0, max) : null;
}

/**
 * Checks and trims what the model sent back. Anything malformed becomes a
 * "none" command, never an error the app has to handle, and ids or field
 * keys that weren't in the context are dropped so the model can't point at
 * things that don't exist.
 */
export function sanitizeCommand(
  raw: unknown,
  allowed: { itemIds: Set<string>; fieldKeys: Set<string> },
): AssistCommand {
  const none: AssistCommand = {
    kind: "none",
    itemKind: "item",
    items: [],
    subjectId: null,
    subject: null,
    target: [],
    fields: [],
    notes: null,
    confidence: 0,
  };
  if (!raw || typeof raw !== "object") return none;
  const r = raw as Record<string, unknown>;
  const kind = COMMAND_KINDS.includes(r.kind as CommandKind)
    ? (r.kind as CommandKind)
    : "none";
  if (kind === "none") return none;
  const itemKind = ITEM_KINDS.includes(r.itemKind as ItemKind)
    ? (r.itemKind as ItemKind)
    : "item";

  const items: AssistItem[] = [];
  if (Array.isArray(r.items)) {
    for (const entry of r.items.slice(0, MAX_ITEMS)) {
      if (!entry || typeof entry !== "object") continue;
      const e = entry as Record<string, unknown>;
      const name = text(e.name);
      if (!name) continue;
      const q = Number(e.quantity);
      items.push({
        name,
        quantity: Number.isFinite(q) ? Math.min(99, Math.max(1, Math.round(q))) : 1,
      });
    }
  }

  const subjectId =
    typeof r.subjectId === "string" && allowed.itemIds.has(r.subjectId)
      ? r.subjectId
      : null;

  const target: string[] = [];
  if (Array.isArray(r.target)) {
    for (const t of r.target.slice(0, MAX_TARGET)) {
      const name = text(t);
      if (name) target.push(name);
    }
  }

  const fields: AssistField[] = [];
  if (Array.isArray(r.fields)) {
    for (const entry of r.fields.slice(0, MAX_FIELDS)) {
      if (!entry || typeof entry !== "object") continue;
      const f = entry as Record<string, unknown>;
      const key = typeof f.key === "string" ? f.key.trim() : "";
      const value = text(f.value);
      if (!value || !allowed.fieldKeys.has(key)) continue;
      fields.push({ key, value });
    }
  }

  const confidence = Number(r.confidence);
  return {
    kind,
    itemKind,
    items,
    subjectId,
    subject: text(r.subject),
    target,
    fields,
    notes: text(r.notes, 500),
    confidence: Number.isFinite(confidence)
      ? Math.min(1, Math.max(0, confidence))
      : 0.5,
  };
}

/** Pulls the first JSON object out of a model reply (some wrap it in prose or fences). */
export function extractJson(reply: unknown): unknown {
  if (reply && typeof reply === "object") return reply;
  if (typeof reply !== "string") return null;
  const cleaned = reply.replace(/<think>[\s\S]*?<\/think>/g, "");
  const start = cleaned.indexOf("{");
  const end = cleaned.lastIndexOf("}");
  if (start < 0 || end <= start) return null;
  try {
    return JSON.parse(cleaned.slice(start, end + 1));
  } catch {
    return null;
  }
}
