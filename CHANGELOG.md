# Changelog

All operator-visible changes to `custos-arcae-control` are recorded here.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) where
`MAJOR` indicates a change that breaks existing runbooks or inventory
contracts, `MINOR` adds a new change class, and `PATCH` fixes documentation or
role internals without changing behaviour.

Each entry must link to the change plan under `docs/change-plans/` (or the PR
if no plan is required) and name the affected environments.

## [Unreleased]

### Added
- Repository governance baseline: `README.md`, `SCOPE.md`, `AGENTS.md`,
  `CHANGELOG.md`.
- GitHub governance: `.github/CODEOWNERS`, `.github/pull_request_template.md`,
  `.github/workflows/validate.yml` (YAML validation, ansible-lint, secret
  scan, lab `--check --diff`).
- Lab inventory (`inventories/lab/`) with non-production hosts used to
  validate role and answer-file changes in CI.
- Ansible base configuration: `ansible/ansible.cfg`,
  `ansible/requirements.yml`, `ansible/playbooks/baseline-hosts.yml`.
- First commissioning workflow: role `ansible/roles/dell_host_baseline/`,
  provisioning notes `provisioning/dell/README.md`, and runbook
  `docs/runbooks/commission-dell-host.md`.
- Initial ADR `docs/adr/0001-record-architecture-decisions.md` and change-plan
  template `docs/change-plans/template.md`.
- Programme-level planning convention `docs/roadmaps/` (`README.md`) and the
  first roadmap `docs/roadmaps/2026-12-17-hermes-first-sprint.md` (HERMES-first
  control-plane hardening sprint). Roadmaps are index/planning artefacts, are
  deliberately outside the `docs/change-plans/` change-plan guard pattern, and
  authorise no change by themselves.
- SCOPE.md **named exception (ADR-0005 §3)**: the hub may record the provisioning
  definition of exactly the five central `ca-*` service VMs (`ca-hermes-server`,
  `ca-mcp-server`, `ca-monitoring`, `ca-vault`, `ca-registry`); closed list, all
  existing guards preserved. Plan: `docs/change-plans/20261222-ca-scope-carveout.md`.
- CODEOWNERS: bound `/provisioning/proxmox-ve/control-plane/` (the `ca-*` central
  control-plane guests) to `@custos-arcae/virtualisation-owners`
  `@custos-arcae/security-reviewers`, adding security sign-off for the trust-anchor
  VMs (ADR-0005 §3 / open Q4). Stricter rule only; no existing owner relaxed.
- `router_baseline` role + `baseline-router.yml` playbook + device-free offline
  harness (wired into `validate.yml`) + `baseline-router` runbook, and a router
  read-only drift check in `verify-site.yml` (ADR-0012 §Decision 2, the L3
  counterpart of `switch_baseline`). Model/gated only — apply is off until
  RouterOS lab-validation (ADR-0012 open Q2); no device change. Plan:
  `docs/change-plans/20261223-router-baseline-build.md`.
- RouterOS lab-validation **harness** (ADR-0012 open Q2): read-only
  `ansible/playbooks/routeros-validation.yml` (LAB-only, never applies) plus a
  device-free offline fixture pair `router-validation-{inventory,offline}.yml`
  wired into `validate.yml` that proves the drift read-back detects a
  declared-but-absent construct. Referenced by the `validate-routeros` runbook
  (AGENTS §2). Does not run validation or grant `router_baseline_validated`.
  Plan: `docs/change-plans/20261223-routeros-lab-validation.md`.
- `docs/runbooks/validate-routeros.md` — dedicated runbook for the
  `routeros-validation.yml` harness (AGENTS §2 one-playbook→one-runbook); the
  harness reference was moved out of `baseline-router.md` so it maps to exactly
  one runbook, and the lab-validation plan now points at it.
- Draft change plan `docs/change-plans/20261223-n2048-vlan40-broadcast-drop.md`
  (class `switch`): diagnose and repair the N2048 broadcast-ARP drop between the
  `pve-prod-hv02` guest trunk and `Gi1/0/48`. Located by dual `tcpdump` on
  `tap316i0`/`nic1` plus a read-only RB5009 audit that exonerated the guest, the
  host's VLAN-aware bridge, the addressing and the router entirely; all fifteen
  hv02 guests (VMIDs 301-314, 316) currently depend on an undocumented
  `nud permanent` gateway neighbour entry in order to route at all. Diagnosis
  and switch repair only — removing the pins from guests is a separate, gated
  follow-up (proxmox-ve class). No device change and no inventory change here.
