# ADR-0002: Multi-project autonomous control-plane architecture

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-11-25 |
| Deciders | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | `custos-arcae` organisation (all repositories), `journeyoflife-org`, `Via-Vitae`, `jolarca-dev` |
| Supersedes | — |
| Implementation plan | Phased; see §Decision.6 |

## Context

`custos-arcae-control` currently manages a single infrastructure estate:
Dell PowerEdge hosts, Proxmox VE, PBS, management networking, and monitoring
for the `lt-vilnius-01` production site. Three application projects operate
independently on separate GitHub organisations:

| Project | Organisation | Domain | Data classification |
| --- | --- | --- | --- |
| Journey of Life | `journeyoflife-org` | Pastoral platform for Catholic Church in Europe; external-website monitoring (~1,200 LT + ~400,000 EU sites) | **GDPR Art. 9** (religious affiliation) |
| ViaVitae | `Via-Vitae` | Privacy-first SaaS for charities, religious communities, social-good organisations | GDPR standard; EEA data residency |
| JolArca Marketplace | `jolarca-dev` | E-commerce marketplace (Django + Next.js); 90% bare metal, 10% GCP | **PCI-DSS SAQ-A** + GDPR + SOC 2 |

Each project already maintains its own Hermes Agent fleet:

- `journeyoflife-org/jol-hermes-agents` — agent definitions, MCP servers, RAG
- `Via-Vitae/viavitae-hermes-agents` — orchestration, contracts, security, audit
- `jolarca-dev/jolarca-hermes-agents` — 12 agents in a layered dependency graph

The operator is a single owner-programmer augmented by AI agents. There is no
dedicated operations team. The infrastructure runs on organisation-owned
hardware in a Lithuanian data centre (own power supply), with planned expansion
to Latvia, Estonia, and the remaining EU-27 member states.

### Problem statement

Without a unified architecture:

1. **No cross-project health visibility.** Infrastructure alerts (host down,
   disk full, backup failure) are invisible to project-level agents, and
   project-level failures are invisible to the infrastructure layer.
2. **Duplicated operational tooling.** Each project reinvents deployment,
   monitoring, TLS management, and secret injection independently.
3. **No enforced isolation boundary.** Nothing technically prevents a
   compromised project agent from accessing another project's Art. 9 data or
   PCI-scoped systems.
4. **No central audit trail.** Autonomous AI actions are logged per-project
   with no correlation to infrastructure events.
5. **No approval-gate enforcement.** The distinction between "Hermes may act
   autonomously" and "human must approve" is prose, not machine-enforced
   policy.
6. **Scaling risk.** Journey of Life's 400,000-site monitoring workload, if
   co-located with infrastructure alerting, could delay a datacentre incident
   response.

### Regulatory drivers

- **SOC 2 Type II** CC6.1 (logical access), CC7.2 (monitoring), CC8.1
  (change management).
- **ISO 27001:2022** A.5.3 (segregation of duties), A.8.22 (network
  segregation), A.8.15 (logging), A.8.32 (change management).
- **GDPR** Art. 5(1)(c) (data minimisation), Art. 9 (special categories),
  Art. 25 (data protection by design), Art. 32 (security of processing),
  Art. 44-49 (transfers — mitigated by EU-only residency).

## Decision

### 1. Repository topology

We will operate a **hub-and-spoke** model with strict boundary enforcement:

```
custos-arcae/                              ← CENTRAL INFRASTRUCTURE ORG
├── custos-arcae-control                   ← Hub: server inventory, provisioning,
│                                             patching, infra monitoring, capacity,
│                                             backup, shared execution & audit
├── custos-arcae-hermes-agents             ← Hub: central AI coordination,
│                                             cross-project action policies,
│                                             approval-gate definitions
├── custos-arcae-shared                    ← Hub: versioned Ansible collection +
│                                             Python package (shared roles, filters,
│                                             MCP base classes, audit format)
├── custos-arcae-datacenter                ← Hub: physical facility documentation
├── custos-arcae-control-journey-of-life   ← Spoke: JoL project-ops IaC
├── custos-arcae-control-viavitae          ← Spoke: ViaVitae project-ops IaC
└── custos-arcae-control-jolarca-marketplace ← Spoke: JolArca project-ops IaC
```

