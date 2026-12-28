# ADR-0014: Lift the Terraform deferral — begin per-tenant Proxmox roots during the interim

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-12-28 |
| Deciders | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers` (teams, not individuals — GDPR Art. 5(1)(c)); owner direction 2026-12-28 |
| Applies to | The three tenant spokes `custos-arcae-control-{journey-of-life,viavitae,jolarca-marketplace}`; the timing clause of ADR-0011 §4 and ADR-0013 §2 |
| Depends on | ADR-0002, ADR-0005, ADR-0011, ADR-0013 (all `Accepted`) |
| Related | SCOPE.md §"Rejected top-level directories", ADR-0003 (naming), the migration-deferral decision |
| Supersedes | **Partially** — lifts only the *timing* of the Terraform deferral in ADR-0011 §4 and ADR-0013 Alternative C, for the three tenant spokes, for scaffold/plan/validate work only. It does **not** supersede ADR-0011 §1/§2/§3 (placement + control baseline), nor ADR-0013 §3 (central `ca-*` classification). |
| Review date | 2027-12-28 (or at the ~30-server Vilnius delivery / Lithuania launch, whichever first) |

## Context

ADR-0011 §4 deferred the introduction of any Proxmox/cloud Terraform layer
until the ~30-server / ~1,200-guest build-out, keeping Ansible the single
source of truth so that no asset is governed by two authorities at once
(ADR-0013 §2, and the migration-deferral decision). The estate is still in the
tens of guests (~55), so that trigger has not fired by date.

The owner has directed that the per-tenant Terraform **roots be scaffolded now,
ahead of the trigger**, so the build at delivery is an execution of
already-reviewed code rather than an emergency authored under load. Scaffolding
module definitions, provider pins and a plan/validate-only CI is materially
lower-risk than *adopting Terraform authority over live guests*: the first
creates reviewable files; the second creates dual authority and drift. This ADR
draws exactly that line.

Two constraints from the prior decisions are **reaffirmed, not relaxed**:

- **Placement (ADR-0011 §1/§2, SCOPE.md rejects).** There is no consolidated
  `infrastructure/` tree in the hub, and never one tree holding several tenants.
  Each tenant's root lives in its own spoke repo with its own backend and lock.
  A stack for `vv-*` or `ja-*` inside a `jol-*` repo recreates the ADR-0005 §2
  ownership inversion and breaks PCI-DSS SAQ-A scope separability; it is out.
- **Central `ca-*` is not a tenant and stays deferred (ADR-0005 §3 closed list,
  ADR-0011 §2 row 1).** The `ca-hermes-server`, `ca-mcp-server`, `ca-monitoring`,
  `ca-vault`, `ca-registry` plane is hub-owned via the narrow provisioning
  carve-out and remains **Ansible** until a *separate* ADR authorises a hub
  Terraform root (ADR-0011 §Open question #3). This ADR does **not** create a
  fourth "shared"/central Terraform root.

## Decision

### 1. Three tenant roots are scaffolded now; plan/validate only

`custos-arcae-control-journey-of-life`, `custos-arcae-control-viavitae` and
`custos-arcae-control-jolarca-marketplace` each receive a Terraform root under
`infrastructure/` with three reusable modules and a plan/validate-only CI. No
`terraform apply`, no live-guest claim, no backend provisioning is authorised
by this ADR.

| Tenant | Spoke repo | Terraform root | Data class |
| --- | --- | --- | --- |
| Journey of Life (`jol-*`) | `custos-arcae-control-journey-of-life` | `infrastructure/` | GDPR Art. 9 |
| ViaVitae (`vv-*`) | `custos-arcae-control-viavitae` | `infrastructure/` | GDPR standard |
| JolArca Marketplace (`ja-*`) | `custos-arcae-control-jolarca-marketplace` | `infrastructure/` | PCI-DSS SAQ-A |
| Central infra (`ca-*`) | hub `custos-arcae-control` | **not built — needs own ADR** | infrastructure |

### 2. Module layout (per spoke, identical shape, tenant-scoped values)

```
infrastructure/
  versions.tf            # pinned: terraform >= 1.5, bpg/proxmox = 0.127.0
  providers.tf           # proxmox provider, token referenced by name (no value)
  variables.tf           # tenant, node, pool, endpoints, sensitive token
  main.tf                # composes baseline + one VM + one LXC (validated example)
  outputs.tf
  modules/
    proxmox_baseline/    # golden image download + hardened source (agent, cloud-init)
    proxmox_vm/          # VM lifecycle (clone from tenant template)
    proxmox_lxc/         # LXC lifecycle (from tenant vztmpl)
  examples/              # one VM, one LXC, one proxmox_baseline import
  .tflint.hcl  README.md  CODEOWNERS  .gitignore
