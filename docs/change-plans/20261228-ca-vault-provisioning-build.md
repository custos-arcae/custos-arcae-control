# Change plan: Build the ca-vault declarative provisioning role

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261228-ca-vault-provisioning-build` |
| Title | Declarative provisioning of the ca-vault control-plane guest (prox01) |
| Change class | proxmox-ve |
| Environment | production/lt-vilnius-01 |
| Runbook | docs/runbooks/provision-ca-vault.md |
| ADR (if required) | docs/adr/0005-layered-ownership-map.md, docs/adr/0006-ca-host-split-placement.md (recorded definition); no new ADR |
| PR | (link at open) |
| Filed | 2026-12-28 |
| Status | Draft |

> This plan covers the **build/record** change class: adding the `proxmox_ve`
> role, playbook, offline fixture, runbook and the *definition* of the ca-vault
> guest in inventory. It authorises merging the declarative artefacts. It does
> **not** authorise creating the guest on prox01 — that is a separate
> **apply** plan with a booked window, and remains human-executed (AGENTS §1.3).

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor (record/merge) | virtualisation-owners |
| Approver | virtualisation-owners + network-owners (CODEOWNERS) |
| Rollback owner | virtualisation-owners |
| On-call during window | oncall-platform |

## 2. Objective

Replace the retired hand-provisioned VM 400 with a declarative, reviewable
definition of the `ca-vault` guest: cloned from template `tpl-ubuntu2404`
(9010) on `prox01`, with network, the `qemu-guest-agent` package and Vault
service configuration delivered through cloud-init `write_files`. This closes the
governance gap where VM 400 / VM 310 existed only as shadow assets outside the
system of record.

## 3. Scope

### 3.1 Target devices

| Asset ID | Hostname | Role in change | Notes |
| --- | --- | --- | --- |
| JBJ1BW2 | prox01 | Hypervisor hosting the defined guest | Only server-grade node; ADR-0006(b) interim ca-* control plane |

### 3.2 Explicitly out of scope

- Creating/starting the guest (separate apply change plan; human-only).
- `vault operator init` / `unseal` (offline human custody; never in Git/CI).
- Any tenant spoke VM; any hv02/hv03 guest.
- Decommission of the stale hv02 shadow VM 310 (tracked separately).

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start / End | Not required for the record/merge step (no device touched) |
| Service impact | none |
| Affected services | none (documentation + gated, apply-inert code) |

## 5. Prerequisites

- [ ] The `community.proxmox` collection pin is resolved to a version that
      actually installs (`ansible-galaxy collection install community.proxmox==<ver>`)
      before `requirements.yml` is uncommented. Operator input pending.
- [ ] The Proxmox API token reference NAME is confirmed by
      virtualisation-owners (`proxmox_ve_api_token_id`). Value never in Git.
- [ ] IPAM confirms `10.60.60.40` is reserved for ca-vault and free of the
      retired shadow.
- [ ] Offline fixture passes locally (`ca-vault-offline.yml`) with zero API calls.
- [ ] CODEOWNERS review obtained before merge.

## 6. Pre-flight checks

```
# Device-free; controller-side only
cd ansible && ansible-playbook -i tests/offline/ca-vault-inventory.yml tests/offline/ca-vault-offline.yml
```

| Check | Command | Expected | Actual (paste) |
| --- | --- | --- | --- |
| Offline role run | ca-vault-offline.yml | ok, changed=0, asserts pass | |
| Inventory parse | ansible-inventory --host prox01 | proxmox_ve_guest.vmid == 400 | |

## 7. Apply steps (the record/merge change)

| # | Step | Command | Gate variable | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Merge role + playbook + fixture | git merge PR | n/a | yes (revert) |
| 2 | Merge inventory guest definition | git merge PR | n/a | yes (revert) |

> No production command is run by this plan. The **apply** of the guest is a
> separate, later change plan (see runbook §7).

## 8. Verification

| Check | Command / observation | Success criterion | Evidence link |
| --- | --- | --- | --- |
| CI green | validate.yml | yamllint, ansible-lint --profile production, offline fixture, secret scan all pass | PR checks |

## 9. Stop conditions

- If the offline fixture opens any network session, abort (offline invariant
  violated).
- If any secret value is found staged, abort and escalate (AGENTS §1.1).
- If `community.proxmox==<ver>` does not resolve, do not uncomment the pin; keep
  the role apply-inert.

## 10. Recovery

### 10.1 Rollback path

| # | Step | Command | Owner |
| --- | --- | --- | --- |
| 1 | Revert the PR | git revert <merge> | virtualisation-owners |

### 10.2 Worst case

No runtime effect from a record/merge revert; the definition simply returns to
absent. Forward repair = resubmit corrected artefacts.

### 10.3 Evidence store

| Artefact | Location | Access |
| --- | --- | --- |
| CI run logs | GitHub Actions | restricted |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | virtualisation-owners |
| Decision deadline | 48h post-merge |
| After deadline | forward repair |

## 12. Post-execution

- [ ] CI green on the PR.
- [ ] Change plan status updated at apply time (separate plan).
- [ ] CHANGELOG.md updated if operator-visible.

## 13. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | virtualisation-owners | | |
| Approver | virtualisation-owners | | |
| Security reviewer | security-owners | | |
| Site owner (production only) | site-owner-lt-vilnius-01 | | |
