# HERMES-first control-plane hardening sprint (30–50 working days)

> **This is a roadmap, not a change plan.** It authorises no change by itself.
> Every production-affecting task below must spawn its own
> `docs/change-plans/YYYYMMDD-<slug>.md` (and runbook/ADR where required) before
> execution. See [`README.md`](README.md) for the convention and
> [`AGENTS.md`](../../AGENTS.md) §6 for the change-plan rule.

## 0. Identification

| Field | Value |
| --- | --- |
| Roadmap ID | `2026-12-17-hermes-first-sprint` |
| Title | HERMES-first control-plane hardening sprint |
| Owner role | `platform-leads` (programme owner) |
| Filed | 2026-12-17 |
| Status | Draft |
| Planning window | 30–50 working days from authorisation |
| WIP cap | **2 concurrent workstreams** (solo-executor capacity is the binding constraint) |
| Base branch | stacked on `docs/scope-and-adr-governance` → `feat/country-first-inventory` (see §10 merge reality) |

## 1. Purpose & scope

Bring the central `ca-*` control plane (`ca-hermes-server`, `ca-mcp-server`,
`ca-monitoring`, `ca-vault`, `ca-registry` — defined in
[ADR-0002](../adr/0002-multi-project-architecture.md) and
[ADR-0005](../adr/0005-layered-ownership-map.md)) to a hardened, auditable
state before any autonomous agent is granted a write path or a second
organisation is connected.

**In scope (as planning/index):** containment of the current exposure, the
hardening gates that must pass before capability is added, and the ADR/SCOPE
corrections the sprint depends on.

**Explicitly out of scope:**
- Any production device mutation — those happen only via spawned change plans.
- Guest/VM *definitions* and application workload (SCOPE "Runtime workloads");
  this roadmap plans the *hardening gates*, not the guest build.
- Secrets themselves (SCOPE "Secrets themselves") — referenced by name only.
- `jol-control` (that spoke owns `journeyoflife-org` GitHub governance only;
  an estate-wide programme does not belong there — SCOPE criterion 5).

## 2. RACI + reviewer risk acceptance

> GDPR: **roles, not people.** Individual attribution lives in Git signatures
> and PR reviews.

| Role | Assignment |
| --- | --- |
| Responsible (does the work) | `platform-leads` (solo owner-operator) |
| Accountable (owns the outcome) | `platform-leads` |
| Consulted | `security-reviewers`; the Hermes agent tier (as tooling, not approver) |
| Informed | Site teams (`site-lt-vilnius`); auditor (post-hoc) |

**Risk acceptance — no independent reviewer (R-A).** The estate is operated by
a single owner-role. CODEOWNERS + required review cannot yield a genuine
second-party approval, so merges proceed under the solo-owner gate. This is
accepted with the **human-in-the-loop compensating control**: every capability
that could act on production is behind an explicit approval gate that a human
must open, and every `Done (evidenced)` row carries an artefact a later auditor
can re-check. Confirm the *actual* branch-protection state on live GitHub before
relying on any merge-block assumption — [`.github/CODEOWNERS`](../../.github/CODEOWNERS)
lines 7-9 state the team slugs are placeholders and AGENTS §5.1 records that
the GitHub human layer is **not verifiable from the repository**.

## 3. Stop conditions (halt rules)

Halt the sprint and escalate to `security-reviewers` if any of the following is
true:

- A containment task in Sprint 0 cannot be evidenced within its day budget.
- The approval-gate denial test (§5, gate G1) does **not** deny-and-log an
  autonomous write attempt.
- The cross-tenant RAG zero-result test (§5, gate G2) returns **any** row from
  another tenant.
- Any task would require committing a secret, personal data, or an invented
  hostname / `asset_id` / IP / serial (AGENTS §1).
- A production device change is requested without an approved covering change
  plan.

## 4. Timeline (Mermaid gantt — text, diffable)

```mermaid
gantt
  title HERMES-first sprint (WIP cap 2)
  dateFormat  YYYY-MM-DD
  section Sprint 0 containment (Days 1-5)
  S0-1 Privatise hermes-agents repo          :s01, 2026-12-18, 1d
  S0-2 Vault recovery keys to offline custody :s02, after s01, 1d
  S0-3 Loki audit store to WORM target        :s03, after s02, 1d
  S0-4 Harbor Cosign verification enforced    :s04, after s03, 1d
  S0-5 MCP token scoped to PVEAuditor         :s05, after s04, 1d
  section Gates
  G1 Approval-gate denial test                :g1, after s05, 1d
  G2 Cross-tenant RAG zero-result test        :g2, after g1, 1d
  G3 ca-* host-split placement decision       :g3, after g1, 2d
  section Workstreams (Days 6-50)
  W1 Vault/Registry/Monitoring hardening      :w1, after g2, 10d
  W2 MCP token + approval gate                :w2, after g1, 8d
  W3 RAG tenant-binding code fix              :w3, after g2, 6d
  W4 ADR/SCOPE corrections                    :w4, after g3, 4d
  W5 ca-* host-split placement                :w5, after g3, 6d
```

