# Change plan: prox01 nightly vzdump job to pbs01 (`prox01-nightly`)

| Field | Value |
| --- | --- |
| Change plan ID | `20270102-prox01-backup-job` |
| Title | Create and execute the first backup job for CA guests 1001-1004 on prox01 |
| Change class | proxmox-backup |
| Environment | production/lt-vilnius-01 |
| Runbook | none — no `docs/runbooks/` entry exists for vzdump-job creation; justified in §14 |
| ADR | not required (executes §5.6/§7 of `20261219-ca-deployment-prox01.md`) |
| Instantiates | `docs/change-plans/20261219-ca-deployment-prox01.md` §5.6, §7 |
| Filed | 2027-01-02 |
| Status | Executed (retroactive authorisation — see §14 process deviation) |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `virtualisation-owners` |
| Approver | `platform-leads` (owner) + `security-reviewers` |
| Rollback owner | `virtualisation-owners` |
| On-call during window | `oncall-platform` |

## 2. Objective

Guests 1001-1004 on `prox01` had **provably zero backup coverage**: `/etc/pve/jobs.cfg`
did not exist and `pvesh get /cluster/backup` returned `[]`. This plan authorises the
creation of a nightly vzdump job pushing to `pbs01` datastore `pbs-store` via the
`pbs-main` storage stanza, the first (additive, non-pruning) execution of that job, and
the retention policy now attached to it. It also records the deviations that the
execution exposed (§13), because two of them (`§13.1` namespace, `§13.2` alerting) mean
the change is **operationally incomplete** even though backups now land.

## 3. Scope

### 3.1 Target devices

| Asset ID | Hostname | Role in change | Notes |
| --- | --- | --- | --- |
| `JBJ1BW2` | `prox01` | job + storage definition, backup source | PVE 9.2.2, 10.60.60.10 |
| (not inventory-managed) | `pbs01` | backup target, verification only | PBS 4.2.14-1, 10.10.10.30, datastore `pbs-store`; no `asset_id` is invented here — `pbs01` is absent from `inventories/production/` |

Guests covered: VMIDs **1001, 1002, 1003, 1004**.

### 3.2 Explicitly out of scope

- Tenant namespaces `custos-hv02`, `jolarca-hv02`, `jolarca-hv03`, `jol-hv02` and their
  jobs on `pve-prod-hv02` — untouched, verified by read-only census only.
- Router / switch configuration (VLAN 40 broadcast drop, ARP pin) — separate class.
- Template `9010` rebuild, and `qm destroy` of anything. **Nothing was deleted from the
  datastore by this change.**
- PBS server-side `prune-job` / `verify-job` / gc schedules — left as found
  (`pbs-store-prune` stays `disable true`).
- Encryption at rest (see §13.4) — not enabled here; needs its own plan and a key
  custody decision.

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start | 2027-01-01T23:05:00Z |
| End | 2027-01-01T23:20:00Z |
| Expected duration | 20 min (actual ≈ 15 min) |
| Service impact | degraded — guest-agent `fs-freeze`/`fs-thaw` per disk, sub-second to ~2 s freezes |
| Affected services | CA control-plane guests 1001-1004 |
| Communication sent to | `oncall-platform` (role, not person) |

## 5. Prerequisites

- [x] `pbs-main` stanza resolvable and carrying the **rotated** push principal
      `pbs01@pbs!pveclient-20270102` (successor of the revoked token).
- [x] TCP/8007 to `pbs01` open from `prox01`.
- [x] All four guests `running`, guest agent enabled, `ping` reachable → snapshot mode viable.
- [x] Datastore capacity known (chunks ≈ 25 GB, ≈ 2.0 TiB free) — recorded in the
      evidence file, re-read this session as unchanged for the root namespace.
- [x] Zero pre-existing `prox01` jobs → no risk of clobbering an existing schedule.
- [ ] **NOT MET at execution time: this plan did not exist in Git before the change** (§14).
- [ ] **NOT MET: PBS namespace `prox01` does not exist** (§13.1), so backups land in the
      datastore root namespace.

