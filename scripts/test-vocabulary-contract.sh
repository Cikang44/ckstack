#!/usr/bin/env bash
# Oracle for FR-013 slice A: the contract has a machine-readable vocabulary of statuses and labels, and it
# carries every label the itsaplan object model lists.
set -u
root="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
contract="$root/skills/store-contract/references/store-contract.md"
vocab="$root/skills/store-contract/scripts/vocabulary.ts"
[ -f "$vocab" ] || { echo "missing skills/store-contract/scripts/vocabulary.ts"; exit 1; }
bun --input-type=module -e "
import { loadVocabulary } from '$vocab';
const v = loadVocabulary('$contract');
const need = ['volatile','decision','spike','open-question','risk','backlog','deferred','fr'];
const states = ['backlog','todo','in-progress','done','canceled'];
for (const s of states) if (!v.states.includes(s)) { console.log('missing state ' + s); process.exit(1); }
for (const l of need) if (!v.labels.exact.includes(l)) { console.log('missing label ' + l); process.exit(1); }
for (const probe of ['prov:primary','sup:corroborated','ws:3']) if (!v.allows(probe)) { console.log('pattern does not allow ' + probe); process.exit(1); }
if (v.allows('bogus-label')) { console.log('the vocabulary allows an unknown label'); process.exit(1); }
" || exit 1
echo "contract vocabulary: states and labels present; an unknown label is refused"
