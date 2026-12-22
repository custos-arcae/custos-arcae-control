# ADR-0011: Tenant IaC separation — where Terraform roots and per-tenant state live

| | |
| --- | --- |
| Status | Proposed |
| Date | 2026-12-22 |
| Deciders | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | `custos-arcae` hub (`custos-arcae-control`) and the three project spokes; the deferred introduction of Proxmox/cloud Terraform |
| Depends on | ADR-0002 (hub-and-spoke) and ADR-0005 (layered ownership map) reaching `Accepted` |
| Related | SCOPE.md §"Rejected top-level directories", ADR-0003 (site/naming), the migration-deferral decision |
| Supersedes | — |
| Review date | 2027-12-22 (or at the ~30-server Vilnius delivery / Lithuania launch, whichever first) |

## Context

The owner proposed a monolithic directory tree inside `custos-arcae-control`:

```
custos-arcae-control/infrastructure/
├── terraform/{modules,environments/{custos,jol,jolarca,viavitae},policies}
├── ansible/inventories/{custos,jol,jolarca,viavitae}
├── packer/ · policies/ · scripts/ · documentation/
└── (plus top-level security/ compliance/ monitoring/ disaster-recovery/ architecture/)
```

with four independent Terraform root configurations, separate state per
"environment", encrypted remote state, state locking, no committed credentials,
restricted Proxmox API service accounts, version-pinned providers/modules,
plan-review-before-apply, owner approval for production, and state
backup/recovery tests. The owner also asked each project to carry its own
inventory, group variables, credentials and execution policy.

Two of those intents are **already architecture law** and two are **new**:

- The isolation principles are correct and reaffirmed by ADR-0002 §Alternatives A
  (monorepo rejected) and SCOPE.md §"Rejected top-level directories", which is
  explicitly durable ("do not re-add without a superseding ADR").
- What is **not** yet written as a single authoritative record is: *exactly where
  the four Terraform root configurations and their state backends live*, and the
  rule that they must **not** be consolidated under a hub `infrastructure/` tree.
  This ADR records that, and does so before any tenant reaches the guest count at
  which Terraform becomes worthwhile (per the migration-deferral decision).

### Terminology correction (recorded before it hardens)

`custos`, `jol`, `jolarca`, `viavitae` are **tenants / projects** (separate GitHub
organisations, separate data classifications — GDPR Art. 9 for JoL, PCI-DSS
SAQ-A for JolArca), **not environments**. The environment axis is `lab` and
`production/<cc>/<site>/` (country-first, ADR-0003). A proposal that
models tenants as sibling `environments/*` folders under one root conflates the
isolation axis (tenant) with the change-risk axis (environment) and, executed
literally, places one tenant's Art. 9 or PCI-scoped state inside another
tenant's blast radius.

## Decision

### 1. The hub does not host a Terraform, packer, scripts, or per-tenant-inventory tree

The proposed `custos-arcae-control/infrastructure/` tree is **rejected for the
hub**. It violates four settled rules simultaneously:

- **SCOPE.md §"Rejected top-level directories"** — `terraform/`, `policies/`,
  `scripts/` are named rejects; the hub is Ansible-only for host-layer IaC.
- **SCOPE.md §Just-in-time rule** — pre-creating `security/`, `compliance/`,
  `monitoring/`, `disaster-recovery/`, `architecture/` and empty module folders
  for hypothetical scale is a compliance smell; those artefacts already live in
  `.github/`, `docs/adr/`, `docs/runbooks/`, and the spokes.
- **ADR-0002 §Alternatives A / ADR-0005 §Alternatives A** — a single repo holding
  all tenants collapses CODEOWNERS granularity into one CI blast radius that
  merges an Art. 9 estate with a PCI-DSS SAQ-A estate.
- **The migration-deferral decision** — no Proxmox-provider Terraform layer is
  introduced while guests are in the tens; Ansible stays the single source of
  truth to avoid dual authority over the same VMs.

### 2. Four independent root configurations live in four independent repositories

The owner's "four independent root configurations" intent is **adopted**, and is
satisfied more strongly by *repository* isolation than by *folder* isolation:

| Tenant | Terraform root lives in (target spoke) | Interim SoR today |
| --- | --- | --- |
| Central infra / `ca-*` | `custos-arcae-control` (hub) — Ansible only; any hub Terraform needs its own future ADR | Ansible roles in hub |
| Journey of Life (`jol-*`) | `custos-arcae-control-journey-of-life` | `jol-infrastructure` |
| ViaVitae (`vv-*`) | `custos-arcae-control-viavitae` | `viavitae-infrastructure` |
| JolArca Marketplace (`ja-*`) | `custos-arcae-control-jolarca-marketplace` | `jolarca-infrastructure` |

Each root has its **own backend, its own lock, and its own provider/module
pin set**. There is **no shared production state**, and no tenant's state
prefix shares a bucket with another tenant's (separate bucket or separate
tenant-scoped path **plus** tenant-scoped credentials and lock keys).

### 3. Per-tenant Terraform control baseline (adopted as a requirement)