## 6. Pre-flight (before-state, captured on the hosts)

```
prox01# stat /etc/pve/jobs.cfg        -> No such file or directory   (absent, not merely unreadable)
prox01# pvesh get /cluster/backup     -> []
prox01# pvesm list pbs-main           -> only vm/9011/2027-01-01T20:14:02Z (orphan, pre-existing)
pbs01#  snapshot census (by directory NAME)  -> 219 total, root namespace = vm/9011 only
pbs01#  /etc/proxmox-backup/prune.cfg -> pbs-store-prune: disable true
```

No VMID in 1001-1004 had any snapshot anywhere before this change.

## 7. Apply steps (as executed)

| # | Step | Command | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Baseline register on target | snapshot-dir name census written to `/root/prox01-backup-baseline.txt` on `pbs01` | — | read-only |
| 2 | Prove the push path, additively, **no prune clause** | `vzdump <vmid> --storage pbs-main --mode snapshot` for 1002, then 1001, 1003, 1004 | no `prune-backups` present | snapshots additive |
| 3 | Create the job **disabled and without retention** | `pvesh create /cluster/backup --id prox01-nightly --vmid 1001,1002,1003,1004 --storage pbs-main --mode snapshot --schedule 06:00 --repeat-missed 1 --comment "..." --enabled 0` | `--enabled 0` | `pvesh delete` |
| 4 | Execute the real job object once | temporarily `pvesh set ... --schedule <now+3min> --enabled 1`, let `pvescheduler` fire it | **`prune-backups` still absent** | — |
| 5 | Install retention + final schedule in one call | `pvesh set /cluster/backup/prox01-nightly --schedule 06:00 --prune-backups keep-daily=7,keep-weekly=4,keep-monthly=6` | after step 4 verified | — |

Step 4 exists because this build's `/cluster/backup/{id}` registers only
GET/PUT/DELETE (+`included_volumes`) and **no run-now child link**, so the job object
itself can only be executed by the scheduler. Deferring `prune-backups` until step 5 is
what makes the tested run non-destructive: in any executed invocation `prune-backups` is
an immediate deletion clause, not metadata.

Final state of `/etc/pve/jobs.cfg` (only record in the file):

```
vzdump: prox01-nightly
        comment CA guests 1001-1004 on prox01 -> pbs01/pbs-store root namespace. Plan: docs/change-plans/20261219-ca-deployment-prox01.md
        schedule 06:00
        enabled 1
        mode snapshot
        prune-backups keep-daily=7,keep-monthly=6,keep-weekly=4
        repeat-missed 1
        storage pbs-main
        vmid 1001,1002,1003,1004
```

`06:00` local (= 04:00Z) was chosen against the known neighbours: `pve-prod-hv02` tenant
jobs at 04:00/04:10/04:30/04:50 local and `pbs01` gc at `sat 04:30`.

## 8. Verification

| Check | Command / observation | Success criterion | Result |
| --- | --- | --- | --- |
| Push landed, client side | `pvesm list pbs-main` | one row per guest | 4 rows for 1001-1004 |
| Job actually fired | `journalctl -u pvescheduler -o cat` | `starting task UPID:...:vzdump::` + 4/4 finished + `exitstatus:OK` | 4/4, 0 errors |
| Landing, server side | snapshot-dir **name** set-difference vs step-1 register on `pbs01` | new names present, `removed_count=0` | 219 → 223 → 227, removed 0 at every step |
| Attribution | `vm/<id>/owner` file per group | rotated successor token id | all four = `pbs01@pbs!pveclient-20270102` |
| Attribution, API side | `/var/log/proxmox-backup/api/access.log` | `upload-backup-log` 200 + backup 101 from `::ffff:10.60.60.10` | present for all four VMIDs |
| No residue | `qm status`, leftover `@vzdump` snapshots | guests running, zero leftover snapshots | confirmed |
| Retention consequence computed | `keep-daily` resolves per UTC day against each group's newest | stated before applying | see §13.6 |

