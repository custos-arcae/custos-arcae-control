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

## 4. Attempt that failed, and the estate claim it falsified

The task was to protect the newest nightly snapshot of VM 316. Two premises turned
out to be wrong:

1. **The push token cannot protect snapshots.** It holds `Backup` and `Prune` but not
   `Datastore.Modify`, which the `PUT /admin/datastore/{store}/protected` route
   requires. The stored claim that "the tenant push token can do it" is therefore
   **false** and must not be relied on again.
2. **A temporary principal with the right grant still got 403.** A throwaway user
   `tmp-protect-20261229@pbs` was created with a 900-second token and
   `DatastorePowerUser` granted on `/datastore/pbs-store/jol-hv02` — bound first to
   the token auth-id, then to the user id, with and without `--propagate`. Every
   attempt authenticated (`/version` → 200) but `GET /access/permissions` returned
   `{"data":{}}` and the protect call returned `403`. Three attempts; work stopped
   rather than iterating on a production auth store.

Teardown was verified, not assumed — this estate's `acl.cfg` rows do **not** cascade
on principal deletion:

| Store | Matches for the temp principal |
| --- | --- |
| `user.cfg` | 0 |
| `token.shadow` | 0 |
| `acl.cfg` | 0 |

`user list` shows no row, and the tenant principal holds exactly one token
(`expire: never`).

## 5. Open question this surfaced — do not close it casually

`pvesh get /nodes/pve-prod-hv02/storage/jol-pbs01/content` fails with
`Cannot find datastore 'pbs-store', check permissions and existence!`, while the two
untouched tenant storages on the same node list content normally.

The difference is visible in `acl.cfg`: three tenants have `DatastoreAudit` on
`/datastore/pbs-store` granted to **both** the user and the token; `jol-hv02` has it
on the **user only**. That asymmetry is present in the row captured *before* any
change in this incident, so it is not established that today's rotation caused the
failure — equally it is not established that listing ever worked.

Consequences and the boundary:

- **Unverified:** whether tonight's `vzdump` for VM 316 will succeed. The token
  authenticates and holds `DatastorePowerUser` on its namespace, which is what a push
  needs; the failing call is a listing path PVE uses for its own validation.
- **Deliberately not tested:** running `vzdump` to find out. Its `prune-backups`
  clause executes immediately and has already destroyed one snapshot in this
  namespace. A probe that can delete the rollback anchor is not a read-only test.
- **Candidate remedy (owner decision, not applied):** add the missing token-level
  grant so `jol-hv02` matches the other tenants —
  `proxmox-backup-manager acl update /datastore/pbs-store DatastoreAudit --auth-id 'backup-jolhv02@pbs!hv02-push'`,
  reversible with `--delete true`. This **widens** a standing production credential,
  so it is a deliberate privilege change and belongs to the owner, not to an agent
  clearing an error message.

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
- Roles, not privileges, are the unit of `acl update`; the enumeration on this build is
  `DatastoreAdmin`, `DatastoreAudit`, `DatastoreBackup`, `DatastorePowerUser`,
  `DatastoreReader`, `NoAccess`.
