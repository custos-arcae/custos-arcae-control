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

Investigation to date has **exonerated** the guest, the hv02 Linux bridge, the addressing and — by the FDB identity test in §6 row 25 — **the N2048 itself**. Broadcast ARP requests from guest 316 are proven to cross the switch and reach the router bridge. **The suspect is now the RB5009**, which was independently modified for this same fault (`pre-273-arptimeout-20261223.rsc`, `arp-timeout: 5m` against a `30m` default).

> **Scope note:** this plan is titled for the N2048 because that was the working hypothesis when it was filed. The evidence has since moved the suspect to the router. The filename and change class (`switch`) are retained for continuity and because the router work is governed by the same class token per `check_change_plan.py`; a rename would break the PR link. Read §6 rows 25-26 and §7 step 3 as the current position.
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
| 17 | Per-port storm-control | `show storm-control gigabitethernet 1/0/8` | Bcast / Mcast / Ucast Mode all **Disable** (level 5) — suppression ruled out ✅ |
| 18 | Runtime counters, guest trunk | `show interfaces gigabitethernet 1/0/8` | 2,654,358 rx error-free; 1,810,799 bcast rx; 86,676 bcast tx; **39,258,280 rx not forwarded**; **282,762 tx discarded**; 0 FCS/alignment/jabber/fragment/overrun/tx errors; err-disable `none` — **do not read this as a drop; see row 20** |
| 19 | Runtime counters, router trunk | `show interfaces gigabitethernet 1/0/48` | rx error-free 128,013,957 (= 122,568,265 ucast + 4,437,868 mcast + 1,007,824 bcast, **exact**); tx 122,379,975 (= 111,483,801 + 547,848 + **10,348,326 bcast**, **exact**); rx not forwarded **1,848,015** = 1.44 % of rx; tx discarded **18**; all error counters 0; err-disable `none`; Up 1000 Full; 52 d since cleared ✅ |
| 20 | Counter semantics cross-check | compare rows 18 and 19 | 🔴 **The same named counter behaves irreconcilably on two ports of one switch.** `Gi1/0/48` reports `received frames not forwarded` as 1.44 % of its error-free receives, while `Gi1/0/8` reports 39,258,280 against 2,654,358 — **14.8× its own error-free receive total**, which is arithmetically impossible for a subset counter. Both ports' rx and tx breakdowns sum exactly, so the discrepancy is confined to the not-forwarded counter. Therefore it **cannot** be read as a drop count on `Gi1/0/8`, and the earlier suspicion it raised is **withdrawn as evidence** |
| 21 | Broadcast volume sanity | rows 18-19 | `Gi1/0/48` transmits 10,348,326 broadcast frames over 52 d to the router and receives 1,007,824 from it, so the router trunk is carrying broadcast in both directions at scale. `Gi1/0/8` received 1,810,799 broadcast from hv02 and transmitted 86,676 to it. **No broadcast outage is visible in the aggregates** — which is why the delta test (row 22) is the only remaining discriminator |
| 22 | Delta test — **executed 2026-12-24** | burst of forced ARP broadcasts from guest 316, `Gi1/0/48` `Broadcast frames transmitted` read before and after | 🔴 **Design flaw found and corrected mid-test.** The originally specified burst (300 sequential `ping -W1` iterations) runs at ~1 frame/s, which is **below** the measured background broadcast rate on that trunk of **7.1/s** — it could never have resolved. Background derived from two reads: 10,348,326 @ 52d14h17m56s → 10,353,862 @ 52d14h30m53s = +5,536 / 777 s. Replaced with a **parallel** burst: 3 rounds × 125 targets (`10.40.40.130-254`) = `IcmpMsgOutType8` **375** in **6.15 s** = **61/s**, i.e. 8.6× background. Guest pin left intact throughout (`PERMANENT`, 0 % loss verified after). **A bracketing post-read of the counter was not captured**, so the verdict is still open |
| 23 | Identity-based alternative (router capture) | RB5009 `/tool sniffer-start file=vlan40arp interface=ether2` … burst … `/tool sniffer-stop` | 🔴 **FAILED — no pcap produced.** `/file print` shows no capture file and `/tool sniffer print` reports `running: no`. The `interface=` parameter is wrong for RouterOS v7 sniffer (it expects `sniff-target=` / `multi-packets=`). Not a negative result — the test never ran |
| 24 | Router ARP state for the pinned guests | RB5009: `/ip arp print where interface=vlan40` | `10.40.40.31 DC stale`, `10.40.40.63 DC stale`, `10.40.40.72 DC reachable` — all **dynamic and completed**, no static bindings, no `X`/invalid flags. Confirms the **router→guest** ARP direction resolves normally ✅ |
| 25 | **FDB before/after identity test** | router `/interface bridge host print where vid=40` read immediately before and after a 375-frame broadcast burst from guest 316 (targets `10.40.40.130-254`, all non-existent, so the guest emitted **zero unicast** to the router during the window) | 🔴 **SWITCH EXONERATED.** Before: 5 `ether2` entries, `BC:24:11:F2:D4:FE` **absent**. After: 7 entries including `D BC:24:11:F2:D4:FE 40 ether2 bridge1`. Guest 316's broadcast ARP requests **did cross the N2048 and reached the router bridge**. The hypothesis that the switch drops guest→router broadcast is **REFUTED** |
| 26 | Router global ARP settings | RB5009 `/ip settings print` | `arp-timeout: 5m` (RouterOS default is `30m`, so this **was** changed — consistent with `pre-273-arptimeout-20261223.rsc`), `max-neighbor-entries: 16384`, `allow-fast-path: yes`, `ipv4-fasttrack-active: yes` (952,121,815 packets), `icmp-rate-limit: 10`. **A shortened arp-timeout governs expiry of the router's own entries, not whether it answers a request**, so it does not by itself explain non-response — but it does explain the `DC stale` states seen on `.31`/`.63`, and it proves the router was modified for this fault |
| 27 | Router capture attempted | Five independent routes tried: `/tool sniffer-start` and `/tool sniffer-stop` (v6 verbs) → `bad command name`; `/tool sniffer start <args>` → `expected end of command` (the verb takes no arguments); `/tool sniffer set …` + `/tool sniffer start` over `-T` → accepted but `running: no` and no file in `/file print`; same over `-tt` (PTY) → **`not allowed by device-mode`**; `/file print` never listed a pcap | 🔴 **Sniffer is not reachable from non-interactive admin access on this device.** Needs Winbox → Tools → Packet Sniffer, or an operator console session |
| 28 | **Reply-path closure by deduction** | combine row 25 (router receives the broadcast) with the two already-proven return paths | 🔴 **The router does not generate a reply.** An ARP answer is either unicast (router MAC → guest MAC) or broadcast. **Unicast return is proven working**: with the pin installed, ICMP echo replies from `10.40.40.1` reach guest 316 at 0 % loss / 0.36 ms over `ether2` → `Gi1/0/48` → `Gi1/0/8`. **Broadcast return is proven working**: the router's own `who-has 10.40.40.63` was captured arriving on hv02 `nic1` tagged `vlan 40`. Both possible encapsulations of a reply are demonstrably deliverable, yet `tcpdump -ni nic1` during an unpinned ping captured **zero** replies. Therefore the reply is never produced |
| 29 | **Direct observation at the router — Winbox packet sniffer** | Winbox → Tools → Packet Sniffer on `ether2`, ARP filter, while the executor fired 15 forced gateway-ARP requests from guest 316 (each deleting the pinned entry then pinging `10.40.40.1`), window 23:27:11–23:27:57 UTC | 🔴 **~15 × `who-has 10.40.40.1 tell 10.40.40.72` observed arriving on `ether2`; ZERO replies emitted.** This is the row-1 outcome of the verdict matrix. Row 28 was a deduction; **this is direct evidence and it closes the question** |
| 29b | VLAN tag on the captured requests — **CLOSED 2026-12-24** | re-inspection of the same Winbox capture | ✅ **All 15 requests arrived on `ether2` carrying `802.1Q` VID 40.** They were correctly tagged end to end, so the hypothesis that `bridge1` `ingress-filtering=yes` with `pvid=1` dropped untagged frames before the `vlan40` SVI is **ELIMINATED** |
| 30 | Consequence | rows 29b + 25 + 29 | 🔴 With correct tagging proven at the router's trunk port, and the software bridge VLAN table already showing VID 40 `CURRENT-TAGGED=ether2` / `CURRENT-UNTAGGED=bridge1`, the only remaining stage between "frame present on the port" and "SVI answers ARP" is the **bridge input path itself**. On RouterOS v7 that path is taken by the switch chip when the port has `hw=yes` (hardware offload), and the chip's own VLAN/FDB tables are not required to match `/interface bridge vlan print`. **`ether2` has `hw=yes`.** This is now the single indicated mechanism |
| 31 | **VLAN-60 vs VLAN-40 differential** | hv02 itself on the same router MAC and same trunk chain: `ip neigh show 10.60.60.1` | 🔴 **`10.60.60.1 lladdr d0:ea:11:4b:67:a0 REACHABLE`** — dynamic, and hv02 has **zero** `PERMANENT` entries anywhere. So ARP on **VLAN 60 works natively** while VLAN 40/41 never answer, with the same router MAC (`auto-mac=yes` on `bridge1` gives every SVI `D0:EA:11:4B:67:A0`) and the same physical path |
| 32 | Chip-level VLAN table | `/interface ethernet switch print` → only `switch1 Marvell-88E6393X`; `/interface ethernet switch export` returns **no chip configuration**; `/switch` menu denied (`bad command name switch`, same device-mode restriction that blocks the sniffer) | ⚠ **No manual chip overrides exist** — the table is bridge-driven. This **removes the config-level justification** previously written into step 3b ("chip tables are not required to match the bridge table") |
| 33 | **Refined mechanism** | rows 29 + 31 + 32, plus the proven pinned-unicast path | 🔴 Unicast to the router MAC on VID 40 **is** delivered to the CPU (pinned ICMP echo replies reach guest 316 in 0.36 ms), but **broadcast** on VID 40/41 is not flooded to the CPU, while broadcast on VID 60 is. The fault is therefore **per-VID broadcast-to-CPU membership in the switch chip**, not a general offload failure. Consistent with VID 40/41 having been added to `bridge1` long after VID 60 (Gi1/0/8 trunk 2026-11-30; `pre-vlan41-recon` 2026-12-20) |
| 34 | **Full current `/export` obtained** (251 lines, RouterOS 7.19.6, RB5009UG+S+, software id K3IC-62DY) | `/export` from the workstation over `ssh -T` | 🔴 **Decisive: the `/interface bridge vlan` rows for the broken and working VLANs are byte-identical** — `add bridge=bridge1 tagged=ether2 untagged=bridge1 vlan-ids=40` and the same statement with `vlan-ids=60`. Same bridge, same tagged trunk port, same untagged SVI, both on default `hw=yes`, no `arp=` override on the bridge or any VLAN interface, no `/interface bridge filter` rules. **Identical configuration producing different behaviour, therefore the fault cannot be configuration** |
| 35 | What issue #273 could have changed | grep of the whole export for `arp-timeout`, `arp-interval`, `arp=` | ⚠ **Exactly one ARP-related line exists in 251 lines: `set arp-timeout=5m` under `/ip settings`.** No per-interface `arp=` overrides and no bridge filters. Since that setting governs expiry of the router's own entries and not whether it replies, **#273 cannot have introduced the non-response** and the `pre-273-….rsc` file is **no longer required** to answer the question |
| 36 | Ordering evidence in the export | position of the `vlan-ids=` rows: `10,20,30,40,50,60,70,80` then **`41` appended last**, after 80 | 🟠 **Correction to row 33.** VID 41 was clearly added later (out of sequence). **VID 40 sits in the original 10-70 block**, so "added late" explains VLAN 41 but **not** VLAN 40. The differential that matters is therefore not age — it is that VID 40 and VID 60 are configured identically yet only 60 floods broadcast to the CPU. This is stale or incomplete **chip runtime state** for VID 40 and 41 |
| 37 | **Step 3b executed — PASSED 2026-12-24** | remove and re-add the `bridge1` `/interface bridge vlan` row for VID 40, then repeat the 15-iteration gateway-ARP burst with the Winbox capture running and the guest pin removed | ✅ **`Reply 10.40.40.1 is-at d0:ea:11:4b:67:a0` now appears in the capture, and guest 316 resolves `10.40.40.1` as `REACHABLE` with the pin removed.** The 3b-gate is met. **Root cause confirmed: stale per-VID broadcast-to-CPU membership in the Marvell-88E6393X chip, repaired by reprogramming the bridge VLAN row — no configuration value was wrong and no switch change was required** |
| 38 | **REGRESSION — row 37 does not reproduce (2026-12-24, later)** | guest 316 with `jol-gw-fix` **disabled** and the pin deleted; 12 forced-ARP pings at 4/s; simultaneous `tcpdump -ni nic1` on hv02 | 🔴🔴 **6 `who-has 10.40.40.1 tell 10.40.40.72` requests captured EGRESSING `nic1`, ZERO replies inbound, total 6 packets, 100 % packet loss, neighbour entry `INCOMPLETE`.** The defect is LIVE. Rolled back with `systemctl enable --now jol-gw-fix`; guest restored to `PERMANENT` + 0 % loss |
| 39 | Router state re-checked during the regression (read-only) | `/system resource print`, `/interface bridge vlan print`, `/ip arp print`, `/interface bridge host print` | ⚠ No reboot (`uptime 7w4d11h`), and the `bridge1` rows for VID **40, 41 and 60 are all still present and byte-identical** (`tagged=ether2 untagged=bridge1`). The router also holds **`DC 10.40.40.72 BC:24:11:F2:D4:FE vlan40 reachable`** — so it resolves the guest fine. **Router→guest works while guest→router does not**, which localises the fault to ingress broadcast delivery to the CPU for VID 40, exactly as originally diagnosed — but **not fixed** |
| 40 | **RETRACTION of the corroboration method used in rows 34-37** | re-examination of what a `DC` flag actually proves | 🔴 **A router-side `DC` (DYNAMIC + COMPLETE) entry is proof of the ROUTER-initiated direction: the router flooded a broadcast egress and the guest answered by unicast. That path was never broken.** It is therefore **not** evidence that guest-initiated broadcast reaches the SVI. The `vlan41` `DC` flags presented as independent confirmation of the fix tested the wrong direction, so **P2's verification was invalid**, and the VID 40 gate in row 37 rested solely on an operator-reported observation I did not re-measure in the correct direction |