.github/workflows/terraform.yml   # fmt + tflint + validate; NO apply
```

Each module ships `variables.tf`, `main.tf`, `outputs.tf`, `README.md`. Code is
byte-identical across spokes so a defect is fixed once; only `terraform.tfvars`
(tenant/pool/node), `CODEOWNERS` and the spoke README differ per tenant. The
reusable `tfstate-backend` module that these roots will ultimately consume lives
in `custos-arcae-shared` (ADR-0011 §A.1) and is **out of scope here** — its
technology is ADR-0011 §Open question #1 and stays open.

### 3. ADR-0011 §3 control baseline stays mandatory and is now a gate

The scaffold must satisfy, and CI must not violate, every §3 item:

1. Encrypted remote state — **not yet wired**: the committed roots use no backend
   (default local) and carry a `TODO(platform-leads)` partial-config placeholder,
   because §Open question #1 is undecided. A root may not `apply` until a real
   isolated backend + lock is configured.
2. State locking — deferred with the backend; one lock per (tenant, root).
3. No credentials in Git — the provider reads the Proxmox API token
   **secret** from an environment/secret-store injection at plan time; only the
   token **ID** and endpoint may appear. `.gitignore` excludes `*.tfvars`,
   `terraform.tfstate*`, `.terraform/`, `crash.log`.
4. Restricted per-tenant Proxmox identity — one realm user → one token → one
   minimal role scoped to that tenant's `pool/<tenant>` only; never `root@pam`
   (ADR-0011 §B.3). Token creation itself is a state-mutating change plan.
5. Version-pinned providers/modules — exact pin `bpg/proxmox = 0.127.0`,
   `terraform required_version >= 1.5`; no floating `latest`.
6. `terraform plan` reviewed before `apply` — CI produces plan artefacts only.
7. Production apply requires owner approval (AGENTS §6).
8. Tested state restore — tracked as an implementation change plan once a backend
   exists; not claimed as done by this scaffold.
9. Tenant isolation by default — separate repo, separate backend, separate
   lock, separate CODEOWNERS per spoke.

### 4. Ansible remains authoritative for existing live guests

Scaffolding Terraform does **not** transfer authority over any guest that Ansible
manages today. Adopting an existing guest into a Terraform root is a per-guest
`import` under its own change plan (ADR-0013 §6). New guests may be defined in
Terraform, but until the cutover decision is taken and a backend exists, these
roots are **plan-only artefacts under review**, not an operating control plane.
This is the guard against the dual-authority failure ADR-0011 §4 named.

## Alternatives considered

| # | Option | Verdict | Rationale |
| --- | --- | --- | --- |
| A | Build one consolidated `infrastructure/` tree holding all tenants | **Rejected** | ADR-0011 §1 rejects the consolidated tree; merges Art. 9 + PCI estates into one CI/CODEOWNERS blast radius (ADR-0005 §2). |
| B | Also stand up a central/`shared` `ca-*` Terraform root here | **Rejected** | `ca-*` is hub-owned with a closed-list carve-out and hub Terraform needs its **own** ADR (ADR-0011 §Open question #3); building it here would breach ADR-0005 §3. |
| C | Adopt Terraform *authority* over live guests now (apply) | **Rejected** | Recreates the dual-authority/drift risk ADR-0013 Alt C was rejected for; deferred until backend + per-guest import change plans land. |
| — | **Chosen:** scaffold three tenant roots, plan/validate only, all §3 controls preserved | **Accepted** | Freezes the build on paper while cheap and reversible, honours isolation, keeps a single authority over live guests today. |

## Consequences

### Positive
- The ~1,200-guest build executes reviewed code instead of inventing it under load.
- Isolation is enforced by repo + backend boundary, so an Art. 9 or PCI root is
  never touched through another tenant's reviewers or state.
- The deferral that was *timing* is lifted deliberately and on the record, not by
  drift; the *placement* and *control* law is unchanged.

### Negative
- Three near-identical module copies until `custos-arcae-shared` hosts the
  reusable module; mitigated by byte-identical bodies and a single-defect fix path.
- A root that cannot yet `apply` (no backend) is a latent artefact; the CI and the
  §3.1/§3.8 gates keep it from being mistaken for an operating control.

### Neutral
- Does not amend SCOPE.md; the hub still rejects `terraform/`. The build lands in
  spokes, which SCOPE.md already names as Terraform's home.
- Leaves ADR-0011 §Open questions #1 and #3 unresolved and still gating.

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC8.1 / ISO 27001 A.8.32 (change management) | Scaffolding is a reviewed PR; plan-before-apply; apply owner-gated. |
| ISO 27001 A.5.3 / A.8.22 (segregation) | One repo/backend/CODEOWNERS per tenant; `ca-*` kept out of tenant roots. |
| GDPR Art. 5(1)(c) / Art. 9 / PCI-DSS SAQ-A | Tenant isolation keeps Art. 9 and PCI-scoped state in their own spoke; deciders are roles. |
| ISO 27001 A.8.24 (cryptography) | Encrypted backend mandated before any apply; no state or creds in Git meanwhile. |

## Acceptance ≠ execution

Acceptance of this ADR, by itself, authorises **only** the creation of the three
spoke scaffolds (files, modules, plan/validate CI) and their review by PR. It
does **not** authorise any of the following, each of which needs its own change
plan and, where noted, its own ADR:

- `terraform apply`, or creating / cloning / destroying any guest.
- Adopting (importing) an existing Ansible-managed live guest into Terraform.
- Provisioning the remote state backend, its key, or its lock table.
- Creating Proxmox realm users / API tokens / pools (state-mutating).
- A hub/central `ca-*` Terraform root (needs a further ADR per §Context).
- Editing `inventories/production/**` or any live device.

## Review

Next review due **2027-12-28**, or at the ~30-server Vilnius delivery if earlier.
At review, confirm: the three roots carry isolated encrypted backends and pass
the §3 baseline; no `ca-*`/central Terraform root was added without its own ADR;
no tenant's stack was placed in another tenant's spoke; and Ansible-vs-Terraform
authority over live guests is single and recorded.
