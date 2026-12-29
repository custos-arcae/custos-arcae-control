# Incident 2026-12-29 — PBS push-token disclosure and credential churn (VM 316 tenant)

| Field | Value |
| --- | --- |
| Incident id | `INC-2026-12-29-pbs-push-token` |
| Detected | 2026-12-29, same minute as the first disclosure |
| Record written | 2026-12-29 21:2x local |
| Severity | Medium — a production backup credential with **delete-capable** rights |
| Status | **Tokens rotated; datastore-visibility question left open (see §5)** |
| Author | Qoder agent (cause of disclosure 1) |
| Related | `INC-2026-12-29-yougile-apikey-disclosure` (hub PR #65), spoke PR #360 |

No token value appears in this file. Values are referred to as v1/v2/v3.

## 1. What was exposed

An API token for the principal `backup-jolhv02@pbs!hv02-push` on `pbs01`, used by
`pve-prod-hv02` to push VM 316 backups into `pbs-store`, namespace `jol-hv02`.

Effective rights of the underlying user (read from the server, not assumed):
`Datastore.PowerUser` on `/datastore/pbs-store/jol-hv02` and `Datastore.Audit` on
`/datastore/pbs-store`. **PowerUser includes prune**, so a holder can delete tenant
backup snapshots — this is the same authority class that removed the snapshot
recorded in the runbook §14 (see spoke PR #360 §15).

## 2. Two disclosures

| # | When | Mechanism | Value |
| --- | --- | --- | --- |
| 1 | ~21:0x | **Agent error.** A script delivered to `ssh pbs01 'bash -s'` on stdin then ran `TOK=$(head -c 200)` on the *same* stdin, consuming its own source. The remaining line — the token — was executed as a command name and echoed back by the shell into the transcript. | v1 |
| 2 | ~21:1x | **Owner paste.** While following a remediation block, the replacement token was printed into the chat. | v2 |

Both values are dead: v1 was deleted during the incident, v2 was deleted when v3 was
minted. v3 was generated server-side and piped host-to-host without ever being
printed.

## 3. Damage caused during remediation, and its repair

- **`pve-prod-hv02:/etc/pve/priv/storage/jol-pbs01.pw` was truncated to 0 bytes.**
  A pipeline `ssh … generate-token | python3 -c 'json.load(sys.stdin)…'` failed
  because that CLI prints `Result: {…}`, not bare JSON; the empty stream still
  reached `cat >`, destroying the file before any write. Cause confirmed by reading
  the raw output shape afterwards.
- Repaired by re-minting (v3) and installing it through a length-gated pipe: the
  value is extracted server-side, its length is asserted to be 36, and only then is
  it streamed to the target file. Verified: `36 bytes mode=600`, and an
  authenticated API read returns **HTTP 200**.
- Temporary capture files on `pbs01` (`/root/.tk.raw`, `/root/.tk.val`) were removed
  with `shred -u`; absence re-checked.

## 4. The failed attempt, and the two wrong conclusions it produced

The task was to protect the newest nightly snapshot of VM 316. The protect call returned
`403` repeatedly, and **both conclusions written into the first revision of this section
were wrong.** Corrected 2026-12-29 19:41Z against measurement:

1. **"The push token cannot protect snapshots" — false.** The rotated
   `backup-jolhv02@pbs!hv02-push` credential did it: `PUT
   /admin/datastore/pbs-store/protected?...&protected=true` returned `200`, and protection
   read back from three surfaces (API `data=true`, the `.protected` marker on disk, and
   `protected=1` in `pvesh .../content`). The stored estate claim in §12 of the YouGile
   runbook stands.
2. **"A temporary principal with the right grant still got 403" — the grant sat on a path
   PBS never consults.** Namespace ACL paths are `/datastore/<store>/<ns>`; the first
   revision's own text records the wrong shape (`/datastore/pbs-store/ns/jol-hv02`) being
   granted. Every "binding variant" therefore attached `DatastorePowerUser` to a resource
   that does not exist, so `403` followed regardless of how it was bound. `GET
   /access/permissions` returning `{"data":{}}` was read as corroboration; it is not —
   that endpoint reflects the *authenticated* principal's own view, so an empty result from
   a low-privilege probe proves nothing about the target.

Teardown was verified, not assumed — this estate's `acl.cfg` rows do **not** cascade on
principal deletion:

| Store | Matches for the temp principal |
| --- | --- |
| `user.cfg` | 0 |
| `token.shadow` | 0 |
| `acl.cfg` | 0 |

`user list` shows no row, and the tenant principal holds exactly one token
(`expire: never`).

**Those three zeros are not proof of a clean teardown.** They assert only that the
principal being removed is absent; structurally they cannot see what else the delete step
removed. It removed a live grant belonging to another tenant — see §5.

## 5. What the teardown actually broke — repaired 2026-12-29 19:41Z

`pvesh get /nodes/pve-prod-hv02/storage/jol-pbs01/content` failed with `Cannot find
datastore 'pbs-store', check permissions and existence!`. The first revision called the
`acl.cfg` asymmetry **pre-existing** and left the question open. It was neither:
**this agent's teardown created it.**

| Evidence | Value |
| --- | --- |
| Same read, same token | **200 at 15:47:59** → **403 at 21:39:22** |
| `acl.cfg` mtime | **21:22:46** — this incident's `acl update ... --delete` step |
| Row left behind | `acl:1:/datastore/pbs-store/jol-hv02:backup-jolhv02@pbs:DatastorePowerUser` |
| Peer tenants (4) | each lists **user *and* token** in the equivalent row |

PBS applies privilege separation to API tokens: a token inherits **nothing** from its
user, so once it is absent from the row it holds no rights at all.

**Why this breaks the nightly, not merely a listing.** `Datastore.Backup` for the push is
checked on exactly the path the `403` names, `/datastore/pbs-store/jol-hv02`. With the
grant gone, the next `vzdump` (04:50 Europe/Vilnius) would have failed. Incident
remediation had therefore introduced a backup outage on the host holding the only backup
set of a production board, and it would have presented as "the nightly did not run".

**Repair applied** — restoring parity, not widening privilege:

```bash
proxmox-backup-manager acl update /datastore/pbs-store/jol-hv02 DatastorePowerUser \
  --auth-id backup-jolhv02@pbs!hv02-push
```

`diff` of `acl.cfg` before/after shows **one line changed**; `pvesh .../content` then
listed every snapshot normally again. The datastore-root `DatastoreAudit` remedy drafted in
the first revision was **not needed and was not applied** — the namespace row alone
restored visibility, so no standing privilege was added beyond what the tenant already
held before this incident.

**Still unverified, deliberately:** whether tonight's `vzdump` succeeds. Running it is not
a read-only test — its `prune-backups` clause executes immediately and has already
destroyed `2026-12-26T02:50:03Z` and `2026-12-26T22:35:16Z` in this namespace. The evidence
point is the landing directory for `2026-12-30`.

### 5.1 The reported GUI protect never reached either management API

The owner reported that `2026-12-29T02:50:11Z` had been protected through the PBS GUI. It
had not been, and no component recorded an attempt:

| Check | Result |
| --- | --- |
| `.protected` marker for that snapshot at 21:35 | **absent** (present from 21:41, this work) |
| Newest `.protected` anywhere in the datastore | 2026-12-27T00:16:04 — the runbook §12 action |
| Browser-agent API requests to `pbs01` today | **0** of 78,807 |
| Control on the previous log file | **48,677** Firefox lines as `root@pam` — the probe detects success |
| Browser requests to `pve-prod-hv02:8006` today | **0** |
| `PUT` on the protected route before this work | only this agent's own 400/403 attempts |

The control line is the part that makes "0" meaningful; without it a broken grep and a
missing action look identical. Whether the GUI view was stale or the click never
submitted is **not recoverable from the server**, and is recorded as unattributed.

### 5.2 Still open, deliberately untouched

`acl.cfg` line 1 grants `DatastoreAudit` on `/datastore/pbs-store` to the **user and the
token** of three peer tenants, but only to the **user** for `backup-jolhv02@pbs`. Using
this token, `GET /api2/json/admin/datastore` returns `{"data":[]}` while every
namespace-scoped call succeeds, and `pvesh .../content` lists normally. So that row is not
what gates this tenant's backups or its content view, and it was left alone.

Whether its asymmetry predates this incident is **unresolved**: the same `--delete` step
demonstrably stripped the namespace row, so it may have stripped this one as well, and no
pre-teardown copy of `acl.cfg` survives (no etckeeper, no config snapshot on this host).
It is recorded as found rather than widened on a guess — closing it is an owner decision,
because it would add a standing privilege to a credential that was disclosed twice today.

## 6. Prevention

- Never read stdin inside a script that is itself delivered on stdin; pass secrets as
  a dedicated file descriptor or read them from a server-side file inside the script.
- Never let a pipeline write to a credential file unconditionally: gate on a
  length/format assertion before the transfer, as the repair did.
- `proxmox-backup-manager user generate-token` prints `Result: {…}`; strip the prefix
  or match the value shape instead of assuming bare JSON.
- PBS token auth header is `Authorization: PBSAPIToken=<auth-id>:<value>` (colon).
  `PBS+TOKEN+…` returns 401 and reads exactly like a revoked credential — a false
  outage produced by the probe, not the server.
- **A teardown assertion must be a diff of the whole file, never a grep for the principal
  being removed.** `grep -c tmp-protect acl.cfg` returning 0 proves the temp principal is
  gone and says nothing about collateral deletion; the row it damaged belonged to another
  tenant and was invisible to that check. Snapshot the config, mutate, `diff`, and require
  the delta to equal exactly the intended lines.
- **Read the `403` body before theorising.** PBS names the resource path it evaluated
  (`... on /datastore/pbs-store/jol-hv02`). Comparing that string with the path granted
  would have ended the three-variant loop on the first attempt.
- **PBS namespace ACL paths have no `ns/` component:** `/datastore/<store>/<ns>`, while the
  on-disk layout *is* `<datastore>/ns/<ns>`. The two spellings differ, and a grant at the
  filesystem form is silently inert rather than rejected.
- **A reported action is not a done action.** Two instances in this estate (a `jobs.cfg`
  copy on the wrong host, this GUI protect) were reported complete with no server-side
  trace. Require the target host's own log or filesystem to show it, with a control that
  proves the probe can detect success.
- Roles, not privileges, are the unit of `acl update`; the enumeration on this build is
  `DatastoreAdmin`, `DatastoreAudit`, `DatastoreBackup`, `DatastorePowerUser`,
  `DatastoreReader`, `NoAccess`.