Each spoke repository contains its own Ansible roles, playbooks, inventories,
CI workflows, and runbooks — fully independent deployment pipelines. Spokes
import the shared collection from `custos-arcae-shared` at a pinned semantic
version and adopt updates on their own schedule.

Application source code remains in each project's own organisation
(`journeyoflife-org`, `Via-Vitae`, `jolarca-dev`). Control repos never contain
application business logic.

### 2. Server architecture

Each project receives three dedicated VMs on the Proxmox VE cluster:

| VM role | Function | Sizing (minimum) |
| --- | --- | --- |
| `{project}-mcp-server` | MCP protocol endpoint; exposes project-specific tools and resources to Hermes | 2 vCPU, 4 GB RAM, 20 GB disk |
| `{project}-rag-server` | Vector database (Qdrant) + embedding pipeline; project-scoped knowledge store | 4-8 vCPU, 16-64 GB RAM, 200 GB+ SSD |
| `{project}-hermes-server` | Hermes Agent runtime; executes skills, scheduled tasks, subagents | 2-4 vCPU, 4-8 GB RAM, 50 GB disk |

Central services (shared across all projects):

| VM role | Function |
| --- | --- |
| `ca-hermes-server` | Central Hermes: infrastructure monitoring, cross-project alerting, capacity planning |
| `ca-mcp-server` | Central MCP: exposes Proxmox, PBS, Vault-health, Prometheus tools |
| `ca-monitoring` | Prometheus + Grafana + Alertmanager + Loki |
| `ca-vault` | HashiCorp Vault (Community Edition, 3-node Raft HA when cluster size permits) |
| `ca-registry` | Harbor container registry (image scanning, signing, replication) |

Journey of Life additionally receives a **monitoring fleet** (isolated):

| VM role | Function |
| --- | --- |
| `jol-monitor-scheduler` | Redis Streams + APScheduler; dispatches probe jobs |
| `jol-monitor-worker-{1..N}` | HTTP/TLS/DNS probe executors; rate-limited per domain |
| `jol-monitor-db` | TimescaleDB; raw probes (30-day retention), aggregates (1-year), alerts (3-year) |

**Total VM count at full build-out:** ~16-18 (within a 3-4 node Dell PowerEdge
cluster with 256-512 GB aggregate RAM).

MCP and RAG servers are **not consolidated** per project. Rationale: different
resource profiles (RAG is memory/CPU-heavy for embeddings; MCP is network-I/O
lightweight), independent upgrade cycles, and reduced blast radius.

### 3. Trust boundaries and data flow

Five concentric trust zones:

| Zone | Contains | Can access | Cannot access |
| --- | --- | --- | --- |
| 5 — Public internet | External websites, Stripe, GCP, AWS, Bitrix24 cloud | Nothing internal | All internal zones |
| 4 — DMZ / Edge | Reverse proxies, load balancers, public APIs | Zone 3 (own project only) | Zone 1-2 |
| 3 — Application | Project workloads (K8s pods, Django, databases) | Own MCP, own RAG, own DB | Other projects, Zone 1 |
| 2 — Operations | Hermes servers, monitoring, CI runners, Vault, registry | Health metrics from Zone 3; SSH to Zone 1 (short-lived certs) | App source code, user PII, RAG content, DB records |
| 1 — Infrastructure | Proxmox hypervisors, switches, PBS, iDRAC/IPMI | Everything at hardware level | N/A (innermost) |

**Hard isolation rules (machine-enforced):**

- Zone 3 ↔ Zone 3 (cross-project): **BLOCKED** at Proxmox SDN / VLAN level.
  No IP route exists between project VMs.
- Zone 2 → Zone 3: Only MCP protocol port (project-specific tools). No
  arbitrary command execution, no database access, no filesystem access.