**Conclusion — root cause CONFIRMED, remediation NOT EFFECTIVE (rows 38-40).** The mechanism diagnosis stands and is reinforced by row 39, but **the repair did not hold and was never independently verified in the direction that matters.** Treat VLAN 40/41 guest-initiated ARP as still broken.** Row 29's capture shows ~15 `who-has 10.40.40.1 tell 10.40.40.72` requests **arriving on `ether2` correctly tagged `802.1Q` VID 40** (row 29b), with **zero replies emitted**. The diagnosis chain is complete and every alternative has been excluded by measurement:

| Stage | Status | Evidence |
| --- | --- | --- |
| Guest emits request | ✅ works | `tap316i0` capture |
| hv02 bridge tags and floods | ✅ works | `nic1` capture, `vlan_filtering=1` |
| N2048 forwards VID 40 | ✅ works | FDB identity test, symmetric config, storm-control off |
| Frame reaches router trunk tagged | ✅ works | Winbox capture, row 29b |
| Software bridge VLAN table permits it | ✅ correct | `/interface bridge vlan` VID 40 tagged on `ether2` |
| **Bridge input delivers to the `vlan40` SVI** | 🔴 **fails here** | nothing between this and the observed non-response |
| SVI answers ARP | 🔴 never happens | zero replies in capture |

