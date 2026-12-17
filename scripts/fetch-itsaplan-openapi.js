#!/usr/bin/env node
/**
 * Pins the itsaplan OpenAPI contract (DEC-003), and checks the pin.
 *
 * Fetch: refused (FR-108; DEC-001, DEC-005). The store daemon serves MCP, not the REST document at /api/docs/json, and no
 *   session holds the tracker key. Fetching the document is an owner step: the owner fetches it with the owner's key, then
 *   records its sha256 and fetchedAt in openapi.lock.json. This script reads no key and makes no request.
 *
 * Check the lock (no network):
 *   bun scripts/fetch-itsaplan-openapi.js --check-lock [--allow-pending]
 *   Verifies that openapi.lock.json is well formed and that openapi.config.json lists only issue and
 *   document operations. A PENDING sha256 or fetchedAt fails unless --allow-pending is given.
 *
 * Exit codes: 0 ok, 1 check failed or fetch refused, 2 usage error.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const ITSAPLAN_DIR = path.join(here, "..", "skills", "store-contract", "itsaplan");
const LOCK_PATH = path.join(ITSAPLAN_DIR, "openapi.lock.json");
const CONFIG_PATH = path.join(ITSAPLAN_DIR, "openapi.config.json");
const PENDING = "PENDING";
const CONTRACT_NAME = "It's a Plan API";
const SOURCE_PATH = "/api/docs/json";
const METHODS = new Set(["GET", "POST", "PUT", "PATCH", "DELETE"]);
const AREAS = new Set(["issue", "document"]);
const REFUSAL = "refused: fetching the itsaplan contract is an owner step. The store daemon serves MCP, not the REST document at /api/docs/json, and no session holds the tracker key (FR-108). The owner fetches the document with the owner's key, then records its sha256 and fetchedAt in openapi.lock.json.";

class UsageError extends Error {}

function parseArgs(argv) {
  const args = { allowPending: false };
  for (const flag of argv) {
    if (flag === "--check-lock") continue;
    if (flag === "--allow-pending") args.allowPending = true;
    else throw new UsageError(`unknown argument: ${flag}`);
  }
  return args;
}

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, "utf8"));
}

/** Returns the problems found and the summary lines to print. An empty problem list means the lock and config are well formed. */
function checkLockFiles({ lock, config, allowPending }) {
  const problems = [];
  const info = [];

  if (!lock || typeof lock !== "object" || Array.isArray(lock)) {
    problems.push("openapi.lock.json must be a JSON object");
  } else {
    info.push(`lock: version ${lock.version}, openapi ${lock.openapi}, sha256 ${lock.sha256}, fetchedAt ${lock.fetchedAt}`);
    if (lock.contract !== CONTRACT_NAME) problems.push(`lock contract must be "${CONTRACT_NAME}"`);
    if (typeof lock.version !== "string" || !/^\d+\.\d+\.\d+$/.test(lock.version)) {
      problems.push("lock version must be a semver string such as 1.15.0");
    }
    if (lock.openapi !== "3.0.3") problems.push('lock openapi must be "3.0.3"');
    if (lock.source !== SOURCE_PATH) problems.push(`lock source must be "${SOURCE_PATH}"`);

    const hashPending = lock.sha256 === PENDING;
    const datePending = lock.fetchedAt === PENDING;
    if (!hashPending && (typeof lock.sha256 !== "string" || !/^[0-9a-f]{64}$/.test(lock.sha256))) {
      problems.push('lock sha256 must be 64 lowercase hex characters or "PENDING"');
    }
    if (!datePending && (typeof lock.fetchedAt !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(lock.fetchedAt))) {
      problems.push('lock fetchedAt must be a YYYY-MM-DD date or "PENDING"');
    }
    if (hashPending !== datePending) {
      problems.push("lock sha256 and fetchedAt must both be PENDING or both be set");
    }
    if ((hashPending || datePending) && !allowPending) {
      problems.push("lock is PENDING: fill sha256 and fetchedAt from a fetch, or pass --allow-pending to accept it");
    }
  }

  if (!config || typeof config !== "object" || Array.isArray(config)) {
    problems.push("openapi.config.json must be a JSON object");
  } else {
    if (config.basePath !== "/api") problems.push('config basePath must be "/api"');
    if (!Array.isArray(config.operations) || config.operations.length === 0) {
      problems.push("config operations must be a non-empty array");
    } else {
      const seen = new Set();
      const counts = { issue: 0, document: 0 };
      config.operations.forEach((op, i) => {
        const where = `config operations[${i}]`;
        if (!op || typeof op !== "object") {
          problems.push(`${where} must be an object`);
          return;
        }
        if (!AREAS.has(op.area)) problems.push(`${where} area must be "issue" or "document", not ${JSON.stringify(op.area)}`);
        else counts[op.area] += 1;
        if (!METHODS.has(op.method)) problems.push(`${where} method must be one of ${[...METHODS].join(", ")}`);
        if (typeof op.path !== "string" || !op.path.startsWith("/")) problems.push(`${where} path must start with "/"`);
        const key = `${op.method} ${op.path}`;
        if (seen.has(key)) problems.push(`${where} duplicates ${key}`);
        seen.add(key);
      });
      if (counts.issue === 0) problems.push("config must keep at least one issue operation");
      if (counts.document === 0) problems.push("config must keep at least one document operation");
      info.push(`config: ${config.operations.length} operations (issue ${counts.issue}, document ${counts.document})`);
    }
  }

  return { problems, info };
}

function runCheckLock(allowPending) {
  let lock;
  let config;
  try {
    lock = readJson(LOCK_PATH);
  } catch (err) {
    console.log(`FAIL: cannot read openapi.lock.json: ${err.message}`);
    console.log("check-lock: FAIL");
    return 1;
  }
  try {
    config = readJson(CONFIG_PATH);
  } catch (err) {
    console.log(`FAIL: cannot read openapi.config.json: ${err.message}`);
    console.log("check-lock: FAIL");
    return 1;
  }
  const { problems, info } = checkLockFiles({ lock, config, allowPending });
  for (const line of info) console.log(line);
  for (const p of problems) console.log(`FAIL: ${p}`);
  if (problems.length > 0) {
    console.log("check-lock: FAIL");
    return 1;
  }
  console.log(lock.sha256 === PENDING ? "check-lock: OK (pending hash allowed)" : "check-lock: OK");
  return 0;
}

async function main(argv) {
  // Only the lock check runs here. Any other call is the fetch, refused before it reads a file or sends a request (FR-108).
  if (!argv.includes("--check-lock")) {
    console.error(REFUSAL);
    return 1;
  }
  let args;
  try {
    args = parseArgs(argv);
  } catch (err) {
    console.error(`usage: ${err.message}`);
    console.error("usage: bun scripts/fetch-itsaplan-openapi.js --check-lock [--allow-pending]");
    return 2;
  }
  return runCheckLock(args.allowPending);
}

if (import.meta.main ?? process.argv[1] === fileURLToPath(import.meta.url)) {
  process.exitCode = await main(process.argv.slice(2));
}