## 5. Gate dependency map (Mermaid flowchart — the blocking gates)

The gates matter more than the dates: capability is added only *after* the
corresponding denial/isolation test passes.

```mermaid
flowchart LR
  TokenScoped[S0-5 MCP token scoped to PVEAuditor] --> WriteGate[G1 Approval-gate denial test passes]
  WriteGate --> WriteTool[May add MCP write tool]
  RAGFix[W3 RAG tenant_id bound to principal] --> ZeroTest[G2 Cross-tenant zero-result test passes]
  ZeroTest --> SecondOrg[May connect 2nd organisation]
  HostSplit[G3 ca-* split across >=2 nodes decided] --> Deploy[ca-* control plane goes live]
```

## 6. Sprint 0 (Days 1–5) — immediate containment

| ID | Task | Status | Evidence | Control (SOC2 / ISO / GDPR) | Risk-ref |
| --- | --- | --- | --- | --- | --- |
| S0-1 | Flip `custos-arcae-hermes-agents` repository to private | **Done (evidenced)** | Verified 2026-12-19: `gh api -X PATCH …/custos-arcae-hermes-agents -f private=true` → `visibility public→private`, `private false→true`, rc=0 (owner-authorized; before/after captured) | SOC 2 CC6.6; ISO A.8.20 | R5 |
| S0-2 | **Create-on-deploy** (ca-vault not yet deployed — verified on `hv02` 2026-12-19): at Vault init, write unseal/recovery key shares **directly to offline custody** so no on-host copy persists; never leave `vault-init*` output on the guest or any Proxmox node | Not started | Offline key-custody note (location + share/quorum counts only — **no secret in repo**); removal of any on-host copy is a separate approved step | SOC 2 CC6.1; ISO A.8.18 | R1 / R7 |
| S0-3 | Point the Loki chunk/index store at an **S3 Object-Lock (Compliance mode) bucket** — NOT the PBS datastore `pbs-store`, which gives access control, not cryptographic WORM (root can unprotect+delete) | Not started | Deletion-attempt test: denial of DeleteObject/overwrite within the retention window, captured at `evidence/<date>-loki-worm-deletion-denial.txt` | SOC 2 CC7.2; ISO A.8.15; GDPR Art. 33 | R7 |
| S0-4 | **Create-on-deploy** (ca-registry/Harbor not yet deployed — verified on `hv02` 2026-12-19): provision Harbor with Cosign signature verification enforced for every project from the start | Not started | Harbor policy capture + unsigned-image denial test (deployment must be denied) | SOC 2 CC7.1; ISO A.8.24 | R7 |
| S0-5 | Create a least-privilege MCP→Proxmox API token (`mcp@pve` user with `--privsep 1`, role `PVEAuditor`); do **not** let `ca-mcp-server` use `root@pam` | Not started | **Verified 2026-12-17 on `hv02`**: no such user/token exists — `/etc/pve/user.cfg` lists only `root@pam`, zero tokens; correct command is `pveum user token list <userid>` (the earlier `pveum token list` was invalid syntax). This is therefore a **create-on-deploy** task, not a re-scope | SOC 2 CC6.3; ISO A.8.18 | R2 |
| S0-6 | Run the approval-gate denial test (autonomous write must be denied **and** logged) — gate **G1** | Not started | Denial log from the gateway | SOC 2 CC6.1; ISO A.8.2 | R2 / R3 |
| S0-7 | Run the cross-tenant RAG zero-result test — gate **G2** | Not started | Zero-result test output | GDPR Art. 5(1)(f) / 25; SOC 2 CC6.1 | R4 |

> **Physical placement TODO.** The Proxmox node(s) and PBS target that host
> `ca-vault` / `ca-monitoring` / the WORM store are **not yet bound to inventory
> `asset_id`s** in this repository. Do not invent them: mark
> `TODO(platform-leads): <asset_id / node>` and resolve via the §7 W5 host-split
> decision and a spawned change plan before execution (AGENTS §1.5).

> **WORM ≠ PBS (verified 2026-12-19).** pbs01 has a single datastore (`pbs-store`)
> and PBS snapshot `protect` is an access control, not a retention clock — an
> authenticated admin can still delete. Audit-grade immutability for S0-3
> therefore requires an S3-compatible bucket with Object Lock in Compliance mode
> (+ legal hold); the deletion-attempt test (an actual denial) is the evidence gate.

**Sprint 0 exit criterion:** all seven rows are `Done (evidenced)` with a
non-empty `Evidence` cell. If any row is `Blocked`, the dependent gate in §5
cannot open and the sprint halts per §3.

## 7. Workstreams (Days 6–50) — same column schema

