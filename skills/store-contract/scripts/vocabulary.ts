/**
 * Reads the statuses and label vocabulary from the store contract (its `vocabulary` block).
 *   loadVocabulary(path) -> { states, labels: { exact, patterns }, allows(label), allowsState(state) }
 */
import fs from "node:fs";

export interface Vocabulary {
  states: string[];
  labels: { exact: string[]; patterns: string[] };
  allows: (label: string) => boolean;
  allowsState: (state: string) => boolean;
}

interface VocabularyBlock {
  states: string[];
  labels: { exact: string[]; patterns: string[] };
}

export function loadVocabulary(contractPath: string): Vocabulary {
  const text = fs.readFileSync(contractPath, "utf8");
  const m = text.match(/```vocabulary\n([\s\S]*?)\n```/);
  if (!m) throw new Error(`no vocabulary block in ${contractPath}`);
  const v = JSON.parse(m[1]!) as VocabularyBlock;
  const patterns = v.labels.patterns.map((p) => new RegExp(p));
  return {
    states: v.states,
    labels: { exact: v.labels.exact, patterns: v.labels.patterns },
    allows: (label: string) => v.labels.exact.includes(label) || patterns.some((re) => re.test(label)),
    allowsState: (state: string) => v.states.includes(state),
  };
}