- Zone 3 → Zone 2: Only metrics push (Prometheus remote-write) and syslog
  (redacted). No PII in log payloads; enforced by Loki pipeline stages.
- Zone 2 → Zone 1: SSH with Vault-issued short-lived certificates (15-minute
  TTL). No standing keys.
- Bitrix24: Read-only OAuth2 (`crm.*.read` scopes only). Token stored in
  Vault. No write-back without human approval via Hermes policy gate.

**What the central layer receives from projects:**

- Health metrics (CPU, RAM, disk, uptime, request-count, error-rate)
- Alert signals (service down, cert expiring, disk full, anomaly detected)
- Deployment status (version running, last deploy timestamp, rollback state)

**What the central layer NEVER receives:**

- Application source code
- User-facing logs containing PII
- RAG document content (parish records, customer data, product catalogue)
- Database contents or credentials
- Bitrix24 CRM record content
- GDPR Art. 9 special-category data

### 4. Hermes Agent integration model

**Autonomy level:** Autonomous executor within pre-approved boundaries.

**Architecture:**

```
Owner (Hermes Desktop App on Ubuntu 26.04 + Telegram gateway)
    │
    ├──▶ ca-hermes-server (central coordination)
    │        ├── MCP → ca-mcp-server (infra tools)
    │        ├── MCP → Prometheus, Vault-health, PBS API
    │        └── Policy: custos-arcae-hermes-agents/policies/
    │
    ├──▶ jol-hermes-server (JoL project agent)
    │        ├── MCP → jol-mcp-server (parish tools, monitoring tools)
    │        ├── RAG → jol-rag-server (canonical law, parish docs)
    │        └── Policy: jol-hermes-agents/config/ + central approval-gates
    │
    ├──▶ vv-hermes-server (ViaVitae project agent)
    │        ├── MCP → vv-mcp-server (deployment, K8s, API health)
    │        ├── RAG → vv-rag-server (documentation, runbooks)
    │        └── Policy: viavitae-hermes-agents/config/ + central approval-gates
    │
    └──▶ ja-hermes-server (JolArca project agent, 12-agent fleet)
             ├── MCP → ja-mcp-server (marketplace, DB, GKE)
             ├── RAG → ja-rag-server (compliance docs, product catalogue)
             └── Policy: jolarca-hermes-agents/policies/ + central approval-gates
```

**Action-policy enforcement (machine-readable YAML):**

The `custos-arcae-hermes-agents` repository defines two policy files consumed
by all Hermes servers:

- `policies/autonomous-actions.yaml` — actions Hermes may execute without
  approval (service restart after 3× health-check failure, TLS cert renewal,
  log rotation, monitoring-probe schedule adjustment within rate limits).
- `policies/approval-gates.yaml` — actions that ALWAYS require human approval
  regardless of project or context.

**Always-require-approval list (non-exhaustive, enforced by policy):**

1. Production deployments (new versions, rollbacks)
2. Permission / access changes (RBAC, firewall rules, CODEOWNERS)
3. Writes to Bitrix24 CRM
4. Any action mutating GDPR Art. 9 data
5. Capacity expansion with cost implications
6. DNS changes affecting external traffic
7. Backup deletion or retention-policy modification
8. Cross-project data access requests
9. Hermes policy self-modification (agents cannot change their own rules)
10. Vault unseal / seal operations
11. Hypervisor-level changes (Proxmox cluster operations)

**Audit trail:** Every autonomous action is logged to an append-only JSONL
file (`/var/log/hermes/actions.jsonl`) on the executing server, with:
timestamp, agent identity, action name, target, parameters (redacted),
outcome, duration. Central Prometheus scrapes audit-log metrics; Grafana
dashboard shows action frequency and failure rate.

### 5. Shared-code reuse strategy

**Mechanism:** Private Ansible collection (`custos_arcae.core`) + Python
package (`custos-arcae-shared`), consumed via semantic version pinning.

```yaml
# Each spoke repo's ansible/requirements.yml
collections:
  - name: custos_arcae.core
    version: ">=1.0.0,<2.0.0"
    source: git+https://github.com/custos-arcae/custos-arcae-shared.git
```

