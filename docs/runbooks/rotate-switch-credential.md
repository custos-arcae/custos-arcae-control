# Runbook: Rotate a switch credential and redact committed secret material

| | |
| --- | --- |
| Change class | `switch` |
| Playbook | none — performed via device console/SSH CLI; the hub `switch_baseline` role is an unbuilt scaffold (ADR-0004 P1). A runbook may exist without a companion playbook (AGENTS §2 is one-directional). |
| Device | Dell EMC Networking N2048 (NOS 6.7.x) and, by extension, any Zone-1 switch carrying committed credential material |
| Change plan | Required for production. Instantiate this runbook with [`docs/change-plans/template.md`](../change-plans/template.md); reference instance: [`20261222-n2048-credential-rotation.md`](../change-plans/20261222-n2048-credential-rotation.md) |
| Governing ADR | [`docs/adr/0004-shared-n2048-switch-ownership.md`](../adr/0004-shared-n2048-switch-ownership.md) §4 gate 2 |
| Approvers (CODEOWNERS) | `@custos-arcae/network-owners`, `@custos-arcae/security-reviewers` |

This runbook is the **reusable procedure for the change class**. A change plan
instantiates it for a specific device and window. Where this says "the
executor", the change plan names the role.

> **Hard rule (AGENTS §1.1, §1.5):** no credential value — old or new, plaintext
> or hash — is ever written to Git, a log, a diff, chat, or this runbook. New
> secrets are created in Vault and referenced by **name/path only**. If a value
> appears anywhere in the open, treat it as burned: rotate again and open a
> security incident.

---

## 1. Purpose

Replace a switch authentication secret (privilege-15 / enable password, and any
SNMP community or SNMPv3 user/engine ID) whose value has been committed to a
repository or otherwise may be disclosed, so the leaked value becomes inert,
then remove it from working trees and record the remediation in the restricted
evidence store.

**Rotation is the primary control.** Once the secret is rotated, copies in Git
*history* are harmless, so a history rewrite is defence-in-depth, not the
mitigation — and it is a separate, consented destructive action (§7.4).

This runbook does **not** reconfigure VLANs or ports, and does **not** migrate
the device to declarative hub ownership (`switch_baseline` build) — those are
different change classes.

## 2. Who may execute

| Role | May execute? | Notes |
| --- | --- | --- |
| `network-owners` | Yes | Primary executor. |
| `platform-leads` | Yes | Secondary; needs network-owner approval on the plan. |
| `security-reviewers` | No (approve only) | Separation of duties; also owns the incident path if a value leaked. |
| Any other team | No | |

The executor must have:

- **Out-of-band console access** to the device (serial console / console server),
  tested independently of the management network — this is the anti-lockout path.
- Console/SSH login to the device under the **current** credential.
- The **new** secrets available in Vault (referenced by path), never inlined.
- Access to the affected repository's working tree (for redaction) and, for a
  cross-org repo, a coordinating maintainer.

## 3. Prerequisites (each is a stop condition)

- [ ] Change plan approved by all CODEOWNERS-required reviewers.
- [ ] Console path tested and reachable **without** traversing the device being
      changed.
- [ ] Full `show running-config` exported to the **restricted store** (not Git)
      as the pre-change baseline; its SHA-256 recorded.
- [ ] **Timer-guarded whole-config revert staged** — the N2048 has no reliable
      per-port rollback, so a saved-config restore is the only dependable
      recovery. Pre-stage the restore block and an auto-revert timer.
- [ ] At least one non-target management path stays up (e.g. a sibling trunk
      not being touched) so in-band recovery remains possible.
- [ ] New secrets generated and staged in Vault under the device path.
- [ ] Monitoring/observability owner briefed — SNMP re-auth can break polls.
- [ ] Maintenance window booked and communicated.

## 4. Expected duration

| Phase | Duration |
| --- | --- |
| Pre-flight (console test, config export, revert staged) | 15 min |
| Rotate admin/enable secret | 5 min |
| Rotate SNMP (community / v3 user / engine ID) | 10 min |
| Re-point monitoring poller + verify | 10 min |
| Redact working tree (device-adjacent repo) | 10 min |
| Verification + evidence | 15 min |
| **Total** | **~45–60 min** |

Git-history purge (§7.4), if approved, is a separate scheduled task, not counted
here.

## 5. Procedure

### 5.1 Pre-flight

```text
# Runs on: the executor's control host. Device reached over the management VLAN.
# 1. Confirm console path BEFORE touching auth (serial/console-server login).
# 2. Confirm in-band reachability, source-pinned (avoid false-green on multi-NIC hosts):
ping -c 3 -I <MGMT_IFACE> <DEVICE_MGMT_IP>
# 3. Export current config to the restricted store; record its hash. Do NOT commit it.
#    (console) copy running-config tftp://<restricted-host>/<plan-id>/running-config.pre
```

**Stop here if** the console login fails, the config export did not land in the
restricted store, or the auto-revert timer is not armed.

### 5.2 Rotate the admin / enable secret