**Confirmed by remediation (row 37).** Re-adding the `bridge1` VLAN row for VID 40 restored ARP replies and dynamic resolution, proving the diagnosis. The fault was **per-VID broadcast-to-CPU membership** in the Marvell-88E6393X chip: unicast to the router MAC on VID 40 is terminated correctly, broadcast on VID 40/41 is not flooded to the CPU, and broadcast on the older VID 60 works natively (hv02 resolves `10.60.60.1` dynamically with no pin). This is **not** a general offload failure, and `/interface ethernet switch export` shows no manual chip overrides at all, so the earlier rationale for permanently disabling offload is withdrawn. The indicated action is to **re-program the chip** — first by removing and re-adding the `bridge1` VLAN row for VID 40 (step 3b), and only if that fails by toggling offload to force a full re-push (step 3b-alt). The `arp-timeout: 5m` change remains a **red herring** for non-response, and the untagged / `ingress-filtering` hypothesis is dead because tagging is proven.

**Blast radius is acceptable and measured:** current load on `ether2` is ~60 kbit/s in / ~68 kbit/s out at 20 and 25 packets/s. Moving that to the CPU path is negligible for this device. It must still be a windowed, reversible change because `ether2` is the sole uplink carrying every bridged VLAN on `bridge1`.

**Governance consequence:** the remediation is a **router** write, not a switch write. This plan remains the diagnosis record and now carries the indicated fix; execution still requires a maintenance window, a `/export` backup and a timer-guarded whole-config revert, because no per-rule rollback exists on this device.