**Shared collection contents:**

- `roles/hermes_server` — Deploy and configure a Hermes Agent runtime
- `roles/mcp_server` — Deploy an MCP protocol endpoint (Python FastMCP)
- `roles/rag_server` — Deploy Qdrant + embedding pipeline
- `roles/monitoring_agent` — Prometheus node_exporter + Loki promtail
- `roles/tls_certificate` — ACME cert management (Let's Encrypt)
- `roles/vault_agent` — Vault agent for secret injection
- `plugins/filter/` — Custom Jinja2 filters (policy validation, audit format)

**Update SLA:**

- Security patches: all spokes update within 24 hours (emergency change plan)
- Bug fixes: spokes update within 1 sprint (7 days)
- Features: spokes adopt at their own pace (no forced update)

**Rejected alternatives:**

| Approach | Rejection rationale |
| --- | --- |
| Git submodules | Painful UX, detached HEADs, CI complexity, poor developer experience |
| Git subtree | Merge conflicts on update, repository bloat |
| Monorepo | Violates project isolation; CODEOWNERS complexity; single CI blast radius |
| Copy-paste | Guaranteed drift; no version tracking; security patches propagate manually |

### 6. Phased implementation

| Phase | Scope | Duration | Exit criteria |
| --- | --- | --- | --- |
| 0 — Foundation | Central repos, ca-hermes, ca-mcp, monitoring, Vault, VLANs, policies | 2 weeks | Central Hermes reports infra health via Telegram |
| 1 — Journey of Life | JoL control repo, 3 VMs, monitoring fleet (1,200 LT sites), Art. 9 boundary verification | 4 weeks | Monitoring operational; central cannot access JoL RAG |
| 2 — ViaVitae | ViaVitae control repo, 3 VMs, integrate existing agent fleet, deployment pipeline | 3 weeks | Existing agents on dedicated server; isolation verified |
| 3 — JolArca | JolArca control repo, 3 VMs, 12-agent fleet, PCI boundary, GCP Terraform, two-person rule | 4 weeks | All 12 agents operational; PCI isolation verified |
| 4 — LLM independence | GPU server, vLLM deployment, switch from Nous Portal to local inference | Post-GPU (~3 months) | No prompts leave the network |
| 5 — EU expansion | Per-country site template, Latvia, Estonia, data-residency federation | 2027+ | New country deployed from template in <1 week |

Phase 1 is Journey of Life (not ViaVitae or JolArca) because JoL has the
strictest data classification (Art. 9) and the largest operational scale
(400K monitored sites). If the isolation architecture works for JoL, it works
for all projects.

### 7. Journey of Life monitoring fleet design

The ~400,000 EU website monitoring workload is **architecturally isolated**
from infrastructure alerting:

- Separate VLAN (no route to infra management network)
- Separate Prometheus instance (not shared with central monitoring)
- Separate alert routing (JoL Alertmanager → batch digest; central
  Alertmanager → immediate Telegram for infra incidents)
- Resource cgroups on worker VMs (cannot starve infrastructure VMs)

**Rate-limiting parameters:**

| Parameter | Value | Rationale |
| --- | --- | --- |
| Max total requests/second | 200 | Avoid ISP throttling |
| Max requests/minute/domain | 1 | Politeness; avoid being blocked |
| LT sites (1,200) probe interval | 5 minutes | High priority, low volume |
| EU sites (400,000) probe interval | 6 hours | ~18.5 req/s sustained |
| Raw probe retention | 30 days | GDPR Art. 5(1)(e) storage limitation |
| Aggregate metric retention | 1 year | Trend analysis |
| Alert event retention | 3 years | SOC 2 evidence |

**Invariant:** An EU-scale monitoring backlog must never delay a datacentre
alert or production deployment. This is enforced by network isolation, not
by priority queuing alone.

### 8. Bitrix24 CRM integration

- Access level: **read-only** (OAuth2 scopes: `crm.lead.read`,
  `crm.deal.read`, `crm.contact.read`, `task.task.read`).
- Denied scopes: all `*.write`, `user.*`, `disk.*`, `telephony.*`.
- Token storage: HashiCorp Vault (short-lived, 1-hour refresh).
- Data handling: Hermes reads status fields only (deal stage, last activity
  date). Never extracts names, emails, or personal data into RAG or logs.
- Audit: every API call logged (timestamp, scope, record ID — not content).
- Recommendation: self-host Bitrix24 on Lithuanian hardware to eliminate
  GDPR Art. 44-49 transfer concerns entirely.

### 9. LLM provider strategy

| Phase | Provider | Data boundary | Fallback |
| --- | --- | --- | --- |
| Now → ~3 months | Nous Portal (hosted) | Prompts leave network; no PII in prompts (enforced by MCP tool design) | Cached skills; queued cron tasks |
| Post-GPU | Self-hosted (vLLM + open-weight model) | No prompts leave network | Nous Portal as secondary |

Hermes Agent supports provider switching via `hermes model` with no code
changes. The architecture does not depend on a specific LLM provider.

### 10. Technology choices

| Layer | Choice | Rationale |
| --- | --- | --- |
| Hypervisor | Proxmox VE (existing) | Already deployed; KVM+LXC; Ansible-manageable; no licensing cost |
| IaC (servers) | Ansible (existing) | Agentless; declarative; operator expertise; offline-testable |
| IaC (cloud) | Terraform (existing in projects) | GCP/AWS standard; state management; OIDC auth |
| MCP servers | Python (FastMCP) | Native MCP SDK; matches existing stack |
| Vector database | Qdrant | Rust performance; Docker-native; EU-headquartered company; good Python client |
| Monitoring | Prometheus + Grafana + Alertmanager + Loki | Industry standard; self-hosted; no per-node cost |
| Secret management | HashiCorp Vault (CE) | SSH certs; dynamic secrets; audit log; JolArca already uses it |
| Container registry | Harbor (CNCF) | Trivy scanning; Cosign signing; replication; self-hosted |
| Timeseries (monitoring fleet) | TimescaleDB | PostgreSQL extension; SQL familiarity; compression; retention policies |
| Queue (monitoring fleet) | Redis Streams | Simple; fast; sufficient for 200 req/s dispatch |
| VPN / mesh | WireGuard | Kernel-native; fast; JolArca already uses it; no SaaS control plane |
| CI/CD | GitHub Actions (existing) | Already configured; CODEOWNERS integration |
| Backup | Proxmox Backup Server (existing) | Incremental; encrypted; deduplicated |
| OS | Ubuntu 24.04 LTS (server VMs) | 10-year support; PEP 668; Hermes compatible |
| Agent runtime | Hermes Agent (NousResearch, MIT) | MCP-native; self-improving skills; scheduled automations; subagents; multi-platform gateway |

## Alternatives considered

### A. Single monorepo for all projects

Rejected. Violates project isolation (a compromised CI token exposes all
projects). CODEOWNERS complexity grows quadratically. Single CI blast radius.
Incompatible with separate GitHub organisations that already exist.

### B. No central coordination layer (projects stay fully independent)

Rejected. No cross-project health visibility. Duplicated tooling. No enforced
isolation (relies on convention, not architecture). No central audit trail.
Does not satisfy SOC 2 CC7.2 (centralised monitoring).

### C. Commercial platform (Datadog + PagerDuty + Backstage)

Rejected. US-hosted SaaS control planes violate EU data-residency preference.
Per-node/per-user licensing incompatible with single-operator model at scale.
Does not provide AI-agent orchestration. Adds vendor dependency for critical
operational visibility.

### D. Kubernetes-only (no VMs, everything in K8s)

Rejected for infrastructure layer. Proxmox VE manages hypervisors, switches,
and PBS — these are not containerisable. Project application layers (ViaVitae,
JolArca) may use K8s internally, but the control plane and Hermes servers run
as VMs for isolation and simplicity. Kubernetes adds operational complexity
disproportionate to a single-operator team.

### E. Consolidate MCP + RAG into one VM per project

Rejected. Different resource profiles (RAG needs 16-64 GB RAM for vector
indexes; MCP needs 2-4 GB). Coupled restarts during upgrades. Wider attack
surface per VM. With own hardware and Proxmox, VM overhead is negligible —
isolation benefit outweighs ~5 extra VMs.

## Consequences

### Positive

- **Enforced isolation.** Project boundaries are network-enforced (VLAN/SDN),
  not convention-enforced. A compromise in one project's Hermes instance
  cannot propagate to another project or to the infrastructure layer.
- **Single-operator sustainability.** Hermes autonomous actions within policy
  reduce routine operational toil. Approval gates ensure the operator retains
  control over consequential decisions.
- **Unified audit trail.** All autonomous actions are logged in a consistent
  format across all projects, correlatable with infrastructure events.
- **Independent upgrade cadence.** Shared collection with semantic versioning
  allows each project to adopt updates on its own schedule without lockstep
  deployment or cross-project breakage.
- **Regulatory evidence.** Architecture directly maps to SOC 2, ISO 27001,
  and GDPR controls. Compliance mapping is embedded in this ADR, not a
  separate document that drifts.
- **Scaling path defined.** EU expansion, LLM independence, and monitoring
  scale-up have explicit phases with exit criteria.
- **GDPR Art. 9 protection.** JoL's special-category data (religious
  affiliation) is architecturally unreachable from the central layer and
  from other projects.