| WS | Workstream | Key gates / deliverables | Control mapping |
| --- | --- | --- | --- |
| **W1** | Vault / Registry / Monitoring hardening | WORM evidence retained; Harbor enforcement sustained; Vault key custody documented | SOC 2 CC7.2 / A1.2; ISO A.8.13 / A.8.15; GDPR Art. 33 |
| **W2** | MCP token + approval gate | `PVEAuditor` scope held; default-deny write gate; hermes-only reachability | SOC 2 CC6.1 / CC6.3; ISO A.8.18 / A.8.2 |
| **W3** | RAG tenant-binding code fix | `tenant_id` bound to principal; cross-tenant zero-result test green | GDPR Art. 5(1)(f) / 25; SOC 2 CC6.1 |
| **W4** | ADR / SCOPE corrections | Close ADR-0002 Q#3 ("one VM or two") as a recorded decision; correct any SCOPE row the sprint invalidates; note single-node `ca-vault` risk with a review date | ISO A.5.8; SOC 2 CC8.1 |
| **W5** | `ca-*` host-split placement decision | Decision recorded **before** deployment: vault+monitoring separated from hermes+mcp across ≥2 nodes | SOC 2 A1.1 / CC6.6; ISO A.8.20 / A.8.22 |

Each workstream row, when executed, follows the same `Status | Evidence |
Control | Risk-ref` discipline as Sprint 0 and spawns the change plans listed in
§9.

## 8. Definition of Done (per row)

A row is `Done (evidenced)` **only** when all of the following hold:

- `Evidence` resolves to a PR link, a command-output file, or a restricted
  evidence-store reference — **never** a pasted secret (AGENTS §1.1).
- The `Control` cell is populated (the plan *is* the control map).
- If the item was deferred, a `Risk-ref` points to a risk-register entry with an
  owner role and a review date.
- Any production-affecting step has an approved covering change plan under
  `docs/change-plans/` and, where a device mutates, a runbook.

Completion percentage is **derived** from the `Status` column, never
hand-maintained; `git log docs/roadmaps/2026-12-17-hermes-first-sprint.md` is
the auditable burn-up record (ISO A.5.8; SOC 2 CC8.1). No external Jira/Notion
board — it is unversioned, unreviewable, and lost on host failure.

## 9. Index of artefacts this roadmap spawns

The roadmap is an **index**, not a duplicate (SCOPE criterion 5). It owns no
decision that another system of record already owns; it links to them.

| Artefact | Type | Owner | Status |
| --- | --- | --- | --- |
| [ADR-0002](../adr/0002-multi-project-architecture.md) Q#3 close (hermes/mcp one VM or two) | ADR addendum | `platform-leads` | Not started |
| `ca-*` host-split placement (W5) | ADR (new) | `platform-leads` + `security-reviewers` | Not started |
| Vault key custody + WORM target (S0-2 / S0-3) | change plan + runbook | `security-reviewers` | Not started |
| Harbor Cosign enforcement (S0-4) | change plan | `security-reviewers` | Not started |
| Create least-privilege MCP→Proxmox token (S0-5; none exists on `hv02` yet) | change plan | `virtualisation-owners` | Not started |
| Approval-gate denial test (S0-6 / G1) | runbook + evidence | `security-reviewers` | Not started |
| RAG tenant-binding fix (W3 / G2) | change plan (code) | `platform-leads` | Not started |
| Repository visibility classification rule (S0-1) | hub policy note / ADR | `security-reviewers` | Not started |

## 10. Merge reality (documented, not hidden)

- This roadmap is committed on `docs/hermes-first-sprint-roadmap`, **stacked on**
  `docs/scope-and-adr-governance` → `feat/country-first-inventory`. It must be
  PR'd against that stack, **not** `main`: `main` is still the empty bootstrap
  (`c4d9eac`), so a `main`-based diff would drag in the entire unmerged baseline.
- [`validate.yml`](../../.github/workflows/validate.yml) triggers on
  `pull_request: branches: [main]`, so a **stacked PR runs no CI** ("no checks
  reported"). Authoritative validation arrives only once the baseline stack lands
  on `main` and this PR is retargeted. Record that reasoning on the PR.
- The change-plan guard does **not** fire on this PR: it touches only
  `docs/roadmaps/**` (+ a CHANGELOG line), never `inventories/production/**`.
- Merging is subject to the solo-owner gate (§2, R-A). Do **not** self-merge
  (AGENTS §1.4); the human-in-the-loop compensating control applies.

## 11. Risk register (referenced by Risk-ref above)

| Ref | Risk | Disposition | Review date |
| --- | --- | --- | --- |
| R1 | Vault recovery keys reachable from a control-plane guest | Contain (S0-2) | TODO(platform-leads) |
| R2 | Over-privileged Proxmox API token enables autonomous write | Contain (S0-5) + gate (G1) | TODO(platform-leads) |
| R3 | Approval gate fails to deny an autonomous write | Halt (§3); no write tool until G1 green | TODO(platform-leads) |
| R4 | RAG returns cross-tenant data | Halt (§3); no 2nd org until G2 green | TODO(platform-leads) |
| R5 | Public repo exposes management-network / segmentation detail | Contain (S0-1) | TODO(platform-leads) |
| R7 | Audit log / image supply chain not immutable or verified | Contain (S0-3, S0-4) | TODO(platform-leads) |