- Draft change plan `docs/change-plans/20261224-hv02-arp-pin-removal.md` (class proxmox-ve): remove the `nud permanent` gateway neighbour pins from all fifteen `pve-prod-hv02` guests (VMIDs 301-314, 316), delete `gw-arp.service` / `jol-gw-fix.service` and `/usr/local/sbin/jol-gw-fix.sh`, and rebuild template 9004 without its four inherited properties (JoL `ciuser`, one shared workstation key, baked `net0 tag=40`, the pinning unit). Ordered disable-then-verify-then-delete per guest, with an explicit stop condition if any guest fails to resolve dynamically. Hard prerequisite: the router re-program must be evidenced for **both** VID 40 and VID 41 first, because removing a pin from a guest on an un-reprogrammed VLAN leaves it with no gateway — **both are re-programmed and verified as of 2026-12-24, so this prerequisite is met and pin removal is unblocked.** Dependency: `20261223-n2048-vlan40-broadcast-drop` row 37.
- `ansible/playbooks/verify-site.yml`: new **read-only proxmox-guest play** implementing the P9 gateway-reachability monitor required by `20261224-hv02-arp-pin-removal` §7.2. For every **running** guest on `proxmox_nodes` it asserts the gateway neighbour entry is `PERMANENT` or `REACHABLE` **and** that a live ping succeeds, then reports or (with `-e verify_site_fail_on_drift=true`) fails. It deliberately ignores `systemctl is-active`: the `Type=oneshot` + `RemainAfterExit=yes` workaround units report active forever after one run, which is how six production guests sat without a gateway undetected. Guests are discovered device-side via `qm list` filtered to `running` — no VMID enters hub inventory (SCOPE.md excludes guest definitions) and stopped templates are skipped so they cannot cause permanent false positives. Documented in `docs/runbooks/verify-site.md` §3/§4.
- Deployed the P9 monitor on `pve-prod-hv02`: `/etc/cron.d/hv02-gw-neighbour-check` runs `/usr/local/sbin/hv02-gw-neighbour-check.sh` every 5 minutes as root, asserting every running guest's gateway neighbour entry is `PERMANENT` or `REACHABLE` and that a live ping succeeds. Tracked source of truth is the new `ansible/files/hv02-gw-neighbour-check.sh`; the node copy is declared interim state with `sha256 89dde7a1…`, a read-only command audit, a byte-verified non-interference check against the existing `jol-hv02-health` watchdog (which covers ZFS, redundancy, growth and backups — zero ARP/neighbour coverage), and a one-line rollback. First fire observed `2026-12-24T20:05:01Z OK guests=15 bad=0`. Recorded in plan `20261224-hv02-arp-pin-removal` §7.3; P9 checked off. Caveat for reviewers: an `/etc/cron.d` file needs a trailing newline or cron silently ignores the final line — the first install looked correct and never ran.
- Wired that P9 monitor to the estate's existing alert transport: registered as `hv02-gw` in the operator workstation's `jol-fleet-health-pull.sh` TARGETS (plus a matching `~/.ssh/config` host block), so an ALERT becomes a desktop notification instead of a line in a root-owned log. Email was **rejected on evidence** — hv02's postfix has an empty `relayhost` and listens only on loopback, the same silently-dead configuration that left pbs01 alerts queued ~19 h while PBS reported them delivered. The script was rewritten to satisfy the puller's three-part contract (`[ts] CRITICAL: ` records, no counted token in the summary, a `HEALTH CHECK COMPLETE` marker); the previous output format would have delivered nothing and logged the host as UNVERIFIED every 15 minutes. Proven end-to-end with a synthetic stopped-template trigger scoped to `ONLY=hv02-gw` — counted as exactly 1 record, notification accepted by the session bus, then recovered to OK — with no guest broken. Plan §7.4. That verification run also surfaced three **unrelated live pbs01 CRITICALs, unresolved for ~68 h**: JolArca groups `ns/jolarca-hv02/vm/312-314` exist on `pbs-store` in neither `FRESH_GROUPS` nor `FROZEN_GROUPS`, so their retention is unmonitored, which requires re-checking this plan's P7 backup claim against retention groups.

