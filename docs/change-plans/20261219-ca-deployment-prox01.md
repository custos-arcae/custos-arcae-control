# Change plan: deploy the `ca-*` control-plane guests on prox01

| Field | Value |
| --- | --- |
| Change class | proxmox-ve |
| Status | Draft |
| Date | 2026-12-19 |
| Executor role | `virtualisation-owners` |
| Approver role | `platform-leads` (owner) + `security-reviewers` |
| Target host | `prox01` (Dell PowerEdge R640, asset_id `JBJ1BW2`, PVE 9.2.2, 10.60.60.10) |
| Backup target | `pbs01` datastore `pbs-store` |
| Instantiates | ADR-0006 (option b), roadmap §7 gate **W5** |

## 1. Scope and boundary

This is the **hub change plan that authorises** the `ca-*` deployment. The
**executable guest manifests (VM/CT definitions, guest images, application
config) are OUT OF SCOPE for this repository** (SCOPE.md:47) and live in the
owning spoke / `provisioning/proxmox-ve/` at apply time. This document records
target VMIDs, sizing, network and storage *as an approved plan of record*; it is
not a runnable manifest.

## 2. Deviation from ADR-0006 / W5 (explicit, owner-accepted)

ADR-0006 and W5 intend **Node A (ca-vault + ca-monitoring)** separated from
**Node B (ca-hermes + ca-mcp + ca-registry)** across **≥2 nodes**. Only **one
server-grade node exists** (`prox01` empty; hv02/hv03 are consumer boards).
Per the owner's placement decision **option (b)**, all five guests are placed on
`prox01` **as an interim single failure domain**. This **does not** satisfy the
≥2-node fault-domain separation. Compensating controls accepted for the interim:

- prox01 carries **no tenant guests** (empty), so `ca-*` are not co-resident with
  production workloads.
- `ca-*` are placed on a **dedicated bridge/VLAN** isolated from tenant traffic.
- Split is **revisited when a second R640 (prox02/03) is provisioned**; until then
  roadmap R1/R2 residual risk stays open.

## 3. Guest allocation (proposed; VMIDs reserved, sizing adjustable)

| VMID | Guest | vCPU | RAM | Disk | Notes |
| --- | --- | --- | --- | --- | --- |
| 400 | ca-vault | 2 | 4 GB | 50 GB | Vault CE; login MFA (admin-enrolled TOTP) |
| 401 | ca-monitoring | 4 | 16 GB | 200 GB | Loki/audit; **chunk store = S3 Object-Lock (Compliance)** per S0-3, not PBS |
| 402 | ca-registry | 4 | 8 GB | 150 GB | Harbor; Cosign verification enforced per S0-4 |
| 403 | ca-mcp-server | 2 | 4 GB | 40 GB | least-priv PVE token (S0-5), `PVEAuditor`, privsep |
| 404 | ca-hermes-server | 4 | 8 GB | 60 GB | central coordination/monitoring |

Totals ≈ 16 vCPU / 40 GB / 500 GB — well within prox01 (80 threads, 93 GB, 6.85 TB
`data_pool`). Deploy order: **400 → 402 → 401 → 403 → 404**.

## 4. Verified host facts (ground truth, 2026-12-19)

- Management bridge **`vmbr0`** = `10.60.60.10/24`, gateway/DNS `10.60.60.1`,
  search `jol.lan`, on `nic1`; **`nic1.60` / `vmbr0v60`** (VLAN 60) present.
  `nic0/nic2/nic3` DOWN.
- PVE storage registered: `local` (dir) + `local-zfs` (~448 GB, rpool). The host
  also has an **unregistered `data_pool` ZFS (6.85 TB: `vm-data`, `iso`,
  `templates`, `ct-data`, `backup`)** — not yet in `pvesm`.
- **No OS template** on prox01; `qm list` empty (no VMID collision risk in 400s).

## 5. Prerequisites (block apply)

1. **Import an Ubuntu 24.04 template** onto prox01 (estate standard; hv03 has
   `tpl-ubuntu2404`) into `data_pool/templates`.
2. **Register `data_pool` datasets** into PVE storage (`vm-data`, `iso`,
   `templates`) — otherwise only ~448 GB rpool is usable.
3. **Guest IP allocation**: static IPs are **not invented** here — assign via
   DHCP reservation on the mgmt VLAN or owner-allocated block; record the chosen
   addresses at apply time (`TODO(virtualisation-owners): <ca-* IPs>`).
4. **Dedicated `ca-*` bridge/VLAN** if tenant isolation is required → spawned
   `management-network` change plan.
5. **Internal DNS** (`jol.lan`) on `pbs01` for guest resolution.
6. **PBS** namespace `prox01` + retention + protected-snapshot policy for backups.
7. **S3 Object-Lock (Compliance) bucket** for the ca-monitoring WORM backend (S0-3).

## 6. Apply steps (each idempotent; executed in the spoke, not this repo)

1. Import template; register `data_pool` storage.
2. Per guest, in deploy order: clone template → VMID/name/vCPU/RAM/disk/bridge →
   cloud-init (hostname, `jol.lan`, SSH key by reference, no inlined secrets) →
   start → run baseline role.
3. Configure per-service hardening (Vault MFA, Harbor Cosign, Loki S3 backend,
   MCP least-priv token).

## 7. Verification / success criteria

- `qm list` on prox01 shows VMIDs 400-404 running; each reachable on `jol.lan`.
- `proxmox-backup-manager` shows a `prox01` namespace with a completed, protected
  backup of each guest.
- Vault unseal shares go **directly to offline custody** at init (S0-2); no
  `vault-init*` on the guest.
- ca-monitoring deletion-attempt test returns a denial (S0-3 WORM evidence).
- Harbor denies an unsigned-image push (S0-4).

## 8. Stop conditions

- If the Ubuntu template import or `data_pool` registration fails, abort before
  any guest is created.
- If a guest IP cannot be assigned from the reserved block, stop; do not fabricate.
- If any prerequisite (DNS, PBS, S3 bucket) is unmet, halt the dependent guest.

## 9. Recovery / rollback

- No guest exists yet, so rollback = destroy created VMIDs (`qm destroy`) and
  unregister storage; host config unchanged. Worst case: rebuild prox01 guests
  from the template + offline Vault shares + PBS restore.
- Rollback owner: `virtualisation-owners`; deadline: end of maintenance window.

## 10. Deferred

The ≥2-node ADR-0006 split (option a) once prox02/03 are provisioned; Terraform
guest lifecycle (deferred, Ansible authoritative); per-service application config
(spoke repos).
