# Change plan: rotate the exposed N2048 credential and redact committed secret material (ADR-0004 P0)

> **Non-deferrable security remediation** from ADR-0004 §4 gate 2 / §Open
> questions. This plan **authorises** the remediation; it does not execute it,
> and it **never reproduces a secret value** — credentials are referenced by
> location/name only (AGENTS §1.1, §1.5).

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261222-n2048-credential-rotation` |
| Title | N2048 privilege-15 password rotation + SNMP engine-ID / hash redaction |
| Change class | switch |
| Environment | production/lt/lt-vilnius-01 |
| Runbook | [`docs/runbooks/rotate-switch-credential.md`](../runbooks/rotate-switch-credential.md) — this plan instantiates that change-class runbook for the N2048 |
| ADR | `docs/adr/0004-shared-n2048-switch-ownership.md` §4 gate 2, §Compliance (GDPR Art. 32) |
| PR | link (fill on open) |
| Filed | 2026-12-22 |
| Status | Draft |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/network-owners` |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/network-owners` |
| On-call during window | `@custos-arcae/network-owners` |
| Cross-org coordination | `journeyoflife-org` maintainer (for the spoke-repo redaction) |

## 2. Objective

The shared Dell N2048 access switch's credential material — a **privilege-15
admin/enable password hash** and an **SNMP engine identifier** — was committed to
`journeyoflife-org/jol-infrastructure/docs/network/` in raw `show running-config`
/ audit dumps. Because that value is now in Git history (and therefore must be
assumed mirrored), the **authoritative mitigation is rotation**: replace the
secret so the committed value is inert, then remove it from the working trees and
record the rotation in the restricted store. This is a precondition of ADR-0004
and a live GDPR Art. 32 / SOC 2 CC6.1 exposure **regardless of the ownership
migration**, so it is executed now, not deferred.

## 3. Scope

### 3.1 Target devices and artefacts

| Asset | Identifier | Role in change | Notes |
| --- | --- | --- | --- |
| Dell N2048 access switch | mgmt `10.10.10.2/24`, fw 6.7.1.24, site `lt-vilnius-01` | rotate credential, refresh SNMP | Zone-1 shared device (ADR-0004) |
| Vault path for switch creds | `TODO(network-owners): <vault path>` | store new admin/enable + SNMP secret | referenced by name only |
| `jol-infrastructure/docs/network/` dumps | cross-org repo | redact committed hash + engine ID from working tree | history purge = separate decision (§7 step 6) |
| Monitoring SNMP poller | observability host | update SNMP auth so polls do not break | coordinate with `@custos-arcae/observability-owners` |

### 3.2 Explicitly out of scope

- The **MikroTik RB5009** (inter-VLAN router) — follow-on ADR-0004 open Q3.
- Migrating the switch to hub declarative ownership (`switch_baseline` build) — ADR-0004 P1–P4, not this plan.
- Any VLAN/port reconfiguration — this plan changes **credentials only**.
- Reproducing or transcribing any secret value into Git, chat, or this plan.

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start / End | `TODO(network-owners)` — schedule off-peak; SNMP re-auth may briefly interrupt polling |
| Expected duration | 30–45 min |
| Service impact | degraded (monitoring SNMP polls may fail until the poller is re-pointed; data plane unaffected) |
| Affected data-plane services | none — credential rotation does not touch forwarding/VLANs |
| Communication sent to | `@custos-arcae/observability-owners`, `@custos-arcae/platform-leads` |

## 5. Prerequisites (each is a stop condition)

- [ ] **Console / out-of-band path to the N2048 tested independently** of the management network (serial console), so a bad auth change cannot lock the operator out.
- [ ] At least one **non-target trunk uplink stays up** (`Gi1/0/48` to RB5009 untouched) so in-band recovery remains possible.
- [ ] Full `show running-config` exported to the **restricted store** (not Git) as the pre-change baseline, and the **timer-guarded whole-config revert** staged (the N2048 has no reliable per-port rollback).
- [ ] New secrets generated and staged in **Vault** under the switch path (values never in Git).
- [ ] `@custos-arcae/network-owners` and `@custos-arcae/security-reviewers` reachable; rollback owner aware of the window.
- [ ] Cross-org coordination confirmed with the `jol-infrastructure` maintainer for the spoke redaction.
- [ ] This plan approved by all CODEOWNERS-required reviewers before execution.

## 6. Pre-flight checks

```bash
# Runs on: the Ubuntu 26.04 workstation, hub repo — evidence only, no secrets printed
# 1. Confirm the exposure exists in the spoke working tree WITHOUT printing values:
ssh jol-infra-maintainer 'grep -rlE "privilege 15|snmp-server.*(engine|community)|password" docs/network/ | wc -l'   # count of affected files
# 2. Confirm switch reachability + console path before touching auth:
ping -c 3 -I <WORKSTATION_MGMT_IFACE> 10.10.10.2
```

| Check | Command / observation | Expected | Actual (paste) |
| --- | --- | --- | --- |
| Affected-file count (no values) | grep -c over spoke dumps | > 0, recorded as evidence | |
| Switch reachable | pinned ping to 10.10.10.2 | replies | |
| Console path tested | serial login | prompt reachable | |
| Baseline config saved | restricted-store copy | present, hash recorded | |

## 7. Apply steps (ordered, each idempotent where possible)

| # | Step | Command / action | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Stage timer-guarded whole-config revert on the N2048 | copy running → backup file; pre-stage restore block | console tested | yes (restore) |
| 2 | Rotate the privilege-15 admin/enable password on the switch | device CLI (`username`/`enable` secret), new value from Vault | step 1 done | restore prior config |
| 3 | Refresh SNMP: rotate community / re-key SNMPv3 user; regenerate engine ID where applicable | device CLI, secret by Vault reference | step 2 done | restore prior config |
| 4 | Re-point the monitoring SNMP poller to the new credential | observability config update (separate change, coordinated) | step 3 done | revert poller auth |
| 5 | Verify old credential fails, new succeeds (login + one SNMP walk) | device + poller check | step 4 done | n/a |
| 6 | Redact committed hash + SNMP engine ID from `jol-infrastructure/docs/network/` working tree | replace with a non-secret pointer to the restricted store | steps 2–5 done | git revert (spoke) |
| 7 | Record rotation evidence (timestamp, key IDs, NOT values) in the restricted store | per ADR-0010 reference contract | step 6 done | n/a |
| 8 | **Decision point:** purge the committed secret from spoke Git **history** | `git filter-repo`/BFG + force-push (cross-org, destructive) | owner + spoke maintainer consent | restore from pre-purge clone |

> **History-purge judgement:** once the credential is **rotated**, the value in
> history is inert, so step 8 is defence-in-depth, not the primary control. It is
> a destructive cross-repo rewrite and must be a **separate, explicitly
> authorised** action (AGENTS §1.3: no force-push without consent), not bundled
> into the rotation.

## 8. Verification

| Check | Command / observation | Success criterion | Evidence |
| --- | --- | --- | --- |
| Old credential rejected | login attempt with prior secret | auth failure | restricted store |
| New credential accepted | login + `show version` | success | restricted store |
| SNMP poll healthy | poller walk on 10.10.10.2 | counters return, no authErr | monitoring dashboard |
| No secret in spoke working tree | grep over `docs/network/` | 0 secret-shaped matches | PR to `jol-infrastructure` |
| No secret in hub | CI `Secret scan` (detect-secrets/gitleaks) | clean | PR checks |
| Rotation recorded | restricted-store manifest entry (no values) | present | ADR-0010 home |

## 9. Stop conditions

- If the console/out-of-band path is not proven before step 2 → **abort** (lockout risk on a device with no per-port rollback).
- If the timer-guarded revert is not staged → **abort**.
- If rotation succeeds but SNMP re-auth breaks monitoring and cannot be restored in-window → halt at step 4, restore poller, reschedule.
- If the spoke redaction would require an unconsented force-push → **stop**; escalate, do not rewrite history unauthorised.

## 10. Recovery

### 10.1 Rollback path

| # | Step | Command | Owner |
| --- | --- | --- | --- |
| 1 | Trigger the staged whole-config revert (or restore saved running-config) | device CLI restore | `network-owners` |
| 2 | Restore prior SNMP auth on the poller | observability config | `observability-owners` |
| 3 | Revert the spoke redaction commit if premature | `git revert` in `jol-infrastructure` | spoke maintainer |

### 10.2 Worst case

Management access lost after an auth change → **serial console** login, restore
the saved running-config. Because the data plane and the RB5009 trunk are
untouched, the worst case is a management-only outage requiring a physical/console
visit, not a network down. Decision point: if console restore fails within the
window → escalate to `platform-leads`; time budget 45 min.

### 10.3 Evidence store (per ADR-0010 — referenced by hash, never value)

| Artefact | Location | Access |
| --- | --- | --- |
| Pre-change running-config export | restricted store | network-owners |
| Rotation record (timestamp, key IDs, no secrets) | restricted store | security-reviewers |
| Redaction PR diff (spoke) | `jol-infrastructure` PR | spoke + hub reviewers |
| Verification captures | restricted store | network-owners |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | `@custos-arcae/network-owners` |
| Decision deadline | end of maintenance window |
| After deadline | forward repair (re-rotate / re-point poller); do not leave monitoring broken |

## 12. Post-execution

- [ ] Verification evidence attached to §8 (restricted store).
- [ ] Audit log reviewed for unexpected auth events.
- [ ] Monitoring confirmed healthy ≥ 30 min after window.
- [ ] ADR-0004 §4 gate 2 marked satisfied (rotation + redaction evidenced).
- [ ] Plan status → Executed; CHANGELOG.md bullet added (operator-visible security action).
- [ ] Open follow-ups: `switch_baseline` build (ADR-0004 P1); history-purge decision (§7 step 8). The `rotate-switch-credential` runbook now exists at `docs/runbooks/rotate-switch-credential.md`.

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
| SOC 2 CC6.1 (logical access) | §2, §7 steps 2–3, §8 |
| SOC 2 CC8.1 (change management) | §0, §1, §4, §7, §10, §13 |
| ISO 27001 A.8.2 / A.8.5 (privileged access, auth) | §7, §8 |
| ISO 27001 A.5.14 / A.8.15 (info transfer, logging) | §10.3, §12 |
| GDPR Art. 32 (security of processing) | §2, §5, §10 |