- Change plan `docs/change-plans/20270102-prox01-backup-job.md` (class `proxmox-backup`)
  recorded **retroactively**: `prox01` had provably zero backup coverage (`/etc/pve/jobs.cfg`
  absent, `pvesh get /cluster/backup` → `[]`), and the job `prox01-nightly` for CA guests
  1001-1004 → `pbs-main`/`pbs01` was applied before its plan existed, which is an AGENTS §6
  ordering deviation stated in §14 rather than hidden. The tested run carried **no**
  `prune-backups` clause (that option is an immediate deletion clause when executed, not
  metadata), retention was installed only after landing was proven, and `removed_count=0`
  held at every diff (219 → 223 → 227 snapshots, measured by snapshot **directory name**).
  Owner files on all four groups attribute the pushes to the rotated token id
  `pbs01@pbs!pveclient-20270102`. §13 records eight deviations, including that backups land
  in the datastore **root** namespace because PBS 4.2 has no namespace CLI verb, that
  `node`/`nodes` is **not** a backup-job property (so the job cannot be node-pinned — the pin
  belongs on the storage stanza), that the rollback verb is `pvesh delete /cluster/backup/<id>`
  and the API declares **no `confirm` parameter**, that backups are unencrypted at rest, and
  that VMID 1004 (`jol-k8s-lab01`) contradicts §2 of the deployment plan.

- Change plan `docs/change-plans/20270102-pbs01-namespace-leastpriv.md` (class
  `proxmox-backup`). **Executed part:** one protected snapshot per guest 1001-1004, taken
  before the first scheduled prune, proven from three independent sources — the PVE content
  read-back, the on-disk representation (the flag is a **zero-byte** `<snapshot>/.protected`
  marker, confirmed by a name-set diff showing exactly one addition per group), and four
  `PUT /api2/json/admin/datastore/pbs-store/protected` → `200` rows in the `pbs01` API log
  whose count for the whole day is exactly four and whose mtimes agree. Three of the four
  anchors reused an existing snapshot instead of writing a new one, so the datastore census
  went 227 → 228 with **removed 0**. **Blocked part, not forced:** namespace creation has no
  CLI path on PBS 4.2.14-1 (full command-group enumeration shows no namespace verb and the
  `pbs` API CLI is absent), so `pvesm set pbs-main --namespace prox01` was deliberately **not**
  run — while the namespace is missing that change makes every push fail with `namespace not
  found`, breaking a working backup chain; `mkdir` of the namespace directory was rejected as
  control-plane desynchronisation, and the ACL narrowing was held back because removing the
  root grant first would leave `prox01` with no writable path. §6 corrects three command forms
  in the tasking that fail on this build (`acl delete` does not exist — revocation is
  `acl update … --delete true`; grant paths omit the `ns/` segment; `pvesh set /cluster/backup
  /<id> --node` is invalid). §7 records the verified over-grant being closed: the push token
  and its user both hold `DatastoreAdmin` **at the datastore root**, which covers every other
  tenant's backups on this datastore.

- Change plan `docs/change-plans/20270102-prox01-alerting.md` (class `monitoring`). Proves the
  `prox01` alert path is dead at **three independent layers** — no notification endpoint exists
  (`/etc/pve/notification/` absent) and `rsyslog` is not installed so `/var/log/mail.log` is
  never written; external mail bounces with Gmail `dsn=5.7.26` (`SPF [prox01.jol.lan] with ip:
  [<site-egress-ip>] = did not pass`, plus no IPv6 route); and local delivery cannot work either,
  because PVE replaces it with `status=sent (delivered to command:
  /usr/libexec/proxmox-mail-forward)` and `/var/mail` stays empty. `notified via target` is
  therefore shown to print while every message bounces, so it must never be accepted as
  delivery proof. §4 also proves **no internal SMTP relay exists** (tcp/25 closed on
  `10.60.60.1`, `10.10.10.30`, `10.60.60.10`; no MX for `jol.lan`), which rules out the
  tasking's `relayhost` option. **Nothing was applied**: the destination cannot be invented
  (AGENTS §1.5), so the plan carries `TODO(platform-leads)` and recommends the estate's
  precedent-backed workstation pull model used for `hv02`.

