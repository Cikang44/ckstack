#!/usr/bin/env node
// Checks the findings schema (proposal P2, study APIPE-356) against fixtures.
// No dependencies: a small validator for the keywords this schema uses.
// Run: node skills/evidence-study/scripts/test-findings-schema.mjs
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const schema = JSON.parse(fs.readFileSync(path.join(here, "..", "references", "findings.schema.json"), "utf8"));

function check(value, s, at, errors) {
  if (s.type) {
    const t = Array.isArray(value) ? "array" : value === null ? "null" : Number.isInteger(value) ? "integer" : typeof value;
    const ok = s.type === "integer" ? t === "integer" : s.type === t;
    if (!ok) return errors.push(`${at}: expected ${s.type}, got ${t}`);
  }
  if (s.enum && !s.enum.includes(value)) errors.push(`${at}: ${JSON.stringify(value)} is not one of ${s.enum.join("|")}`);
  if (typeof value === "string") {
    if (s.minLength !== undefined && value.length < s.minLength) errors.push(`${at}: shorter than ${s.minLength}`);
    if (s.pattern && !new RegExp(s.pattern).test(value)) errors.push(`${at}: ${JSON.stringify(value)} does not match ${s.pattern}`);
  }
  if (typeof value === "number" && s.minimum !== undefined && value < s.minimum) errors.push(`${at}: below ${s.minimum}`);
  if (Array.isArray(value)) {
    if (s.minItems !== undefined && value.length < s.minItems) errors.push(`${at}: needs at least ${s.minItems} item(s)`);
    if (s.items) value.forEach((v, i) => check(v, s.items, `${at}[${i}]`, errors));
  }
  if (value && typeof value === "object" && !Array.isArray(value)) {
    for (const k of s.required ?? []) if (!(k in value)) errors.push(`${at}: missing "${k}"`);
    for (const [k, sub] of Object.entries(s.properties ?? {})) if (k in value) check(value[k], sub, `${at}.${k}`, errors);
    if (s.additionalProperties === false) for (const k of Object.keys(value)) if (!(k in (s.properties ?? {}))) errors.push(`${at}: unexpected "${k}"`);
  }
}

const good = {
  task: "T1.1",
  findings: [{ claim: "SKILL.md names no runtime product", fact_id: "F1", provenance: "primary", support: "direct" }],
  gaps: ["the protocol was not run on a T3 thread"],
  calls_used: 6,
};
const fixtures = [
  ["complete findings pass", good, true],
  ["no gaps line fails (gaps is mandatory)", { ...good, gaps: [] }, false],
  ["a grade outside the vocabulary fails", { ...good, findings: [{ ...good.findings[0], support: "strong" }] }, false],
  ["a missing calls_used fails", (({ calls_used, ...rest }) => rest)(good), false],
  ["a task tag without a number fails", { ...good, task: "T1" }, false],
];

// T3 rejects the JSON Schema "pattern" keyword, so these two forms are checked here, on the output.
function formChecks(value) {
  const errors = [];
  if (typeof value.task === "string" && !/^T[0-9]+\.[0-9]+$/.test(value.task)) errors.push(`$.task: ${JSON.stringify(value.task)} is not a task tag`);
  for (const [i, f] of (value.findings ?? []).entries()) {
    if (typeof f.fact_id === "string" && !/^F[0-9]+(\.[0-9]+)?$/.test(f.fact_id)) errors.push(`$.findings[${i}].fact_id: ${JSON.stringify(f.fact_id)} is not a fact id`);
  }
  return errors;
}

let failed = 0;
for (const [name, value, expectPass] of fixtures) {
  const errors = [];
  check(value, schema, "$", errors);
  if (errors.length === 0) errors.push(...formChecks(value));
  const passed = errors.length === 0;
  const ok = passed === expectPass;
  if (!ok) failed++;
  console.log(`${ok ? "ok  " : "FAIL"} ${name}${errors.length ? ` (${errors[0]})` : ""}`);
}
if (failed) {
  console.error(`${failed} fixture(s) behaved unexpectedly`);
  process.exit(1);
}
console.log("findings schema: all fixtures behaved as expected");
