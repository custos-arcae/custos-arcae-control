# Change plan: Loki WORM backend via S3 Object Lock (Compliance)

| Field | Value |
| --- | --- |
| Change class | monitoring |
| Status | Draft |
| Date | 2026-12-21 |
| Executor role | `observability-owners` |
| Approver role | `security-reviewers` (+ `platform-leads`) |
| Target | `ca-monitoring` Loki chunk/index store + external S3 bucket |
| Roadmap | Sprint 0 **S0-3** (immutable audit log); gates R7 |

## 1. Context

S0-3 requires the agent/infra audit log (Loki) to be **write-once / tamper-evident**.
Two facts established this session drive the design:

- **ca-monitoring is not yet deployed** (verified: no `monitor`/`loki` guest on prox01,
  hv02, hv03; no ssh alias). This plan is therefore **pre-deployment design**; the
  verification steps run only once the guest + Loki exist.
- **A Proxmox Backup Server datastore is NOT cryptographic WORM.** On `pbs01`
  (`pbs-store` at `/backup-pool/pbs-store`, the only datastore) immutability is an
  **access control**: the snapshot `protect` flag plus removing a delete-capable
  principal stop casual deletion, but `root@pam` can still unprotect and delete, and
  there is **no retention clock or legal hold**. It cannot satisfy audit-grade WORM.

## 2. Decision

Point the **Loki chunk store and index at an S3-compatible bucket with Object Lock in
Compliance mode** (Loki's native `aws`/s3 backend), with a **retain-until date** equal
to the log retention window. Compliance mode cannot be overridden by any principal
(including the account root) until the retain-by-date expires; this is the immutability
guarantee PBS cannot provide.

- **Rejected B** — Loki chunks into a protected PBS namespace: access control only, admin
  can delete, no clock → fails S0-3.
- **Rejected C** — filesystem `chattr +i` / append-only: single-node, coarse, not audit-grade.

## 3. Bucket prerequisites (Object Lock rules — get these right up front)

1. Object Lock **must be enabled at bucket creation** — it cannot be turned on afterwards.
2. Versioning must be **enabled** (required by Object Lock).
3. Set a **default retention** (Compliance) `retain-until = now + <retention-window>`
   on new objects (e.g. 90 days). Legal hold optional per object.
4. Credentials referenced **by name only** (Vault path / env), never inlined (AGENTS §1.1).
5. `TODO(observability-owners): provider, bucket name, endpoint, region, retention-window`.

## 4. Loki configuration (design; applied in the spoke, not this repo)

- `chunk_store_config.chunk_store: aws` and `schema_config...object_store: aws`.
- `storage_config.aws`: `s3: <endpoint>/<bucket>`, `s3forcepathstyle`, region, and
  credentials via env/Vault reference (not committed).
- `table_manager.retention_period` + `limits.retention_enabled` aligned to §3.3 so the
  store and the Object-Lock clock agree.
- Keep only WAL/TSDB cache on the guest disk; chunks/index live in the locked bucket.

## 5. Verification — the immutability gate (HUMAN RUNS; this is the evidence)

1. Ingest at least one real chunk into the bucket (write path works).
2. **Within** the retention window, attempt to defeat immutability and expect refusal:
   - `aws s3api delete-object --bucket <b> --key <chunk>` → must return **AccessDenied**.
   - `aws s3api put-object --bucket <b> --key <chunk> ...` (overwrite) → must be denied /
     produce a new non-destructive version, never replace the protected object.
   - Attempt `put-object-retention` to shorten / remove → must be denied in Compliance.
3. Positive control: confirm a delete **is** refused now but a past-retain-until object (or
   a non-locked control bucket) **can** be deleted — proving the denial is the lock, not a
   permissions accident.
4. Capture raw denial responses to `evidence/20261221-loki-worm-deletion-denial.txt`
   (restricted store; **no secrets, no credentials, never committed to Git**).

## 6. Stop conditions

- If any delete/overwrite **succeeds** inside the window → bucket is misconfigured
  (Governance mode, no retain-by-date, or Object Lock absent) → **abort; do not mark
  S0-3 Done.** A silent success is a failed control, not a pass.
- Do not enable Object Lock on a bucket that already holds intended-immutable data
  (can't backdate the lock).

## 7. GDPR erasure tension (must be addressed, not ignored)

Immutable storage collides with GDPR **Art. 17 right to erasure**. Rule: **no natural-person
personal data** may enter the immutable audit stream — logs are machine/actor telemetry
(roles, VMIDs, timestamps, action ids), pseudonymised at source. If personal data is ever
required, use **crypto-shredding** (per-record key destroyed; ciphertext retained) rather
than putting raw PII in a Compliance-locked bucket. Owner: `security-reviewers`.

## 8. Compliance mapping

- **SOC 2** CC7.2 (monitoring/log retention), A1.2; **ISO/IEC 27001** A.8.15/A.8.16
  (logging, monitoring); **GDPR** Art. 5(2) accountability + Art. 17 handled via §7.

## 9. Recovery / rollback

- Pre-deployment; no live system touched. If the bucket/Loki integration fails, revert
  Loki to a non-S3 store (no data loss of the locked objects; they simply remain).
- Rollback owner: `observability-owners`; deadline: pre go-live.

## 10. Deferred

Actual bucket provisioning, ca-monitoring guest + Loki install, and the deletion-attempt
run — all execute after ca-monitoring is deployed and the owner supplies §3.5 values.
