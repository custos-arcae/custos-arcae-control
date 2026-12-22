# Change plan: build the `router_baseline` role, playbook, inventory model and offline harness (ADR-0012)

> **Build change class, CONTINGENT.** This plan authorises authoring the hub's
> declarative RB5009 router support (ADR-0012 §Decision 2/5.3). It does **not**
> change any device. **Blocker: ADR-0012 is still `Proposed`** — this plan must not
> execute until ADR-0012 is Accepted (AGENTS §6/§8).

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261223-router-baseline-build` |
| Title | Build `router_baseline` role + router playbook + inventory model + offline fixture |
| Change class | management-network |
| Environment | lab (development/validation); the inventory model targets production/lt-vilnius-01 but applies nothing |
| Runbook | required deliverable — the new router playbook must be referenced by exactly one runbook (AGENTS §2) |
| ADR | `docs/adr/0012-rb5009-ownership.md` (**Proposed** — dependency, not yet Accepted) |
| PR | link (fill on open) |
| Filed | 2026-12-23 |
| Status | Draft |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/network-owners` |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/network-owners` (revert the code PR; no device state) |

## 2. Objective

Give the hub a machine-verifiable model of the RB5009 (inter-VLAN routing, NAT,
firewall filter, management access) so it can be represented, drift-checked
read-only, and later applied under its own plan — the L3 counterpart of
`switch_baseline`. This is a prerequisite of ADR-0012 migration, not the migration.

## 3. Scope

### 3.1 Deliverables

| Artefact | Path | Notes |
| --- | --- | --- |
| Role | `ansible/roles/router_baseline/` (`defaults`, `tasks`, `handlers`, `meta`, `templates`, `README`) | inputs/outputs/verification/rollback (AGENTS §2) |
| Playbook | `ansible/playbooks/baseline-router.yml` | bounded, read-mostly default |
| Inventory model | lab `host_vars/<router>.yml` + group (mirrors the lab switch model) | L3 data as inventory, not in the role (AGENTS §3) |
| Offline harness | `ansible/tests/offline/router-{inventory,offline}.yml` + a `validate.yml` step | CI runs hardcoded fixture pairs — the step is mandatory or the fixture is silently ignored |
| Runbook | `docs/runbooks/baseline-router.md` | AGENTS §2 one-playbook→one-runbook |
| Read-only check | extend `verify-site.yml` with a router drift check | ADR-0012 §Decision 2 |

### 3.2 Explicitly out of scope

- **Any change to the live RB5009** — no config push, no reboot. Separate apply plan + window.
- The N2048↔RB5009 trunk change (coordinated apply plan, ADR-0012 §Decision 3).
- Committing any credential value — Vault/env-var names only.

### 3.3 Asset coverage & guard gap (must resolve before the build PR)

- The router `asset_id` is **not** recorded here and must not be invented:
  `TODO(network-owners): RB5009 asset_id`.
- **CI guard gap:** `check_change_plan.py` maps `ansible/roles/switch_baseline/` →
  token `switch`, but has **no entry for `ansible/roles/router_baseline/`**. Until a
  mapping is added (a separate **ci** change class — e.g. `router_baseline` →
  `management-network` or a new `router` token), a router production PR would not be
  class-gated. Track this as a prerequisite (§5).

## 4. Maintenance window

**Not applicable — code/CI change only.** No device touched; service impact none.
Omitted with justification (template §4).

## 5. Prerequisites (stop conditions)

- [ ] **ADR-0012 is `Accepted`** (currently `Proposed`) — hard blocker.
- [ ] ADR-0012 open questions resolved enough to design: RouterOS automatability
  (Q2), the interim system of record (Q1), and the role name (Q4).
- [ ] **Guard mapping added** for `router_baseline` (or an explicit decision to reuse
  `management-network`), so router production PRs are class-gated (§3.3).
- [ ] Role ships an `ansible.builtin.assert` fail-fast on missing inventory vars (AGENTS §3).
- [ ] Reboot/reload gated by a `router_baseline_allow_reboot`-style var defaulting false; handlers used for config apply (AGENTS §3).
- [ ] Offline harness runs device-free and passes in CI (AGENTS §5).

## 6. Pre-flight checks

```bash
# Runs on: the Ubuntu 26.04 workstation, hub repo (CI-matched venv)
cd ansible && ansible-galaxy install -r requirements.yml
ansible-lint --profile production --nocolor --exclude collections/    # 0 findings
ansible-playbook -i ../inventories/lab/hosts.yml --syntax-check playbooks/baseline-router.yml
```

| Check | Expected | Actual (paste) |
| --- | --- | --- |
| ansible-lint production | 0 findings | |
| syntax-check | ok | |
| offline router fixture | failed=0 | |

## 7. Apply steps (authoring; each reviewable)

| # | Step | Gate | Reversible? |
| --- | --- | --- | --- |
| 1 | Scaffold `router_baseline` role with fail-fast assert | lint | yes |
| 2 | Model routing/NAT/firewall/mgmt data in inventory (secrets by Vault name) | assert passes | yes |
| 3 | Write `baseline-router.yml` (bounded, read-mostly) | syntax | yes |
| 4 | Add offline fixtures + **wire a `validate.yml` step** (hardcoded-pair harness) | CI green | yes |
| 5 | Author `baseline-router.md` runbook (AGENTS §2) | link resolves | yes |
| 6 | Add router read-only drift check to `verify-site.yml` | verify gate | yes |
| 7 | (separate ci change class) add `router_baseline` → class token in the guard | guard test green | yes |

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Lint | `ansible-lint --profile production` | 0 findings |
| Syntax | `--syntax-check baseline-router.yml` | ok |
| Device-free logic | offline router fixture | failed=0, drift deterministic |
| No secret in Git | CI Secret scan | clean |
| Guard mapping | `pytest tests/test_ci_scripts.py -k change_plan` | passes with new mapping |

## 9. Stop conditions

- ADR-0012 not Accepted → **do not start**.
- Offline harness needs a live device → reject; redesign with rendered-config assertions.
- Any credential value committed → abort; use Vault reference.
- Role hard-codes site values instead of reading inventory → abort (AGENTS §3).

## 10. Recovery

### 10.1 Rollback
Code-only: `git revert` the build PR. No device state exists to restore.

### 10.2 Worst case
A merged-but-wrong role is inert until an apply plan runs it; worst case is a
reverted code change. No production impact from this plan alone.

### 10.3 Evidence store
CI run URL + offline fixture output on the PR (repository evidence). No device evidence.

## 11. Rollback deadline
Not device-bound; revertible at any time. Rollback owner `@custos-arcae/network-owners`.

## 12. Post-execution
- [ ] CI green (lint, syntax, offline harness, secret scan, change-scope guard).
- [ ] Runbook authored and linked to the playbook (AGENTS §2).
- [ ] ADR-0012 §5.3 build gate satisfied.
- [ ] Follow-on router apply change plan drafted (separate, window + console + real asset_id).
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
| SOC 2 CC6.1 / CC8.1 | §5 (Vault refs, ADR gate), §7, §12 |
| ISO 27001 A.8.22 (network segregation) | §3.1 (declarative L3 model) |
| ISO 27001 A.8.32 (change management) | §0, §7, §10, §13 |
| GDPR Art. 5(1)(c) | §1 (roles), §3.2 (no secrets) |
