// Reads a Windows security descriptor by security ID. Account and group names are translated by Windows into the system
// language ("Administrators" is "Administratoren" on a German machine), so no rule here compares names.
import { execFileSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

/** SDDL aliases for the principals a loose ACL most often grants, for the error message. */
const NAMES: Record<string, string> = {
  WD: "Everyone",
  BU: "Users",
  AU: "Authenticated Users",
  IU: "Interactive",
  OW: "Owner Rights",
  CO: "Creator Owner",
};

/** SYSTEM and the Administrators group, as SDDL writes them. */
const TRUSTED = new Set(["SY", "BA", "S-1-5-18", "S-1-5-32-544"]);

/**
 * The first principal in `sddl` that is granted access and is not `me`, SYSTEM or Administrators, or null when there is
 * none. Throws when nothing is granted at all, which also covers a missing DACL (access for everyone).
 */
export function sddlBreach(sddl: string, me: string): string | null {
  const dacl = /D:[A-Z_]*((?:\([^)]*\)+)+)/.exec(sddl)?.[1] ?? "";
  let granted = 0;
  for (const ace of dacl.match(/\([^)]*\)/g) ?? []) {
    const fields = ace.slice(1, -1).split(";");
    if (["D", "OD", "XD"].includes(fields[0] ?? "")) continue; // a deny entry grants nothing
    const sid = fields[5] ?? "";
    granted += 1;
    // SDDL writes the machine's built-in Administrator account (relative ID 500) as LA rather than as its SID.
    if (TRUSTED.has(sid) || sid === me || (sid === "LA" && me.endsWith("-500"))) continue;
    return NAMES[sid] ? `${NAMES[sid]} (${sid})` : sid;
  }
  if (granted === 0) throw new Error("its ACL grants no access entry, so it cannot be checked");
  return null;
}

const system32 = (exe: string): string => path.join(process.env.SystemRoot ?? "C:\\Windows", "System32", exe);

let mySid: string | undefined;
function currentSid(): string {
  if (mySid) return mySid;
  const out = execFileSync(system32("whoami.exe"), ["/user", "/fo", "csv", "/nh"], { encoding: "utf8" });
  const found = /S-1-[0-9-]+/.exec(out)?.[0];
  if (!found) throw new Error("whoami reported no security ID");
  return (mySid = found);
}

/** The principal that makes `file` readable beyond its owner, or null. Throws when the ACL cannot be read. */
export function aclBreach(file: string): string | null {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "ckstack-acl-"));
  try {
    const saved = path.join(dir, "acl");
    execFileSync(system32("icacls.exe"), [file, "/save", saved, "/q"], { stdio: "pipe" });
    return sddlBreach(fs.readFileSync(saved, "utf16le"), currentSid());
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}
