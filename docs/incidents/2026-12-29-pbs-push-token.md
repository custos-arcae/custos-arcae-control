# Incident 2026-12-29 — PBS push-token disclosure and credential churn (VM 316 tenant)

| Field | Value |
| --- | --- |
| Incident id | `INC-2026-12-29-pbs-push-token` |
| Detected | 2026-12-29, same minute as the first disclosure |
| Record written | 2026-12-29 21:2x local |
| Severity | Medium — a production backup credential with **delete-capable** rights |
| Status | **Tokens rotated; both ACL casualties of the teardown repaired (see §5, §5.2)** |
| Amended | 2026-12-29 19:57Z — §5.2 rewritten: the root `DatastoreAudit` loss was this agent's teardown, not pre-existing |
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
listed every snapshot normally again. That repaired the *content* view only. The same
teardown had also stripped this token from the datastore-root `DatastoreAudit` row, and
this revision initially reported that second loss as pre-existing and out of scope; it is
resolved in §5.2.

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

### 5.2 The second casualty — datastore-root `DatastoreAudit`, resolved 2026-12-29 19:57Z

The first revision of this section called the root-row asymmetry pre-existing and left it
alone as an owner decision. **Both halves were wrong.** It was this agent's teardown, and
restoring it is a revert, not a privilege widening.

**Why the teardown was invisible to permission auditing.** A principal that lacks
`Datastore.Audit` on the datastore root is **not denied** — PBS answers
`GET /admin/datastore/pbs-store/status` with `200` and a *trimmed* body. Measured on this
host, same endpoint, same window:

| Principal | root row lists its token? | `/status` body | body carries capacity? |
| --- | --- | --- | --- |
| `backup-custoshv02@pbs!hv02-push` | yes | 101 B | yes |
| `backup-jolarcahv02@pbs!hv02-push` | yes | 101 B | yes |
| `backup-vvhv02@pbs!hv02-push` | yes | 101 B | yes |
| `backup-jolarca@pbs!hv03-push` | no | 67 B | no |
| `backup-jolhv02@pbs!hv02-push` | **no — after teardown** | **67 B** | **no** |

`backup-jolarca@pbs!hv03-push` is the control: it has held no root grant since at least
26 Dec and has answered 67 B throughout, which is what pins the body size to root-row
membership rather than to server state.

**What it cost.** `pvesm status` on `pve-prod-hv02` reported `jol-pbs01` as `active` with
`Total 0 / Used 0 / Available 0` while `jolarca-pbs01`, backed by the *same* datastore,
reported 2 262 704 640 KiB. Nothing failed loudly; capacity alerting for this tenant was
simply reading zero. The pool was healthy throughout (`zpool status -x`: all pools
healthy; 3.27 TiB, 2.1 TiB free), so the defect was purely in the privilege.

**Attribution.** Across the 28–29 Dec log this token made 16 459 root-`/status` calls
returning 101 B, then 97 returning 67 B. The last 101 B answer was `21:12:29` local and the
first 67 B answer `21:40:59`, with no intervening call — so the loss is bounded by that gap.
The repair write at `21:40:49` is excluded by its own `diff`: it changed exactly one line
(the namespace row), so the root row lost the token at **21:22:46**, the same `acl update
... --delete` that stripped the namespace grant.

**Repair, with the guard this incident originally lacked** — snapshot, mutate, `diff`, and
assert that no *other* principal vanished from the edited row:

```bash
proxmox-backup-manager acl update /datastore/pbs-store DatastoreAudit \
  --auth-id backup-jolhv02@pbs!hv02-push --propagate true
```

Row 1 went from 7 to 8 principals with none lost, `diff` again touched one line, and the
role on that row stayed `DatastoreAudit`. After it, `pvesm status` shows `jol-pbs01` at
`2262704640 KiB / 0.98 %`, byte-identical to its peer, and the token's own `/status`
returns `total`/`used`/`avail` again.

### 5.3 Restoring that row also restored a cross-tenant read — found 2026-12-29 20:05Z

While confirming §5.2 this agent read the **propagate flag**, which the first two revisions
of this record never examined. Row 1 is `acl:1:/datastore/pbs-store:...:DatastoreAudit` —
propagate **is** set, so a grant on the datastore root reaches every namespace beneath it,
including every *other tenant's*.

`proxmox-backup-manager user permissions backup-jolhv02@pbs!hv02-push` on pbs01 returns:

| Path | Effective privileges |
| --- | --- |
| `/datastore/pbs-store` | `Datastore.Audit` (*propagated*) |
| `/datastore/pbs-store/custos-hv02` | `Datastore.Audit` |
| `/datastore/pbs-store/jol-hv01` | `Datastore.Audit` |
| `/datastore/pbs-store/jol-hv02` (own) | `Datastore.Backup`, `Datastore.Prune` |
| `/datastore/pbs-store/jolarca-hv02` | `Datastore.Audit` |
| `/datastore/pbs-store/jolarca-hv03` | `Datastore.Audit` |
| `/datastore/pbs-store/vv-hv02` | `Datastore.Audit` |

