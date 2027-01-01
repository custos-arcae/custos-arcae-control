# ADR-0016: A self-hosted governance gate for the private end-state

| Field | Value |
| --- | --- |
| Status | Accepted — acceptance is evidenced by the **non-author** approving review recorded on its acceptance PR (the ADR-0015 §2.2 pattern). Every factual correction this acceptance depends on landed in the same change, because `docs/adr/README.md` §Conventions permits editing an accepted ADR only to change its `Status` line; see *Acceptance corrections*. |
| Date | 2026-12-29 |
| Deciders | `platform-leads` (decision), `virtualisation-owners` (execution), `security-reviewers` (change-plan approval) |
| Depends on | ADR-0002 (multi-project architecture), ADR-0005 (layered ownership map), ADR-0006 (`ca-*` host-split placement), ADR-0007 (visibility classification), ADR-0009 (evidence tamper-evidence posture), ADR-0015 (standing non-author reviewer) |
| Related | Hub issue **#63** (dated control-state record, 2026-12-29), `AGENTS.md` §1.2/§1.4/§5.1/§6/§8, `docs/runbooks/commission-dell-host.md`, `docs/change-plans/template.md` |
| Review due | 2027-02-04 — moved forward from the draft's 2027-06-29 at acceptance, because a review dated *after* this record's own binding deadline cannot police it. Interim checkpoint: the §2 C1–C5 spike outcome is due on the record by **2027-01-21**. |
| Owner rulings (2026-12-29) | **R1** — `prox01` is **not** available to this programme; it is a single-node Proxmox host reserved for Journey Of Life (`journeyoflife-org`). **R2** — at launch of the three projects and `custos-arcae` — **about 30 working days** out, counted **2027-02-11** — **every repository becomes private and stays private**; "public + gated" is a bounded interim, not the posture. Full text in **§0**. |

---

## Context

### 1. Two accepted rules cannot both be true on the current platform

`ADR-0007` §2 classifies this hub and the tenant spokes as **Private**. `ADR-0015` §3 requires
**machine-enforced** review gating (approving review + required status checks) as the repository-guard
layer of `AGENTS.md` §5.1.

Measured on 2026-12-29 against the live org (`plan=free`, two seats), after all four control repos were
made private:

| Probe | Public repo (`custos-arcae-control`, before flip) | Same repo, private (after flip) |
| --- | --- | --- |
| `GET .../branches/main/protection` | `200`; approvals=1, code-owner required | **`403`** "Upgrade to GitHub Pro or make this repository public to enable this feature." |
| `GET .../rulesets` | `200` (empty list) | **`403`**, same message |
| Open PR, zero approvals | `REVIEW_REQUIRED` | `reviewDecision=""`, mechanically mergeable |
| Pending code-owner review requests | present | **cleared** |

The official plan matrix lists these as **public-repository** features on GitHub Free, available for
private repositories only from the GitHub Team tier upward: protected branches, required pull request
reviewers, multiple pull request reviewers, **team pull request reviewers**, **code owners**, scheduled
reminders, and repository rulesets. This is not one missing setting — it is the whole mechanism
`AGENTS.md` §5.1 and `ADR-0015` were written against. On this plan "private" and "gated" are mutually
exclusive, and "private" additionally means `CODEOWNERS` becomes a file the platform no longer interprets.

The last table row is the sharper half of the finding: the flip removed the *trigger* that notifies the
reviewer, not merely the enforcement. Re-measured on PR **#64**: a team review request returns **HTTP 200
with `requested_teams: []`** — silently discarded — while the individual request lands. An API call that
succeeds without doing the thing is the failure mode this estate keeps hitting.

### 2. This also explains the 2026-12-19 control that vanished by itself

`ADR-0015` §2 records that protection applied and verified on 2026-12-19 was found **absent** on
2026-12-28 with no human edit and no recoverable cause. That gap now has an explanation: a public→private
visibility change on this plan **deletes** protection rules rather than hiding them — when the hub was
public again on 2026-12-28 (`repo updated_at=2026-12-21T14:19:13Z`) the read returned `404 Branch not
protected`, not a permissions error. No actor removed the control; a plan limitation did, silently, in the
permissive direction. Any future control on this platform must be re-read after every settings change,
because the platform can revoke it without an audit event.

### 3. Ground truth on the proposed target, measured 2026-12-29 (read-only)

> **Superseded in part by §0 R1 (2026-12-29):** the owner ruled that `prox01` is reserved for Journey Of Life
> and is not available to this programme. The measurements below remain accurate as observations of the node;
> they no longer describe the chosen destination.

`inventories/production/lt-vilnius-01/host_vars/prox01.yml` (`role: ca-control-plane-host`, Dell PowerEdge
R640, `memory_gib: 93`, `clustered: false`, PVE 9.2.2). Live probe of the node:

| Fact | Measured value | Consequence for this decision |
| --- | --- | --- |
| Guests | **only** VMID `9010 tpl-ubuntu2404`, stopped | `prox01` is idle; no `ca-*` guest is deployed anywhere yet |
| Containers | none | no address contention on the management bridge |
| RAM | 5 GiB used of 93, **87 GiB available** | capacity is *not* the blocker for two small guests |
| Disk | `local-zfs` 428 GiB free, `vmdata` ~7,006 GiB free | ample for repositories |
| Backup target | storages are `isostore`, `local`, `local-zfs`, `vmdata` — **no PBS remote** | a system of record would start with **zero** backup or restore path |
| Load / uptime | 0.08, up 5 days | node is healthy and quiet |

Three further measured facts constrain the design:

- **Template `9010` has no cloud-init drive** (`qm config 9010 | grep -c cloudinit` → `0`) yet declares
  `agent: enabled=1`. That combination is precisely what stranded the previous guest built from it: the
  clone booted, never acquired an address, and never opened a guest-agent channel. Cloning the forge or
  its runner from this template reproduces the failure.
- Commits on `main` are **mostly** signed, and mostly verifiable here — not uniformly unverifiable. Measured
  on 2027-01-01 at `origin/main` = `b67490be` with `git log --format='%G?' origin/main | sort | uniq -c`
  (176 commits): **110 `G`** (good signature, key present), **64 `E`** (signature present, not checkable on
  this workstation), **2 `N`** (**no signature at all**). The first draft stated the value was `E` throughout;
  that was wrong in both directions — most signatures do verify here, and two commits carry none.
  The unsigned pair is `c4d9eac` (repository bootstrap, 2026-11-25) and `8124d44` — **ADR-0014's own landing
  commit**, 2026-12-28 — a deviation from §6.3 ("unsigned work is rebased or squashed before merge") that is
  recorded here rather than absorbed. The `E` population splits by committer identity: 53 commits carry a Git
  author name that differs from the canonical one only by an added salutation, and 11 carry the standing
  reviewer's account name — i.e. two signing keys are absent from this workstation's keyring, so those 64
  commits cannot be verified locally at all. Names are deliberately not reproduced here (`AGENTS.md` §1.6;
  `docs/adr/README.md` §Conventions). That split bears directly on **C7** ("two accounts, distinct identities
  … provably different"): publishing one key per identity, and one canonical author name per account, are
  prerequisites to claiming C7 rather than part of the spike itself. Signed history remains the part of the `ADR-0009`
  evidence posture that **does** migrate with `git`. Approvals, review comments and check results are platform
  metadata and **do not** — they are lost on cut-over unless exported deliberately.
- Private repositories draw on the org's **$12 USD monthly included compute** instead of the free
  hosted-runner allowance granted to public repositories. CI capacity is therefore now a finite shared
  budget, and a budget that runs dry stops checks reporting — which, with no required checks configured,
  nothing observes.

## Decision

**Adopted by the owner as a `platform-leads` ruling.** The adoption takes effect on the date the
non-author approving review lands on this acceptance PR: that review *is* the evidence
(`ADR-0015` §2.2), so the effective date is its `submitted_at`, read back from `pulls/<n>/reviews` —
**not** the drafting date 2027-01-01 carried by the *Acceptance corrections* heading below. Acceptance
makes the route in this record authoritative and puts §6's compensating controls in force; it authorises
**nothing** operational — see *Acceptance ≠ execution*.

### 0. Owner rulings of 2026-12-29 (authoritative; they bound everything below)

The first draft of this ADR named `prox01` as the forge host. The owner overruled that on 2026-12-29 and
fixed the end-state. Both rulings are recorded here so they are not re-litigated by a later reader or
agent. Where anything below conflicts with R1 or R2, **this section governs**.

**R1 — `prox01` is not available to this programme.** Owner statement, 2026-12-29: *"nothing can be done on
the server `prox01`; it is intended only for Journey Of Life"* — a single-node Proxmox cluster serving
`github.com/journeyoflife-org`. Every mention of `prox01` in the rest of this record therefore means
**"the forge host, to be decided"**. No substitute host is named here, because none exists to name; naming
one would breach `AGENTS.md` §1.5.

Ground truth measured on `prox01` the same day, so the ruling rests on observation and not on memory:

| Probe | Result |
| --- | --- |
| `pveversion` | **`pve-manager/9.2.2`**, kernel `7.0.2-6-pve` |
| `hostname` | `prox01` |
| `qm list` | one guest only: `9010 tpl-ubuntu2404`, **stopped** |
| `pct list` | zero containers |
| `pvecm status` | no cluster membership (standalone node) |

**Recorded discrepancy, unresolved on purpose:** the owner's statement gives *Proxmox 9.3.1*, while the node
reports **9.2.2**; `pve-prod-hv03` is the estate node running 9.3.1. Neither figure is adopted here as fact
about `prox01`'s intended state — re-read the node before any planning that depends on its patch level.

**A consequence R1 creates, flagged rather than fixed:** `inventories/production/lt-vilnius-01/host_vars/prox01.yml`
asserts a control-plane role for this node, and a `ca-vault` guest (VMID 400) was previously cloned onto it
and has since been removed. Under R1 that inventory assertion is in conflict with the ruling. This ADR does
**not** edit it — `inventories/production/**` is a different change class and requires its own change plan —
but records correcting or re-homing it as a required follow-up for `platform-leads`.

**R2 — privacy is the permanent end state; "public and gated" is the bounded interim.** Owner statement,
2026-12-29: at launch of the three projects and `custos-arcae` — **about 30 working days** out — **all
repositories will be private**. Read against §1's plan matrix, this inverts the direction of the deviation
recorded in hub issue **#63**:

| | Before R2 | After R2 |
| --- | --- | --- |
| Permanent posture | private, gate mechanism undecided | **private, and the gate must work on private repositories** |
| Interim posture | public + gated, treated as an open-ended deviation | public + gated, **expiring at launch** |
| Interim length | "until cut-over" | **until launch: 2027-02-11** — the 30th working day counted from 2026-12-29 (Mon–Fri, excluding the Lithuanian holidays 2027-01-01 and 2027-01-06 that fall inside the window). The owner's wording was "about 30 working days", so this date is a *counting of the owner's estimate*, not a date the owner fixed: if launch moves, the interim moves with it and never beyond it |
| §7 option (b), "return the gated repositories to public" | available indefinitely | **unavailable from launch onward**; usable only as a pre-launch expedient |

Two requirements follow mechanically, and neither is optional:

1. The gate must be **live and proven before launch**, not "eventually". Whichever route is taken — a paid
   tier that protects private repositories, or a self-hosted forge on a host chosen under R1 — the phases in
   *Migration sequence* must complete inside that window.
2. Because R1 leaves **no host** for the forge, the paid tier is the only route that can be executed inside
   the window without commissioning a machine first. Stating that is a recommendation about sequencing, not
   a decision about money: the owner has declined hiring on cost grounds, and a plan tier is a different
   order of expense. The decision stays with `platform-leads` and is due in §7.

### 1. Governance gating moves to a self-hosted forge; GitHub becomes a mirror

Stand up a self-hosted forge **on the host decided under §0 R1 — not on `prox01`** — holding the authoritative
repositories, protected branches and review workflow for `custos-arcae-control` and the three
`custos-arcae-control-*` spokes. After cut-over, GitHub is a **read mirror** (or is retired) and no part of
`AGENTS.md` §5.1's machine layer may depend on a GitHub plan tier. Until cut-over, the compensating controls
in §6 apply. If no host can be decided in time for §0 R2's launch date, this ADR's route is not abandoned in
silence: §7's option (a) is executed instead, on the record.

**Software selection is not decided here.** `Forgejo` and `Gitea` are the candidates; the choice is made
by the §2 spike and recorded in the change plan. This ADR deliberately does not assert capability claims
about either product — see §2.

### 2. Capability proof precedes migration (blocking)

No repository may become authoritative on the forge until each row below is **demonstrated on the deployed
instance** and the evidence is attached to the change plan. A capability cited from documentation, release
notes or this ADR is not a capability.

| # | Required capability | Pass condition |
| --- | --- | --- |
| C1 | Protected branch on a **private** repository | an unreviewed PR cannot be merged by an account with write/admin access |
| C2 | Required approving review count = 1, **non-author** | the author cannot self-approve; a self-review attempt fails |
| C3 | Code-owner or team-scoped required reviewer | approval from `security-reviewers`/`platform-leads` equivalent satisfies C2; auto-request fires on PR open |
| C4 | Required status checks by exact name, **pending blocks merge** | a PR whose check has not reported cannot merge (the GitHub lesson: a required-but-absent check must not silently pass) |
| C5 | Block force-push and branch deletion on `main` | attempted force-push is rejected by the server |
| C6 | Commit-signature verification exposed in the UI/API | `ADR-0009` posture survives the move |
| C7 | Two accounts, distinct identities, no shared credential | author and reviewer are provably different, as in `ADR-0015` §1 |
| C8 | Programmable via CLI/API from the workstation | the flows in this repo (PR open, review request, readback) remain scriptable and verifiable |
| C9 | Server-side hook or scheduled job able to emit a signed daily ref manifest | §5 drift detection is possible |

If **C1–C5** cannot be satisfied by either candidate, this ADR fails and §7's expiry branch executes: buy
the plan tier that supports private-repository protection, or return the gated repositories to public. That
outcome must be recorded, not quietly abandoned.

### 3. Placement and the fault-domain honesty problem

*(Read with §0 R1: the host discussed below is **the forge host to be decided**, not `prox01`.)*

`ADR-0006` requires the `ca-*` guests to be split **by trust role across at least two nodes**, with
`ca-vault`+`ca-monitoring` (trust anchor) separated from the agent runtime. `host_vars/prox01.yml` records
that the estate is currently operating under **ADR-0006 option (b)** — a single interim `ca-*` node until a
second R640 exists. This ADR inherits that deferral and does not resolve it.

Within that constraint, the separation that *is* achievable, and is mandatory here:

- **`ca-forge`** — holds the repositories, branch protection, review records. Trust-anchor class. Needs
  backup above all else.
- **`ca-ci-runner`** — executes pipeline code **from pull requests**, i.e. from a partly untrusted source.
  Execution-tier class. It must be a **separate guest**, with **no** Proxmox, PBS, Vault or iDRAC
  credentials, no SSH key able to reach `prox01`/`hv02`/`pbs01`, and egress restricted to what a build
  needs.

This matters because the forge's CI replaces GitHub-hosted runners, which today sandbox repository code
outside the estate network. Self-hosting moves that execution **inside** the management network: from
cut-over onward, accepting a PR becomes equivalent to running code on estate hardware. The runner isolation
above is the control that keeps that statement false, and it is exactly the kind of control that is easy to
skip under time pressure. If the isolation cannot be built, CI must stay off the forge (§7 fallback: forge
for review/gating only, checks run out-of-band and reported by API).

`ca-forge` and `ca-ci-runner` extend the five-service `ca-*` enumeration in `ADR-0002`. This ADR does **not**
edit that accepted record; it extends it, and where the two conflict for these two services, this ADR
governs. The `ADR-0003` host-naming grammar applies; no hostname, VMID or address is assigned here.

### 4. The repository of record must survive its own hypervisor

An owner decision of 2026-12-22 requires the IaC control plane to live on hardware that survives a Proxmox
loss; the dedicated physical host for it **does not exist yet** (no verified hostname, address or asset id —
none is invented here). Putting the system of record in a guest on any Proxmox node therefore conflicts with
that direction until the physical host arrives, and after §0 R1 `prox01` is not an available node at all. The
interim resolution is a **decoupled mirror**, which must exist before cut-over, not after:

- A bare `git clone --mirror` of every authoritative repository on the **workstation**, plus storage on the
  host chosen under §0 R1 that is **not** the forge guest's own dataset, refreshed at least daily.
- A **PBS remote configured on that host and one proven restore** of the `ca-forge` guest before any
  repository is cut over. The node originally named here (`prox01`) was measured to have no backup target at
  all; the substitute must not start from the same gap. "System of record with no backup" is not an
  acceptable steady state, even briefly, and even though the mirror above partially covers it.
- Recovery order stated plainly in the runbook: if the forge's host dies, the estate is repaired **from the
  mirror**, not from the forge.

### 5. Drift detection replaces the deleted enforcement

While no server-side gate exists, and after the gate moves, the estate keeps an independent check that
`main` has not been rewritten:

- **Signed daily manifest** produced outside the forge: for every repository, every protected ref and its
  commit SHA, written to the evidence store, hash-chained to the previous day's manifest per `ADR-0009`.
- **Compare against the mirror.** Any SHA on the live forge that is absent from the mirror, or any manifest
  gap, is treated as a suspected history rewrite: freeze merges, investigate, restore from mirror if needed.
- **Safety tag per merge**, pushed to the mirror, so a merged state is independently nameable.
- This is a `tamper-evidence` control, not a `tamper-proof` one, and must be described that way to an
  auditor (the same wording `ADR-0009` requires).

### 6. Interim compensating controls (in force on acceptance, until cut-over)

As re-measured on 2026-12-29, the estate is **public and gated**: the same-day private experiment was
reverted because it removed every guard described in §1, and protection was re-applied and read back on the
hub and the three spokes. That state is the **bounded interim of §0 R2**, not a steady state. Until §2 passes
— **or launch arrives, whichever comes first** — these controls are in force:

1. **The rule binds even though nothing enforces it.** No merge without a recorded non-author approval
   (`ADR-0015` §2). `mergeStateStatus=CLEAN` on an unreviewed PR is not authorisation; it is the absence of
   a guard.
2. **Reviewers are requested explicitly, by individual account,** on every PR, and the request is read back.
   While a repository sits **private** on this plan, code-owner auto-request does not fire and team review
   requests are silently discarded (§1), so a request aimed at `@custos-arcae/security-reviewers` yields
   neither a notification nor an error. Read back `pulls/<n>/requested_reviewers` after every request — an
   empty list is a failure, not a no-op. Auto-request works again while the repository is public, but the
   read-back rule stays: it is the only evidence that a human was actually addressed.
3. **Signed commits** continue; unsigned work is rebased or squashed before merge.
4. **§5's manifest and mirror** run before the forge exists (they operate on GitHub today), so the
   evidence chain starts now rather than at cut-over.
5. **Dated records** for each merge in this window, on the PR, naming this ADR as the authorising context
   for merging without a machine gate.
6. **No production-affecting execution is added** to the queue during the window. `ADR-0013`'s
   "acceptance ≠ execution" and the change-plan requirement are unchanged; `verify-site.yml` stays read-only.
7. **Every settings change on this platform is re-read afterwards**, per §2's lesson about silent revocation.
8. **Merge execution stays with the author.** `ADR-0015` §2.2 has the reviewer approve and the author merge.
   The PR that carried this record (**#64**) was approved by the standing non-author reviewer at
   2026-12-29T20:06:51Z and then **merged by that same reviewer** at 2026-12-29T20:39:25Z
   (`author=JourneyOfLife`, `merged_by=GoodWay4You`). The independence §2.2 protects was preserved — the
   approval was not self-approval — but practice and procedure differed. This acceptance PR is to be merged by
   its author after the approving review; if reviewer-executed merges are instead intended, `ADR-0015` §2.2
   must be amended on the record rather than diverged from silently.

### 7. Expiry — this state must not become permanent

If the capability spike (§2) has not passed **before the launch date fixed by §0 R2 (counted: 2027-02-11)**,
the gate route must be chosen on the record. The earlier draft's **2027-02-28** is superseded: launch, not the
calendar, is the constraint, and launch makes option (b) impossible. In this order of preference:

- **(a)** buy the GitHub plan tier that supports protected branches on private repositories and re-apply the
  snapshot preserved in hub issue **#63**; or
- **(b)** return the gated repositories to public **with protection** for the remainder of the interim, and
  only *before* launch — from launch onward this option is closed by §0 R2 and must not be cited;
- **(c)** continue self-hosting with CI kept out of the estate (§3 fallback).

Running private, ungated and unmirrored past that date is not an option that may be chosen by inaction. The
launch itself is not a decision point: per §0 R2 the repositories **become private at launch regardless**, so
the only thing that may be deferred past it is *which* mechanism enforces review — never *whether* it exists.

## Migration sequence

Each phase has an exit criterion that is **read back from the server or the node**, never inferred from a
command's exit code.

| Phase | Work | Exit criterion / evidence |
| --- | --- | --- |
| **0. Evidence export (first, before any change)** | Export every open PR's reviews, comments, review requests and check results for the four control repos, plus issue **#63**; store in the evidence home with a hash manifest | JSON artefacts exist off-GitHub and are hash-listed. Order matters: `ADR-0009` approvals are platform metadata and will **not** survive cut-over |
| **1. Baseline the host** | Name the host decided under §0 R1 — **not** `prox01` — then commission/verify it per `docs/runbooks/commission-dell-host.md`; confirm PVE patch state, NTP, management-network placement | Node facts recorded in a **new** `host_vars/<hostname>.yml` for that node; drift recorded |
| **2. Fix provisioning first** | Rebuild template `9010` **with** a cloud-init drive and a working guest agent, or replace it with a supported PVE cloud image | A throwaway clone boots, **reports an address via the guest agent**, and is reachable over SSH. This is the gate the previous guest failed; do not skip it |
| **3. Backup path** | Add a PBS remote on the §0 R1 host, back up the (empty) node config, and **perform one test restore** | Restore proven on a scratch VMID; PBS datastore and retention named in the change plan |
| **4. Build the mirror** | `git clone --mirror` for all four repos to the workstation + a second storage location; start the signed daily manifest of §5 | Mirror SHAs equal live SHAs on day one; manifest verified chainable |
| **5. Install the forge** | `ca-forge` guest, TLS-terminated, access restricted to the estate; local accounts + 2FA equivalent; no public ingress by default | Instance reachable by the two operator identities only; anonymous/external access refused **and proven refused** |
| **6. Capability spike** | Run C1–C9 on a scratch repository against the deployed instance | Pass/fail table recorded in the change plan; failure routes to §2's fall-back |
| **7. Create the separate runner** | `ca-ci-runner` guest with §3's credential and egress restrictions; port `validate.yml` and the spoke Terraform workflow | A PR on the scratch repo produces the three required check names, and a **pending** check blocks merge (C4) |
| **8. Port the gate, then the content** | Create repositories (private), recreate `platform-leads`/`security-reviewers` equivalents, port every `CODEOWNERS` file (**note: the hub keeps its `CODEOWNERS` under `.github/`; the three spokes keep it at the repository root** — both locations must be carried), apply protection, push all refs **including open PR branches and tags**, then the PRs listed below | Protection read back equals the **#63** snapshot; `git ls-remote` on the forge matches GitHub for every ref |
| **9. Migrate open work** | Hub **#60**, hub **#43**, hub issue **#63**, and `custos-arcae-control-viavitae#1` (still unmerged, awaiting the standing reviewer) — plus any PR opened after this ADR | Each item exists on the forge with its discussion; the GitHub copy is annotated "migrated to forge, frozen" |
| **10. Cut over** | Declare the forge authoritative; apply protection; **revoke write access on GitHub** (teams → read/none) or archive the repos; start GitHub→forge mirror sync as read-only | A deliberate unreviewed merge attempt on GitHub **fails**. Until this row is proven, cut-over has not happened |
| **11. Retire the interim controls** | Close §6 with a dated note; keep §5's manifest permanently (it is now the drift detector for the forge too) | Issue/record closed by the non-author reviewer, not by the author |

Open-work inventory for phase 9, re-counted on the day of migration rather than from this table.

## Prerequisites discovered, not assumed

1. Template `9010` cannot currently produce a reachable guest (§3 measured: no cloud-init drive). **Fix first.**
2. The §0 R1 host has **no measurement on record yet**; the node originally named (`prox01`) was measured to
   have **no PBS remote** at all (§3). A system of record must not precede its backup path.
3. The central evidence home named by `ADR-0010` still does not exist: `/opt/projects/custosarcae/` contains
   `config/`, `logs/`, `repos/`, `scripts/` and **no `evidence/`**. Phase 0 needs a real destination, so `ADR-0010`'s
   Option A must be settled or explicitly deferred with a substitute location named in the change plan.
4. **The organisation holds seven repositories, not the four this draft assumed.** Re-measured 2027-01-01
   (`gh api orgs/custos-arcae/repos`, then a per-repository `branches/main/protection` read):

   | Repository | Visibility today | `main` protection read 2027-01-01 | In this record's scope |
   | --- | --- | --- | --- |
   | `custos-arcae-control` (hub) | public | approvals=1, code-owner required, 3 required contexts | yes — §1–§7 as written |
   | `custos-arcae-control-{journey-of-life, jolarca-marketplace, viavitae}` | public | approvals=1, code-owner required, 1 required context | yes — §1–§7 as written |
   | `custos-arcae-hermes-agents` | public | **none — `404 Branch not protected`** | named here; **not gated today** |
   | `.github` | public | **none — `404 Branch not protected`** | named here; **not gated today** |
   | `custos-arcae-datacenter` | **private** | **`403` — "Upgrade to GitHub Pro or make this repository public"** | **absent from the first draft** |

   `custos-arcae-datacenter` is the finding that changes the shape of §6: it is not waiting for launch, it is
   **already** private and therefore already ungated on this plan — exactly the state §7 forbids reaching "by
   inaction". A ruling is due now, and it is not this ADR's to make: re-publish and protect it, or accept it
   as ungated with compensating controls named on the record. For all three, direction is settled by §0 R2
   (private at launch); what remains unresolved is the execution and the protection re-application each flip
   will destroy, and that belongs to a separate change class.
5. The pre-existing plan to consolidate tenant agent trios onto `prox01` plus `ca-*` **400-404** predates
   §0 R1 and must be re-read against it by whoever owns that capacity plan. This ADR adds **no** guest to
   `prox01`; its two guests belong to the host chosen under R1, whose capacity is not yet measured.

## Open values (deliberately unassigned here)

Per `AGENTS.md` §1.5 these are gaps to be filled from ground truth by the named role, not placeholders an
agent may complete. No value below is invented in this record.

| Unknown | Marker | Source of truth when filled |
| --- | --- | --- |
| `ca-forge` guest name | `TODO(platform-leads): forge hostname` | `ADR-0003` grammar `<site-id>-<owner>-<env>-<service>NN` against `lt-vilnius-01` |
| `ca-ci-runner` guest name | `TODO(platform-leads): runner hostname` | same grammar; distinct service token from the forge |
| VMIDs for both guests | `TODO(virtualisation-owners): VMIDs` | live `qm list` on the **host chosen under §0 R1** (not `prox01`), plus the `ca-*` block decided for that host; re-probed at build time |
| Management address / DNS record | `TODO(platform-leads): address and DNS` | allocated by the internal DNS owner; the existing zone is evidenced by `proxmox_uri` in `host_vars/prox01.yml` |
| TLS issuer for the forge | `TODO(security-reviewers): certificate source` | estate internal CA decision; must state expiry and renewal path |
| PBS destination and retention for `ca-forge` | `TODO(virtualisation-owners): pbs remote, datastore, retention` | requires the cross-estate question (is the `jol` PBS in scope for `custos-arcae`?) answered first |
| Evidence-store destination for phase 0 and §5 manifests | `TODO(observability-owners): evidence home path` | blocked on `ADR-0010` Option A; the path it names does not exist yet |
| Runner isolation technology | `TODO(security-reviewers): isolation model` | chosen in the change plan after C4/C5 pass; must state what the runner can reach if fully compromised |
| Patch and upgrade cadence for the forge | `TODO(platform-leads): maintenance window` | one operator, two people total; must be an interval that is actually survivable |

## Acceptance ≠ execution

Accepting this ADR authorises **none** of the following, each of which needs its own change plan under
`docs/change-plans/` and, for the forge install, a runbook under `docs/runbooks/`:

- creating, cloning, starting or destroying any guest on `prox01`, `hv02` or `hv03`;
- installing Forgejo/Gitea, an act-runner, or any package on any host;
- opening, forwarding or restricting any network port, firewall rule, DNS record or TLS certificate;
- adding a PBS remote, datastore, client, token or retention policy;
- creating repositories, teams, members or protection rules on any forge;
- moving any repository, ref, issue or PR, or revoking access on GitHub;
- changing `inventories/production/**`, `ansible/**` or `provisioning/**`.

## Consequences

### Positive

- `ADR-0007` (private) and `ADR-0015` §3 (enforced review) become simultaneously satisfiable, on estate
  terms, with no per-seat dependency.
- The machine layer no longer silently degrades when a plan boundary is crossed — the failure mode that
  erased the 2026-12-19 protection is structurally impossible when we own the gate.
- The gate, its evidence and the infrastructure it protects share one operational surface that this
  repository can already describe, back up and lint.

### Negative

- New production system to own: patching, TLS, backups, upgrade testing, and a security-advisory inbox for
  the forge software itself. A forge is an internet-style web application holding the estate's source of
  truth; it is the most attractive target in the estate.
- **CI execution moves inside the estate network** (§3). Runner isolation is a hard requirement, and the
  blast radius of a malicious or compromised pull request grows accordingly.
- Bus factor: two identities in the org, one of them a courtesy reviewer. A forge that only one person can
  administer weakens `ADR-0015`'s independence rather than strengthening it.
- Migration is where evidence dies. Reviews, approvals and check history are platform metadata; a cut-over
  that forgets phase 0 destroys the record that the control exists to create.
- Capacity and cost are no longer free. §0 R1 also withdraws the node this ADR first named, which a
  pre-existing tenant-consolidation plan was counting on — that plan must be re-read (Prerequisite 5), and a
  substitute host has to be identified **and** commissioned inside §0 R2's window, which is the binding
  schedule risk in this record.

### Neutral

- `ADR-0007` is **not reversed** — private remains required, and §0 R2 extends it by closing Decision item 4's
  "may stay public" allowance at launch. The forge hosts private repositories.
- `ADR-0015` §1, §2, §4 are **unaffected**: the standing non-author reviewer, approve-then-merge, and the
  break-glass conditions all move to the new platform unchanged. Only §3's implementation target changes.
- `ADR-0011`/`ADR-0013`/`ADR-0014` are not amended; Ansible remains authoritative for infrastructure facts,
  and the Terraform roots stay plan/validate-only.
- Existing repository files, inventories and playbooks are untouched by this record.

## Compliance mapping

- **ISO/IEC 27001 A.8.20 / A.8.22** — network and service segregation: `ca-forge` vs `ca-ci-runner`, and the
  runner's credential-free, egress-restricted position.
- **ISO/IEC 27001 A.5.15 / A.8.13** — information backup: phase 3's proven restore and phase 4's mirror are
  the control's evidence.
- **ISO/IEC 27001 A.5.18 / A.8.8** — use of privileged utilities and installation of software in a controlled
  environment: the §2 capability gate plus the change plan requirement.
- **SOC 2 A1.2 / A1.3** — backup and recovery of processing facilities: tested restore before cut-over.
- **SOC 2 CC6.1 / CC6.6** — logical access and boundary protection: private-by-default, restricted ingress,
  revoked write access at phase 10.
- **SOC 2 CC7.1 / CC8.1** — vulnerability identification and change management: forge patch cadence, and
  change plans for every phase.
- **GDPR Art. 32(1)(b)(c)** — integrity, availability and the ability to restore in a timely manner; Art. 5(1)(c)
  minimisation is served by keeping host identifiers out of the forge's public surface entirely.

## Acceptance corrections (2027-01-01)

The record landed on 2026-12-29 as `Proposed` and was never edited afterwards. Acceptance therefore carries
the corrections below **in the same change**, since `docs/adr/README.md` §Conventions allows editing an
accepted ADR only to change its `Status` line. Each is re-derivable; none is to be taken on trust from this
text.

| # | Correction | Reason | Re-derive with |
| --- | --- | --- | --- |
| A1 | `Proposed` → `Accepted`; §6 controls now in force | As landed, §6 bound itself "in force on acceptance" while nothing scheduled an acceptance — no open PR referenced this record and the newest change plan was 20261224. Seven controls were operative in practice and unauthorised on paper, and §7's clock had no start | this PR's approving review, read back from `pulls/<n>/reviews` |
| A2 | Review due 2027-06-29 → 2027-02-04 | The draft's review date fell about 4.5 months **after** its own binding deadline (launch, counted 2027-02-11), so the review could never affect the decision it exists to check | arithmetic recorded immediately below |
| A3 | Signature claim restated with measured `G`/`E`/`N` counts | The draft asserted every commit is signed and none verifiable locally; both halves are false, and one unsigned commit is a governance record (`8124d44`, ADR-0014) | `git log --format='%G?' origin/main \| sort \| uniq -c` |
| A4 | Estate inventory corrected to seven repositories | `custos-arcae-datacenter` is already private and already ungateable on this plan tier; two further repos are public and unprotected. The first draft described a smaller estate than exists | `gh api orgs/custos-arcae/repos --jq '.[] \| "\(.name) \(.visibility)"'` plus a per-repo protection read |
| A5 | §Review 5's "no admin bypass is configured" qualified | `enforce_admins=false` everywhere, so the claim overstated the machine layer and understated where the control actually lives | `gh api repos/custos-arcae/<repo>/branches/main/protection/enforce_admins --jq .enabled` |
| A6 | §6.8 added, recording the #64 merge-execution deviation | #64 was merged by the reviewer rather than the author; independence held, but procedure and practice diverged with no note | `gh api repos/custos-arcae/custos-arcae-control/pulls/64 --jq '.merged_by.login'` |
| A7 | `docs/crosswalks.md` brought under version control, with its superseded ADR-0008 dependency corrected | It had been authored 2026-12-21 and left untracked in the operator's working tree — a governance reference with no off-machine copy, citing a record superseded on 2026-12-28 | `git log --oneline -1 -- docs/crosswalks.md`; `git status --porcelain docs/crosswalks.md` |

**A2 arithmetic, recomputed rather than inherited.** Thirty working days counted from Tuesday 2026-12-29
(Mon–Fri, excluding the Lithuanian holidays that fall inside the window — 2027-01-01 and 2027-01-06; 2027-02-16
falls outside it) land on **Thursday 2027-02-11**. The draft's date is confirmed correct. The review date was
set one week earlier, on 2027-02-04, so a review can still change the outcome rather than record it.

**What acceptance does not settle.** These stay open and are not closed by flipping the Status:

1. §0 R1 leaves **no host** for the forge; only the owner may lift R1, and no substitute is named here
   (`AGENTS.md` §1.5).
2. The §2 capability spike has not run; C1–C9 are unevidenced until demonstrated on a deployed instance.
3. `ADR-0010`'s evidence home still does not exist — `/opt/projects/custosarcae/` holds `config`, `logs`,
   `repos`, `scripts` and no `evidence/`, which blocks phase 0.
4. `custos-arcae-datacenter`, `custos-arcae-hermes-agents` and `.github` need an owner ruling (A4).
5. `enforce_admins` is to be enabled or the governance wording amended (A5).
6. Signing-key hygiene and one canonical author name per identity, as prerequisites to C7 (A3).

## Review

Re-derive, do not re-read this document approvingly:

1. `GET/` equivalent protection readback on the forge matches the **#63** snapshot, and an unreviewed merge
   attempt still fails (C1/C2/C4/C5).
2. The mirror and signed manifest ran every day in the window, with no unexplained SHA divergence.
3. Backup and one restore of `ca-forge` were performed in the preceding 90 days.
4. `ADR-0006`'s two-node split is still deferred; if a second node now exists, `ca-forge` and
   `ca-ci-runner` placement must be re-decided rather than inherited.
5. The reviewer relationship in `ADR-0015` still holds on the new platform: two identities, author cannot
   self-approve, and no admin bypass is configured. **Read as measured, the last clause is not yet true on
   GitHub:** `enforce_admins=false` on all four protected repositories and zero rulesets, so an organisation
   admin *can* merge through the gate — what is absent is an *explicit* bypass actor, not the capability.
   Until `enforce_admins` is enabled (an owner/admin action, re-read afterwards per §6.7) this item must be
   scored as "the only thing standing between an admin and an unreviewed merge is `ADR-0015` §2.2, which is
   procedural". Enabling it is listed as an open item, not assumed by this acceptance.
6. Both §0 rulings are still standing: `prox01` remains reserved to Journey Of Life (only the owner may lift
   R1 — an agent or a reviewer re-opening it is a defect in this record, not a proposal), and §0 R2's launch
   date has not passed with the gate route still unchosen on the record.
