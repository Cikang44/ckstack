/**
 * The study-root rules, shared by the checker (check-study.js) and the index generator (build-index.js), so both see
 * the same study in the same store (FR-007, S-002). Pure functions over the nodes and documents the store lists; they
 * read nothing and write nothing.
 *
 *   isRoot(node)          a study root is any [STUDY] node: a top-level study, or one nested in another study (FR-023).
 *   studyName(root)       a study's name is its root's title without the [STUDY] tag.
 *   studyRules({ nodes, docs, indexIds })
 *                         -> { roots, parentStudyOf(root), mapsFor(root) }
 *
 * A top-level study's map is a child of the study index, and its title is exactly the study's name (FR-022). A nested
 * study's map is a child of its parent study's map. indexIds is the set of ids (as strings) of the study index
 * documents; each caller computes it from the documents it has read.
 */

/** A node or document as the store lists it: only the fields the study rules read. */
export interface StudyItem {
  id: string | number | null;
  title: string;
  parent?: string | number | null;
}

export type StudyNode = StudyItem;
export type StudyDoc = StudyItem;

export interface StudyRulesInput {
  nodes: StudyNode[];
  docs: StudyDoc[];
  indexIds: Set<string>;
}

export interface StudyRules {
  roots: StudyNode[];
  parentStudyOf: (root: StudyNode) => StudyNode | undefined;
  mapsFor: (root: StudyNode, depth?: number) => StudyDoc[];
}

// A study root is any [STUDY] node: a top-level study, or a study nested inside another study (FR-023).
export const isRoot = (n: { title: string }): boolean => /^\[STUDY\]/.test(n.title);

// A study's name is its root's title without the [STUDY] tag. A study map is a child of the study index, and its title
// is exactly that name (FR-022): the index is the entry point, so the map carries no "Study map" prefix.
export const studyName = (n: { title: string }): string => n.title.replace(/^\[STUDY\]\s*/, "");

export function studyRules({ nodes, docs, indexIds }: StudyRulesInput): StudyRules {
  const roots = nodes.filter(isRoot);

  // The study a root sits inside, if any. A top-level study has none.
  const parentStudyOf = (root: StudyNode): StudyNode | undefined =>
    root.parent === null || root.parent === undefined ? undefined : roots.find((r) => String(r.id) === String(root.parent));

  // The study maps of a root: documents titled with its name, under the study index (top level) or under the parent
  // study's maps (nested). The depth guard stops a malformed parent cycle from recursing forever.
  const mapsFor = (root: StudyNode, depth = 0): StudyDoc[] => {
    if (depth > 50) return [];
    const parent = parentStudyOf(root);
    const homes = parent ? new Set(mapsFor(parent, depth + 1).map((d) => String(d.id))) : indexIds;
    return docs.filter((d) => d.title === studyName(root) && homes.has(String(d.parent)));
  };

  return { roots, parentStudyOf, mapsFor };
}
