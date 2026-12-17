---
name: keymap-gate
description: Drop a client from `changes_for` in spec/vectors/keymap once its runner gates the cases (SPEC-KEYMAP §8.1), remove emptied `change` markers, and keep bindings.json, keymap.cases.json, the family README and docs/SPEC-KEYMAP.md in step. Use when a client wave lands keymap behaviour.
argument-hint: "<client: web|apple|tui|admin> <change marker, e.g. PNAV> [context or case-id prefix]"
---

# Keymap gate: $ARGUMENTS

## The rule (SPEC-KEYMAP §8.1, `spec/vectors/keymap/README.md`)

- A case with `change` runs **report-only** on the clients in `changes_for` (all its clients when `changes_for` is absent) until the wave that implements it lands; that wave makes it gating **in the same change**.
- A pass is not a reason to drop a client (a no-op case already passes). Drop a client only when its runner really gates the case.
- A binding row in `bindings.json` loses a client only when that client gates every case the row backs.
- When `changes_for` empties (every client gates), remove both `change` and `changes_for` from the case or row.
- Key changes update `docs/SPEC-KEYMAP.md` and the `spec/vectors/keymap` data together; a key change in one client means all clients.

## Steps

1. Make the client's runner gate the cases (web: the `*.vectors.test.ts` runners such as `nav/nav-keys.vectors.test.ts`, `src/test/pnav-gate.ts`; Apple: `P2KeymapVectorTests` and siblings; TUI: `ui/keymap_vectors_test.go`, which reads `changes_for`; admin: `src/lib/keys/keymap.vectors.test.ts`). Run it and see the cases pass as gating.
2. Edit the data with a script, never by hand (1555 cases). Example, dropping `tui` from the `PNAV` cases of one context:
   ```sh
   cd /Users/vinizap/Projects/personal/lumi/spec/vectors/keymap
   python3 - <<'EOF'
   import json
   CLIENT, CHANGE, CTX = "tui", "PNAV", "projects2"
   p = "keymap.cases.json"; d = json.load(open(p))
   n = 0
   for c in d["cases"]:
       if c.get("change") == CHANGE and c.get("context") == CTX and CLIENT in c.get("changes_for", []):
           c["changes_for"].remove(CLIENT); n += 1
           if not c["changes_for"]:
               del c["changes_for"], c["change"]
   open(p, "w").write(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
   print(n, "cases")
   EOF
   git diff --stat .
   ```
   `keymap.cases.json` round-trips byte for byte through `indent=2, ensure_ascii=False` plus a trailing newline; check that `git diff` shows only the intended lines. Do the same for the backing rows in `bindings.json` (check its layout the same way first).
3. Validate: `cd spec/go && go test ./... && go run ./cmd/lumi-vectors`, then `cd spec && scripts/check-copies.sh ..` for drift in the client copies.
4. Record it in `spec/vectors/keymap/README.md` (one dated sentence: which client gates which marker) and, if a row's status changed, in the `docs/SPEC-KEYMAP.md` table.
5. Rerun all three clients' keymap runners: a case that left `changes_for` now fails hard on that client if it regresses.