When a spoke introduces Terraform, all of the following are mandatory and must be
evidenced in that spoke's CI and change plans:

1. **Encrypted remote state** at rest and in transit; state is treated as a
   secret-bearing artefact (it can contain private IP, hostname, and provider
   attributes).
2. **State locking** (native backend lock or DynamoDB-class lock table) to
   prevent concurrent applies.
3. **No credentials in Git** — providers authenticate via OIDC, a documented
   secret-store reference, or environment injection at plan/apply time
   (AGENTS §1.1).
4. **Restricted, per-tenant service accounts** for the Proxmox API: least
   privilege, scoped to that tenant's pool/node only, so a compromised spoke
   token cannot read or mutate another tenant's guests.
5. **Version-pinned providers and modules** (explicit version constraints;
   no floating `latest`).
6. **`terraform plan` reviewed before `apply`**; the plan output is captured as
   change evidence.
7. **Production apply requires owner approval** (matches AGENTS §6 and the
   ADR-0002 approval-gate list: hypervisor-level changes are always-approve).
8. **State backup and recovery are tested**, not merely configured: a restore
   drill is run and its result recorded as evidence (per ADR-0010 evidence-home
   reference contract).
9. **Tenant isolation is the default**: separate backend, separate lock, separate
   credentials, separate CODEOWNERS — never one backend with four prefixes.

### 4. Timing — this ADR authorises the map, not the build

This ADR creates no directory, no repository, and no Terraform file. It records
*where* the roots will live and the control baseline they must meet. The actual
introduction of Proxmox/cloud Terraform stays **deferred** until the ~30-server
Vilnius delivery / ~1,200-guest build-out, or until a second team gains apply
authority — whichever first invalidates the single-source-of-truth rationale.
Until then Ansible remains authoritative, and building spokes or Terraform roots
during the deferral window is explicitly out of scope.

## Alternatives considered

| # | Option | Verdict | Rationale |
| --- | --- | --- | --- |
| A | One hub `infrastructure/terraform/environments/{4 tenants}` tree | **Rejected** | Merges Art. 9 + PCI estates into one CI/CODEOWNERS blast radius; re-adds SCOPE-rejected dirs without cause; conflates tenant with environment. |
| B | One Terraform backend with four workspace prefixes | **Rejected** | Shared state bucket + shared lock is a shared blast radius; a single state compromise touches every tenant. |
| C | New short-named repos (`jol-control`, `jolarca-control`, `viavitae-control`) | **Rejected** | Fails the ADR-0005 §6 threefold repo test; canonical spoke names already exist. |
| — | **Chosen:** four roots in four spokes, per-tenant isolated backends, deferred until build-out | **Accepted (proposed)** | Preserves ADR-0002 isolation, satisfies the owner's separation intent, keeps one governed system of record today. |

## Consequences

### Positive

- Tenant isolation is enforced by repository boundary, not folder convention.
- One authoritative statement of where Terraform roots live, so future
  consolidation proposals are judged against a rule, not re-debated.
- The owner's security checklist is preserved verbatim as a per-tenant baseline
  and strengthened (per-tenant lock/credentials, tested restores, state-as-secret).
- Ansible remains the single source of truth during the deferral — no drift from
  dual authority.

### Negative

- The decision is inert until the deferral trigger fires; the spokes are empty
  scaffolds, so this is design law ahead of an executable system of record.
- Per-tenant backends multiply the number of state stores to secure, back up, and
  restore-test; mitigated by the shared collection and a common backend-module
  pattern in `custos-arcae-shared`.

### Neutral

- Does not change SCOPE.md; it reaffirms the existing rejects. Any change to a
  rejected top-level directory still requires a superseding ADR (SCOPE.md).
- Does not decide backend *technology* (Vault-based S3, Proxmox-adjacent, or
  self-hosted MinIO+Object Lock) — that is a per-spoke change plan once built.

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC6.1 / CC6.3 (logical access, least privilege) | Per-tenant, per-node Proxmox API tokens; no shared state; no standing credentials in Git. |
| SOC 2 CC8.1 / ISO 27001 A.8.32 (change management) | Plan-before-apply review; owner approval gate for production apply. |
| ISO 27001 A.5.3 (segregation of duties) | One CODEOWNERS/CI boundary per tenant; a tenant's state is never governed through another tenant's reviewers. |
| ISO 27001 A.8.24 / A.8.10 (cryptography, deletion) | Encrypted remote state at rest and in transit; state treated as secret-bearing. |
| ISO 27001 A.5.12 / A.8.13 (backup, test) | State backup **and tested recovery** mandated as evidence. |
| GDPR Art. 5(1)(c) / Art. 9 / Art. 32 | Tenant isolation keeps Art. 9 (JoL) and PCI-scoped (JolArca) state out of other tenants' reach; no personal data in the decision record. |

## Open questions (require owner decision before acceptance)

| # | Question | Blocks |
| --- | --- | --- |
| 1 | Which state backend technology is standardised across spokes (self-hosted S3 + Object Lock vs. Vault-managed)? | Backend module in shared collection |
| 2 | Confirm the four roots map to the four canonical repos above (no new `*-control` minting). | §2 |
| 3 | Does any hub-side Terraform ever exist (e.g. GitHub-org governance), or is Terraform spokes-only by rule? | SCOPE.md boundary |

