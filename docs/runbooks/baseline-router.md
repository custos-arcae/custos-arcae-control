# Runbook: Baseline the shared MikroTik RB5009 inter-VLAN router

| | |
| --- | --- |
| Change class | `switch` (guard maps `ansible/roles/router_baseline/` → `switch`, PR #38) |
| Playbook | [`ansible/playbooks/baseline-router.yml`](../../ansible/playbooks/baseline-router.yml) |
| Validation playbook | [`ansible/playbooks/routeros-validation.yml`](../../ansible/playbooks/routeros-validation.yml) — read-only lab-validation harness (ADR-0012 open Q2), run before any apply |
| Role | [`ansible/roles/router_baseline/`](../../ansible/roles/router_baseline/) |
| Governing ADR | [`docs/adr/0012-rb5009-ownership.md`](../adr/0012-rb5009-ownership.md) §Decision 2/5 |
| Change plan | Required for production. Instantiate [`docs/change-plans/template.md`](../change-plans/template.md). |
| Approvers (CODEOWNERS) | `@custos-arcae/network-owners`, `@custos-arcae/security-reviewers` |

This runbook is the reusable procedure for the router-baseline change *class*.
A change plan instantiates it for a specific device and window. It is the L3
counterpart of [`baseline-switch.md`](baseline-switch.md).

> **Apply is gated OFF.** The role only models and reports drift until
> `router_baseline_validated=true` (lab-confirmed RouterOS command/API surface,
> ADR-0012 open Q2). This router performs inter-VLAN routing and firewall for
> **every** estate VLAN, so a bad apply can sever management and all tenants at
> once. A real apply needs a console path, a saved config, and a timer-guarded
> whole-config revert.

---

## 1. Purpose

Declare the RB5009's routed interfaces (inter-VLAN), NAT, firewall filter, and
management access as inventory data, and verify the live device against that
model — so the hub has a machine-checkable L3 representation (ADR-0012
§Decision 2) and drift is detectable read-only via `verify-site.yml`.

## 2. Who may execute

| Role | May execute? | Notes |
| --- | --- | --- |
| `network-owners` | Yes | Primary executor. |
| `platform-leads` | Yes | Secondary; needs network-owner approval on the plan. |
| `security-reviewers` | No (approve only) | Separation of duties. |

The executor must have:

- Console / out-of-band access to the router, tested independently of the routed
  paths (the anti-lockout path — a router lockout is whole-site).
- Device credentials available via Vault / env-var NAMES (never values, never
  inventory, never a raw RouterOS export committed to Git — ADR-0012 §Decision 2).
- A booked maintenance window and the rollback owner reachable.

## 3. Prerequisites (stop conditions)

- [ ] ADR-0012 `Accepted` and its §5 migration gates satisfied.
- [ ] Change plan approved by all CODEOWNERS-required reviewers.
- [ ] Console path tested; the router stays reachable out-of-band if the in-band
      path is lost mid-apply.
- [ ] `/export` (redacted) saved to the restricted store; timer-guarded
      whole-config revert staged.
- [ ] `router_baseline_validated=true` only after lab validation on a
      non-production device; otherwise run read-only (drift report) only.
- [ ] Any N2048↔RB5009 trunk dependency is covered by a coordinated change plan
      naming **both** devices (ADR-0012 §Decision 3).

## 4. Procedure

### 4.1 Read-only drift report (default, safe)

```bash
# Runs on: the control node, inside the maintenance window.
cd ansible
ansible-playbook -i ../inventories/production/lt-vilnius-01/hosts.yml \
  playbooks/baseline-router.yml --limit <router-host> --check --diff \
  -e custos_change_plan=docs/change-plans/<plan-id>.md
```

Review the reported `router_baseline_drift` lines. **Stop** if the model does not
match intended site design.

### 4.2 Apply (only if validated)

```bash
ansible-playbook -i ../inventories/production/lt-vilnius-01/hosts.yml \
  playbooks/baseline-router.yml --limit <router-host> \
  -e custos_production_change_enabled=true \
  -e custos_change_plan=docs/change-plans/<plan-id>.md \
  -e router_baseline_apply=true \
  -e router_baseline_validated=true
  # Reboot is rarely needed (RouterOS applies live). Add
  # -e router_baseline_allow_reboot=true ONLY if the plan names a reboot.
```

Watch the console in a second terminal for the entire apply.

## 5. Verification

| # | Check | Command / observation | Success criterion |
| --- | --- | --- | --- |
| 1 | Drift cleared | re-run §4.1 | `router_baseline_drift` empty |
| 2 | Management path alive | pinned ping to `router_management.address` | replies |
| 3 | Inter-VLAN routing intact | ping across a sampled VLAN pair through the router | reaches as designed |
| 4 | Firewall/NAT expected | `/ip firewall print` on the console | matches model, no unintended default-drop |
| 5 | Audit event | `router_baseline.complete` in the audit log | present |

Evidence goes to the restricted store, **not** Git.

## 6. Stop conditions

- Console path untested → do not apply.
- Any credential value appears in a log/diff/console → abort, rotate, incident.
- Management or a tenant path lost → trigger the staged whole-config revert.
- Window overrun > 50% → abort and revert.

## 7. Recovery

- **Rollback:** restore the saved config (timer-guarded whole-config revert).
  There is no reliable per-rule rollback on a live-routing device.
- **Lockout:** console (serial/Netinstall-path) login → restore config. Worst
  case is a site-wide routing outage — this is why apply stays gated off.

## 8. Success criteria

All §5 checks pass; drift is zero; management and tenant paths intact; audit
event present; change plan marked Executed; CHANGELOG entry merged.

## 9. Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.1 / CC8.1 | §2, §3, §4 |
| ISO 27001 A.5.3 / A.8.22 (segregation, network) | §1, §5 |
| ISO 27001 A.8.32 (change management) | §3, §4, §7 |
| GDPR Art. 5(1)(c) / Art. 32 | §2 (roles), §3 (no secrets in Git), §6 |

## 10. Revision history

| Date | Revision | Author (role) | Notes |
| --- | --- | --- | --- |
| 2026-12-23 | 1.0 | `network-owners` | Initial router-baseline runbook; referenced by `baseline-router.yml` (AGENTS §2). Implements ADR-0012 §Decision 2. |
