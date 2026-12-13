#!/usr/bin/env bun
/**
 * Generates the typed itsaplan client for only the operations in openapi.config.json (DEC-003, S-014).
 *
 *   bun scripts/generate-itsaplan-client.js <contract.json> [out.ts]
 *
 * The contract is read from the path given. It lives outside the repo and is never copied into it.
 * The generator refuses a contract whose sha256 differs from openapi.lock.json, or whose info.version
 * differs from the lock version. It builds a document with only the configured operations and writes
 * the openapi-typescript output. The default output is skills/store-contract/itsaplan/client.generated.ts.
 * The output is deterministic: the same contract and config always give the same bytes.
 *
 * Exit codes: 0 ok, 1 generation failed, 2 usage error.
 */
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import openapiTS, { astToString } from "openapi-typescript";

const here = path.dirname(fileURLToPath(import.meta.url));
const ITSAPLAN_DIR = path.join(here, "..", "skills", "store-contract", "itsaplan");
const LOCK_PATH = path.join(ITSAPLAN_DIR, "openapi.lock.json");
const CONFIG_PATH = path.join(ITSAPLAN_DIR, "openapi.config.json");
const DEFAULT_OUT = path.join(ITSAPLAN_DIR, "client.generated.ts");
const METHODS = new Set(["get", "put", "post", "delete", "patch"]);

class UsageError extends Error {}

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, "utf8"));
}

function sha256(file) {
  return crypto.createHash("sha256").update(fs.readFileSync(file)).digest("hex");
}

/** Builds an OpenAPI document holding only the configured operations. */
function selectOperations(contract, config) {
  const doc = {
    openapi: contract.openapi,
    info: { title: `${config.contract} (configured operations)`, version: contract.info?.version },
    paths: {},
  };
  for (const op of config.operations) {
    const method = op.method.toLowerCase();
    if (!METHODS.has(method)) throw new Error(`unsupported method in config: ${op.method}`);
    const item = contract.paths?.[op.path];
    const operation = item?.[method];
    if (!operation) throw new Error(`configured operation is not in the contract: ${op.method} ${op.path}`);
    if (!doc.paths[op.path]) {
      doc.paths[op.path] = item.parameters ? { parameters: item.parameters } : {};
    }
    doc.paths[op.path][method] = operation;
  }
  // The selected operations must be self-contained; otherwise the generator would need the components too.
  if (JSON.stringify(doc.paths).includes('"$ref"')) {
    throw new Error("configured operations use $ref; extend the generator to carry the referenced components");
  }
  return doc;
}

async function main(argv) {
  if (argv.length < 1 || argv.length > 2) {
    throw new UsageError("usage: bun scripts/generate-itsaplan-client.js <contract.json> [out.ts]");
  }
  const contractPath = path.resolve(argv[0]);
  const outPath = path.resolve(argv[1] ?? DEFAULT_OUT);

  const lock = readJson(LOCK_PATH);
  const config = readJson(CONFIG_PATH);

  const actual = sha256(contractPath);
  if (actual !== lock.sha256) {
    throw new Error(`contract sha256 ${actual} does not match lock ${lock.sha256}; refusing to generate`);
  }

  const contract = readJson(contractPath);
  if (contract.info?.version !== lock.version) {
    throw new Error(`contract version ${contract.info?.version} does not match lock ${lock.version}`);
  }

  const doc = selectOperations(contract, config);
  const ast = await openapiTS(doc);
  fs.writeFileSync(outPath, astToString(ast));
  const lines = fs.readFileSync(outPath, "utf8").split("\n").length - 1;
  console.log(`wrote ${outPath} (${config.operations.length} operations, ${lines} lines)`);
}

main(process.argv.slice(2)).catch((err) => {
  console.error(`generate-itsaplan-client: ${err.message}`);
  process.exit(err instanceof UsageError ? 2 : 1);
});
