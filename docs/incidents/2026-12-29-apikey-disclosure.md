# Incident 2026-12-29 — YouGile admin API key disclosed into an agent transcript

| Field | Value |
| --- | --- |
| Incident id | `INC-2026-12-29-yougile-apikey-disclosure` |
| Detected | 2026-12-29 14:04Z (same minute as the disclosure) |
| Record written | 2026-12-29 14:35Z |
| Severity | High — full write authority on the estate tracker for the exposure window |
| Status | **CLOSED 2026-12-29T21:51Z — successor minted, every consumer repointed, disclosed key revoked and proven dead by a live `401` (§9)** |
| Closed | 2026-12-29T21:51:34Z (revocation re-proven independently 22:15:54Z; audit C1–C9 9/9 at 22:56Z) |
| Author | Qoder agent (the agent that caused the disclosure) |
| Data class | Machine credential, no personal data (GDPR Art. 4 test: no natural person identifiable from this record) |

No key value, key prefix, or recoverable derivative of the key appears in this
file. Counts and lengths only, so the record itself cannot extend the exposure.

> **⚠ Read §9 before acting on §5–§7.** Those sections describe the state while the
> credential was still live. Two of their conclusions are now false: rotation was **not**
> owner-blocked, and the key **is** revoked. The premise that blocked it — recorded in the
> spoke runbook as "a lost password has no reset path" — did not survive contact with the
> product's own operator tooling (§9.1). The *decision* in §6 not to revoke before a
> successor existed remained correct throughout; only its premise failed.

`C1`–`C9` in this record are the nine checks of the owner's 2026-12-29 YouGile
configuration audit (C1 projects, C2 boards and columns, C3 Portfolio, C4 real
backlog tasks, C5 read-only enforcement, C6 Qoder MCP registration, C7 key
rotation and custody, C8 secret placement, C9 GitHub pilot). They are **not** the
`C1`–`C9` required-capability table in
`docs/adr/0016-self-hosted-forge-governance-gate.md`, which uses the **same nine
identifiers** for unrelated forge-protection conditions — there its `C6` is
commit-signature exposure and its `C8` is CLI/API programmability, neither of which
this record means. Every identifier therefore collides by number and is separated
only by this paragraph; cite it when cross-referencing.

## 1. What was disclosed

The **YouGile instance admin API key** for `https://yougile.jol.lan`
(company `custos-arcae` tenant estate, VMID 316 on `hv02`):

- 64 bytes, single-line;
- bound to the instance's **only** admin account (`isAdmin=true`, 1 of 2 seats);
- that account holds tracker write authority over all five boards-per-project
  structures and the four project tenants.

## 2. Mechanism

Agent shell error, not a system defect. While piping the key from the guest
into a Python one-liner, the interpreter was invoked as `python3 -`, which
reads **stdin as source code**. The key was therefore echoed back as the
syntax-error line and entered the conversation transcript verbatim.

Corollary that matters more than the cause: the transcript is persisted by the
IDE, so the disclosure is durable at rest, not merely a display artefact.

## 3. Impact assessment

| Question | Answer, with evidence |
| --- | --- |
| Is the key still valid? | **Yes.** `GET /api-v2/users/me` → 200 with `isAdmin=true`. Re-tested 14:43Z by a **byte-identity probe**: the value now served by the secret store is found verbatim inside the leaked transcript cache, i.e. it is the same key that was disclosed — not a successor. Rotation has therefore **not** happened. |
| Can it be used for writes? | Yes — direct REST with `Authorization: Bearer <key>` is unrestricted. The MCP server's staged-approval gate does not apply to direct API calls. |
| Was it used maliciously? | No evidence of third-party use. Every write in the window is attributable to this agent's own audited actions (12 `POST /api-v2/tasks` → 201, backlog counts re-read after each). |
| Who else could have read it? | Anyone with access to this conversation transcript, or to `~/.qoder/shared_client/cache/db/local.db` on the workstation (see §4). |
| Blast radius limits | 1 admin seat, single company, LAN-only service (`yougile.jol.lan` not publicly resolvable), no SMTP so no attacker-usable reset path. |

