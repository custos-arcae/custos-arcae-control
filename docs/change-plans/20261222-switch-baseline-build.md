# Change plan: build the `switch_baseline` role, playbook, inventory model and offline harness (ADR-0004 P1)

> **Build change class.** This plan authorises **authoring** the hub's declarative
> switch support so the N2048 can become a machine-verifiable Zone-1 asset
> (ADR-0004 §4 gate 3). It does **not** change any device; applying config to the
> live switch is a **separate** change plan + maintenance window.

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261222-switch-baseline-build` |
| Title | Build `switch_baseline` role + switch playbook + inventory model + offline fixture |
| Change class | switch |
| Environment | lab (development/validation); the inventory model targets production/lt/lt-vilnius-01 but applies nothing |
| Runbook | required deliverable — the new switch playbook must be referenced by exactly one runbook (AGENTS §2); authored in this change class |
| ADR | `docs/adr/0004-shared-n2048-switch-ownership.md` §4 gate 3, §Decision 2 |
| PR | link (fill on open) |
| Filed | 2026-12-22 |
| Status | Draft |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/network-owners` |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/network-owners` (revert the code PR; no device state to roll back) |

## 2. Objective

The hub cannot manage what it does not model (ADR-0004 §Problem 2). Today
`ansible/roles/switch_baseline/` is an empty scaffold, there is no switch
playbook, no inventory representation of the N2048, and no offline harness. This
plan builds those four artefacts so that (a) switch config is declarative and
reviewable, (b) CI exercises the logic **device-free** (AGENTS §5), and (c) a
later apply change plan has a real landing spot. This is a prerequisite of the
ADR-0004 migration, not the migration itself.

## 3. Scope

### 3.1 Deliverables (artefacts to create)

| Artefact | Path | Notes |
| --- | --- | --- |
| Role | `ansible/roles/switch_baseline/` (`defaults/main.yml`, `tasks/main.yml`, `handlers/main.yml`, `meta/main.yml`, `templates/`, `README.md`) | inputs, outputs, verification, rollback (AGENTS §2) |
| Playbook | `ansible/playbooks/baseline-switch.yml` | bounded target set; read-mostly by default |
| Inventory model | `inventories/production/lt/lt-vilnius-01/host_vars/<switch-inventory-host>.yml` + `management_switches` group | VLAN/port model as data, not in the role (AGENTS §3) |
| Offline harness | `ansible/tests/offline/` (switch fixtures + a `switch-offline.yml` playbook run) | mirrors the `dell_host_baseline` harness |
| Runbook | `docs/runbooks/` entry for the switch playbook | AGENTS §2 one-playbook→one-runbook |

### 3.2 Explicitly out of scope

- **Any change to the live N2048** — no config push, no reload. That is a separate apply plan + window.
- The MikroTik RB5009 (ADR-0004 open Q3).
- The P0 credential rotation (`20261222-n2048-credential-rotation.md`) — independent, and a precondition of trusting the device.
- Committing any credential value — the role references Vault paths / env-var names only.

### 3.3 Asset coverage (guard requirement)

The switch `asset_id` is **not** recorded here and must not be invented. The
**apply** PR that later adds `inventories/production/**` with the switch
`asset_id:` key must name that real value in this plan's text (or an
update of it) so `check_change_plan.py` asset coverage passes.
`TODO(network-owners): N2048 asset_id`.

## 4. Maintenance window

**Not applicable — code/CI change only.** No device is touched; service impact
none. Omitted with justification (template §4).

## 5. Prerequisites (stop conditions)

- [ ] ADR-0004 is `Accepted` (it is) and P0 credential remediation is **evidenced** before any later apply (not required for this build PR, but blocks the follow-on apply).
- [ ] `ansible.netcommon` (pinned 6.1.3) is the chosen connection/provider basis; the **NOS 6.7.x automatability question** (ADR-0004 open Q2) is resolved enough to design `tasks/` (declarative `cli_config`/`net_config` vs command) — recorded in the role README.
- [ ] The role ships an `ansible.builtin.assert` at the top failing fast on missing/malformed inventory vars (AGENTS §3).
- [ ] Reboot/reload is gated by `switch_baseline_allow_reload` (already defaults `false` in `inventories/lab/group_vars/all.yml`) and handlers are used for any config apply (AGENTS §3).
- [ ] Offline harness runs the role logic with **zero network calls** and passes in CI (AGENTS §5).

## 6. Pre-flight checks

```bash
# Runs on: the Ubuntu 26.04 workstation, hub repo (CI-matched venv)
cd ansible && ansible-galaxy install -r requirements.yml
ansible-lint --profile production --nocolor --exclude collections/    # 0 findings
# Syntax + offline harness (device-free):
ansible-playbook --syntax-check playbooks/baseline-switch.yml
```

| Check | Expected | Actual (paste) |
| --- | --- | --- |
| ansible-lint production | 0 findings | |
| syntax-check | ok | |
| offline switch fixture | failed=0 | |

## 7. Apply steps (authoring; each reviewable)

| # | Step | Gate | Reversible? |
| --- | --- | --- | --- |
| 1 | Scaffold role (`defaults/tasks/meta/handlers/templates/README`) with fail-fast assert | lint | yes (revert) |
| 2 | Model VLAN/port/credentials data in inventory (secrets by Vault name only) | assert passes | yes |
| 3 | Write `baseline-switch.yml` playbook (bounded, read-mostly default) | syntax | yes |
| 4 | Add offline fixtures + harness run (rendered-config assertions, no device) | CI green | yes |
| 5 | Author the switch runbook referencing the playbook (AGENTS §2) | link resolves | yes |
| 6 | Add `verify-site.yml` read-only drift check (idempotent, side-effect-free) | verify gate | yes |

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Lint | `ansible-lint --profile production` | 0 findings |
| Syntax | `--syntax-check baseline-switch.yml` | ok |
| Device-free logic | offline switch fixture | failed=0, changed=0 on idempotent re-run |
| No secret in Git | CI Secret scan | clean |
| Drift check safe | `verify-site.yml` task is read-only | runs without a maintenance window |
| Playbook→runbook | AGENTS §2 reference exists | resolves |

## 9. Stop conditions

- If the offline harness requires a live device to pass → **reject** (violates AGENTS §5 device-free CI); redesign with rendered-config assertions.
- If any credential value would be committed → **abort**; use Vault reference.
- If the role hard-codes site values instead of reading inventory → **abort** (AGENTS §3 site-agnostic rule).

## 10. Recovery

### 10.1 Rollback
Code-only: `git revert` the build PR. No device state exists to restore.

### 10.2 Worst case
A merged-but-wrong role is inert until an apply plan runs it; worst case is a
reverted code change. No production impact from this plan alone.

### 10.3 Evidence store
CI run URL + offline fixture output on the PR (repository evidence). No device
evidence, since no device is touched.

## 11. Rollback deadline
Not device-bound; revertible at any time. Rollback owner `@custos-arcae/network-owners`.

## 12. Post-execution
- [ ] CI green (lint, syntax, offline harness, secret scan, change-scope guard).
- [ ] Runbook authored and linked to the playbook (AGENTS §2).
- [ ] ADR-0004 §4 gate 3 marked satisfied.
- [ ] Follow-on apply change plan drafted (separate, with window + console path + real asset_id).
- [ ] CHANGELOG bullet (new change class capability).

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
| SOC 2 CC6.1 / CC8.1 | §5 (Vault refs), §7, §12 |
| ISO 27001 A.8.22 (network segregation) | §3.1 (declarative VLAN/port model) |
| ISO 27001 A.8.32 (change management) | §0, §7, §10, §13 |
| GDPR Art. 5(1)(c) | §1 (roles), §3.2 (no secrets) |