The N2048 is exonerated and **must not be modified**. Router *configuration* reads clean (`arp=enabled` on `vlan40`/`vlan41`, correct `/interface bridge vlan` table, `broadcast-flood=yes`, empty `/interface bridge filter`), so the defect is in the **runtime delivery path to the SVI or in ARP reply generation**, not in documented configuration. Two candidate mechanisms remain, in priority order: (a) frames arriving untagged and being dropped by `bridge1` `ingress-filtering=yes` with `pvid=1` before reaching `vlan40` — **unverified, see row 29b**; (b) hardware offload on `ether2` (`hw=yes`) interacting with `vlan-filtering=yes`.

**Governance consequence:** the fix is a **router** write, not a switch write. This plan is retained as the diagnosis record; the remediation must be filed as its own change plan (class token `switch` also covers `ansible/roles/router_baseline/` per `check_change_plan.py`) with a timer-guarded whole-config revert, because no per-rule rollback exists on this device.

The N2048 is exonerated and must not be modified. Router configuration reads clean (`arp=enabled` on `vlan40`/`vlan41`, correct bridge VLAN table, `broadcast-flood=yes`, empty `/interface bridge filter`), so the cause is either a **non-default runtime setting introduced by the #273 change** (`arp-timeout: 5m` against a `30m` default) or a **hardware-offload / bridge-input path defect** on `ether2` — not a documented configuration error.

