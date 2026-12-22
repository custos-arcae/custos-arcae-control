# ADR-0011: Tenant IaC separation — where Terraform roots and per-tenant state live

| | |
| --- | --- |
| Status | Accepted |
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
| — | **Chosen:** four roots in four spokes, per-tenant isolated backends, deferred until build-out | **Accepted** | Preserves ADR-0002 isolation, satisfies the owner's separation intent, keeps one governed system of record today. |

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

**Adopted by the owner on 2026-12-22.**

Owner decision: **Accepted as written** — the hub `infrastructure/` tree is **rejected**; the four Terraform root configurations and their isolated encrypted state live in the **four tenant spokes** (+ `custos-arcae-shared` for the reusable backend module); Proxmox/cloud Terraform stays **deferred** until the ~30-server / ~1,200-guest trigger.

> **Dependency note (recorded, not resolved by this acceptance):** the header declares a dependency on ADR-0002 and ADR-0005 reaching `Accepted`; both remain `Proposed` at the time of this acceptance. The owner adopts 0011 as the placement ruling ahead of them; its §2/§3 constraints are consistent with ADR-0002/0005. Closing 0002/0005 is tracked as a follow-up.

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

## Appendix B — Reference: state & execution model (informative, non-normative)

> **Status of this appendix:** the same deferral caveat as Appendix A applies —
> nothing here is instantiated now. It records the *shape* of the four-tenant
> state architecture (§7.3) and Ansible execution model (§7.4) so the build is
> frozen on paper. All machine identity (control-node hostname/IP/asset_id,
> backend endpoints, token scopes) is `TODO(<role>)`; inventing it is prohibited
> (AGENTS §1.5). Verified estate facts may be cited (e.g. `prox01` = Dell R640,
> asset_id `JBJ1BW2`, `10.60.60.10`); unverified ones may not.

### B.1 The twelve logical state domains

Each tenant splits state **by concern**, so a routine change to one concern never
re-plans (or risks) another. Each `.tfstate` is one root module with its own
`plan`/`apply`:

| Tenant | State domains | Concern |
| --- | --- | --- |
| CUSTOS (central) | `management` · `security` · `monitoring` | shared platform: mgmt network, trust anchor (Vault/CA), infra monitoring |
| JOL | `network` · `compute` · `services` | tenant VLAN/bridge/firewall · guest lifecycle · app-tier (trio, DB) |
| JOLARCA | `network` · `compute` · `services` | as above, PCI-DSS SAQ-A scope |
| VIAVITAE | `network` · `compute` · `services` | as above |

These are **twelve logical state objects across four isolated backends** — not
files kept in one `terraform-state/` folder. Physically each lives in its tenant
spoke's remote backend (Appendix A §A.1).

### B.2 Remote-backend properties (all mandatory per §3)

A **supported remote backend** — in a self-hosted EU estate an S3-compatible
store with Object Lock — must provide:

1. **Encryption at rest** — server-side encryption under a customer-managed key;
   the key *name* is referenced, never the value.
2. **Encryption in transit** — TLS-only endpoint, certificate validation on.
3. **State locking** — native S3 lock (`use_lockfile`, Terraform ≥1.10, TODO pin)
   or a DynamoDB-class lock table; **one lock per (tenant, domain)**.
4. **Versioning** — every prior state retained so a bad `apply` rolls back.
5. **Access control** — least-privilege per tenant: JOL's identity can touch only
   `jol/*` and cannot list `viavitae/`.
6. **Recovery copies** — replication **plus a run restore drill**; an untested
   backup is a hypothesis, not a control (§3.8, evidence per ADR-0010).
7. **Separate project identities** — one credential per tenant (OIDC role or
   scoped key) so state changes are attributable and a leaked token is
   tenant-bounded.

**Why not a private GitHub repo:** state holds plaintext IPs/hostnames/IDs, every
clone is a full history copy, Git has no locking, and access control is
repo-coarse. Git holds the **code**; the backend holds the **state**.

### B.3 Proxmox dedicated restricted API identity (never `root@pam`)

