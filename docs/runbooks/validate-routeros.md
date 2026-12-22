# Runbook: Validate RouterOS automatability for `router_baseline` (ADR-0012 open Q2)

| | |
| --- | --- |
| Change class | `switch` (guard maps `ansible/roles/router_baseline/` → `switch`, PR #38) |
| Playbook | [`ansible/playbooks/routeros-validation.yml`](../../ansible/playbooks/routeros-validation.yml) (read-only harness) |
| Role | [`ansible/roles/router_baseline/`](../../ansible/roles/router_baseline/) |
| Governing ADR | [`docs/adr/0012-rb5009-ownership.md`](../adr/0012-rb5009-ownership.md) §Decision 4, §Open questions Q2 |
| Change plan | [`docs/change-plans/20261223-routeros-lab-validation.md`](../change-plans/20261223-routeros-lab-validation.md) — this runbook's instantiated instance |
| Related runbook | [`baseline-router.md`](baseline-router.md) (the apply change class this gates) |
| Approvers (CODEOWNERS) | `@custos-arcae/network-owners`, `@custos-arcae/security-reviewers` |

This runbook is the reusable procedure for the **RouterOS lab-validation** change
*class*: it establishes, on a **non-production** device, whether each
`router_baseline` construct is automatable via `ansible.netcommon` and whether the
drift read-back is trustworthy. A change plan instantiates it for a specific device.

> **READ-ONLY, LAB-ONLY.** This never pushes config and never grants
> `router_baseline_validated`. The harness playbook asserts
> `custos_environment == 'lab'` and refuses apply. Granting
> `router_baseline_validated=true` is a *later* decision recorded in the plan §9
> only after the findings below are evidenced in the restricted store.

---

## 1. Purpose

Answer ADR-0012 open question Q2 — *"Is RouterOS automatable via `ansible.netcommon`
for every modelled construct, or CLI-only?"* — by exercising each construct
(routed interfaces, NAT, firewall filter, management access) against a lab RouterOS
device, and by proving the `/export verbose` **drift read-back** line-matches the
model the role emits. Its output is the evidence that may justify enabling apply in
a separate apply plan.

## 2. Who may execute

| Role | May execute? | Notes |
| --- | --- | --- |
| `network-owners` | Yes | Primary; needs a lab RouterOS/CHR device. |
| `platform-leads` | Yes | Secondary. |
| `security-reviewers` | No (approve only) | Separation of duties. |

The executor must have:

- A **non-production** RouterOS device (CHR or spare) whose RouterOS version matches
  the intended production target (a mismatch makes the finding non-portable).
- Console / out-of-band path and a captured (de-identified) config snapshot to reset
  the lab device if a construct leaves it in a bad state.
- Device credentials via Vault / env-var **names** only (never values, never a raw
  `/export` dump committed to Git — ADR-0012 §Decision 2).

## 3. Prerequisites (stop conditions)

- [ ] ADR-0012 `Accepted` (it is) and the `router_baseline` build merged (PR #41).
- [ ] Lab RouterOS reachable; `/system resource print` version recorded.
- [ ] `ansible.netcommon` 6.1.3 installed (pinned `requirements.yml`).
- [ ] Lab `/export` captured to the restricted store for reset.
- [ ] `routeros-validation.yml` invoked WITHOUT `router_baseline_apply` (harness refuses it).

## 4. Procedure

### 4.1 Model build + drift read-back logic (device-free, CI)

```bash
# Runs on: the control node (CI-matched venv). Device-free; no connection.
cd ansible
ansible-playbook -i tests/offline/router-validation-inventory.yml tests/offline/router-validation-offline.yml
# Expect: "Drift read-back correctly detected the one omitted construct."
```

### 4.2 Live lab read-back (non-production device)

```bash
# Runs on: the control node, against a LAB RouterOS host (NOT production).
cd ansible
ansible-playbook -i ../inventories/lab/hosts.yml playbooks/routeros-validation.yml \
  -e router_baseline_offline=false
# Read the emitted checklist and the drift line-count vs the live /export verbose dump.
```

### 4.3 Per-construct idempotency (manual, on the lab device)

For each construct, apply it to the lab device **twice** and confirm the second
run reports no change; then confirm the change is present in `/export verbose` in a
form the model diff can match. Record each verdict in plan §9:
`automatable / CLI-only / partial`.

## 5. Verification

| # | Check | Observation | Success criterion |
| --- | --- | --- | --- |
| 1 | Read-back logic | §4.1 offline fixture | drift == exactly the one omitted line |
| 2 | Live read-back trust | §4.2 dump vs model | line-matching is reliable (else redesign: rendered-config assertions) |
| 3 | Each construct | §4.3 re-apply | idempotent; verdict recorded |
| 4 | No secret committed | CI Secret scan | clean |
| 5 | Finding recorded | plan §9 filled | ADR-0012 Q2 answerable |

Evidence → restricted store (ADR-0010), **not** Git.

## 6. Stop conditions

- Device is production, or version ≠ intended target → do not proceed (non-portable).
- Any credential value in a log/console/dump → abort, rotate, incident.
- A construct leaves the lab device unrecoverable → reset from the §3 snapshot; mark
  that construct unsafe to automate.
- Read-back does not line-match → **Q2 answered partially**; do NOT grant
  `router_baseline_validated`; redesign the model/diff before re-attempting.

## 7. Recovery

- Lab device only: reset from the captured `/export` snapshot (or Netinstall as a
  last resort). No production impact is possible from this runbook.

## 8. Success criteria

All §5 checks pass; each construct has a recorded verdict; read-back confirmed
reliable; plan §9 signed. **Only then** may a follow-up grant
`router_baseline_validated=true` under the apply plan — this runbook does not do it.

## 9. Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.1 / CC8.1 | §2, §3, §4 |
| ISO 27001 A.8.32 (change management) | §3, §4, §7 |
| ISO 27001 A.8.22 (network segregation) | §1, §5 |
| GDPR Art. 5(1)(c) / Art. 32 | §2 (roles), §3 (no secrets in Git), §5 (restricted store) |

## 10. Revision history

| Date | Revision | Author (role) | Notes |
| --- | --- | --- | --- |
| 2026-12-23 | 1.0 | `network-owners` | Initial RouterOS lab-validation runbook; referenced by `routeros-validation.yml` (AGENTS §2). Instantiated by plan `20261223-routeros-lab-validation.md`. |