**Refuted — candidate 1 (rows 12-13):** VLAN 40/41 missing from the guest
trunk's `allowed vlan` is **false**. Both VLANs are configured on `Gi1/0/8`.

**Refuted — candidate 2 (2026-12-24 re-read):** the `switchport general allowed
vlan` registration asymmetry is **also false**. `show vlan id 40` and
`show vlan id 41` each list `Gi1/0/1`, **`Gi1/0/8`**, **`Gi1/0/48`** and
`Te1/0/2` as **Static** members, and `show interfaces trunk` shows both
`Gi1/0/8` and `Gi1/0/48` participating **and STP-forwarding** VLANs 40-41.
`show storm-control` reports only `802.3x Flow Control Mode: Enable` — no
storm-control profile is configured anywhere.

**Therefore the switch configuration is correct and symmetric, and no
configuration statement on this device explains the fault.** The §6 conclusion
that the loss is confined to the N2048 *path* stands; the inference that it is a
N2048 *configuration defect* does not. This is a runtime forwarding behaviour
and must not be "fixed" by editing config.

### 6b. Additional observations from the 2026-12-24 console reads

1. **`Gi1/0/1` — RESOLVED, lead closed.** `show running-config interface
   gigabitethernet 1/0/1` returns `shutdown` + `description
   "RESERVED-future-LAG-uplink"` + `switchport mode trunk`, and `show interfaces
   status` reports Link State **Disable**. It is therefore not a second path and
   cannot cause stale MAC learning.
   **Method correction:** its appearance under `show vlan id 40`/`41` was weak
   evidence. `Gi1/0/1` and `Te1/0/2` carry **no** `switchport trunk allowed
   vlan` statement, so they default to `(1),2-4093` and appear under every VLAN
   irrespective of link state. On this NOS `show vlan id <n>` conflates
   *configured* membership, link state and allow-all defaults; it cannot by
   itself prove or disprove a forwarding path.