- Change plan `docs/change-plans/20270102-guest-gateway-arp.md` (class `proxmox-ve`). The
  tasking's premise **does not hold on `prox01`**: measured inside all four guests, the
  gateway `10.60.60.1` resolves dynamically with the correct router MAC, `INCOMPLETE` appeared
  on none, ping/WAN/DNS all succeed, and no guest carries a pinning unit. That is expected
  rather than exculpatory — the `20261223` defect is per-VLAN (VID 40/41) and `prox01`'s
  guests are untagged on `vmbr0` = the management VLAN where row 31 already showed native
  ARP. No fleet script was deployed on a false premise. The measurement instead exposed a
  **false-positive defect in shipped monitoring**: `verify-site.yml` L146-164 and
  `ansible/files/hv02-gw-neighbour-check.sh` L53-71 read `ip neigh` **before** their ping and
  accept only `PERMANENT`/`REACHABLE`, so an idle healthy guest in the normal NUD state
  `STALE` is reported as unable to reach its gateway — reproduced on 2 of 4 guests, with the
  idle sampler showing the entry decay `REACHABLE → STALE` on its own. Invisible on `hv02`
  today only because every guest there is pinned; it would begin alerting on all fifteen the
  moment pin removal succeeds. The `--selftest` cannot catch it because `classify()` only
  string-matches an already-computed `GWSTATE=` token and has no `STALE` fixture. Fix proposed
  as its own PR (§7), deliberately not bundled here.

- Change plan `docs/change-plans/20270102-prox01-template-9010-rebuild.md` (class
  `proxmox-ve`). **Planned, nothing executed.** Records eight measured residuals of template
  9010 and corrects two assumptions in the tasking: what blocks the K8s guest 1004 is the
  missing `cpu: host` (guests show `virt_flags=0` and `/dev/kvm` absent while the host is a
  Ryzen 7 3700X with SVM and KVM loaded), not the machine type; and `package_update` is absent
  rather than false. Also measured: **guests 1002 and 1003 share an identical root filesystem
  UUID** (`qm clone --full` does not regenerate it), `qemu-guest-agent` is installed per-guest
  after cloning but never baked, no cloud-init drive is attached, and scratch guest 9099
  `tpl-fix-ubuntu2404` is a **plain VM** (`template: 0`) whose name claims otherwise. Design:
  build a new VMID 9020, never mutate or delete 9010 before the replacement is boot-verified.

### Environments affected
- `production/lt-vilnius-01` for the rows above that say so: the switch/route diagnostics,
  the `pve-prod-hv02` P9 monitor deployment and its fleet-health wiring, the `prox01`
  backup job and its protected snapshot anchors (`20270102-prox01-backup-job`,
  `20270102-pbs01-namespace-leastpriv`), and read-only measurement on `prox01`/`pbs01` for the
  alerting, gateway-ARP and template plans (all three applied **no** host change). Device-free
  CI checks and `lab` cover the rest.
  (Corrected 2027-01-02: this bullet previously read “`lab` only. No production change in
  this release.”, which the preceding entries had already made untrue.)

### Changed
- **Production inventory path standardised to the flat layout**
  `inventories/production/lt-vilnius-01/` (matches the actual tracked tree). ADR-0003
  §5 amended (2026-12-23, owner) to make flat authoritative until lt-vilnius-01 is
  commissioned; the `<country-code>/<site-id>` nesting is deferred to commissioning.
  Reconciled ~18 references across playbooks, change-plans, runbooks, SCOPE.md,
  CODEOWNERS site rule, tests and templates. No owner/permission change; CODEOWNERS
  entry only had its path corrected (owners unchanged).

## [0.1.0] - 2026-11-24

Initial Python helper package skeleton (`src/custos_arcae_control/`, `tests/`,
`pyproject.toml`, `main.py`). No infrastructure workflows yet.

[Unreleased]: https://github.com/custos-arcae/custos-arcae-control/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/custos-arcae/custos-arcae-control/releases/tag/v0.1.0