## 4. Exposure surface measured on disk (2026-12-29 14:3xZ)

Byte-exact search for the key value across `~/.hermes`, `~/.qoder`,
`~/.config`, `~/.local/share`, `~/.local/bin`, `/tmp`,
`/opt/projects/custosarcae`, `/opt/projects/journeyoflife`:

| Location | State now |
| --- | --- |
| `~/.hermes/.env` | **clean** — literal removed, value now supplied at runtime (§5) |
| `~/.qoder/mcp.json` | **clean** — no literal; the entry written here was inert for this build and has since been reverted (§5.4) |
| `~/.hermes/.env.bak-pre-c8` | **destroyed** (`shred -u`, absence re-asserted) — this agent created it during remediation and it became a second copy |
| `~/.qoder/shared_client/cache/db/local.db` | **still contains the key** — IDE-managed conversation cache; cannot be surgically edited, and deleting it destroys the evidence trail for this incident. **Accepted as residual by the owner, option B (§4.1)** |
| Any file under `/opt/projects/**` (both Git trees) | **clean** — the key was never committed, staged or pushed |

### 4.1 Owner-accepted residual — option B (2026-12-29 20:5xZ)

The owner elected to **accept** the IDE conversation-cache copy instead of purging
it. Recorded as a decision with its limits, not as a closed item.

| Field | Value |
| --- | --- |
| Decision | **B — accept as residual.** `~/.qoder/shared_client/cache/db/local.db` is **not** deleted |
| File state | at decision time `mode=644 size=2017783808 mtime=2026-12-29 20:44:14` — i.e. **world-readable**, not merely readable by the operator. Tightened to `0600` during this session (`chmod 600`, SQLite keeps its open fd, IDE unaffected). Same directory as the transcript; not replicated or backed up off-box |
| Reason | that cache is the primary evidence trail for this incident: the disclosure line itself, the remediation steps, and three rotation reports the instance's own records did not corroborate. Deleting it to remove one copy of a credential would also destroy the audit record of that credential's exposure, and no independent evidence store exists for this session |
| Exposure retained | one cleartext copy of the disclosed admin key. Before the `chmod` it was readable by **every** local account and by root; after it, by the operator's uid and root only |

| Why tolerable short-term | the value is already disclosed in the transcript, so this file adds no new principal and no new reader. The material risk is that the credential is **live**, which is action 1 and 2; the file is a secondary copy of an already-burned value |
| Not covered by this decision | it does not close the incident, does not reduce C7, and does not authorise creating any *further* copy of the key |
| Compensating controls | the key exists in no consumer file (§4, byte-verified); the agent-side write boundary is enforced at call time (§7.1); the workstation is single-user; the incident record never reproduces the value |
| Review trigger | re-open when any of: the workstation gains a second user or an inbound remote shell; a backup or sync job starts covering `~/.qoder`; the transcript is exported or shared; or the evidentiary reason lapses |
| Automatic expiry | at rotation. Once the disclosed value is revoked, this file holds a dead credential and the residual lapses without further action |

## 5. Remediation applied by the agent (safe, reversible)

1. Runtime secret store: `age` keypair at `~/.config/sops/age/keys.txt` (0600),
   encrypted document `~/.local/share/custos-secrets/yougile.enc.yaml` (0600,
   outside both Git trees so it cannot become a cross-tree segregation event).
2. `~/.hermes/fetch-secrets.sh` (0700) exports `YOUGILE_API_KEY`,
   `YOUGILE_BASE_URL`, `YOUGILE_SSL_CA_CERT` into the process environment only.
3. Literal removed from `~/.hermes/.env`; the `hermes-gateway` user service given
   a systemd drop-in that sources the fetch before `ExecStart` (verified with
   `systemd-analyze verify`, which checks **syntax only** — see the caveat below).
   The same drop-in was added to `hermes-agent.service`, which cannot start for an
   unrelated pre-existing reason: its `ExecStart` target `/snap/bin/hermes-agent.daemon`
   does not exist on this workstation (the snap is not installed) and the unit has
   been crash-looping since **2026-11-25** with `status=127`, roughly a month before
   this remediation. The credential path for that unit is therefore **unexercised**,
   not verified.

   `hermes-gateway.service` was restarted at 14:46Z and the store-backed path is now
   proven end-to-end (unit `active (running)`, `NRestarts=0`, MCP child respawned,
   `hermes mcp test yougile` connects and `hermes tools list` still reports the three
   write tools excluded). **Restarting does not reduce this incident's exposure**: the
   credential in the new process environment is byte-identical to the disclosed one,
   because the store has not been re-keyed. Exposure ends at rotation, not at restart.