```text
# On the device CLI (console session preferred over in-band during rotation):
configure terminal
username <admin-user> password <NEW_VALUE_FROM_VAULT> privilege 15
enable secret <NEW_ENABLE_FROM_VAULT>
write memory            # persist
end
```

Immediately verify: a fresh login with the **old** secret must fail; with the
**new** secret must succeed. Do not proceed until both hold.

### 5.3 Rotate SNMP

```text
# SNMPv2c community (rotate the community string):
configure terminal
no snmp-server community <OLD>
snmp-server community <NEW_FROM_VAULT> ro
# SNMPv3 (preferred): re-key the auth user; the engine ID changes only on
# `clear snmp` / re-provisioning — record the new engine ID reference (value is
# not secret, but treat the auth/passphrase as secret):
end
write memory
```

Then re-point the monitoring poller to the new community/v3 credentials (separate
observability change), and confirm one SNMP walk returns counters with no
`snmpAuthGetRequest`/auth-error increases.

### 5.4 Redact committed secret material from the working tree

In the affected repository (e.g. `jol-infrastructure/docs/network/`):

- Replace the committed password hash / SNMP engine+community lines with a
  **non-secret pointer** to the restricted-store artefact (path + SHA-256), never
  the value.
- Confirm the redaction with a **count-only** scan (do not print matches):

```bash
# Runs on: the executor's control host, inside the affected repo working tree.
grep -rlE "privilege 15|password 9 |snmp-server (community|engine-id)" docs/network/ | wc -l
# expected: 0 after redaction; the scan lists file paths only, never values.
```

## 6. Verification

| # | Check | Command / observation | Success criterion |
| --- | --- | --- | --- |
| 1 | Old admin secret rejected | fresh login attempt | auth failure |
| 2 | New admin secret accepted | login + `show version` | success |
| 3 | Old SNMP community rejected | `snmpget` with old community | no response / authErr |
| 4 | New SNMP community accepted | `snmpwalk` with new community | counters return |
| 5 | Monitoring healthy | poller dashboard | no auth-error growth |
| 6 | No secret in working tree | count-only grep (§5.4) | 0 files |
| 7 | No secret in hub CI | PR `Secret scan` (detect-secrets/gitleaks) | clean |
| 8 | Rotation recorded | restricted-store manifest (timestamp, key IDs, **no values**) | present, per ADR-0010 |

Evidence goes to the restricted store named in the change plan §10.3, **not** Git.

## 7. Recovery

### 7.1 Trigger the staged revert

If any rotation step leaves the device unreachable or mis-authenticated, restore
the saved running-config (the pre-staged whole-config revert / `copy
tftp://…/running-config.pre running-config`), or wait for the auto-revert timer.

### 7.2 Console lockout

If in-band management is lost, log in via the **serial console** (§3 prerequisite)
and restore config there. Because the data plane and non-target trunks are
untouched, the worst case is a management-only outage needing a physical/console
visit — not a network down.

### 7.3 Monitoring left broken

If SNMP re-auth cannot be reconciled in-window, revert the poller to a working
state and reschedule; do not leave observability degraded.

### 7.4 Git-history purge (separate, consented)

Purging the value from history (`git filter-repo` / BFG + force-push) is
**optional defence-in-depth** (the secret is already rotated) and is a
**destructive, cross-repo rewrite**. It requires explicit owner + repo-maintainer
consent (AGENTS §1.3: no unconsented force-push), a pre-purge clone backup, and a
separate change plan. Do not bundle it with the rotation.

## 8. Stop conditions

- Console/out-of-band path not proven → abort before any auth change.
- Auto-revert not staged → abort.
- Any credential value appears in a log, diff, terminal scrollback shared, or PR →
  **abort, rotate again, open a security incident** (mirror of
  `commission-dell-host` S9).
- History purge would need an unconsented force-push → stop; escalate.

## 9. Success criteria

All §6 checks pass; the old secrets are rejected and new ones accepted; monitoring
is healthy; no secret value remains in any working tree or CI; the rotation is
recorded in the restricted store; the change plan status is `Executed`; a
CHANGELOG entry (operator-visible security action) is merged.

## 10. Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.1 / CC6.2 (logical access, registration) | §5.2–5.3, §6 |
| SOC 2 CC8.1 (change management) | §3, §5, §7, change plan |
| ISO 27001 A.8.2 / A.8.5 (privileged access, authentication) | §5.2–5.3 |
| ISO 27001 A.5.14 / A.8.15 (info transfer, logging) | §6, §7.4 |
| ISO 27001 A.8.32 (change management) | §3, §5, §7 |
| GDPR Art. 32 (security of processing) | §3, §5, §8 |
| GDPR Art. 5(1)(c) (data minimisation) | §2 (roles not persons), §6 (evidence not in Git) |

## 11. Revision history

| Date | Revision | Author (role) | Notes |
| --- | --- | --- | --- |
| 2026-12-22 | 1.0 | `network-owners` | Initial runbook for the switch-credential rotation change class; instantiated by `20261222-n2048-credential-rotation.md`. |
