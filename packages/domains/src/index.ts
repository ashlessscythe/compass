import type { DomainPack, DomainPackSummary } from "@compass/api";

import mtgV1 from "../packs/mtg/v1.json";
import jewelryV1 from "../packs/jewelry/v1.json";
import clothingV1 from "../packs/clothing/v1.json";
import electronicsV1 from "../packs/electronics/v1.json";
import toolsV1 from "../packs/tools/v1.json";

const packs: Record<string, DomainPack> = {
  mtg: mtgV1 as DomainPack,
  jewelry: jewelryV1 as DomainPack,
  clothing: clothingV1 as DomainPack,
  electronics: electronicsV1 as DomainPack,
  tools: toolsV1 as DomainPack,
};

/** All published domain pack ids. */
export const domainPackIds = Object.keys(packs);

/** Summaries for list endpoints. */
export function listDomainPacks(): DomainPackSummary[] {
  return domainPackIds.map((id) => {
    const pack = packs[id]!;
    return {
      id: pack.id,
      moduleId: pack.moduleId,
      version: pack.version,
      displayName: pack.displayName,
      description: pack.description,
    };
  });
}

/** Full manifest for one pack, or undefined when unknown. */
export function getDomainPack(packId: string): DomainPack | undefined {
  return packs[packId];
}

export { mtgV1, jewelryV1, clothingV1, electronicsV1, toolsV1 };
export type { DomainPack, DomainPackSummary } from "@compass/api";