### Negative

- **VM proliferation.** ~16-18 VMs require Proxmox cluster capacity planning
  and patching. Mitigation: shared Ansible collection automates VM lifecycle;
  Hermes monitors capacity and alerts before exhaustion.
- **Complexity for one operator.** Five trust zones, four Hermes servers,
  three MCP servers, three RAG servers. Mitigation: Hermes itself manages
  routine operations; runbooks cover every change class; the architecture is
  designed to be *operated by AI under human supervision*, not manually.
- **Shared collection is a coupling point.** A breaking change in
  `custos_arcae.core` v2.0 would require coordinated migration. Mitigation:
  semantic versioning; `<2.0.0` pin; deprecation period of 1 quarter before
  any breaking change.
- **Nous Portal dependency (interim).** Prompts traverse a third-party
  network until GPU acquisition. Mitigation: no PII in prompts (enforced by
  MCP tool design — tools return metrics, not user data); Phase 4 eliminates
  the dependency.
- **Phased delivery means partial architecture during rollout.** During
  Phases 0-2, not all projects are onboarded. Mitigation: each phase has
  explicit exit criteria; partial architecture is still safer than status quo
  (no isolation, no audit).

### Neutral

- This ADR does not change the scope of `custos-arcae-control` (see SCOPE.md).
  The new spoke repositories are separate; the hub repo retains its existing
  infrastructure-only scope.