## Decision

_(To be completed by the owner. This ADR does not self-adopt.)_

Owner decision: ____ on ____

## Review

Next review due: **2027-12-22**, or at the ~30-server Vilnius delivery / Lithuania
launch if earlier. At review, confirm:

- Terraform roots were created only in the spokes named in §2, each with an
  isolated encrypted backend + lock.
- Every §3 control baseline item is enforced in each spoke's CI and evidenced.
- No hub `infrastructure/` tree and no SCOPE-rejected top-level directory was
  re-added; if any was, this ADR is superseded by the one authorising it.
- The migration-deferral rationale still holds, or the trigger fired and the
  build is proceeding per ADR-0002 phases.

## Appendix A — Reference layout (informative, non-normative)

> **Status of this appendix:** a design-time blueprint only. It does **not**
> override §4 (the deferral): no directory, backend, or `.tf` file is created by
> this ADR, and none is to be instantiated until the ~30-server / ~1,200-guest
> trigger. It is recorded here so the build is frozen on paper while cheap and
> reversible, and executed once at delivery. Every version/bucket/key is a
> `TODO(<role>)` placeholder — inventing vendor versions or machine identity is
> prohibited (AGENTS §1.5). This is Ansible-vs-Terraform design context, not an
> authorisation to introduce Terraform authority over live guests.

### A.1 Where each artefact lives (boundary is the point)

| Artefact | Home repo | Rationale |
| --- | --- | --- |
| Tenant root configs, tenant modules, per-env state | the **spoke** (`custos-arcae-control-<tenant>`) | ADR-0011 §2 — tenant isolation is enforced by repo boundary |
| Reusable `tfstate-backend` module (encryption + lock + Object Lock) | **`custos-arcae-shared`** (caret-pinned) | ADR-0002 §5 — security-critical backend reviewed once, not re-invented per tenant |
| Policy scans (checkov/tfsec) | the **spoke** | SCOPE.md rejects `policies/` in the hub |
| GitHub-org governance-as-code | `*-control` governance plane (e.g. existing jol-control) | not tenant infra |

### A.2 Per-spoke tree (one tenant; `tenant` ∈ {jol, vv, ja})

```text
custos-arcae-control-<tenant>/        # SPOKE repo — never the hub
├── README.md · CODEOWNERS · Makefile · .tflint.hcl
├── modules/{proxmox-vm,network,firewall,storage,backup}/   # each: main/variables/outputs/versions/README
├── components/guest/               # composition of the VM+net+backup trio
├── envs/                           # one INDEPENDENT ROOT per (tenant, environment)
│   ├── lab/                        #   main.tf, versions.tf, backend.hcl, variables.tf, *.tfvars, outputs.tf
│   └── production/lt-vilnius-01/   #   country-first (ADR-0003); own backend.hcl key + own lock
└── .github/workflows/{validate,plan}.yml   # plan-only CI; apply is a separate human-gated job
```

**Roots are per (tenant, environment)** to satisfy §3 "no shared production
state / no shared lock": one backend *bucket*, distinct `key` prefix and distinct
lock table per (tenant, env).

### A.3 Shared backend-module contract (`custos-arcae-shared/terraform-modules/tfstate-backend`)

Inputs: `tenant`, `environment`, `encryption_key_ref` (**key NAME, never value**,
Vault/OIDC-referenced per §3.3), `lock_alias`, `region`, `retain_until_days`.
Outputs: a `backend.hcl` fragment, bucket id, lock id. Pins providers/modules
(§3.5) and enables versioning + Object Lock so a **restore drill** (§3.8, evidence
per ADR-0010) proves recovery, not just configuration.

### A.4 Spoke backend wiring (illustrative, placeholder values)

```hcl
# SPOKE file: envs/production/lt-vilnius-01/backend.hcl
bucket         = "TODO(custos-arcae-tfstate): <tenant>-prod-lt-vilnius-01"
key            = "envs/production/lt-vilnius-01/terraform.tfstate"
encrypt        = true
dynamodb_table = "tflock-<tenant>-prod-lt-vilnius-01"   # unique per (tenant, env) — no shared lock
region         = "eu-local"   # GDPR Art. 44-49 residency; TODO(confirm)
```

```hcl
# SPOKE file: envs/production/lt-vilnius-01/versions.tf
required_version = "TODO(pin: >=1.x,<2.0)"
# proxmox provider: source = "bpg/proxmox", version = "TODO(pin: ~> X.Y)" — no floating latest
```

### A.5 Open dependencies this appendix must not silently resolve

- **§Open question #1** (backend technology: self-hosted S3+Object Lock vs
  Vault-managed) — the `tfstate-backend` body stays abstract until chosen.
- Proxmox provider version pin and per-tenant pool/node token scope —
  `TODO(security-reviewers)`.
- Whether any hub-side Terraform ever exists — `§Open question #3`.
