# Change plan: register live Proxmox nodes in the lt-vilnius-01 inventory

| Field | Value |
| --- | --- |
| Change class | proxmox-ve |
| Status | Approved |
| Date | 2026-12-19 |
| Executor role | `virtualisation-owners` |
| Approver role | `platform-leads` (owner) |
| Target environment | production / site `lt-vilnius-01` |
| Change type | inventory registration (read + declarative record only) |

## 1. Purpose

Record the three **verified, live** Proxmox VE nodes of the estate into the
private production inventory as the system of record, and register the
`ADR-0006` option **(b)** placement decision (interim single server-grade node
`prox01` for the `ca-*` control plane). This plan authorises edits under
`inventories/production/lt-vilnius-01/**`.

## 2. Devices in scope

| Host | asset_id | Model | Management | Verified |
| --- | --- | --- | --- | --- |
| prox01 | JBJ1BW2 | Dell PowerEdge R640 | 10.60.60.10 (iDRAC 10.10.10.11) | cert CN + dmidecode + PVE 9.2.2 |
| pve-prod-hv02 | TODO(platform-leads) | ASUS (unprogrammed SMBIOS) | 10.60.60.21 | cert CN + dmidecode |
| pve-prod-hv03 | TODO(platform-leads) | Gigabyte AX370-Gaming 5 | 10.60.60.22 | cert CN + dmidecode + PVE 9.3.1 |

`asset_id` `JBJ1BW2` is the real Dell service tag read on-host; the consumer
boards have no valid serial and are left as `TODO(platform-leads)` rather than
invented (AGENTS §1.5).

## 3. Pre-flight checks (already captured)

- `:8006` connect scan of `10.60.60.0/24` returned exactly `.10`, `.21`, `.22`
  (three live PVE nodes; `10.60.60.20`/hv01 absent — decommissioned).
- TLS cert CN per node: `prox01.jol.lan`, `pve-prod-hv02.jol.lan`,
  `pve-prod-hv03.jol.lan`.
- `pvecm status` on each: no `/etc/pve/corosync.conf` → all standalone (not a
  cluster).
- `qm list` / `pct list`: prox01 empty; hv03 8 VMs (210-217); hv02 agent trios
  (301-309, prior record).

## 4. Apply steps (idempotent)

1. Add `inventories/production/lt-vilnius-01/hosts.yml` defining the
   `proxmox_nodes` group with the three hostnames + `ansible_host`.
2. Add `host_vars/prox01.yml`, `host_vars/pve-prod-hv02.yml`,
   `host_vars/pve-prod-hv03.yml` with verified hardware/management fields.
3. No host is mutated; this change is declarative only.

## 5. Verification / success criteria

- `ansible-inventory -i inventories/production/lt-vilnius-01 --graph` lists
  `prox01`, `pve-prod-hv02`, `pve-prod-hv03` under `proxmox_nodes`.
- `yamllint` and `ansible-lint` pass on the new files.
- change-plan guard satisfied (this file names asset `JBJ1BW2`).

## 6. Stop conditions

- If `ansible-inventory` cannot parse the files, abort the PR.
- If a claimed `asset_id` cannot be tied to a real service tag, replace it with
  `TODO(platform-leads)` and stop; do not ship an invented identifier.

## 7. Recovery / rollback

- Worst case: revert this PR (`git revert`); no live system was touched, so
  recovery is a clean rollback to the prior empty inventory state.
- Rollback owner: `platform-leads`; deadline: before any dependent `ca-*`
  provisioning change is applied.

## 8. Deferred (explicit)

The **`ca-*` guest deployment** (VMIDs, sizing, VLAN/bridge wiring, Vault
init/key-custody, S3 Object-Lock WORM backend) is **out of scope** here; it
requires its own `proxmox-ve` change plan with concrete, human-approved values.
The `ADR-0006` ≥2-node fault-domain split is deferred until a second server-grade
R640 is provisioned (option (b) interim).