- Existing project Hermes agent repositories (`jol-hermes-agents`,
  `viavitae-hermes-agents`, `jolarca-hermes-agents`) remain authoritative for
  project-specific agent definitions. `custos-arcae-hermes-agents` adds the
  central coordination and cross-project policy layer; it does not replace them.
- The `custos-arcae-datacenter` repository is documentation-only (rack
  layouts, power, cooling, physical access procedures). It contains no
  executable automation.
- Ubuntu 26.04 LTS is referenced as the operator workstation OS. Server VMs
  use Ubuntu 24.04 LTS (current supported release). This will be revisited
  when 26.04 LTS ships.

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC6.1 (logical access security) | Five trust zones with machine-enforced boundaries; Vault-issued short-lived SSH certs; no standing access to production |
| SOC 2 CC6.7 (third-party access) | LLM provider strategy defines data boundary per phase; Nous Portal interim has no-PII constraint; Phase 4 eliminates third-party inference |
| SOC 2 CC7.2 (system monitoring) | Central Prometheus + Grafana receives health from all projects; Hermes alert-router correlates cross-project events |
| SOC 2 CC8.1 (change management) | Approval-gate policy (machine-enforced); change plans required for production; two-person rule for JolArca |
| ISO 27001 A.5.3 (segregation of duties) | Hermes cannot approve its own policy changes; approval gates separate agent from owner |
| ISO 27001 A.5.34 (privacy / PII protection) | Art. 9 data architecturally unreachable from central; Bitrix24 read-only; no PII in logs crossing zone boundaries |
| ISO 27001 A.8.2 (privileged access rights) | Vault SSH certs with 15-min TTL; no shared accounts; per-agent identity tags |
| ISO 27001 A.8.15 (logging) | Append-only JSONL audit on every Hermes server; central scrape; 3-year retention for security events |
| ISO 27001 A.8.22 (network segregation) | Proxmox SDN / VLAN isolation between projects; monitoring fleet on separate VLAN |
| ISO 27001 A.8.24 (use of cryptography) | Vault for all secrets; TLS 1.3 for all inter-zone communication; WireGuard mesh |
| ISO 27001 A.8.32 (change management) | Shared collection semantic versioning; spoke repos pin versions; emergency patch SLA |
| GDPR Art. 5(1)(c) (data minimisation) | Central layer receives metrics only, never content; raw probe retention 30 days |
| GDPR Art. 5(1)(e) (storage limitation) | Explicit retention schedule per data class (30d / 1y / 3y) |
| GDPR Art. 9 (special categories) | JoL RAG and DB on isolated VLAN; no route from central or other projects |
| GDPR Art. 25 (data protection by design) | Isolation is architectural (VLAN), not procedural (policy document) |
| GDPR Art. 32 (security of processing) | Encryption in transit (TLS 1.3, WireGuard) and at rest (Vault transit, PBS encryption) |
| GDPR Art. 44-49 (transfers) | EU-only data residency; self-hosted Bitrix24 recommended; Phase 4 eliminates US LLM dependency |
| PCI-DSS SAQ-A (JolArca) | Payment boundary isolated; Stripe-hosted checkout; no card data touches Hermes or MCP servers |

