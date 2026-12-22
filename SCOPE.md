# SCOPE

This document defines the boundaries of `custos-arcae-control`. Reviewers use it
to reject out-of-scope changes early. If a change is not clearly in scope, it
does not belong in this repository.

## In scope

`custos-arcae-control` owns the **declarative, reviewable, reproducible**
description of how a Custos ARCAE site is built and operated:

1. **Host commissioning inputs**
   - Dell firmware and iDRAC baseline definition.
   - Console / out-of-band access assumptions.
   - Disk layout and RAID preparation inputs.
   - Proxmox VE installer answer-file format and pinned installer version.

2. **Inventory of managed entities**
   - Hosts, switches, and out-of-band controllers per environment (`lab`,
     `production/lt/lt-vilnius-01`; country-first layout per ADR-0003).
   - Stable asset IDs and site/device-specific approved settings.
   - **Secret references** (never plaintext credentials).

3. **Reusable configuration logic**
   - Ansible roles that describe *how* a component is configured
     (`dell_host_baseline`, `proxmox_ve`, `proxmox_backup`,
     `management_network`, `switch_baseline`, `monitoring`).

4. **Operator entry points**
   - One Ansible playbook per change class, each with a bounded target set:
     host baseline, Proxmox VE, Proxmox Backup, management network, switches,
     monitoring, and a strictly read-only `verify-site.yml`.

5. **Governance artefacts**
   - CODEOWNERS and required reviewers per path.
   - PR template, automated validation (YAML/Ansible lint, secret scan, safe
     lab checks).
   - Architecture Decision Records, change-plan template, and runbooks that
     specify prerequisites, authorised executors, success criteria, stop
     conditions, and recovery.

## Out of scope

The following do **not** belong here. Proposals touching them should be
redirected to the owning system.

- **Runtime workloads.** VM/CT definitions, guest OS images, application
  configuration, Kubernetes manifests.

  > **Named exception (ADR-0005 §3):** the hub **may** record the *provisioning
  > definition* — guest creation, sizing, network attachment, and the service's
  > own config — of exactly these five central infrastructure VMs:
  > `ca-hermes-server`, `ca-mcp-server`, `ca-monitoring`, `ca-vault`,
  > `ca-registry`. This is a **closed list**; adding a sixth requires a
  > superseding ADR. The exception does **not** cover tenant application code or
  > any `jol-*` / `vv-*` / `ja-*` guest, and every existing guard still applies
  > (no secrets in Git, no personal data, production changes gated on a change
  > plan, `host_vars/<inventory_hostname>.yml` naming invariant).

- **Secrets themselves.** Passwords, API tokens, private keys, certificates,
  recovery seeds. These live in Ansible Vault / the external secret store,
  referenced from inventory by name only.
- **Personal data.** Operator names, personal emails, personal phone numbers,
  HR data. Ownership is expressed as team/role and resolved externally
  (GDPR data-minimisation).
- **Vendor tickets and support case management.** Use the vendor portal; link
  the case ID from the change plan.
- **Physical site documentation** (rack elevations, cabling diagrams, power
  single-lines) unless they are required as verification evidence for a
  runbook and stored as text/drawings under `docs/`.
- **Application-level monitoring rules** for services that are not part of the
  infrastructure estate.
- **Ad-hoc scripts.** Anything executed once and never reviewed is a shadow
  change; it must be either promoted to a role/playbook or discarded.
- **Production credential material in CI.** No production secret, key or
  certificate may be reachable from a pull-request workflow.

### Rejected top-level directories (settled)

The following top-level directories have been proposed for this repository and
are **rejected**. Each belongs to a project spoke, a project organisation, or a
shared repository — never to the infrastructure hub. This list is durable: do
not re-add any of them without a superseding ADR.

| Rejected dir | Correct home | Reason |
| --- | --- | --- |
| `llm/` | JoL spoke (`custos-arcae-control-journey-of-life`) / `jol-llm` | LLM *application* deployment assets are project workload. The hub owns the LLM **host** only as a Dell/Proxmox baseline target. |
| `kubernetes/` | Project orgs (`Via-Vitae`, `jolarca-dev`) | Runtime workload / Kubernetes manifests — out of scope (above). |
| `helm/` | Project orgs | Application deployment packaging — out of scope (above). |
| `terraform/` | Owning project org (archive there) | Cloud modules belong to the project that owns the workload; frozen "never-applied" legacy code in the hub is a shadow-change risk. |
| `policies/` (opa, checkov, tfsec) | Project level; cross-project approval policy → `custos-arcae-hermes-agents` | These guard project Terraform/Kubernetes. Infrastructure policy already lives in `.github/` and `.yamllint.yml`. |
| `scripts/` | Promote to `ansible/roles/` or `ansible/playbooks/`; CI guards in `.github/scripts/` | An ad-hoc script dumping ground is a shadow change (above). |

**Just-in-time rule.** Create a directory only when a workflow needs it, it has a
named owner role, and it has a runbook or change plan. Never pre-create
directories for hypothetical future scale — empty stubs are a compliance smell
(see `AGENTS.md` §2 and `README.md`). Scale is absorbed by the hub-and-spoke
split (ADR-0002) and by inventory topology (`inventories/production/<cc>/<site>/`),
not by new top-level trees.

## Environment boundaries

| Environment | Purpose | CI may touch? | Change plan required? |
| --- | --- | --- | --- |
| `lab` | Disposable validation of roles, playbooks, and answer-file formats. | Yes (safe, read-mostly checks). | No, but PR description must state lab evidence. |
| `production/lt/lt-vilnius-01` | The live Vilnius site (country-first path, ADR-0003). | **No.** Production credentials are never available to PR CI. | **Yes**, filed under `docs/change-plans/`. |

Adding a new production site requires an ADR under `docs/adr/` describing:
network reachability, secret-store binding, escalation path, and the delta
from the reference site `lt-vilnius-01` (inventory path
`production/lt/lt-vilnius-01`).

## Acceptance criteria for scope disputes

A change is in scope only if **all** of the following hold:

1. It is declarative and reviewable in a PR diff.
2. It has a named executor role in a runbook (or introduces one).
3. Its verification and recovery are describable in text.
4. It contains no secret material and no personal data.
5. It does not duplicate a system of record that already owns the concern.

If any item fails, close the PR and route the change to the correct system.