4. The MCP server's launch command was **verified standalone**, with no key value
   in any config file: running exactly what §7 action 4 specifies completed
   `initialize` → `tools/list` (15 tools) → `list_projects` (5 titles).
   An earlier revision of this record stated the server had been **registered** in
   `~/.qoder/mcp.json`. That claim is **withdrawn**: this JetBrains build does not
   load user-scope MCP servers from that file, and this is a **negative** finding
   only: `~/.qoder/mcp.json` holds zero entries while the runtime set is five named
   servers, so that file cannot be the source. The settings page states its own
   config file outright — **`Config File: /home/jol/.qoder/shared_client/mcp.json`**
   (observed in the UI at 20:3x) — so that file is the user config, and
   `~/.qoder/shared_client/extension/local/mcp.json` is the derived store it is
   mirrored into: entries there carry a generated `identifier` plus
   `disabled`/`autoApprove` fields, and both files are rewritten as a pair. An
   earlier revision of this record called the authoritative file “not
   established” on the strength of a name-for-name tie; that inference was weak and
   is now replaced by the page's own declaration. The entry written to
   `~/.qoder/mcp.json` was
   therefore inert and was **reverted to its backup** (file restored to 22 bytes,
   `mcpServers` empty, byte-identical to the pre-change content, no key literal;
   Hermes connectivity re-checked afterwards and unaffected). Registering the
   server was an **owner step** through **Settings → Qoder → MCP Servers**. It
   completed at 20:38 and closes **check C6 only**: runtime status reports
   `connected` with 15 tools, the loader emitted `mcps/yougile/`, and a
   `list_projects` call made through the IDE's own MCP surface returned the four
   estate slugs plus `Example Project`. It closes nothing else — the disclosed
   credential is still live and §6.3 stands unchanged.
5. Pilot script hardened: `curl_json` previously ignored HTTP status, so a 401
   body parsed as JSON and the run reported success with zero tasks — a false
   green. It now fails loudly on status ≥ 400, proven with a deliberately
   invalid key.

None of the above rotates the credential. None of it closes this incident.

## 6. Why the agent did not rotate the key

The owner instructed rotation. It was attempted and it is **not agent-reachable**:

- `POST /api-v2/auth/keys` requires `login`, `password`, `companyId`
  (confirmed against the instance's own OpenAPI document);
- four request variants all returned HTTP 400 `password should not be empty`;
  no key was created and no state changed;
- the admin password is held by the owner. `docs/runbooks/yougile-server.md:71`
  records that the first admin account is a web signup and that
  **"Agents must not set passwords"**;
- no alternate source exists: the spoke repository holds no admin credential
  variable, the guest has no application `.env` carrying one, no Vault is
  reachable (`VAULT_ADDR` unset, `127.0.0.1:8200` refused), and no Vaultwarden
  answers (`10.60.60.33:8090/8080/443` all unreachable).

This is the "something only a human can do" class: a key passphrase.

### 6.1 A reported rotation was not corroborated (2026-12-29 14:59Z)

The owner reported that the key had been rotated, the old key revoked
("old now 401") and `hermes-gateway` restarted. Four independent measurements
say otherwise; the incident therefore stays OPEN and no check may be closed on
that report:

| Probe | Source | Result |
| --- | --- | --- |
| Behavioural | `GET /api-v2/users/me` with the disclosed value | **200, `isAdmin=true`** — not 401 |
| Server request log | `/var/log/nginx/access.log`, `auth/keys` | 6 hits, **all the agent's own failed attempts** (`192.168.88.249`, 16:20:43 / 16:30:45, all `400`/`404`). No `POST` returning 201, no `DELETE`, from any client |
| Server key registry | `/opt/yougile/yougile/database/db.api-key.data` | mtime **2026-12-28 17:51:34**, 504 bytes — untouched today; a mint or revoke rewrites it |
| Client store | `~/.local/share/custos-secrets/yougile.enc.yaml` | mtime 16:28:14 / 1346 bytes = the agent's own earlier edit; its value is byte-present in the disclosed transcript cache |

Also `hermes-gateway` `ExecMainStartTimestamp = 16:45:58`, which is the agent's
restart, not a later owner one.

Note the loopback caveat: a request to `127.0.0.1:8001` on the guest would not
appear in the nginx log, which is why the key-registry mtime was checked as a
second, transport-independent source. Both agree.

### 6.2 Second reported rotation, also not corroborated — with the cause (17:0xZ)

A retry was reported as `mint returned 201 / old key now 401`. The instance
recorded something different:

| Evidence | Reading |
| --- | --- |
| `nginx access.log` | three `POST /api-v2/auth/keys` from the workstation at 17:01:25, 17:01:25 and 17:02:04, user-agent `curl/8.18.0` — **all HTTP 401**, no 201, no `DELETE` |
| `db.api-key.data` | mtime still **2026-12-28 17:51:34**, 504 bytes — a mint or a revoke rewrites this file |
| Behavioural | the disclosed value still returns `users/me` 200 `isAdmin=true` |

**Cause, established by contrast rather than guesswork:** a body missing
`password` yields **400** (validation), while a syntactically valid body with
wrong credentials yields **401 "Not authorized"** — reproduced deliberately with
a bogus login. The 401s therefore mean the credential pair was rejected, not
that the request was malformed.

The account's own `login` field is **empty**; its identifier is the **email**
(24 characters, contains `@`). `users/me` exposes the fields
`email, id, isAdmin, lastActivity, messengerOnly, realName, status` — there is
no username to use. The mint body must therefore carry that email as `login`.
This record does not reproduce the address or any password.

### 6.3 Third reported rotation, still not corroborated — and a lockout warning

A third attempt, reported as `minted with the email as login and revoked the old
key`, produced the same server record:

| Evidence | Reading at 17:0xZ |
| --- | --- |
| `nginx access.log` | four `POST /api-v2/auth/keys` from the workstation (17:01:25, 17:01:25, 17:02:04, 17:03:44), user-agent `curl/8.18.0` — **every one HTTP 401**. No 201 and no `DELETE` has ever been logged |
| `db.api-key.data` | mtime **2026-12-28 17:51:34**, 504 bytes, unchanged across all three rounds |
| Behavioural | the disclosed value still returns `users/me` 200 `isAdmin=true` |
| Client store | mtime 16:28:14 / 1346 bytes, value byte-present in the disclosed transcript cache — still the leaked key |
| `guest 316:/root/yougile-api-key` | mtime 2026-12-26 20:23:11, 64 bytes, **byte-identical to the store value** — the guest copy was never rotated either |

Whether `login` was wrong or `password` was wrong cannot be distinguished from
outside: the API answers `401 "Not authorized"` identically for both, and no
identity field is readable on disk for comparison — `db.auth.data` (887 bytes,
mtime 2026-12-26 18:01) and the 196 KB company record contain neither `login`
nor `email`.

> **Operational warning.** This instance has no working password reset (the
> `smtp` block in `conf.json` is empty) and the admin account is the only one
> with a seat. Repeated failed `POST /api-v2/auth/keys` calls risk locking the
> single administrator out permanently, with a VM restore as the only recovery.
> Verification of the password by another route must precede any further attempt.

Consequence for this incident: **no check may be closed on a rotation claim.**
The credential disclosed at 14:04Z remains the live administrator credential as
of 17:0xZ, and §7 remains the whole of the closure path.

## 7. Owner actions required to close this incident

1. **Rotate** — mint a successor with the admin login, then revoke the exposed key:

   ```sh
   # 1. mint (needs admin login + password; 201 returns the new key)
   curl -sS -X POST https://yougile.jol.lan/api-v2/auth/keys \
     --cacert /usr/local/share/ca-certificates/jol-internal-ca.crt \
     -H 'Content-Type: application/json' \
     -d '{"login":"<ADMIN_LOGIN>","password":"<ADMIN_PASSWORD>","companyId":"c56123b5-2ea2-4f79-999d-55401876e154"}'

   # 2. place the new value into the store without it touching a shell history line
   sops --edit ~/.local/share/custos-secrets/yougile.enc.yaml

   # 3. revoke the exposed key (path parameter is the old key itself)
   curl -sS -X DELETE "https://yougile.jol.lan/api-v2/auth/keys/<OLD_KEY>" \
     --cacert /usr/local/share/ca-certificates/jol-internal-ca.crt \
     -H "Authorization: Bearer <NEW_KEY>"
   ```

   `companyId` above is the instance's only company, read live from
   `GET /api-v2/companies` → `c56123b5-2ea2-4f79-999d-55401876e154` (title
   `Journey Of Life`). It is **not** any project id; an earlier revision of this
   block carried `21117cf2-…`, which is the `custos-arcae` **project** UUID and
   would have made the mint fail.

2. **Prove revocation**: `GET /api-v2/users/me` with the OLD key must return 401;
   with the NEW key, 200 and `isAdmin=true`.
3. **Restart the consumer** so it picks up the rotated value from the store:
   `systemctl --user restart hermes-gateway.service`.
   Only `hermes-gateway` is restartable: the in-memory copy of the burned key sits
   in the MCP child process (`~/.hermes/mcp-yougile/run_server.py`, whose parent is
   the gateway `MainPID`), so a gateway restart clears it. `hermes-agent.service`
   cannot start at all (see §5.3) and restarting it achieves nothing.
4. **Register the MCP server in Qoder — DONE 2026-12-29 20:38, closes check C6.**
   Kept as the procedure that worked. `/mcp reload` alone does not load it:
   `~/.qoder/mcp.json` holds no entries at all, while the page's own config file is
   `~/.qoder/shared_client/mcp.json` (see §5.4), so editing the first cannot take
   effect. Add it through **Settings → Qoder → MCP Servers**, then confirm
   `connected` in the runtime status view. Two behaviours measured while doing this,
   both of which wasted a cycle here and are worth knowing: the plugin spawns a
   server **only at import time**, so a save is not retried until the next reload,
   and the page's own status dot **lags the truth** — it still read `Error` for
   `yougile` after a live `list_projects` call through the IDE had already returned
   all five projects:

   ```json
   {
     "mcpServers": {
       "yougile": {
         "command": "/opt/projects/custosarcae/scripts/yougile-mcp-launchprobe.sh",
         "args": [],
         "env": {
           "YOUGILE_BASE_URL": "https://yougile.jol.lan",
           "YOUGILE_SSL_CA_CERT": "/usr/local/share/ca-certificates/jol-internal-ca.crt"
         }
       }
     }
   }
   ```

   The wrapper records each spawn's environment to
   `logs/yougile-mcp-launch.log` — lengths and booleans only, never a key value —
   and then execs the server. That log is what finally showed the earlier failures
   were spawn-side rather than config-side: the plugin's own environment already had
   `PATH` including `/usr/local/bin` and `HOME` set, disproving two hypotheses this
   record had previously relied on. An earlier `/bin/bash -lc` form was staged twice
   and never connected; whether the command form or the elapsed time mattered is
   **not isolated**, because the plugin only spawns at import time, so this is
   recorded as observation and not as a proven cause.

   `YOUGILE_BASE_URL` is the **site root**; the server appends `/api-v2` itself, so
   a value carrying that suffix would double the path. No key value belongs in this
   block — the credential arrives from the runtime fetch, which keeps the
   configuration C8-compliant (no literal here, and none in any consumer file).
5. **IDE cache — DECIDED 2026-12-29: option B, accepted as residual (§4.1).**
   No deletion. The decision lapses automatically once action 2 proves the disclosed
   key returns 401, because the cached value is then dead. If the owner later chooses
   option A instead, re-run the exposure scan afterwards and record it here.
6. **Close the two structural gaps this incident exposed** (both pre-existing,
   both recorded in hub issue #63 / the YouGile runbook): set up admin-account
   recovery (SMTP is dead, so a lost password is terminal), and mint a
   least-privilege read-only token for agents so that a future transcript leak
   cannot grant tracker writes.

## 7.1 Agent-side boundary applied while the credential stays burned (17:0xZ)

Owner-approved capability removal, applied and proven at call time rather than
by config display — using the free tool-capable model, since the account holds
no paid credits:

| Capability | State | Runtime response when forced |
| --- | --- | --- |
| `terminal` | disabled | `'terminal' is not available in this execution context` |
| `code_execution` | disabled | `'code_execution' is not a known tool name` |
| `file` | disabled | `'file' is not a known tool name` |
| `computer_use` | disabled (closes the GUI-to-terminal path) | `'computer_use' is not available in this execution context` |
| `yougile:propose_task_create` | excluded | `'mcp__yougile__propose_task_create' is not a known tool name`, no task created |
| `node_repl:js` | excluded | not dispatchable; `tool_search` for exec/node returns 0 matches |

Read path unaffected: `list_projects` through an agent turn returned
`Example Project, custos-arcae, journeyoflife, viavitae, jolarca`, which also
proves the store → runtime-fetch → MCP chain works end to end.

Residual, deliberately left in place: `browser`, `connections`, `cronjob`,
`delegation` and `skills` remain enabled, so a funded agent could still reach
the tracker through the logged-in SPA rather than the API. This boundary is
enforcement by the installed Hermes build, not by credential scope, and a
least-privilege token (action 6) is still the durable fix.

## 8. Prevention

- Secrets reach consumers **only** through the runtime fetch; no consumer file
  holds a literal (verified by byte-exact scan, §4).
- Never route a secret through stdin of an interpreter (`python3 -`), and never
  let a command's stdout be a secret carrier into a transcript: pass credentials
  by environment or file descriptor, print status codes and lengths only.
- Any future agent run against this instance starts with the revocation check of
  §7 action 2, not with an assumption that rotation happened.

## 9. Closure amendment (2026-12-29T22:56Z)

### 9.1 Why the block was not real

§6 concluded the agent could not rotate because minting requires login plus password and no
route sets a password. The second half was wrong. The boxed install ships an operator CLI
suite in `/opt/yougile/yougile/tasks/`, driven from the app directory:

```bash
# RUNS ON guest 316, as root or via the service account
cd /opt/yougile/yougile && sudo -u yougile ./server task set-password <email> <new password>
```

It POSTs to a `/manage/` control plane on `localhost:8001`, authenticated by
`.tmp-manage-key`. That plane is **not described in the OpenAPI document at `/api-json`**
(73 operations), which is exactly why enumerating the REST surface "proved" the capability
absent. A spec is an interface, not a capability inventory. Full record: spoke
`docs/runbooks/yougile-server.md` §16.

### 9.2 Closure evidence

| Step | UTC | Evidence read back |
|---|---|---|
| Password reset | 21:48 | task printed `Done`; `db.auth.data` (fields `email`, `passHash`) mtime moved at **21:49, one minute late** |
| Credential proven, not assumed | 21:48–21:50 | `POST /auth/companies` → `200` with exactly 1 company; **wrong-password control → `401`**; empty → `400` |
| Successor minted | 21:50 | `POST /auth/keys` → **`201`**, 64 chars |
| Consumers repointed | 21:50–21:51 | sops store `0600`; guest `/root/yougile-api-key` `0600`; `hermes-gateway` restarted and `active`; Qoder MCP respawned `22:51` |
| Disclosed key revoked | 21:51:34 | `DELETE /api-v2/auth/keys/<old>` → `200 {"result":"ok"}` |
| **Revocation proven** | 21:51 | live `users/me` with the disclosed value → **`401`**; successor → **`200`** |
| **Revocation re-proven independently** | 22:15:54 | the disclosed literal recovered from the leak cache by its recorded SHA-256 → **`401`** |
| Audit | 22:56 | C1–C9 **9 of 9 PASS**, exit `0` |

### 9.3 Amendments to the exposure surface (§4)

- **Two admin passwords** transited this transcript: one was never applied (the reset failed on
  a placeholder), one was applied and then superseded by an owner-chosen value at their explicit
  instruction. Both are dead. §4's table recorded key material only, so this row closes a gap in
  the record rather than contradicting it.
- A **mint response body** was left at `/tmp/yg-key.out` holding the live successor key for
  roughly ten minutes. This was my omission — the script shredded its request bodies and not the
  response. Caught by this estate's own C8 check, then shredded. Mode `0600`, single-user
  workstation, no observed cross-host egress; assessed as contained, not as a second disclosure.
- `db.api-key.data` **grew** `504 → 665 B` on revocation instead of shrinking, so the revoked
  record appears retained. Because that store is keyed **by the secret itself** (§4's own
  warning), the disclosed literal may still exist inside the guest datastore as a key name.
  Functionally dead — `401` proven twice — but not erased.
- The IDE cache `local.db` still holds the original disclosed key, unchanged from §4.1's accepted
  option B. What makes that acceptance safe is precisely that the value it preserves is revoked.

### 9.4 A finding with broader privilege than this incident's credential

`.tmp-manage-key` measured **`0644`, 20 bytes, `yougile:yougile`** on guest 316. That key can
create users, set any user's password and remove users — a wider authority than the API key this
incident is about. `ansible/roles/yougile_server/tasks/80_hygiene.yml` names the file in its own
comment header but omits it from the tightening loop, so the spoke runbook §2 claim of `0640` is
unenforced, and because nothing asserts the file, `--check --diff` can never report drift on it.
Compensating control: `8001` is loopback-only and ufw denies it externally, so the blast radius
is local accounts inside the guest, not the LAN. The fix belongs in the role with its own change
plan and is **deliberately not bundled** into this record's PR.

### 9.5 Corrections to claims made in this record

- §5.4's withdrawn `~/.qoder/mcp.json` registration claim stands as corrected.
- "Guest egress on `tcp/25/465/587` is blocked" was measured against `1.1.1.1`, which has no mail
  listener. Re-measured against a real relay: **`587`, `465` and `25` are open**, while `tcp/25`
  to Google's MX is blocked. The conclusion that mail was unusable still holds, but for different
  reasons: example SMTP values, no credentials, and no secret store to hold them.
- "There is no SMTP editor in the product" was first derived from a grep against a path that does
  not exist (`public/build/app.js`). Re-derived against the real bundle
  (`target/public/js/app.js`, 15,862,499 bytes) the conclusion stands — the only `smtp` strings
  are IMAP/EWS mailbox-import labels — but the first evidence was invalid.

### 9.6 Prevention additions

- Before declaring a capability absent, enumerate the product's **own** operator tooling:
  `tasks/`, CLI subcommands, loopback admin planes. Do not treat a public REST spec as complete.
- A verification probe must not derive its expected-failure input from state the successful
  action destroys. C7 read the old key from the file the rotation overwrites, so a *completed*
  rotation could never pass.
- Do not gate a completed change on a wall-clock date. "registry mtime is today" turned a
  `21:51Z` rotation into a failure after midnight.
- An absence derived from a pattern needs a positive control and a justified charset: a byte-scan
  using `[A-Za-z0-9]{64}` reported the leaked token absent because it contains `-` and `_`.
- Configuration presence is not service health. The plugin reported `connected` with 15 tools
  while every call returned `401`; only an actual call discriminates.

### 9.7 Residual items this record does not close

- Backup-key and CA-key custody with a serving rehearsal (spoke DoD line 3). All five snapshots of
  VM 316 depend on one `jol-pbs01.enc`, and no recovery ceremony has ever been run.
- 2FA is not enabled on the sole administrator account, which the product supports.
- The current admin password is an owner-chosen low-entropy value that also exists in this
  transcript's cache; rotate it or bind it with 2FA.
- Demo content (`Example Project`, the stray `Profile` company) remains, and the desktop client
  is still pointed at the cloud tenant (DoD line 6).
- PR #67 (audit tooling) awaits a non-author review, and the `80_hygiene.yml` fix is unfiled.