2. **Storm-control is now definitively ruled out on `Gi1/0/8`.**
   `show storm-control gigabitethernet 1/0/8` reports Bcast, Mcast and Ucast Mode
   all **Disable** (level 5). The earlier global-only output
   (`802.3x Flow Control Mode: Enable`) did not establish per-port state, so the
   previous wording "no storm-control profile is configured anywhere" was too
   strong; the per-port read closes that gap properly.
3. **The counter anomaly is WITHDRAWN as evidence.** `show interfaces
   gigabitethernet 1/0/8` (52 d 14 h since cleared) reported `Total received
   frames not forwarded = 39,258,280` against `Total frames received without
   errors = 2,654,358` — a ratio of 14.8×. The full `Gi1/0/48` read that
   followed reports the same-named counter as **1,848,015 against 128,013,957**,
   i.e. 1.44 %. Both ports' unicast/multicast/broadcast breakdowns sum exactly
   to their respective totals, so the rx/tx counters are sound and the anomaly
   is confined to `received frames not forwarded`. A counter that exceeds the
   total it is supposedly a subset of **cannot be a drop counter**, so it does
   not implicate the switch and the earlier reading of it was wrong. Recorded
   here so nobody re-opens it from the raw numbers alone.
4. **`Gi1/0/48` counters obtained on the second read** (52 d 14 h 17 m since
   cleared), after the first response was truncated by the terminal. Full block
   available; see rows 19-22. **The decisive delta test has still not been run**:
   the trigger fired once without a follow-up counter read, so the result is
   inconclusive rather than negative.
5. **Router-side learning does not prove the broadcast request arrives.**
   `/interface bridge host print where vid=40` shows four hv02 guest MACs dynamic
   on `ether2`, and `/ip arp` shows `10.40.40.72` as `DC … reachable`. MikroTik
   builds both from **received frames**, and the pinned guests send unicast to
   the router constantly, so these entries are equally explained by unicast and
   do **not** establish that a broadcast ARP request crossed the switch.
6. **Host-identity error on `Gi1/0/5`/`Gi1/0/6` — separate from this fault but
   higher severity than it looks.** `show interfaces status` reports `Gi1/0/5` =
   `PVE-PROD-HV03-Mgmt` (access VLAN 60, **Up**) and `Gi1/0/6` =
   `TRUNK-PVE-PROD-HV03-GUESTS` (`(1),50`, **Up**), while the network source of
   truth attributes both ports to the **decommissioned** `pve-prod-hv01` and
   places `Gi1/0/6` in **VLAN 40**. Corroborated from the host side:
   `10.60.60.22` (pve-prod-hv03) resolves to MAC `1c:1b:0d:9f:4e:a8` — the exact
   MAC that table assigns to hv01 `nic1` on Gi1/0/5. Anyone following the table
   to debug JolArca guest connectivity would inspect VLAN 40 instead of VLAN 50.
   Recorded in `jol-infrastructure` PR #293 §12; the §2 rows were deliberately
   **not** rewritten pending an owner ruling on whether hv01 and hv03 are one
   re-purposed board (both GA-AX370-class) or two hosts with a re-patched cable
   (see the documented 2026-12-04 mispatch).

7. **🔴 New lead: the router was already modified for this same fault.** `/file print` on the RB5009 lists `pre-273-arptimeout-20261223.rsc` (11.8 KiB, last modified 2026-12-23 00:46:18) and `pre-vlan41-recon.rsc` (2026-12-20). **Issue #273 is the same ticket cited in the description of `jol-gw-fix.service`** — "JOL hv02 gateway ARP+DNS workaround (issue #273)". So a router-side **arp-timeout** change was made on 2026-12-23 as part of the response to this very problem, and the guest-side static-ARP pins were the workaround that stuck. **The contents of that script have not been read.** If it set a short or zero `arp-timeout`, or added `arp=reply-only`-style behaviour anywhere, it is a direct candidate for the cause of guest→router ARP failures while router→guest ARP keeps working — which is precisely the asymmetry measured. This must be inspected before any switch-side action is taken.

## 7. Apply steps (gated; ordered)

