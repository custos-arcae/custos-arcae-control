# Change plan: prox01 PBS namespace, protected anchors, and least-privilege token

| Field | Value |
| --- | --- |
| Change plan ID | `20270102-pbs01-namespace-leastpriv` |
| Title | Move prox01 backups into a `prox01` namespace and narrow the push token |
| Change class | proxmox-backup |
| Environment | production/lt-vilnius-01 |
| Runbook | none — `docs/runbooks/` has no PBS namespace procedure |
| ADR | not required; relates to ADR-0005 (ownership map), ADR-0009 (evidence posture) |
| Related | `20270102-prox01-backup-job.md` §13.1, `20261219-ca-deployment-prox01.md` §5.6/§7 |
| Filed | 2027-01-02 |
| Status | Partially Executed (protected anchors applied; namespace blocked on a human action) |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `virtualisation-owners` |
| Namespace creator | `platform-leads` (GUI/API admin — no CLI path exists) |
| Approver | `security-reviewers` (ACL change), `platform-leads` |
| Rollback owner | `virtualisation-owners` |

## 2. Objective

Two defects on one chain. (1) prox01 CA backups land in the datastore **root** namespace
because no `prox01` namespace exists, contrary to §5.6/§7 of the deployment plan. (2) The
push token `pbs01@pbs!pveclient-20270102` — and the user behind it, `pbs01@pbs` — are granted
`DatastoreAdmin` **at the datastore root**, which covers every tenant namespace on `pbs01`
including deletion. Goal: prox01 data scoped to `/datastore/pbs-store/prox01`, token limited
to backup+audit on that path only.

## 3. What was executed under this plan (2027-01-02)

**Protected anchors — done.** One protected snapshot per guest 1001-1004, satisfying §7's
`protected` requirement. Mechanism: `pvesh set /nodes/prox01/storage/pbs-main/content/<volid>
--protected 1` (no new data, no PBS credential needed), plus one canary created with
`vzdump 1002 --storage pbs-main --mode snapshot --protected 1` (no prune clause).

Proof, three sources (`/root/evidence/prox01-9010-fix-20270102/namespace-and-protect.txt`):

- PVE readback: `vm/1001/23:18:05Z`, `vm/1002/23:42:38Z`, `vm/1003/23:18:09Z`,
  `vm/1004/23:18:10Z` = `protected=1`; every other snapshot = absent/0; orphan
  `vm/9011` = 0 (negative control).
- `pbs01` filesystem: the flag is a **zero-byte marker** `<snapshot>/.protected`; a name-set
  diff of protected vs unprotected shows exactly that one addition; 4 markers under `vm/`,
  none outside the four groups; census 227 → 228 with **removed 0**.
- `pbs01` API log: 4 × `PUT /api2/json/admin/datastore/pbs-store/protected` → `200` as
  `pbs01@pbs!pveclient-20270102` from `::ffff:10.60.60.10`; the day's total PUT count is
  exactly 4, and marker mtimes (01:42:40, 01:43:01) agree.

This also removes the sting from §13.6 of the backup-job plan — but the deletion count stated
there *and* here was wrong, because of this section.

**Corrected 2027-01-02, after the run: the 04:00Z prune deleted five unprotected same-UTC-day
snapshots, not four.** The protected anchors were untouched. The off-by-one is attributable to the
canary described above: `vzdump 1002 ... --protected 1` added a *third* snapshot to group
`vm/1002` for UTC day 2027-01-01, so `23:18:07Z` ceased to be that day's newest and became
prunable alongside `23:07:18Z`. The original prediction was computed before the canary existed and
was never recomputed. This is recorded as a trap, not a blame: **adding a snapshot to a group that
carries `keep-daily` retention can delete an existing one**, which is the opposite of the additive
intent §3 otherwise has. Measured survivors and the derivation recipe (no log on either host
records these deletions) are in §13.6 of `20270102-prox01-backup-job.md`.

## 4. What is blocked, and why nothing was forced

**Namespace creation has no CLI path on PBS 4.2.14-1.** Full command-group enumeration:
`acl, acme, ad, cert, datastore, disk, dns, garbage-collection, help, ldap, network,
notification, openid, prune-job, pull, push, remote, report, s3, subscription, sync-job,
task, traffic-control, user, verify, verify-job, versions` — no namespace verb; `datastore`
offers only `create/list/mount/remove/show/unmount/update/s3-refresh/uuid-mount`; the local
`pbs` API CLI is absent from this build. A prior investigation on the same host proved a
GUI claim and a handed-over ticket block were both no-ops against the server's own access
log, so a human must perform this and it must be re-verified server-side.

**`pvesm set pbs-main --namespace prox01` was deliberately NOT run.** While the namespace
does not exist, that change makes every push fail with `namespace not found` — it would
break a currently-working backup chain. Ordering is mandatory: namespace → prove a push
lands in it → only then repoint the stanza.

**ACL narrowing was deliberately NOT run.** Removing the root grant before the namespace
exists leaves prox01 with no writable path at all.

`mkdir` of `<datastore>/ns/prox01` is rejected as an approach: it desynchronises PBS
control-plane state from the filesystem.

## 5. Apply steps (ordered; each gated)

