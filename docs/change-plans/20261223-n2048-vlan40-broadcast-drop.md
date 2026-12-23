# Change plan: repair the N2048 VLAN 40/41 broadcast drop forcing static gateway ARP pins on hv02

> **Device-mutating change class.** This plan authorises reading and then
> correcting the **live** shared Dell N2048 access switch. It does **not**
> authorise removing the static ARP pins from any guest — that is a separate,
> follow-up change gated on §8 passing here.
>
> No secret value and no unverified identifier appears in this document. The
> N2048 `asset_id` and inventory hostname remain `TODO(network-owners)` and
> must be supplied by a human before the apply PR (AGENTS §1.5).

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261223-n2048-vlan40-broadcast-drop` |
| Title | Repair N2048 VLAN 40/41 broadcast-ARP drop between the hv02 guest trunk and the router trunk |
| Change class | switch |
| Environment | production/lt-vilnius-01 |
| Runbook | [`docs/runbooks/baseline-switch.md`](../runbooks/baseline-switch.md) (apply) · [`docs/runbooks/verify-site.md`](../runbooks/verify-site.md) (pre/post drift) |
| Role / playbook | [`ansible/roles/switch_baseline/`](../../ansible/roles/switch_baseline/) · [`ansible/playbooks/baseline-switch.yml`](../../ansible/playbooks/baseline-switch.yml) |
| ADR | `docs/adr/0004-shared-n2048-switch-ownership.md` (device ownership) · related `docs/adr/0012-rb5009-ownership.md` (router, exonerated — see §2) |
| PR | link (fill on open) |
| Filed | 2026-12-23 |
| Status | Draft |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/network-owners` |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/network-owners` |
| On-call during window | `@custos-arcae/network-owners` |
| Vendor support contact | Dell EMC (N2048, fw 6.7.1.24) — no case opened yet |

## 2. Objective

Broadcast ARP requests originating from Proxmox host `pve-prod-hv02`'s guest
trunk are not delivered to the site gateway in VLAN 40 and VLAN 41, while
known-unicast in both directions works. As a result **all fifteen guests on
that host carry a static (`nud permanent`) neighbour entry for their gateway**
in order to route at all. This plan identifies the defect on the N2048 and
repairs it so that dynamic ARP works, removing a fleet-wide, undocumented
dependency.

Investigation to date has **exonerated** every other suspect by measurement
(§6): the guest, the Linux bridge on hv02, the addressing, and the entire
MikroTik RB5009 configuration. The remaining path segment is the switch.

## 3. Scope

### 3.1 Target devices

| Asset ID | Hostname | Role in change | Notes |
| --- | --- | --- | --- |
| `TODO(network-owners): <real N2048 asset_id>` | Dell EMC N2048, fw 6.7.1.24, mgmt `10.10.10.2/24` | the device to be read and corrected | inventory hostname also `TODO(network-owners)` per ADR-0003 §1 |
| `JBJ1BW2` | `prox01` | observer only | not modified |
| `TODO(platform-leads)` | `pve-prod-hv02` | source of the test traffic | **not** modified by this plan |

Ports in scope, **identified by learned MAC, never by documentation** (see §5):

| Port | Attached device, proven by MAC | Function |
| --- | --- | --- |
| `Gi1/0/8` — **confirmed on the console 2026-12-24** by its own description `"TRUNK-PVE-PROD-HV02-GUESTS"` | `24:4b:fe:55:b1:c5` — Realtek `r8169`, live host name `nic1` | hv02 guest trunk, tagged VLAN 30/40/41 |
| `Gi1/0/48` — confirmed by description `"MikroTik-RB5009-TRUNK-ALL-VLANs"` | `d0:ea:11:4b:67:a0` — RB5009 `ether2` | router trunk, uplink, STP root |

### 3.2 Explicitly out of scope

- **Removing the static ARP pins from guests.** Follow-up plan, gated on §8.
- Any change to the RB5009. It was audited read-only and found correct:
  `arp=enabled` on `vlan40`/`vlan41`; `/interface bridge vlan` lists VID 40 and
  41 `CURRENT-TAGGED=ether2`; `ether2` port is `frame-types=admit-only-vlan-tagged`,
  `broadcast-flood=yes`, `unknown-unicast-flood=yes`; `/interface bridge filter`
  is **empty**. Its own ARP table shows `10.40.40.72 … status=reachable`.
- Any change to `Gi1/0/48` membership or the management VLAN path.
- hv02's bridge configuration — proven correct by capture.
- P0 credential rotation (`20261222-n2048-credential-rotation.md`) — a
  **prerequisite**, not part of this change.

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start / End | `TODO(network-owners)` — off-peak, booked |
| Expected duration | 45–60 min (30 min read/diagnose, 30 min correct + verify) |
| Service impact | degraded risk. A mis-applied trunk or storm-control setting can isolate **all** guest traffic on VLAN 30/40/41 for every tenant on hv02 simultaneously |
| Affected services | JoL, ViaVitae, JolArca and `ca` agent guests on `pve-prod-hv02`; no other host's data plane |
| Communication sent to | `@custos-arcae/platform-leads`, on-call |

## 5. Prerequisites (each is a stop condition)

- [ ] **P0 evidenced**: N2048 credential rotated and redaction complete
  (`20261222-n2048-credential-rotation.md` status Executed, evidence in the
  restricted store).
- [ ] **Console / serial path tested** independently of the management network.
  In-band CLI to `10.10.10.2` has been unreliable in this estate: two recent
  port changes (Gi1/0/8, Gi1/0/9) had to be applied over the **serial console**,
  and an in-band `show running-config` from the control node returned success
  with **empty output**. Plan for console.
- [ ] **Port identified by MAC learning or by the device's own interface
  description, not by the documentation.** The network source of truth recorded
  hv02's Intel `24:4b:fe:55:b1:c4` as `nic1` and its Realtek `24:4b:fe:55:b1:c5`
  as `nic0`; the live host is the **reverse** (`nic0` = Intel = `vmbr0`
  management, `nic1` = Realtek = `vmbr1` trunk). The 2026-12-24 console read
  resolves the ambiguity directly: `Gi1/0/8` is the port described
  `TRUNK-PVE-PROD-HV02-GUESTS`, so the guest trunk is `Gi1/0/8` and the
  MAC→port binding in the table was correct — only the `nicN` labels were wrong.
- [ ] **Saved running-config exported to restricted storage** and a
  **timer-guarded whole-config revert staged** — this platform has no reliable
  per-port rollback (recorded decision).
- [ ] Pre-change broadcast baseline captured (§6) so post-change comparison is
  like-for-like.
- [ ] Rollback owner reachable and aware of the window.
- [ ] Real `asset_id` and inventory hostname filled into §3.1;
  `host_vars/<inventory_hostname>.yml` named to equal the inventory hostname
  (ADR-0003 invariant).
- [ ] Change plan approved by all CODEOWNERS-required reviewers.

## 6. Pre-flight checks — host/router evidence 2026-12-23, switch console 2026-12-24

All reads were non-mutating except two transient neighbour-entry operations on
the disposable lab guest 316, each immediately reverted and re-verified.

| # | Check | Command (run from) | Result |
| --- | --- | --- | --- |
| 1 | Guest sends the request | `hv02`: `qm guest exec 316` + `tcpdump -ni tap316i0 -e arp` | 6 × `who-has 10.40.40.1 tell 10.40.40.72` broadcast ✅ |
| 2 | Bridge floods it out correctly tagged | `hv02`: `tcpdump -ni nic1 -e arp` | same 6 frames, **`vlan 40` tagged** ✅ |
| 3 | Reply returns | same capture | **none** 🔴 |
| 4 | Reverse direction works | `hv02`: `tcpdump -ni nic1 -e arp` | router `who-has 10.40.40.63` arrives tagged vlan40; guest replies ✅ |
| 5 | Guest↔guest ARP works | `qm guest exec 301 -- ip neigh show` | `10.40.40.72 … REACHABLE` (never leaves the host bridge) ✅ |
| 6 | Router resolves the guest | RB5009: `/ip arp print where address=10.40.40.72` | `DC … status=reachable` ✅ |
| 7 | Router ARP mode | RB5009: `/interface vlan print detail` | `arp=enabled` on vlan40 and vlan41 ✅ |
| 8 | Router VLAN gate | RB5009: `/interface bridge vlan print` | VID 40/41 `CURRENT-TAGGED=ether2` ✅ |
| 9 | Router port policy | RB5009: `/interface bridge port print detail` | `admit-only-vlan-tagged`, `broadcast-flood=yes` ✅ |
| 10 | Router L2 filter | RB5009: `/interface bridge filter print` | empty ✅ |
| 11 | Pin blast radius | `hv02`: per-guest `ip neigh show dev eth0` | **15/15 guests** (301-314, 316) carry `PERMANENT`; 301-314 use `gw-arp.service`, 316 uses `jol-gw-fix.service` 🔴 |
| 12 | Guest trunk VLAN membership (console) | `show running-config interface gigabitethernet 1/0/8` | `description "TRUNK-PVE-PROD-HV02-GUESTS"`, `switchport mode trunk`, **`switchport trunk allowed vlan 30,40-41`** — VLAN 40 **and** 41 are present. **No** `switchport general allowed vlan` line. **No** storm-control / `switchport block` line 🔴 |
| 13 | Router trunk VLAN membership (console) | `show running-config interface gigabitethernet 1/0/48` | `description "MikroTik-RB5009-TRUNK-ALL-VLANs"`, `switchport mode trunk`, **`switchport general allowed vlan add 10,20,30,40-41,50,60,70,85,90 tagged`**, `switchport trunk allowed vlan 10,20,30,40-41,50,60,70,85,90` |
| 14 | Per-VLAN port registration | `show vlan id 40` / `show vlan id 41` | **NOT YET OBTAINED** — the console session chained them with `;`, which this CLI rejects (`% Invalid input detected at '^' marker`). Re-run **one command per line**. This is the decisive read (see §7 step 3) |
| 15 | MAC-table lookup | `show mac-address-table \| include 24:11` | **NOT YET OBTAINED** — rejected as invalid input on this NOS revision. Use the router instead (row 16) |
| 16 | Router-side view of VLAN 40 port membership | RB5009: `/interface bridge host print where vid=40` | Four hv02 guest MACs (`BC:24:11:47:BE:8E`, `…6E:48:E6`, `…D3:88:45`, `…F3:CA:35`) are learned **dynamic on `ether2`** under VID 40; the router SVI MAC `D0:EA:11:4B:67:A0` is `DL` on `bridge1`. **Proves VLAN 40 frames from `Gi1/0/8` do reach the router** — so the trunk is not blind to this VLAN. Guest 316's MAC is absent, consistent with `ageing-time=5m` and no recent traffic rather than with a fault |

**Conclusion:** the loss is confined to the N2048 between the hv02 guest trunk
and `Gi1/0/48`, and it affects **broadcast** while passing **known-unicast**.

**Refuted by evidence 12-13:** the original leading candidate — VLAN 40/41
missing from the guest trunk's `allowed vlan` — is **false**. Both VLANs are
configured on `Gi1/0/8`. Storm-control / `switchport block` also appear absent
from the interface configuration.

**New surviving candidate:** the two trunks are configured **asymmetrically**.
`Gi1/0/48` carries a `switchport general allowed vlan add … tagged` registration
line; `Gi1/0/8` has **none**. Whether that 802.1Q general-membership difference
is what suppresses broadcast flooding from the guest trunk is **not established**
— `show vlan id 40` is the read that settles it, by listing which ports the
switch actually considers tagged members of VLAN 40.

**Narrowing from row 16:** unicast from the guest trunk reaches the router and is
learned on `ether2` under VID 40, so the defect is **specific to broadcast
delivery** from `Gi1/0/8` toward `Gi1/0/48`, not a general VLAN-40 outage on that
port. Any remaining candidate must explain a broadcast-only asymmetry.

## 7. Apply steps (gated; ordered)

| # | Step | Command | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Complete the console reads — **one command per line; this CLI rejects `;` chaining**, and `show mac-address-table` is not a valid verb on this revision | `show vlan id 40` · `show vlan id 41` · `show storm-control` · `show interfaces trunk` · `show running-config interface gigabitethernet 1/0/8` | console proven + revert staged | read-only |
| 1b | Cross-check the switch's own view of the guest MACs via the router (the CLI route failed) | RB5009: `/interface bridge host print where vid=40` | router reachable | read-only |
| 2 | Record the defect actually found (do not assume) | paste step-1 output to the restricted evidence store | §5 complete | read-only |
| 3 | **Conditional on step 1.** If `show vlan id 40` does **not** list `Gi1/0/8` as a tagged member despite `switchport trunk allowed vlan 30,40-41`, register the port in the VLAN the way the router trunk is registered: | `configure` → `interface gigabitethernet 1/0/8` → `switchport general allowed vlan add 30,40-41 tagged` → `end` → `copy running-config startup-config` | step 1 output reviewed by approver **before** the write; if `Gi1/0/8` **is** listed as tagged, **do not apply this** — the candidate is wrong and the plan must be re-derived | `no switchport general allowed vlan …`, or whole-config revert |
| 3b | If `Gi1/0/8` is already a tagged member, stop and re-diagnose | no command | — | n/a |
| 4 | Re-run the §6 broadcast test | capture on `nic1` while guest 316 is unpinned | §8 pass criteria | re-pin guest 316 |

No step in this plan writes to any guest, to the RB5009, or to `inventories/production/**`.

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Broadcast now answered | `hv02`: `tcpdump -ni nic1 -e arp` during an unpinned ping from 316 | a `Reply 10.40.40.1 is-at d0:ea:11:4b:67:a0` frame is observed inbound |
| Dynamic ARP resolves | guest 316: `ip neigh show dev eth0` after `ip neigh del` | entry returns as **`REACHABLE`, not `PERMANENT`** |
| Gateway reachable unpinned | guest 316: `ping -c 4 -W 2 -I eth0 10.40.40.1` with `jol-gw-fix` stopped | 0 % loss |
| VLAN 41 parity | same test from guest 312 toward `10.41.41.1` | 0 % loss, dynamic entry |
| Management path intact | pinned ping to `10.10.10.2`; console still reachable | replies |
| Uplink untouched | `show interfaces status` | `Gi1/0/48` trunk up |
| Drift | re-run `verify-site.yml` for the switch | `switch_baseline_drift` reflects only intended state |

Evidence → restricted store (ADR-0010), **not** committed to Git.

## 9. Stop conditions

- Console path not proven, or whole-config revert not staged → do not write.
- The corrective statement cannot be expressed as a single, named change → stop;
  the defect is not yet understood.
- Management path lost mid-apply → trigger the staged revert immediately.
- Any credential value appears in a log, diff or console capture → abort,
  rotate, open an incident.
- §8 fails after the correction → revert, re-derive, reschedule. Do **not**
  leave the switch half-modified.
- Window overrun > 50 % → abort and revert.

## 10. Recovery

### 10.1 Rollback path

Restore the saved running-config via the pre-staged **timer-guarded
whole-config revert** (no per-port rollback exists on this platform). Re-check
`show vlan` and interface state after restore. Guest pins are untouched by this
plan, so no guest action is required to roll back.

### 10.2 Worst case

Loss of the guest trunk isolates every hv02 guest across VLAN 30/40/41 for all
four tenants at once; loss of `Gi1/0/48` would isolate the router from the
whole site. Mitigation: `Gi1/0/48` is not modified, and at least one other
trunk plus the serial console remain available.

- Decision point: console restore fails inside the window → escalate to
  `@custos-arcae/platform-leads`.
- Time budget: 60 min.
- Escalation: physical visit; vendor case if the platform rejects the restore.

### 10.3 Evidence store

| Artefact | Location | Access |
| --- | --- | --- |
| Pre-change running-config export | restricted store | network-owners |
| §6 capture set (tap + nic1, router reads) | restricted store | network-owners, security-reviewers |
| Post-change capture | restricted store | network-owners |
| Apply run log / console transcript | restricted store | security-reviewers |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | `@custos-arcae/network-owners` |
| Decision deadline | end of maintenance window |
| After deadline | forward repair (re-derive model, re-apply); do not leave broadcast flooding partially enabled |

## 12. Post-execution

- [ ] §8 evidence attached to the restricted store.
- [ ] Plan status → Executed; CHANGELOG bullet added.
- [ ] **Follow-up plan opened**: remove `gw-arp.service` from guests 301-314 and
  `jol-gw-fix.service` from guest 316, and delete `/usr/local/sbin/jol-gw-fix.sh`
  plus the baked copy from template 9004. This is a separate change class
  (proxmox-ve) and must not ride in this PR.
- [ ] **Follow-up**: determine who created `gw-arp.service` on the production
  trios — it appears in no netplan, cloud-init or repository artefact, which is
  itself a shadow-config finding worth its own record.
- [ ] **Follow-up**: correct `dell-n2048-port-table.md` — hv02 `nic0`/`nic1`
  labels inverted (corrected by MAC in `jol-infrastructure` PR #293); trunk row
  recorded as `30,40` but the device reads **`30,40-41`** (confirmed on the
  console 2026-12-24, so the doc fix is now fact, not inference); the port table
  also omits the `switchport general allowed vlan` distinction that
  `Gi1/0/48` carries; `Last verified` stale.
- [ ] Note for capacity planning: the router documents `vlan41` as
  `;;; JolArca-AI-hv02`, which no repository records.

## 13. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | `@custos-arcae/network-owners` | | |
| Approver | `@custos-arcae/security-reviewers` | | |
| Approver | `@custos-arcae/platform-leads` | | |

---

### Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.1 / CC8.1 | §5 (P0 + console + staged revert), §7, §13 |
| SOC 2 CC7.2 (monitoring) | §6, §8, §9, §12 |
| ISO 27001 A.8.22 (network segregation) | §3.1, §6, §8 |
| ISO 27001 A.8.32 / A.5.24 | §7, §9, §10 |
| ISO 27001 A.8.16 (monitoring activities) | §8, §12 |
| GDPR Art. 5(1)(c) / Art. 32 | §1 (roles, not persons), §10.3 (restricted store), no personal data |
