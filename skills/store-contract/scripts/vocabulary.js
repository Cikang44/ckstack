/**
 * Reads the statuses and label vocabulary from the store contract (its `vocabulary` block).
 *   loadVocabulary(path) -> { states, labels: { exact, patterns }, allows(label), allowsState(state) }
 */
import fs from "node:fs";

export function loadVocabulary(contractPath) {
  const text = fs.readFileSync(contractPath, "utf8");
  const m = text.match(/```vocabulary\n([\s\S]*?)\n```/);
  if (!m) throw new Error(`no vocabulary block in ${contractPath}`);
  const v = JSON.parse(m[1]);
  const patterns = v.labels.patterns.map((p) => new RegExp(p));
  return {
    states: v.states,
    labels: { exact: v.labels.exact, patterns: v.labels.patterns },
    allows: (label) => v.labels.exact.includes(label) || patterns.some((re) => re.test(label)),
    allowsState: (state) => v.states.includes(state),
  };
}