Independent sources were required deliberately: the vzdump log line alone had already
been shown to over-claim (`notified via target mail-to-root` prints even when delivery
bounces, §13.2).

## 9. Stop conditions

- If `pvesm list pbs-main` shows no new volume after a run → stop, do not create the job.
- If any snapshot directory disappears during a step (`removed_count > 0`) → halt
  immediately; a deletion clause has fired that was not authorised.
- If a guest fails to freeze/thaw → abort the remaining VMIDs; do not force, do not
  `--stop`.
- If `pbs01` reports `namespace not found` → stop; do not `mkdir` the namespace by hand
  (desynchronises PBS control-plane state from the filesystem).

## 10. Recovery / rollback

### 10.1 Rollback path

```
prox01# pvesh delete /cluster/backup/prox01-nightly
prox01# pvesh get /cluster/backup            # expected: []
```

Correcting two forms that do **not** work on PVE 9.2.2 and must not be written into an
runbook: `pvesh set /cluster/backup/<id> --delete` is invalid, and the `DELETE {id}`
method in `/usr/share/perl5/PVE/API2/Backup.pm` declares **no `confirm` parameter**, so
"do not execute without `--confirm`" cannot be honoured — the guard is the operator, not
the CLI.

Deleting the job removes no backup data. Snapshots cannot be un-created by rollback and
PBS offers no delete-undo; that is acceptable here because the change is additive
(`removed_count=0`).

### 10.2 Worst case

Worst case: the job's retention is mis-tuned and prunes the only good snapshot. Recovery
is `qmrestore` from whichever snapshot survives; if none survives, rebuild the guest from
template `9010` + cloud-init (the guests are control-plane, re-creatable, but 1001/1002/1003
hold service state — forward repair from application-level backup, which is out of scope).
Decision point: 2027-01-02T04:10:00Z (first scheduled run + 10 min). Time budget: 1 h.
Escalation: `platform-leads`.

### 10.3 Evidence store (restricted; **not** committed to Git)

| Artefact | Location on `prox01` | Access |
| --- | --- | --- |
| Job/run record | `/root/evidence/prox01-9010-fix-20270102/vzdump-backup-job.txt` | `0600 root` |
| Per-run logs | `/root/evidence/prox01-9010-fix-20270102/backup/vzdump-*.log` | `0600 root` |
| Job cfg before/after | `/root/evidence/prox01-9010-fix-20270102/backup/jobs.cfg.*` | `0600 root` |
| Landing register | `/root/prox01-backup-baseline.txt` on `pbs01` | `0600 root` |
| Guest/template config diffs | `/root/evidence/prox01-9010-fix-20270102/{9010,100*}.conf.*` | `0600 root` |
| Boot A/B proof | `armA-clean.log`, `armB-clean.log` (same directory) | `0600 root` |
| Token rotation record | `pbs-rotation.txt` (same directory) — **309 B, adequacy under review**, §13.7 | `0600 root` |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | `virtualisation-owners` |
| Decision deadline | 2027-01-02T12:00:00Z |
| After deadline | forward repair; retention changes go through a new plan |

## 12. Post-execution

- [x] Verification evidence in §10.3.
- [ ] Audit log reviewed for unexpected events beyond the attributed pushes.
- [ ] **Monitoring confirmed healthy — cannot be met** (§13.2: no working alert path).
- [ ] §5.6 of `20261219-ca-deployment-prox01.md` re-checked once namespace exists.
- [ ] `CHANGELOG.md` row for the job creation (pending, this PR).
- [x] Deviations recorded in §13 rather than silently accepted.

## 13. Deviations (reported, not ploughed through)

