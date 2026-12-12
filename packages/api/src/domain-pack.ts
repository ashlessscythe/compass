import type { AttributeValueType, ModuleId } from "./types";

export interface DomainPackAssetType {
  id: string;
  name: string;
  moduleId: ModuleId;
  description?: string | null;
  parentId?: string | null;
}

export interface DomainPackAttributeDefinition {
  id: string;
  key: string;
  valueType: AttributeValueType;
  assetTypeId?: string | null;
  moduleId?: ModuleId | null;
  displayName?: string | null;
  unit?: string | null;
  vocabularyKey?: string | null;
  /** Free-text field with type-ahead options from this vocabulary (stores the text). */
  suggestionsKey?: string | null;
  required?: boolean;
}

export interface DomainPackControlledValue {
  id: string;
  vocabularyKey: string;
  canonicalKey: string;
  label: string;
  parentId?: string | null;
}

export interface DomainPackCsvField {
  key: string;
  required?: boolean;
  attributeKey?: string;
  headerAliases: string[];
}

export interface DomainPackCsvDialect {
  id: string;
  detectHeaders: string[];
}

export interface DomainPackCsvImport {
  fields: DomainPackCsvField[];
  dialects: DomainPackCsvDialect[];
}

export type DomainPackCsvExportSource =
  | "asset.name"
  | "asset.quantity"
  | "asset.notes"
  | "asset.path";

export interface DomainPackCsvExportColumn {
  header: string;
  source?: DomainPackCsvExportSource;
  attributeKey?: string;
}

export interface DomainPackCsvExport {
  columns: DomainPackCsvExportColumn[];
}

export interface DomainPackCatalogProvider {
  id: string;
  matchKeys: string[];
}

export interface DomainPackProviders {
  catalog?: DomainPackCatalogProvider;
}

export interface DomainPack {
  id: string;
  moduleId: ModuleId;
  version: string;
  displayName: string;
  description: string;
  tagline?: string;
  defaultAssetTypeId: string;
  assetTypes: DomainPackAssetType[];
  attributeDefinitions: DomainPackAttributeDefinition[];
  controlledValues: DomainPackControlledValue[];
  csvImport: DomainPackCsvImport;
  csvExport: DomainPackCsvExport;
  providers: DomainPackProviders;
  /** How quick add and voice mode talk about this pack's things. */
  voice?: DomainPackVoice;
}

/** Words and reading rules for quick add and voice mode. */
export interface DomainPackVoice {
  /** What one thing is called aloud: "card", "piece". */
  itemNoun?: string;
  itemNounPlural?: string;
  /** "my ring" vs "this Sol Ring". */
  owner?: string;
  /** Sum up lists by last word ("3 rings") or by full name. */
  groupBy?: "noun" | "name";
  /** Sample names for quick add tiles. */
  exampleItems?: string[];
  /** Attribute keys read aloud when describing a thing, in order. */
  describe?: string[];
  /** Attribute keys voice mode asks for when filling in details, in order. */
  edit?: string[];
  /**
   * How to ask for a detail aloud, by attribute key, without "?". Also
   * `notes` (the closing description question; put "notes" in `edit` to
   * place it) and `more` (the final "Anything else?").
   */
  ask?: Record<string, string | DomainPackVoicePrompt>;
}

/** A detail question with wordier (Slow) and shorter (Fast) takes. */
export interface DomainPackVoicePrompt {
  normal: string;
  slow?: string;
  fast?: string;
}

export interface DomainPackSummary {
  id: string;
  moduleId: ModuleId;
  version: string;
  displayName: string;
  description: string;
}
