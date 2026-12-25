# Site VM & server index — lt-vilnius-01 (read-only)

**Measured 2026-12-25** by `qm list` on each Proxmox node and `gh api` per org.
This file is a **read-only cross-project index**. It records *where* each class
of asset is authoritatively documented and the live census counts; it does
**not** duplicate guest rows and it asserts **no authority** over them.
Authority follows the ADR-0005 layer map:

- **Physical hosts and site naming** → this repo,
  `inventories/production/lt-vilnius-01/` (hub layer 2).
- **VM/LXC guests** → the owning project's system of record (spoke), never the
  hub (SCOPE.md out-of-scope bullet 1 excludes runtime workloads).
- **Cross-project visibility** → this index, by pointer only. Shared visibility
  is acceptable; shared authority is not.

## Proxmox nodes (hub-authoritative)

| Node | Mgmt IP | Role | Live guests | Templates |
|------|---------|------|-------------|-----------|
| `prox01` | 10.60.60.10 | Dell R640, JOL business fleet (planned) | **0** | 9010 |
| `pve-prod-hv02` | 10.60.60.21 | ASUS X570, tenant agent trios + YouGile lab (JoL) | **15** (301–314, 316) | 9000, 9003, 9004 |
| `pve-prod-hv03` | 10.60.60.22 | Gigabyte AX370, JolArca marketplace | **8** (210–217) | 9001, 9002 |

There is no `hv04`; `pve-prod-hv01` is decommissioned. Do not place guests on
either.

## Where the guest rows live (pointer, not copy)

| Fleet | System of record | Live count |
|-------|------------------|-----------|
| JOL / ViaVitae / Custos-Arcae / JolArca guests on hv02, plus the **planned** prox01 fleet (VMIDs 1001–1018) | `journeyoflife-org/jol-infrastructure` → `docs/servers/guest-register.md` (merged #318, measured 2026-12-25) | 15 live; prox01 **0 live, 18 planned** |
| JolArca marketplace guests on hv03 (210–217) | `jolarca-dev/jolarca-infrastructure` → Terraform (`terraform/environments/production`), IaC is the system of record | 8 live |
| Control host `terraform.jol.lan` (10.60.60.33, VLAN 60, N2048 Gi1/0/9) | `journeyoflife-org/jol-infrastructure` → `docs/servers/terraform-jol-lan.md` | n/a (not a tenant guest) |

The prox01 18-guest fleet (1001–1018) is **planned, not provisioned**: `qm list`
on prox01 returns only template 9010. It must not be recorded as live anywhere
until `qm list` shows it.

## Repository census (measured 2026-12-25)

| Org | Repos |
|-----|-------|
| `journeyoflife-org` | 42 |
| `jolarca-dev` | 17 |
| `custos-arcae` | 7 |

## Open defects (tracked elsewhere; listed so the index can spot drift)

1. **Nine hv02 guests carry no backup job**: 304–311 and 316. Live
   `pvesh get /cluster/backup` shows only `jol-hv02-nightly` (301–303) and
   `jolarca-hv02-nightly` (312–314) on hv02, and `jolarca-hv03-nightly`
   (210–217) on hv03.
2. **hv03 live names are short** (`market01`, `arka-*`) and violate the ADR-0003
   VM grammar; targets are recorded in the JOL guest register. Renaming is a
   change-plan event.
3. **VMID block**: hv02 316 was outside the old 300–313 block; **ratified to
   300–319 (+ templates 9000–9019) by JOL #324 (2026-12-25)**. The prox01
   **1001–1018** block is still unratified and needs its own #174-style amendment.
4. **Planned prox01 names carry two defects** to fix at provisioning time:
   `…-jol-prod-api0` lacks the two-digit suffix (`api01`), and `…-jol-stg-app01`
   uses env token `stg` outside the closed list {`prod`,`stage`,`lab`}.
5. **PR #318** (the guest register itself) is open and not yet merged.

## Scale trigger

The hand-written one-file-per-entity pattern is sound to roughly 100 guests per
project. Past that it becomes drift-prone and a machine-readable inventory must
become authoritative with human views generated from it. The estate is planned
to reach ~500 VM + ~500 LXC at the ~30-server delivery; that delivery is the
trigger to revisit, not before (AGENTS §2 just-in-time).

---

> **Addendum 2026-12-26 (post-merge corrections):** ADR-0013 (Accepted)
> reclassified YouGile / VM 316 to **Journey of Life** spoke-owned, so the hv02
> role no longer reads "ca lab"; JOL #324 ratified the hv02 VMID block to
> **300–319**; JOL #318 guest-register is merged. Census counts (guest/repo) are
> the 2026-12-25 measurement and move — re-derive before acting on them.
