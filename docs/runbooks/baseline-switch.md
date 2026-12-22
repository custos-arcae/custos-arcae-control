# Runbook: Baseline the shared N2048 access switch

| | |
| --- | --- |
| Change class | `switch` |
| Playbook | [`ansible/playbooks/baseline-switch.yml`](../../ansible/playbooks/baseline-switch.yml) |
| Role | [`ansible/roles/switch_baseline/`](../../ansible/roles/switch_baseline/) |
| Governing ADR | [`docs/adr/0004-shared-n2048-switch-ownership.md`](../adr/0004-shared-n2048-switch-ownership.md) |
| Change plan | Required for production. Instantiate [`docs/change-plans/template.md`](../change-plans/template.md). |
| Approvers (CODEOWNERS) | `@custos-arcae/network-owners`, `@custos-arcae/security-reviewers` |

This runbook is the reusable procedure for the switch-baseline change *class*.
A change plan instantiates it for a specific device and window.

> **Apply is gated OFF.** The role only models and reports drift until
> `switch_baseline_validated=true` (lab-confirmed NOS 6.7.x command surface,
> ADR-0004 open Q2). Pushing config to a shared Zone-1 access switch can isolate
> the management path, so a real apply needs a console path, a saved config and
> a timer-guarded whole-config revert (see
> [`rotate-switch-credential.md`](rotate-switch-credential.md)).

---

## 1. Purpose

Declare the N2048's VLANs, per-port access/trunk assignment, descriptions and
port-security policy as inventory data, and verify the live device against that
model — so the hub has a machine-checkable representation (ADR-0004 §Problem 2)
and drift is detectable read-only via `verify-site.yml`.

## 2. Who may execute

| Role | May execute? | Notes |
| --- | --- | --- |
| `network-owners` | Yes | Primary executor. |
| `platform-leads` | Yes | Secondary; needs network-owner approval on the plan. |
| `security-reviewers` | No (approve only) | Separation of duties. |

The executor must have:

- Console / out-of-band access to the switch, tested independently of the
  management network (the anti-lockout path).
- Device credentials available via Vault / env-var NAMES (never values, never
  inventory).
- A booked maintenance window and the rollback owner reachable.

## 3. Prerequisites (stop conditions)

- [ ] Change plan approved by all CODEOWNERS-required reviewers.
- [ ] Console path tested; at least one non-target trunk stays up.
- [ ] `show running-config` exported to the restricted store; timer-guarded
      whole-config revert staged.
- [ ] `switch_baseline_validated=true` only after lab validation on a
      non-production switch; otherwise run read-only (drift report) only.
- [ ] For port-security ports: dump current port-security + MAC-table state
      first (documented port role can be stale); plan an explicit
      clear-then-reconfigure.

## 4. Procedure

### 4.1 Read-only drift report (default, safe)

```bash
# Runs on: the control node, inside the maintenance window.
cd ansible
ansible-playbook -i ../inventories/production/lt/lt-vilnius-01/hosts.yml \
  playbooks/baseline-switch.yml --limit <switch-host> --check --diff \
  -e custos_change_plan=docs/change-plans/<plan-id>.md
```

Review the reported `switch_baseline_drift` lines. **Stop** if the model does not
match intended site design.

### 4.2 Apply (only if validated)

```bash
ansible-playbook -i ../inventories/production/lt/lt-vilnius-01/hosts.yml \
  playbooks/baseline-switch.yml --limit <switch-host> \
  -e custos_production_change_enabled=true \
  -e custos_change_plan=docs/change-plans/<plan-id>.md \
  -e switch_baseline_apply=true \
  -e switch_baseline_validated=true
  # Add -e switch_baseline_allow_reload=true ONLY if the change plan names a reload.
```

Watch the console in a second terminal for the entire apply.

## 5. Verification

| # | Check | Command / observation | Success criterion |
| --- | --- | --- | --- |
| 1 | Drift cleared | re-run §4.1 | `switch_baseline_drift` empty |
| 2 | Management path alive | pinned ping to `switch_management.address` | replies |
| 3 | Uplink trunk intact | `show interfaces status` on the console | RB5009 trunk up |
| 4 | Port-security re-armed | `show port-security interface <int>` | expected secure MACs |
| 5 | Audit event | `switch_baseline.complete` in the audit log | present |

Evidence goes to the restricted store, **not** Git.

## 6. Stop conditions

- Console path untested → do not apply.
- Any credential value appears in a log/diff/console → abort, rotate, incident.
- Management path lost → trigger the staged whole-config revert.
- Window overrun > 50% → abort and revert.

## 7. Recovery

- **Rollback:** restore the saved running-config (timer-guarded whole-config
  revert). The N2048 has no reliable per-port rollback.
- **Lockout:** serial console login → restore config. Worst case is a
  management-only outage (data plane and non-target trunks untouched).

## 8. Success criteria

All §5 checks pass; drift is zero; management path intact; audit event present;
change plan marked Executed; CHANGELOG entry merged.

## 9. Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.1 / CC8.1 | §2, §3, §4 |
| ISO 27001 A.8.22 (network segregation) | §1, §5 |
| ISO 27001 A.8.32 (change management) | §3, §4, §7 |
| GDPR Art. 5(1)(c) / Art. 32 | §2 (roles), §3 (no secrets in Git), §6 |

## 10. Revision history

| Date | Revision | Author (role) | Notes |
| --- | --- | --- | --- |
| 2026-12-22 | 1.0 | `network-owners` | Initial switch-baseline runbook; referenced by `baseline-switch.yml` (AGENTS §2). |