Confirmed behaviourally with the tenant credential itself from `pve-prod-hv02`, listing
**other tenants'** backup groups:

| Query | Result |
| --- | --- |
| own ns `jol-hv02`, guest 316 | 200, 4 rows |
| own ns, nonexistent guest | 200, 0 rows — so an empty list means "no such guest", **not** "denied" |
| foreign ns `custos-hv02`, guest 307 | **200, 4 rows** |
| foreign ns `jolarca-hv02`, guest 312 | **200, 8 rows** |

The confounded middle row is the reason the table matters: a zero-row answer cannot be
read as isolation, so the pairs were built with a guest id that genuinely exists in the
target namespace.

**Exposure.** Returned rows carry guest ids, snapshot timestamps, file names, sizes and
`crypt-mode` per file. Observed on a foreign guest: `"filename":"qemu-server.conf.blob",
"crypt-mode":"none"` — that blob is not encrypted at rest, and a PVE `qemu-server.conf` can
hold cloud-init fields. **This agent did not attempt to fetch blob contents**; enumerating
inventory was already enough to establish the grant, and pulling another tenant's VM config
would cross a confidentiality line the investigation does not need.

**Attribution, stated precisely.** This is *not* new damage from the incident. Three peer
tokens held the propagated root `Datastore.Audit` throughout, and `backup-jolhv02@pbs!hv02-push`
held it until the 21:22:46 teardown — the 16 459 full-body `/status` replies in §5.2 are the
proof. The §5.2 repair therefore re-established the estate's prior state, and the 35-minute
window in which the token lacked it is the only period isolation held for this tenant. What
this agent got wrong is the order of operations: the grant was restored for peer parity
**before** its blast radius was measured.

**Why reverting is cheap and why it was not done unilaterally.** The nightly push needs only
the namespace-level `DatastorePowerUser` of §5 — root `Datastore.Audit` plays no part in a
backup, which is why the tenant pushed successfully on the 27th and 28th and why the 21:41Z
protect worked. Removing it costs only the capacity figure in `pvesm status` (§5.2), and that
figure can be obtained locally on pbs01, where the watchdog already runs as root via cron.
Reverting changes isolation posture for a credential disclosed twice today **and** diverges
from three peers, so it is an owner ruling, not an agent cleanup — see §7.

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
- **On PBS, `200` is not proof of sufficient privilege.** Missing root `Datastore.Audit`
  returns `200` with a truncated body instead of a `403`, so both denial greps and
  status-code auditing pass while capacity silently reads zero. Diff the *field set* of the
  response against a peer principal.
- **Never anchor a denial grep to end-of-line.** `grep -E '" (401|403) $'` reported "0
  denials" for a token that had three, because the access-log line continues with the
  response size and the user agent. Run every zero-returning probe against a known-positive
  case first.
- **Before restoring a privilege, read its propagate flag.** A row at `/datastore/<store>`
  with `propagate=1` is cross-tenant. "Restore parity with peers" is not a safety argument if
  the parity being restored is a leak — peers can all be wrong.
- Roles, not privileges, are the unit of `acl update`; the enumeration on this build is
  `DatastoreAdmin`, `DatastoreAudit`, `DatastoreBackup`, `DatastorePowerUser`,
  `DatastoreReader`, `NoAccess`.

## 7. Open items handed to the owner

1. **Rule on tenant `Datastore.Audit` at the datastore root (recommend: remove).** The revert
   is one command, but it is the same verb shape that caused this incident and must not be
   run bare:

   ```bash
   cp -a /etc/proxmox-backup/acl.cfg /tmp/acl.pre-revert.$(date +%s)
   proxmox-backup-manager acl update /datastore/pbs-store DatastoreAudit \
     --auth-id 'backup-jolhv02@pbs!hv02-push' --delete true
   ```

   Three guards are mandatory, all learned from §5:
   - **Single-quote the auth-id.** Unquoted, an interactive bash history-expands `!hv02` and
     aborts the line; the residual arguments then reach the CLI as a different command
     (observed: `Error: missing 'userid' or 'group' parameter`, no write performed).
   - **Diff the whole file afterwards and require the delta to be the intended row only.**
   - **Assert no other principal left row 1.** `acl update ... --delete` is proven in this
     incident to have removed a principal other than the one named; the mechanism is still
     **unresolved** (no pre-teardown copy survives), so a bare delete on this shared row must
     be treated as capable of collateral loss. Check the count goes 8 to 7 and that the seven
     names are exactly the others, then re-read `proxmox-backup-manager user permissions
     backup-jolhv02@pbs!hv02-push` to confirm the foreign namespace rows are gone.

   The coherent fix is all four tenant tokens plus a local capacity probe on pbs01, which
   restores ADR-0005 §2 isolation instead of trading it for a dashboard number.
2. Confirm the 2026-12-30 nightly landed (the `2026-12-30T02:50:xxZ` directory is the proof).