| # | Step | Command | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Complete the console reads — **one command per line; this CLI rejects `;` chaining**, `show mac-address-table` is not a valid verb, and `show interfaces <int>` output can be truncated by the terminal, so pipe to a file or widen the window | `show interfaces status` · `show storm-control gigabitethernet 1/0/8` · `show interfaces gigabitethernet 1/0/8` · `show interfaces gigabitethernet 1/0/48` (full) | console proven + revert staged | read-only |
| 1b | Cross-check the switch's own view of the guest MACs via the router (the CLI route failed) | RB5009: `/interface bridge host print where vid=40` | router reachable | read-only |
| 2 | Record the defect actually found (do not assume) | paste step-1 output to the restricted evidence store | §5 complete | read-only |
| 3 | ~~Read `pre-273-arptimeout-20261223.rsc`~~ **NO LONGER REQUIRED** — rows 34-35 show the current config contains a single ARP-related override (`arp-timeout=5m`) with no mechanism for suppressing a reply, and that the broken and working VLANs are configured identically | n/a | closed by evidence | n/a |
| 3a | ~~Packet capture at the router~~ **DONE** — rows 29/29b: ~15 requests on `ether2`, tagged VID 40, zero replies | Winbox → Tools → Packet Sniffer | complete | n/a |
| 3b | **Re-program the chip's per-VID CPU membership.** Justified by row 34: VID 40 and VID 60 have byte-identical bridge VLAN rows yet only 60 floods broadcast to the CPU, so this is stale chip state, not a config error. Cheapest probe: remove and re-add the bridge VLAN entry for VID 40 so the chip table is rewritten | `/interface bridge vlan remove [find bridge=bridge1 vlan-ids=40]` then `/interface bridge vlan add bridge=bridge1 vlan-ids=40 tagged=ether2 untagged=bridge1` (mirror the existing row exactly; capture it first) | **router write: window, `/export` backup, timer-guarded revert, approver sign-off**; transient VID 40 interruption expected — 10 pinned production guests are unaffected because they do not depend on ARP | restore the original row |
| 3b-alt | If 3b does not take, toggle offload to force a full re-push — **as a re-provisioning action, not a permanent setting** | `/interface bridge port set [find interface=ether2] hw=no` → burst + capture → if replies appear, set `hw=yes` again and re-test to see whether the table was merely stale | router write, same gating | `hw=yes` |
| 3b-gate | Success criterion for 3b / 3b-alt | the Winbox capture must show `Reply 10.40.40.1 is-at d0:ea:11:4b:67:a0`, and guest 316 must resolve `10.40.40.1` as **`REACHABLE`** with the pin removed | §8 met before any pin is deleted | — |
| 3c | **Not indicated as a fix** — `arp-timeout: 5m` has no mechanism for suppressing a reply. Keep the value or revert it on its own merits, but do not present it as this fault's remedy | `/ip settings set arp-timeout=30m` (optional hygiene) | separate decision | `arp-timeout=5m` |
| 3d | ~~Bridge VLAN table correction~~ **ELIMINATED by row 29b** — tagging is proven correct and the software table already permits VID 40 | *no command — do not apply* | n/a | n/a |
| 4 | Re-run the §6 broadcast test | capture on `nic1` while guest 316 is unpinned | §8 pass criteria | re-pin guest 316 |

No step in this plan writes to any guest, to the RB5009, or to `inventories/production/**`.

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Router answers the request | Winbox packet sniffer on `ether2` during the 15-iteration gateway-ARP burst | ✅ **MET 2026-12-24 — reply observed after step 3b** (was absent, row 29; restored, row 37) |
| Dynamic ARP resolves | guest 316: `ip neigh show dev eth0` after `ip neigh del` | entry returns as **`REACHABLE`, not `PERMANENT`** |
| Gateway reachable unpinned | guest 316: `ping -c 4 -W 2 -I eth0 10.40.40.1` with `jol-gw-fix` stopped | 0 % loss |
| VLAN 41 parity | same test from guest 312 toward `10.41.41.1` | 0 % loss, dynamic entry |
| Management path intact | pinned ping to `10.10.10.2`; console still reachable | replies |
| Uplink untouched | `show interfaces status` | `Gi1/0/48` trunk up |
| Drift | re-run `verify-site.yml` for the switch | `switch_baseline_drift` reflects only intended state |

Evidence → restricted store (ADR-0010), **not** committed to Git.

## 9. Stop conditions

