# Change plan: RouterOS lab-validation for `router_baseline` (closes ADR-0012 open Q2)

> **Lab-only validation change.** This plan authorises exercising the MikroTik
> RouterOS command/API surface on a **non-production** device to determine which
> `router_baseline` constructs are automatable via `ansible.netcommon` and which
> are effectively CLI-only. It answers **ADR-0012 open question 2** and, when
> complete, is the sole evidence that can justify setting
> `router_baseline_validated=true`. It touches **no** production device and
> commits **no** credential value.

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261223-routeros-lab-validation` |
| Title | Validate the RouterOS command/API surface for every modelled `router_baseline` construct |
| Change class | switch |
| Environment | lab (non-production RouterOS instance / CHR or spare RB device) |
| Runbook | [`docs/runbooks/validate-routeros.md`](../runbooks/validate-routeros.md) — this plan instantiates that change-class runbook (read-only harness `routeros-validation.yml`) |
| ADR | `docs/adr/0012-rb5009-ownership.md` §Decision 4, §5 gate 3, §Open questions Q2 (Accepted 2026-12-23) |
| PR | link (fill on open) |
| Filed | 2026-12-23 |
| Status | Draft |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/network-owners` |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/network-owners` (lab device only; no production state) |
| On-call during window | not applicable (lab, isolated) |
| Vendor support contact *(optional)* | MikroTik support, if a RouterOS capability gap is found |

## 2. Objective

ADR-0012 §Decision 4 keeps `router_baseline` apply **off by default** because it is
**not confirmed** that RouterOS is automatable via `ansible.netcommon` (api / the
`routeros` network platform) for every construct the model declares — inter-VLAN
routed interfaces, NAT, firewall filter, and management access (open question Q2).
This plan runs that confirmation on a **lab** device, records the per-construct
result, and (only if every construct is confirmed idempotently automatable)
supplies the evidence that justifies granting `router_baseline_validated=true` in a
later apply. It closes the knowledge gap without authorising any production change.

## 3. Scope

### 3.1 Target devices (lab identity; production values never invented)

| Asset ID | Hostname | Role in change | Notes |
| --- | --- | --- | --- |
| `TODO(network-owners): lab RouterOS asset_id` | `lab-router-01.test` (lab inventory host) | subject of validation | RFC 5737 doc range; maps to the lab `management_routers` entry, not the production RB5009 |
| RouterOS version under test | `TODO(network-owners): version` | must match the intended production target | record exact `/system resource print` version; a lab match is required before the finding is portable |

### 3.2 Explicitly out of scope

- **Any change to the production RB5009** — this is lab-only; the production
  device is not reachable or referenced here.
- Setting `router_baseline_validated=true` — that is a *consequence* recorded in a
  follow-up (apply plan §5), not performed by this validation PR.
- The router APPLY change plan (`20261223-router-baseline-apply.md`) — this plan is
  a **prerequisite** to it, not part of it.
- N2048 L2 validation (`switch_baseline` has its own ADR-0004 open Q2 track).
- Committing any credential value or a raw `/export` dump — evidence is de-identified
  and stored in the restricted store (ADR-0010), not Git.

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start / End | not applicable — isolated lab device, no production service impact |
| Expected duration | 1–2 hours of executor time (no window booked) |
| Service impact | none (lab only) |
| Affected services | none |
| Communication sent to | `@custos-arcae/network-owners` |

## 5. Prerequisites (each is a stop condition)

- [ ] A **non-production** RouterOS device / CHR instance is available and reachable
      from the control node, with a RouterOS version recorded for portability.
- [ ] Lab credentials available via Vault / env-var NAMES only (never committed,
      never in a log) — same references the lab `router_management` uses.
- [ ] `ansible.netcommon` 6.1.3 (pinned in `requirements.yml`) installed; the
      intended RouterOS connection profile (`network_os`) chosen for the test.
- [ ] A known-good lab config export captured (de-identified) so the lab device can
      be reset if a construct leaves it in a bad state.
- [ ] `router_baseline` role is at the built revision (PR #41) so the modelled
      constructs under test are exactly the ones the role can emit.

## 6. Pre-flight checks

```bash
# Runs on: the control node (CI-matched venv), against the LAB inventory only.
cd ansible
ansible-galaxy install -r requirements.yml
# Lab reachability to the RouterOS lab host (no production target).
ansible -i ../inventories/lab/hosts.yml management_routers -m ansible.netcommon.cli_command \
  -a 'command="/system resource print"' -e router_baseline_offline=false