## Open questions (implementation-time; non-blocking to acceptance)

> **Acceptance note (2026-12-22, owner):** the architectural ruling is **accepted**; the questions below are reclassified as **implementation-time decisions that do not block acceptance**. They remain to be settled in the relevant change plans / follow-up ADRs. Several are already materially informed by verified estate facts (e.g. `prox01` = Dell R640, asset_id `JBJ1BW2`); the "~16-18 VM" figure is a planning placeholder for the agent-isolation argument only, **not** capacity sizing.

| # | Question | Blocks phase |
| --- | --- | --- |
| 1 | Is Bitrix24 self-hosted or cloud (bitrix24.com)? Determines GDPR transfer analysis. | Phase 1 |
| 2 | Current Proxmox cluster: how many hosts, total RAM? Determines VM capacity. | Phase 0 |
| 3 | Should `ca-hermes-server` and `ca-mcp-server` be one VM or two? | Phase 0 |
| 4 | JoL 400K EU sites: static domain list or dynamic discovery? Determines scheduler design. | Phase 1 |
| 5 | JolArca GCP 10%: migrate to own hardware or keep hybrid? Determines Terraform scope. | Phase 3 |
| 6 | AWS Terraform workloads: which projects, what purpose? | Phase 0 |
| 7 | Shared collection: private Galaxy server or direct Git consumption? | Phase 0 |
| 8 | Ubuntu version confirmation: 24.04 LTS for servers, 26.04 for workstation? | Phase 0 |

## Review

Next review due: **2027-11-25** (or upon Phase 3 completion, whichever is
earlier). At review, confirm:

- All phases delivered or explicitly deferred with rationale.
- Isolation boundaries verified by penetration test at each phase exit.
- No cross-project data leak detected in audit logs.
- Hermes autonomous-action failure rate < 1% (else tighten policy).
- Shared collection at v1.x with no breaking-change pressure.
- Open questions resolved or re-scoped.
- Technology choices still valid (Qdrant, Vault CE, Harbor licence status).