1. **Root namespace placement.** The `pbs-main` stanza carries no `namespace` field, so
   snapshots land in datastore **root** (`vm/1001/...`), while §5.6/§7 of the deployment
   plan intend a `prox01` namespace. PBS 4.2 exposes **no CLI verb** for namespace
   creation (`proxmox-backup-manager` command groups enumerated: acl, acme, ad, cert,
   datastore, disk, dns, garbage-collection, help, ldap, network, notification, openid,
   prune-job, pull, push, remote, report, s3, subscription, sync-job, task,
   traffic-control, user, verify, verify-job, versions — no namespace verb; `pbs` API CLI
   is absent on this build). Interim acceptance rationale: tenant grants are scoped to
   `/datastore/pbs-store/<tenant>` and ACL propagation reaches children, not the parent,
   so tenant principals cannot read or delete the root namespace. Follow-on:
   `20270102-pbs01-namespace-leastpriv.md`.
2. **Alerting is dead.** PVE prints `notified via target mail-to-root`, which is only a
   handoff to the local MTA. There is no `/etc/pve/notification/` target set, postfix is
   `inet_interfaces = loopback-only` with an empty `relayhost`, the `root@pam` contact is a
   personal consumer-domain mailbox, and direct-to-MX delivery is rejected by the
   recipient's SPF check for `prox01.jol.lan`. **No internal SMTP relay exists** to point
   `relayhost` at: 25 is closed on 10.60.60.1, 10.10.10.30 and on prox01's own address
   (only 127.0.0.1:25, postfix itself). Consequence: a nightly failure of this job is
   invisible. Follow-on: `20270102-prox01-alerting.md`.
3. **Evidence durability.** The bounce was originally read from `/var/log/mail.log`;
   that file is now absent and `rsyslog` is **not installed** on this host, so
   file-based mail evidence does not persist. Re-proving from journald
   (`SYSLOG_IDENTIFIER=postfix/bounce`, `proxmox-mail-forward` are present in the
   journal) is part of the alerting plan.
4. **Not encrypted at rest.** `pbs-main` has no `encryption-key`; restore therefore
   requires only the token, and data is confidential at the datastore, not cryptographically.
5. **No node pin, and it is not a job property.** `node`/`nodes` is **not** in the
   backup-job API schema (`create_job` accepts only `id, schedule, starttime, dow,
   enabled, repeat-missed, comment` plus the vzdump common properties), so
   `pvesh set /cluster/backup/prox01-nightly --node prox01` is rejected by design. The
   estate convention (`nodes prox01`) belongs on the **storage stanza**
   (`pvesm set pbs-main --nodes ...`). `prox01` is standalone, so the pin has no effect
   today; recorded rather than attempted.
6. **First scheduled run deleted five snapshots, not four (corrected 2027-01-02, after the
   run).** This item predicted four (`23:07:18Z`, `23:09:43Z`, `23:10:36Z`, `23:11:28Z`) and that
   the whole `23:18:0xZ` set would survive. The computation was correct when written and then went
   stale: §3 of `20270102-pbs01-namespace-leastpriv.md` added a *third* 2027-01-01 snapshot to
   group `vm/1002` (the canary `23:42:38Z`), and the retention set was not recomputed. With
   `keep-daily=7` resolved per UTC day against each group's newest, `vm/1002` lost **two**
   predecessors while 1001, 1003 and 1004 lost one each. Measured deletions — `vm/1001/23:09:43Z`,
   `vm/1002/23:07:18Z`, `vm/1002/23:18:07Z`, `vm/1003/23:10:36Z`, `vm/1004/23:11:28Z` = **5**.
   Survivors in the datastore root namespace: the four protected anchors (`1001/23:18:05Z`,
   `1002/23:42:38Z`, `1003/23:18:09Z`, `1004/23:18:10Z`) plus the four nightly (`04:00:08Z`,
   `04:00:10Z`, `04:00:11Z`, `04:00:13Z`) = 8, alongside orphan `vm/9011`. No unique data is lost
   (predecessors minutes apart, chunk-shared) and no protected anchor was touched.
   **No log on either host records the deletions**, so the count is derived, not read: `prox01`
   has zero `vzdump` task-log directories under `/var/log/pve/tasks`, and `pbs01` wrote no task
   log for these prune calls. The derivation is a snapshot-name set difference against the
   pre-change census, corroborated by exactly 4 × `POST /api2/json/admin/datastore/pbs-store/prune`
   → `200` at 06:00:10/:11/:13/:15 local and **0** `DELETE` calls in 2027. Note that four is the
   *call* count — one call prunes a whole group — and it is not a deletion count.
   Alternative if an anchor per guest must survive: mark it protected first (§14 item 2 —
   protected snapshots are exempt from retention).
