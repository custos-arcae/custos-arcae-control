# Change plan: prox01 guest gateway ARP — premise not reproduced, monitoring defect found

| Field | Value |
| --- | --- |
| Change plan ID | `20270102-guest-gateway-arp` |
| Title | Test the claimed guest gateway-ARP defect on `prox01`; fix the fleet check that would misreport it |
| Change class | proxmox-ve |
| Environment | production/lt-vilnius-01 |
| Runbook | [`docs/runbooks/verify-site.md`](../runbooks/verify-site.md) (§ monitoring) |
| Role / playbook | [`ansible/playbooks/verify-site.yml`](../../ansible/playbooks/verify-site.yml) L146-164 · [`ansible/files/hv02-gw-neighbour-check.sh`](../../ansible/files/hv02-gw-neighbour-check.sh) L53-71 |
| ADR | not required |
| Related | [`20261223-n2048-vlan40-broadcast-drop.md`](20261223-n2048-vlan40-broadcast-drop.md) (the real defect) · [`20261224-hv02-arp-pin-removal.md`](20261224-hv02-arp-pin-removal.md) §7.2/P9 (this check's origin) · [`20270102-prox01-backup-job.md`](20270102-prox01-backup-job.md) §13 |
| Filed | 2027-01-02 |
| Status | Assessed — defect **not present** on `prox01`; a monitoring false-positive defect **is** present and needs its own PR |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `virtualisation-owners` |
| Approver | `platform-leads` |
| Rollback owner | `virtualisation-owners` |
| Router work (not in this plan) | `network-owners`, under `20261223-n2048-vlan40-broadcast-drop` |

## 2. Objective and what was actually asked

The tasking was: confirm that `prox01`'s guests show `INCOMPLETE` for their gateway
`10.60.60.1`, add a fleet-health check that alerts on that condition (and **not** on
service state), and file this plan. It explicitly excluded touching the router.

**Outcome: the premise does not hold on `prox01`, so no new check was deployed.** The
measurement instead found a latent false-positive in the check that already exists and is
already merged. Deploying a second, host-specific script on the stated premise would have
added shadow monitoring and would have started alerting on healthy guests.

## 3. Scope

Read-only observation of guests 1001-1004 on `prox01`, plus a code read of the two tracked
monitoring artefacts. **No** guest configuration, **no** host configuration, **no** router
configuration, **no** playbook edit was made in this change. The proposed classifier fix is
deliberately **not** bundled here (AGENTS §2, one PR = one change class) — see §7.

## 4. Why `prox01` was never expected to show the defect (structural)

The defect documented in `20261223-n2048-vlan40-broadcast-drop` is **per-VLAN**, not
per-host: guest-initiated broadcast ARP fails on **VLAN 40 and VLAN 41**, while VLAN 60
resolves dynamically with no pin. That plan's own row 31 records `pve-prod-hv02` reaching
`10.60.60.1` as `REACHABLE` with **zero** `PERMANENT` entries, i.e. the same gateway MAC
works natively on the management VLAN.

`prox01` guests sit on exactly that VLAN:

```
iface vmbr0 inet static
    address 10.60.60.10/24
    bridge-ports nic1
```

`net0: …,bridge=vmbr0` for all of 1001-1004 — untagged `vmbr0`, `10.60.60.0/24` = VLAN 60,
no VLAN tag on the guest port. So absence of the defect here is **consistent** with the
existing diagnosis and does not exonerate or implicate the router. It also does not prove
VLAN 40/41 fixed: that regression (row 38) stands, and no pin may be removed.

## 5. Measurement (read-only, `prox01`, 2027-01-02)

Full record: `/root/evidence/prox01-9010-fix-20270102/gw-arp-prox01-check.txt` (`0600 root`).
Each guest was probed **inside** the guest through the guest agent, replaying the shipped
classifier verbatim.

| guest | pre-ping neighbour entry | state | ping `GW` | WAN | DNS | `gw-arp`/`jol-gw-fix` unit | **shipped classifier verdict** |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1001 | `10.60.60.1 lladdr d0:ea:11:4b:67:a0 STALE` | stale | ok | ok | ok | none | **`BAD`** |
| 1002 | `… REACHABLE` | dynamic | ok | ok | ok | none | `OK` |
| 1003 | `… STALE` | stale | ok | ok | ok | none | **`BAD`** |
| 1004 | `… REACHABLE` | dynamic | ok | ok | ok | none | `OK` |

Host control (same bridge, unpinned): `host_neigh=[10.60.60.1 dev vmbr0 lladdr
d0:ea:11:4b:67:a0 REACHABLE]`, `host_ping=ok`, **0** `PERMANENT` entries on the host.

Idle decay sampler — five reads 8 s apart, **no ping in between**, so the probe does not
itself refresh the entry:

```
1001  IDLE_SAMPLES_NO_PING [STALE][REACHABLE][REACHABLE][REACHABLE][REACHABLE]
1003  IDLE_SAMPLES_NO_PING [STALE][REACHABLE][REACHABLE][REACHABLE][REACHABLE]
1002  IDLE_SAMPLES_NO_PING [REACHABLE][REACHABLE][REACHABLE][REACHABLE][REACHABLE]
1004  IDLE_SAMPLES_NO_PING [REACHABLE][REACHABLE][REACHABLE][REACHABLE][REACHABLE]
```

**Findings.**

1. `INCOMPLETE` was observed on **none** of the four guests, at any sample. No `FAILED`
   either. The claimed symptom is absent.
2. All four guests reach their gateway, the WAN, and resolve names. No guest carries a
   pinning unit. `prox01`'s guests use **dynamic ARP successfully** — the behaviour that
   `20261223` §7 is trying to restore on VLAN 40/41.
3. Two of four healthy guests are nevertheless classified **`BAD`** by the shipped rule.

## 6. Root cause of the false positive

`verify-site.yml` L146-164 and `ansible/files/hv02-gw-neighbour-check.sh` L53-71 contain the
same probe, and it has two compounding faults:

1. **The neighbour table is read before the ping.** `ip neigh` is refreshed to `REACHABLE`
   by a successful round trip, so the read that decides the verdict reflects the state
   *before* the reachability test — the ping's own proof is discarded.
2. **The accepted state set is too narrow.** It admits only `PERMANENT` and `REACHABLE`.
   Under the standard NUD machine, an idle neighbour's entry decays `REACHABLE → STALE`
   after `base_reachable_time` (~30 s, randomised) and goes `STALE → DELAY → REACHABLE` on
   the next confirmation. `STALE` is therefore the **normal steady state of a healthy,
   idle guest** — precisely what the sampler above captured on 1001 and 1003, in the very
   first sample after prior traffic aged out.

Consequence: a guest with working dynamic ARP is reported as "unable to reach their
gateway" whenever the check happens to run during an idle window. The bug is invisible on
`hv02` today **only because every guest there carries a `PERMANENT` pin**, which always
matches first. The moment `20261224-hv02-arp-pin-removal` succeeds and pins are removed,
this same check would begin alerting on all fifteen guests of a healthy host — the
verification instrument would misreport the success of the change it exists to guard.

Why the existing `--selftest` did not catch it: `classify()` (L74-79) only string-matches
`GWSTATE=OK` on an **already-computed** token, so its four fixtures (L130-133) exercise the
transport, never the state→verdict mapping inside `PROBE`. There is also no `STALE` or
`DELAY` fixture. A selftest that cannot reach the faulty logic reports green.

## 7. Proposed fix (separate PR, class `proxmox-ve`)

Not applied here. The rule should assert the **effect** and use the neighbour state only as
diagnosis, which is also what the tasking asked for ("alert on `INCOMPLETE` … do **not**
alert on service state only"):

- ping first, then read the entry;
- `BAD` **only** on ping loss, or on `INCOMPLETE`/`FAILED` **after** the ping;
- emit `neigh=stale|delay|permanent|dynamic|…` as an attribute, so "pin installed" vs
  "dynamic ARP working" remains visible for the pin-removal plan without either being a
  failure;
- add `STALE`, `DELAY` and empty-entry fixtures to a selftest that exercises the mapping,
  not the string.

Applies to both artefacts, which must stay byte-synchronised (tracked master copy rule,
`20261224-hv02-arp-pin-removal` §7.3).

## 8. Stop conditions

- Do **not** deploy a new `prox01`-local monitoring script: coverage already exists via the
  `proxmox_nodes` play, and the defect is absent. Adding a second implementation is the
  shadow-config class already recorded in this estate.
- Do **not** remove any pin anywhere. `20261223` row 38 shows the VID 40 fix did not hold.
- Do **not** treat "no `INCOMPLETE` today" as "router healthy": different VLAN, different
  broadcast-to-CPU path.
- If the §7 fix is applied without a `STALE` fixture in the selftest, the defect can be
  reintroduced silently.

## 9. Recovery

No state was changed, so there is nothing to roll back. Verification is re-runnable
read-only; the probe transcript is in the restricted evidence store (ADR-0010), not Git.

## 10. Explicitly out of scope

- Router / N2048 changes — governed by `20261223-n2048-vlan40-broadcast-drop`, need a window
  and Winbox.
- The `verify-site.yml` classifier edit (§7) — own PR, own review.
- Fleet-wide ARP sweep across `pve-prod-hv02`/`hv03` — would need the same corrected rule
  first, otherwise it produces the same false positives.

## 11. Method corrections recorded while producing this evidence

Kept here so a later reader does not reuse the broken probes:

- **`qm guest status <vmid>` is not a verb on PVE 9.2** — it returns
  `ERROR: unknown command`. A first version of this probe guarded on it, so **every guest
  was skipped** and the run printed `AGENT_UNREACHABLE` four times while looking like a
  completed check. The guard is now removed and the probe's own output is asserted
  (`probe_blocks=4`). Correct forms: `qm agent <vmid> status`, or attempt the exec and parse.
- `qm guest exec` returns JSON; splitting it on commas corrupts `out-data`. Decode it.
- `qm list | awk '/template/'` is **vacuous** on this node — `qm list` has no template
  column and these guests are named `tpl-*`. Filter on `qm config <vmid> | grep template:`
  instead (this is the same trap that `20261224-hv02-arp-pin-removal` P9 hit with stopped
  templates).
- The workstation has **no `prox01` ssh alias**; `~/.ssh/config` defines `pve` →
  `10.60.60.20`, which is a *different* host. `prox01` is reached by
  `ssh root@10.60.60.10`, matching `inventories/production/lt-vilnius-01/hosts.yml`
  (`ansible_host: 10.60.60.10`). Using the `pve` alias would have driven the wrong machine.
- `pveversion` reports `proxmox-ve: 9.2.0` while `pve-manager: 9.2.2`; the tasking's
  "PVE 9.2.2" matches `pve-manager`. Not a discrepancy — recorded so it is not chased.

## 12. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | `virtualisation-owners` | assessed, nothing applied | 2027-01-02 |
| Approver | `platform-leads` | | |

---

### Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC7.2 (monitoring) | §5, §6, §7 — a detector that misfires on healthy state is a detection failure |
| SOC 2 CC8.1 (change) | §3, §7 — fix deliberately split into its own PR |
| ISO 27001 A.8.16 | §5, §6, §7 |
| GDPR Art. 5(1)(c) | §1 (roles, not persons); MAC/IP are infrastructure identifiers already tracked in `20261223` |
