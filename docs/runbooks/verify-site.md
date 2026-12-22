# Runbook: Verify site (read-only drift checks)

| | |
| --- | --- |
| Change class | `verify` |
| Playbook | [`ansible/playbooks/verify-site.yml`](../../ansible/playbooks/verify-site.yml) |
| Roles exercised | [`switch_baseline`](../../ansible/roles/switch_baseline/) (read-only), [`router_baseline`](../../ansible/roles/router_baseline/) (read-only) |
| Governing ADR | [`docs/adr/0004-shared-n2048-switch-ownership.md`](../adr/0004-shared-n2048-switch-ownership.md) §Decision 2, P3; [`docs/adr/0012-rb5009-ownership.md`](../adr/0012-rb5009-ownership.md) §Decision 2 |
| Change plan | **Not required** — read-only, side-effect-free, safe without a maintenance window (AGENTS §2) |
| Approvers (CODEOWNERS) | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers` |

## 1. Purpose

Detect drift between the hub's declared configuration model and the live estate
**without** changing anything, so a maintenance window is only booked when drift
is actually found. It verifies the shared N2048 switch VLAN/port model (ADR-0004)
and the RB5009 router routing/NAT/firewall model (ADR-0012); more subsystems are
added here as their roles land.

## 2. Read-only contract (enforced)

- The playbook pins `switch_baseline_apply=false` and `router_baseline_apply=false`
  and asserts each in its play's `pre_tasks` (extra-vars outrank play vars, so the
  assert is the real guard).
- The only device interaction is a read-only config dump (`show running-config` on
  the switch, `/export verbose` on the router).
- No handler can fire (reload is gated off), and no config is pushed.
- Running it is safe at any time; it needs no window and no rollback.

## 3. Procedure

```bash
# Runs on: the control node. Read-only; no window needed.
cd ansible
ansible-playbook -i ../inventories/production/lt/lt-vilnius-01/hosts.yml \
  playbooks/verify-site.yml --limit <switch-host>
```

- Default: **reports** drift (`switch_baseline_drift` line count) without failing.
- Scheduled/enforcing mode: add `-e verify_site_fail_on_drift=true` so drift fails
  the run (useful for a cron/CI check).

## 4. Interpreting results

| Observation | Meaning | Next action |
| --- | --- | --- |
| `switch config matches the declared model` | No drift | none |
| `N declared line(s) not present` | Live switch differs from inventory model | file a `switch` change plan; do not ad-hoc fix |
| Device unreachable | Management path issue | investigate before any apply |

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