7. **Thin rotation record.** `pbs-rotation.txt` is 309 bytes for a credential rotation and
   additionally stores a truncated password-hash fragment. Re-checked against `pbs01` server
   logs rather than assumed: the rotation itself **is** genuinely proven (51 × HTTP 401 from
   `10.60.60.10` after revocation, predecessor last success 00:54:24, successor 1689/701 row
   counts, `list-tokens` shows only the successor). Corrected record written to
   `pbs-rotation-final.txt`; the original file should be treated as superseded, not as the
   evidence of record.
8. **VMID 1004 contradicts the deployment plan.** `1004 lt-vilnius-01-jol-k8s-lab01` is a
   JOL lab guest, while §2 of the deployment plan states `prox01` carries **no tenant
   guests**. This job therefore backs up a tenant guest under a CA-labelled job. Owner
   decision needed: re-scope the job, or amend §2 of the deployment plan.

## 14. Process deviation and follow-on authorisation

**Deviation.** AGENTS §6 requires the plan in Git *before* execution. The job was applied
first and documented here afterwards. Cause: the operator's instruction was to execute
next-step 5 in-session; the agent produced host-side evidence but no repository plan and
did not stop to escalate the ordering conflict. This section is the correction; the
deviation is not retroactively clean.

Follow-on changes are **not** authorised by this document except item 2 below, and each
carries its own plan:

1. Namespace + ACL narrowing → `20270102-pbs01-namespace-leastpriv.md` (write, not yet
   executed; blocked on a human PBS admin action).
2. **Authorised by this plan, additive only:** mark one snapshot per guest
   (1001-1004) protected before the first scheduled prune, via a manual
   `vzdump <vmid> --storage pbs-main --mode snapshot --protected 1` (no prune clause).
   Additive, creates a restore anchor, reduces deletion risk. Tracked in §8 of the
   namespace plan for evidence.
3. Alerting → `20270102-prox01-alerting.md`.
4. Guest gateway ARP → `20270102-guest-gateway-arp.md`. **Result: the claimed defect does not
   reproduce on this host** (all four guests resolve `10.60.60.1` dynamically with working
   ping/WAN/DNS, no pinning units); the plan instead records a false-positive defect found in
   the shipped gateway-neighbour classifier.
5. Template 9010 residuals and rebuild → `20270102-prox01-template-9010-rebuild.md`.
6. Hygiene follow-ups executed on 2027-01-02: session staging scripts removed from both hosts
   (`/root/*.sh`); `/root/prox01-backup-baseline.txt` retained on `pbs01` (9538 B) as the
   pre-change census. `blkM.sh` / `blockQ.sh` named in the tasking **do not exist** on either
   host. `pbs01` retains `/root/07-protect-all.sh` and `/root/09-protect-cron.sh` (dated
   2026-12-24, not authored by this session, no cron/systemd reference found) — left in place
   for their owner rather than deleted blind, so `remaining_staging=0` is **not** claimed.

## 15. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | `virtualisation-owners` | Applied | 2027-01-02 |
| Approver | `platform-leads` | **Pending — retroactive** | |
| Security reviewer | `security-reviewers` | Pending (§13.2, §13.4) | |
| Site owner | `platform-leads` | Pending (§13.8 VMID 1004) | |