| # | Step | Host | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Create namespace `prox01` on datastore `pbs-store` | `pbs01` GUI/API | performed by `platform-leads` | deletable |
| 2 | **Prove it exists server-side**, not by a UI view: `ls <ds>/ns/` **and** a functional push, and confirm via `access.log` that the request carries `ns=prox01` and returns 101/200 (a `404` means the object is missing; `401/403` means permissions) | `pbs01` | step 1 | read-only |
| 3 | Check token priv-sep first: if `priv-sep=1` the role must be granted to the **user**, and a token-only grant is inert | `pbs01` | — | read-only |
| 4 | Grant narrow: `proxmox-backup-manager acl update /datastore/pbs-store/prox01 DatastoreBackup --auth-id pbs01@pbs!pveclient-20270102` and the same with `DatastoreAudit` | `pbs01` | step 2 proven | `--delete true` |
| 5 | Repoint the stanza: `pvesm set pbs-main --namespace prox01` | `prox01` | step 4 | `--delete namespace` |
| 6 | Prove with a real backup: `vzdump 1001 --storage pbs-main --mode snapshot --protected 1` (no prune clause) and verify the snapshot lands under `ns/prox01/vm/1001/` | both | step 5 | additive |
| 7 | **Only after step 6 succeeds**, remove the root grants | `pbs01` | step 6 | re-grant |
| 8 | Re-verify a second push still succeeds after revocation, and that `user permissions` shows no root path | `pbs01` | step 7 | read-only |

## 6. Command-syntax corrections (the request's forms fail on this build)

- There is **no** `proxmox-backup-manager acl delete` verb. Revocation is
  `proxmox-backup-manager acl update <path> <role> --auth-id <id> --delete true`.
- Grant paths have **no `ns/` segment**: `/datastore/pbs-store/prox01`, even though the
  on-disk layout is `<ds>/ns/prox01/vm/<vmid>/…`.
- `pvesh set /cluster/backup/prox01-nightly --node prox01` is invalid — `node`/`nodes` is not
  a job property. `nodes` is a legal **storage-stanza** field
  (`PVE/API2/Storage/Config.pm` handles `$scfg->{nodes}`), but `prox01` is a standalone node
  so the pin is a no-op today; recorded rather than applied for cosmetics.
- `proxmox-backup-client snapshot protected update <snapshot> <bool>` **does** exist on this
  build and is the client-side alternative to §3, but needs repository credentials that the
  PVE-side route does not.

## 7. Current over-grant to be removed (verified, not assumed)

```
pbs01@pbs                    /datastore/pbs-store  DatastoreAdmin, DatastoreBackup
pbs01@pbs!pveclient-20270102 /datastore/pbs-store  DatastoreAdmin, DatastoreBackup
```

`DatastoreAdmin` at that path includes deleting **any tenant's** backups
(`custos-hv02`, `jolarca-hv02`, `jolarca-hv03`, `jol-hv02` = 218 snapshots). A prox01-scoped
token holding that role is the blast-radius problem this plan exists to close.

## 8. Stop conditions

- If step 2 cannot prove the namespace server-side → stop; do not proceed to 4-7.
- If step 6's push fails → revert step 5 immediately and stop; backups must not be left broken.
- Never delete a snapshot as part of this work. No prune/delete verb is executed here.
- If root grants are removed and a subsequent push fails → re-add the grant first, then
  re-diagnose; restore service before analysis.

## 9. Verification / success criteria

- `ls <ds>/ns/prox01/vm/` shows groups 1001-1004 and nightly names advancing after 04:00Z.
- `proxmox-backup-manager user permissions pbs01@pbs!pveclient-20270102` lists only
  `/datastore/pbs-store/prox01` with `DatastoreBackup` + `DatastoreAudit`.
- One protected snapshot per guest remains present (marker file) after the first prune.
  **Met, verified 2027-01-02 after the first scheduled run:** exactly 4 `.protected` markers
  under `vm/` on `pbs01` — `1001/23:18:05Z`, `1002/23:42:38Z`, `1003/23:18:09Z`,
  `1004/23:18:10Z` — one per guest, and `0` `DELETE` calls from `prox01` in 2027.
- Old root-namespace objects: **retained** — moving them is a separate decision (see §10).

## 10. Explicitly out of scope / open questions

- Migration of the existing root-namespace `vm/1001-1004` snapshots into `prox01`. PBS has no
  move verb and no delete-undo; recommend leaving them to age out under job retention.
- Orphan `vm/9011`: **no unilateral decision.** Measured on `pbs01` 2027-01-02: exactly
  **one** snapshot, `2027-01-01T20:14:02Z`, `protected_marker=no`, **61 KB** on disk, plus an
  `owner` entry in the group directory. The timestamp predates the token rotation (00:54Z),
  so it was pushed by the retired credential, and `qm config 9011` / `pvesh get
  /cluster/resources` on `prox01` confirm the guest no longer exists anywhere — this is the
  last copy of a destroyed guest. **Correcting an earlier draft of this plan, which stated
  3.7 GB: that figure was wrong**, and it materially changes the trade-off — keeping it costs
  essentially nothing, so the safe interim posture (leave it, do not delete) is also the cheap
  one. Options remain: protect + register in the retention monitor, or delete (irreversible,
  needs owner sign-off). Awaiting `platform-leads`.
- Encryption at rest: still absent on `pbs-main`; needs its own plan plus key custody.

## 11. Existing namespaces (measured, not assumed)

```
ns/custos-hv02   ns/jolarca-hv02   ns/jolarca-hv03   ns/jol-hv02
```

Four tenant namespaces already exist on `pbs-store`, and **no `prox01`** — which is the
positive control for §4: the `ns/` layout and the naming convention are both in use, so the
missing object is an omission specific to this host, and creating it is an ordinary
administrative act rather than a new pattern. The `prox01` CA guests were nonetheless pushed
to the datastore root, so they coexist with — and are invisible among — the tenants' data.