```

| Check | Command | Expected | Actual (paste) |
| --- | --- | --- | --- |
| Lab RouterOS reachable | `/system resource print` | version string returned | |
| Connection profile works | `cli_command` trivial read | stdout, no auth error | |
| netcommon version | `ansible-galaxy collection list ansible.netcommon` | 6.1.3 | |

## 7. Validation steps (lab; each construct assessed)

For **each** modelled construct, run it via `router_baseline` (apply against the
**lab** device only) **twice** and confirm idempotency (second run → no change) and
that the resulting config round-trips through the model. Record the verdict.

| # | Construct | Test | Automation verdict (fill) | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Routed interface (VLAN + address) | apply `/interface vlan` + `/ip address`, re-apply | automatable / CLI-only / partial | reset lab config |
| 2 | NAT rule | apply `/ip firewall nat`, re-apply | automatable / CLI-only / partial | reset lab config |
| 3 | Firewall filter rule | apply `/ip firewall filter`, re-apply | automatable / CLI-only / partial | reset lab config |
| 4 | Management access | apply mgmt/settings, re-apply | automatable / CLI-only / partial | reset lab config |
| 5 | Read-back for drift | `/export verbose` parse vs model lines | reliable / unreliable for `verify-site.yml` drift | — |

> The **drift read-back** (step 5) matters: `verify-site.yml` and the role compute
> drift by diffing modelled lines against a device dump. If the dump form does not
> line-match the emitted commands, the drift logic must be redesigned (rendered-
> config assertions) before `router_baseline_validated` can be granted.

## 8. Verification

| Check | Command / observation | Success criterion | Evidence link |
| --- | --- | --- | --- |
| Every construct automatable | steps 1–4 | all "automatable", idempotent on re-apply | restricted store |
| Drift read-back trustworthy | step 5 vs `verify-site.yml` | model↔dump diff is meaningful | restricted store |
| No secret committed | CI Secret scan on any role tweak PR | clean | PR run URL |
| Finding recorded | §9 summary written | ADR-0012 Q2 answerable | this plan §9 |

Evidence → restricted store (ADR-0010), not Git.

## 9. Findings & stop conditions

### 9.1 Outcome template (fill at execution)

- Routed interfaces: __  |  NAT: __  |  Firewall: __  |  Mgmt: __  |  Drift read-back: __
- **If all automatable + drift reliable** → record that `router_baseline_validated=true`
  is justified for RouterOS version __; hand to the apply plan §5 (a *later* action).
- **If any construct is CLI-only / partial** → the role must not auto-apply that
  construct; either restrict the model to automatable constructs or mark the router
  a documented manual-change device (ADR-0012 §Decision 4). Q2 is then answered
  *negatively for those constructs*, and apply stays gated.

### 9.2 Stop conditions

- Lab device unreachable or version ≠ intended production target → the finding is
  not portable; abort and re-provision.
- Any credential value appears in a log/console → abort, rotate, incident.
- A construct leaves the lab device unrecoverable → reset from §5 capture; note the
  construct as unsafe to automate.

## 10. Recovery

### 10.1 Rollback path

| # | Step | Command | Owner |
| --- | --- | --- | --- |
| 1 | Reset lab device to captured config | restore `/export` snapshot on the lab RouterOS | network-owners |

### 10.2 Worst case

- Worst case: the lab device is misconfigured (no production impact — it is isolated).
- Decision point: reset from the §5 snapshot fails → re-provision the lab instance.
- Time budget: 1 h lab recovery; no production clock.
- Escalation: `@custos-arcae/network-owners`; vendor only if a RouterOS defect is found.

### 10.3 Evidence store

| Artefact | Location | Access |
| --- | --- | --- |
| Per-construct automation verdicts | restricted store | network-owners |
| De-identified lab config exports | restricted store | network-owners |
| Run logs | restricted store | security-reviewers |
| RouterOS version under test | this plan §3.1 | — |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | `@custos-arcae/network-owners` |
| Decision deadline | end of the lab session (no production dependency) |
| After deadline | not applicable — lab only; findings are recorded, nothing external changed |

## 12. Post-execution

- [ ] §9 findings filled; a decision recorded on whether each construct is automatable.
- [ ] **ADR-0012 open Q2 answerable** from this record (the plan does not edit the ADR;
      the answer is cited when the apply plan §5 is signed).
- [ ] If any construct is CLI-only, a follow-up updates the `router_baseline` model /
      runbook to exclude it from auto-apply (a separate change class).
- [ ] This plan status → Executed; CHANGELOG bullet added if it changes operator-visible
      guidance.
- [ ] Explicitly **not** done here: enabling `router_baseline_validated`, touching the
      production RB5009, or executing the apply.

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
| SOC 2 CC8.1 (change management) | §0, §5, §7, §13 |
| SOC 2 CC6.1 (logical access) | §5 (credential names only), §10.3 |
| ISO 27001 A.8.32 / A.5.24 (change mgmt, incident) | §7, §9, §10 |
| ISO 27001 A.8.22 (network segregation) | §3.1, §8 (L3 model verified in lab) |
| GDPR Art. 5(1)(c) / Art. 32 | §1 (roles), §3.2 (no secrets), §10.3 (restricted store) |