1. `root@pam` can destroy any guest on any node — one leak compromises all
   tenants (fails SOC 2 CC6.1 / ISO 27001 A.8.2).
2. Create **one realm user per tenant**, then an **API token** for it (revocable
   independently of the password). *State-mutating → done under a change plan.*
3. Put each tenant's guests in a **pool** (`pool/jol`, …) and grant the token a
   **minimal role on that pool path only** (`/pool/jol`).
4. Enable **privilege separation** on the token so its ACL is its own scope.
5. Reference the token **ID** in config; inject the **secret** from Vault/OIDC at
   apply time — never committed.

Shape: **one user → one token → one minimal role → one pool path**, per tenant.

### B.4 Ansible execution model mapped to the repo's real settings

| §7.4 requirement | Where it is enforced today |
| --- | --- |
| Independent inventory | country-first `inventories/production/<cc>/<site-id>/` (ADR-0003); `host_vars/<inventory_hostname>.yml` name invariant; `unparsed_is_failed=True` fail-closed |
| Separate SSH identities | one key per tenant + `IdentitiesOnly=yes`; per-tenant `UserKnownHostsFile`; `StrictHostKeyChecking=yes`, `host_key_checking=True` |
| Dedicated Vault / secret refs | reference names not values (cf. `custos_oob_username_var: CUSTOS_LAB_IDRAC_USER`); per-tenant Vault namespace |
| Restricted execution env | the dedicated control node (B.5); non-root `remote_user=costos-operator`, `become=False`, `become_ask_pass=True`; CI-matched pinned toolchain (`ansible==10.5.0`, exact Galaxy pins) |
| Role-based access | CODEOWNERS per path; Proxmox pool roles; backend IAM roles; roles not persons (GDPR) |
| Separate job history | per-tenant `log_path` + `log_plays` callback — **see B.6 defect** |
| Production approval | change plan (AGENTS §6) + non-author code-owner review (AGENTS §5.1); reboots gated by `*_allow_reboot=false` |
| No silent boundary crossing | hub coordinates + receives **metrics only**; never tenant source/PII/RAG/credentials/Art. 9 (ADR-0002 §3) |

### B.5 The dedicated physical control node

The Terraform+Ansible control plane runs on a **dedicated physical Ubuntu 24.04
host that must survive a Proxmox loss** (it is the tool that rebuilds Proxmox, so
it cannot be a guest on Proxmox). Its **hostname, IP and asset_id are
`TODO(platform-leads)`** — the management VLAN `10.60.60.0/24` has no DHCP, so
the address is static and **allocated by the owner from IPAM**, never guessed.
Hardened as an execution node: per-tenant keys, no secrets at rest beyond
references, CI-matched toolchain, per-tenant log paths, non-root operator user.

### B.6 Per-tenant summary and known blockers

| | CUSTOS | JOL | JOLARCA | VIAVITAE |
| --- | --- | --- | --- | --- |
| Spoke repo | hub (Ansible today) | `…-journey-of-life` | `…-jolarca-marketplace` | `…-viavitae` |
| Data class | infra | **GDPR Art. 9** | **PCI-DSS SAQ-A** | GDPR standard |
| Proxmox pool | `pool/custos` | `pool/jol` | `pool/jolarca` | `pool/viavitae` |
| Backend | isolated `custos-*` | isolated `jol-*` | isolated `jolarca-*` | isolated `viavitae-*` |

**Blockers to close before execution (recorded, not resolved here):**

- **Capacity:** consolidating tenant trios onto `prox01` (~93 GiB) is RAM-blocked
  (`ca-*` ~40 GB + trios ~84 GB ≈ 124 GB). Needs a RAM upgrade or a staggered
  move.
- **Audit logging:** `ansible.posix.log_plays` has been observed to **silently
  fail to load** (duplicate collection versions) — a control that claims to log
  but does not is worse than none; add a gate asserting the log is produced.
- **`record_vars=True`** persists resolved variables at rest — a production
  data-minimisation concern; tighten under its own ADR-guarded change class.
- **Open question #1** (backend technology) and **#3** (any hub-side Terraform)
  remain unanswered and gate B.2/B.1 becoming concrete.
