# Runbook: Verify site (read-only drift checks)

| | |
| --- | --- |
| Change class | `verify` |
| Playbook | [`ansible/playbooks/verify-site.yml`](../../ansible/playbooks/verify-site.yml) |
| Roles exercised | [`switch_baseline`](../../ansible/roles/switch_baseline/) (read-only), [`router_baseline`](../../ansible/roles/router_baseline/) (read-only). The proxmox guest check has **no role**: `ansible/roles/proxmox_ve/` is empty and the check must not wait on provisioning work. |
| Governing ADR | [`docs/adr/0004-shared-n2048-switch-ownership.md`](../adr/0004-shared-n2048-switch-ownership.md) §Decision 2, P3; [`docs/adr/0012-rb5009-ownership.md`](../adr/0012-rb5009-ownership.md) §Decision 2 |
| Change plan | **Not required** — read-only, side-effect-free, safe without a maintenance window (AGENTS §2) |
| Approvers (CODEOWNERS) | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers` |

## 1. Purpose

Detect drift between the hub's declared configuration model and the live estate
**without** changing anything, so a maintenance window is only booked when drift
is actually found. It verifies the shared N2048 switch VLAN/port model (ADR-0004),
the RB5009 router routing/NAT/firewall model (ADR-0012), and — since 2026-12-24 —
whether every **running Proxmox guest can actually reach its own gateway**. More
subsystems are added here as their roles land; the proxmox guest check is the
recorded exception because it detects a live-impact silent failure
([plan §7.2](../change-plans/20261224-hv02-arp-pin-removal.md)) rather than provisioning drift.

## 2. Read-only contract (enforced)

- The playbook pins `switch_baseline_apply=false` and `router_baseline_apply=false`
  and asserts each in its play's `pre_tasks` (extra-vars outrank play vars, so the
  assert is the real guard).
- The only device interaction is a read-only config dump (`show running-config` on
  the switch, `/export verbose` on the router).
- No handler can fire (reload is gated off), and no config is pushed.
- The proxmox play runs only `qm list` and `qm guest exec` of `ip route show`,
  `ip neigh show` and `ping`. It **never** restarts a unit, writes a neighbour entry,
  deletes a pin or touches a guest. Both commands are registered with
  `changed_when: false` and `failed_when: false`, so an unreachable agent is reported,
  not fatal.
- Guests are discovered device-side with `qm list`, filtered to `running`. **No VMID is
  stored in hub inventory** — SCOPE.md excludes VM/CT definitions from this hub, and
  discovery also means a newly created guest is covered without a hub change. Stopped
  templates are excluded deliberately: probing them would report a false failure forever.
- Running it is safe at any time; it needs no window and no rollback.

## 3. Procedure

```bash
# Runs on: the control node. Read-only; no window needed.
cd ansible
ansible-playbook -i ../inventories/production/lt-vilnius-01/hosts.yml \
  playbooks/verify-site.yml --limit <switch-host>
```

- Default: **reports** drift (`switch_baseline_drift` line count) without failing.
- Scheduled/enforcing mode: add `-e verify_site_fail_on_drift=true` so drift fails
  the run (useful for a cron/CI check).
- Gateway-reachability check for the Proxmox nodes only:

```bash
# Runs on: the control node. Read-only; no window needed.
cd ansible
ansible-playbook -i ../inventories/production/lt-vilnius-01/hosts.yml   playbooks/verify-site.yml --limit proxmox_nodes   -e verify_site_fail_on_drift=true
```

  This is the check P9 of plan `20261224-hv02-arp-pin-removal` requires. It asserts the
  **neighbour-table state plus a live ping**, and deliberately does **not** consult
  `systemctl is-active`: the workaround units are `Type=oneshot` with
  `RemainAfterExit=yes`, so they report `active` forever after one successful run even
  when the static entry they installed has been lost. Six production guests were dark
  in exactly that state while every unit read healthy.

## 3b. Deployed instance (node-local, interim)

As of 2026-12-24 the same check also runs **on `pve-prod-hv02` itself every 5 minutes**, so it keeps
watching without a control node, credentials or a logged-in operator:

```bash
# Runs on: pve-prod-hv02 (installed by cron, not by an operator)
cat /var/log/hv02-gw-neighbour-check.log        # one line per run
tail -20 /var/log/hv02-gw-neighbour-check.log | grep ALERT
/usr/local/sbin/hv02-gw-neighbour-check.sh --selftest   # proves the alert path, touches no guest
```

`OK guests=15 bad=0` is healthy; `ALERT guests=N bad=K` lists the failing VMIDs with the reason.
This node copy is **declared interim state**, not the authority: the playbook above is, the tracked
bytes live in `ansible/files/hv02-gw-neighbour-check.sh`, and plan §7.3 records hashes plus the
one-line removal. Hand-editing the node file without updating the tracked copy recreates exactly the
shadow-config class this whole incident was about.

## 4. Interpreting results

| Observation | Meaning | Next action |
| --- | --- | --- |
| `switch config matches the declared model` | No drift | none |
| `N declared line(s) not present` | Live switch differs from inventory model | file a `switch` change plan; do not ad-hoc fix |
| Device unreachable | Management path issue | investigate before any apply |
| `<host>: N guest(s) checked, 0 unable to reach their gateway` | All guests routed | none |
| `GWSTATE=BAD ... neigh=incomplete ping=loss` | **Guest has no gateway.** The neighbour entry is missing or unresolved | restart that guest's pin unit (re-runs its own `ExecStart`), then find why the entry was lost — see plan §7.2 and prerequisite P8 |
| `neigh=dynamic ping=ok` | Dynamic ARP is working (no pin needed) | **positive signal** — this is the state that proves the router defect is fixed; per-guest, not fleet-wide |
| `reason=no-default-route` | Guest has no route at all | investigate the guest's own network config |

## 5. Safety / stop conditions

- If a run is attempted with `switch_baseline_apply=true`, the pre-flight assert
  **fails** — that is the read-only contract working, not a bug. Do not bypass it.
- This playbook never reconfigures a port; a drift finding is a trigger to open a
  change plan (see `docs/runbooks/baseline-switch.md`), never to hand-edit the
  switch.

## 6. Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC7.2 (monitoring) | §1, §3 |
| ISO 27001 A.8.15 / A.8.22 (logging, network segregation) | §1, §4 |
| ISO 27001 A.8.32 (change management) | §4 (drift → change plan) |

## 7. Revision history

| Date | Revision | Author (role) | Notes |
| --- | --- | --- | --- |
| 2026-12-22 | 1.0 | `network-owners` | Initial read-only verify-site runbook; first check is N2048 switch drift (ADR-0004 P3). |
| 2026-12-24 | 1.2 | `virtualisation-owners` | Added the proxmox-guest play: per-guest gateway neighbour-state + ping check for P9 of plan `20261224-hv02-arp-pin-removal`. Guests discovered via `qm list` (running only); no VMID in inventory and no role dependency. |
| 2026-12-24 | 1.3 | `virtualisation-owners` | Deployed the P9 monitor as a 5-minute node-local cron on `pve-prod-hv02` (`/etc/cron.d/hv02-gw-neighbour-check` + `/usr/local/sbin/hv02-gw-neighbour-check.sh`), tracked under `ansible/files/` and recorded in plan §7.3 with hashes, read-only audit and rollback. First observed fire `2026-12-24T20:05:01Z`. |