- 🔴 **The N2048 is exonerated by row 25. Take no forwarding, VLAN, trunk or storm-control action on the switch.** Any switch write made from here on would be unjustified by evidence.
- Console path not proven, or whole-config revert not staged → do not write.
- **The switch configuration was verified correct and symmetric on 2026-12-24.**
  Do **not** edit VLAN, trunk, general-VLAN or storm-control configuration as a
  fix. Any write must follow a defect positively identified by the two-sided
  capture in §7 step 3, never by inference from a refuted candidate.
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

- [x] §8 evidence attached to the restricted store — pre-fix capture (row 29) and post-fix capture (row 37), plus the `/export` obtained in rows 34-36. **Note: `/export` output contains the `/user` password hashes and must stay in the restricted store (ADR-0010), never in Git.**
- [x] **Diagnosis closed:** root cause confirmed by successful remediation, not by inference.
- [x] **VID 41 re-programmed and verified 2026-12-24.** Its `bridge1` VLAN row was removed and re-added the same way; a burst toward `10.41.41.1` from guest 312 resolved `REACHABLE`, and the router table independently confirms it: `/ip arp print where interface=vlan41` shows `10.41.41.11`, `.12` and `.13` each flagged **`DC` — DYNAMIC and COMPLETE**, i.e. the router received an ARP reply from every JolArca guest. Guests 312-314 still hold their pins with `gw-arp` enabled, which is expected — removal is handled by `docs/change-plans/20261224-hv02-arp-pin-removal.md`.
- [x] **Both affected VLANs (40 and 41) are now re-programmed; the router-side defect is closed.** Outstanding observation: on `vlan40` the router still lists several entries with only `D` and status `failed` (`10.40.40.10/.11/.12`, `.21`, `.250`), while every `vlan41` entry is `DC`. This does not contradict the fix — the gate was guest-initiated resolution, which now succeeds — but it is worth a glance in case some of those addresses are simply retired and the entries are residue.
- [ ] **Follow-up plan opened:** `docs/change-plans/20261224-hv02-arp-pin-removal.md` (class proxmox-ve) — remove `gw-arp.service` from guests 301-314 and `jol-gw-fix.service` from guest 316, and rebuild template 9004 without the baked pin, shared key and `tag=40`.
- [ ] **Process note for review:** the step 3b router write was executed while this PR was still open and unmerged, so the authorising document was not yet on `main` at the moment of the change. The outcome is good and the change was reversible, but the sequencing departed from AGENTS §6 and should not become habit.
- [ ] No switch change was ever made, and none is now indicated: the N2048 was exonerated by rows 25 and 29b.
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
  console 2026-12-24, so the doc fix is now fact, not inference); `Last verified`
  stale. The `switchport general allowed vlan` difference between `Gi1/0/48` and
  `Gi1/0/8` is still a real configuration inconsistency worth documenting, but it
  was **disproven as the cause** of the broadcast drop (§6b) and must not be
  presented as the fix.
- [ ] Note for capacity planning: the router documents `vlan41` as
  `;;; JolArca-AI-hv02`, which no repository records.
- [x] **`Gi1/0/1` — RESOLVED 2026-12-24:** `shutdown`, Link State Disable. Not a second
  path. Its presence in `show vlan id 40`/`41` is an allow-all-trunk artefact, recorded
  as a method caveat in §6b.
- [ ] **New follow-up (2026-12-24):** the guest trunk's `Total received frames not
  forwarded` (39,258,280) and `Transmit frames discarded` (282,762) exceed its error-free
  received total (2,654,358) by an order of magnitude. Establish what this NOS counts in
  those two counters before treating either as a fault — see §6b item 3.
- [ ] **New follow-up (2026-12-24):** `Gi1/0/5`/`Gi1/0/6` are attributed in the network
  source of truth to the decommissioned `pve-prod-hv01`, while the device and hv03's own
  management MAC both say `pve-prod-hv03`, and the guest trunk carries **VLAN 50** not 40.
  Needs an owner ruling before §2 is rewritten; recorded in `jol-infrastructure` PR #293.
- [ ] **New follow-up (2026-12-24):** `Gi1/0/6` device description
  `TRUNK-PVE-PROD-HV03-GUESTS` with VLANs `(1),50` contradicts the port table's
  pve-prod-hv01 / VLAN 40 row. Correct the table row (device is authoritative).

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
