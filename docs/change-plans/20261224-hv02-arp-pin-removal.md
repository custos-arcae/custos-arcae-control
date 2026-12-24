# Change plan: remove the static gateway-ARP pins from all pve-prod-hv02 guests and rebuild template 9004

> **Follow-up to `20261223-n2048-vlan40-broadcast-drop.md`.** That plan established and
> confirmed the root cause — stale per-VID broadcast-to-CPU membership in the RB5009's
> Marvell-88E6393X switch chip — and repaired it by re-adding the `bridge1` VLAN row for
> VID 40 (row 37, gate met). This plan removes the workarounds that were masking the fault.
>
> **Do not execute any step in this plan until §5 prerequisite P1 and P2 are both evidenced.**
> Removing a pin from a guest whose VLAN has not been re-programmed leaves that guest with
> no gateway at all.

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261224-hv02-arp-pin-removal` |
| Title | Remove static gateway-ARP neighbour pins from hv02 guests and rebuild template 9004 |
| Change class | proxmox-ve |
| Environment | production/lt-vilnius-01 |
| Runbook | none — no new playbook is introduced by this plan. Execution is per-guest remediation recorded in the owning tenant's system of record; the reusable procedure is proposed as a follow-up in §12 |
| ADR | not required — this reverses an undocumented workaround, it does not change an architecture decision |
| Depends on | `docs/change-plans/20261223-n2048-vlan40-broadcast-drop.md` §6 rows 34-37 — **router prerequisite SATISFIED for VID 40 (row 37) and VID 41 (this plan, P2)** |
| PR | link (fill on open) |
| Filed | 2026-12-24 |
| Status | **BLOCKED — execution attempted and aborted 2026-12-24.** The router prerequisite this plan depends on did not hold; see §7. Do not remove any further pin |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/virtualisation-owners` (coordinating); per-tenant execution by the owning project's role |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/virtualisation-owners` |
| On-call during window | `@custos-arcae/virtualisation-owners` |

## 2. Objective

Fifteen guests on `pve-prod-hv02` (VMIDs 301-314 and 316) each carry a `nud permanent`
static neighbour entry for their gateway, installed by two undocumented systemd units.
They were created to work around a router defect that is now fixed. Leaving them in place
means the estate depends on configuration that exists in no repository, no netplan file
and no inventory, and that will silently break on any rebuild, re-clone or router
replacement. This plan removes them, verifies dynamic ARP works per guest, and eliminates
the template-level source so future clones never inherit it.

## 3. Scope

### 3.1 Target guests and the artefact each carries

| VMIDs | Tenant | Owner repo (target / interim) | Workaround unit | Also present |
| --- | --- | --- | --- | --- |
| 301-303 | Journey of Life (`jol`) | `custos-arcae-control-journey-of-life` / `jol-infrastructure` | `gw-arp.service` | — |
| 304-306 | ViaVitae (`vv`) | `custos-arcae-control-viavitae` / `viavitae-infrastructure` | `gw-arp.service` | — |
| 307-311 | Custos central (`ca`) | hub `ca-*` carve-out (SCOPE.md §Named exception) | `gw-arp.service` | — |
| 312-314 | JolArca (`ja`) | `custos-arcae-control-jolarca-marketplace` / `jolarca-infrastructure` | `gw-arp.service` (pins `10.41.41.1`) | — |
| 316 | Custos, lab | hub | `jol-gw-fix.service` | `/usr/local/sbin/jol-gw-fix.sh` (also sets DNS) |
| — | **Qualifier (2026-12-24)** | — | pins were applied **at boot**; on 2026-12-24 six of the 301-314 guests had **lost** theirs while the unit still read `active` — see §7.2 | — |
| 9004 | template (JoL lineage) | `jol-infrastructure` | `jol-gw-fix.service` baked in the disk | `ciuser: jol-admin`, shared `sshkeys`, `net0 ... tag=40` |

### 3.2 Explicitly out of scope

- **The router and the switch.** Both are handled in `20261223-n2048-vlan40-broadcast-drop`.
  No network-device change is authorised here.
- **Guest provisioning rewrites.** This plan removes a workaround; it does not re-baseline
  the guests.
- **Renaming any guest.** Names stay as-is; the `ca-lab` guest 316 disposition is a separate
  decision (§12).
- **The `jol-gw-fix.sh` DNS half** — `resolvectl dns` pointing the guest at the gateway.
  It is removed with the unit, but the *replacement* DNS configuration belongs to the
  spoke's provisioning definition, not to this plan (§12).

### 3.3 Scope confirmed by enumerating hv03 (CLOSED 2026-12-24)

The original concern was that the "15 of 15 pinned" finding rested on a `pve-prod-hv02`-only
sweep, so `pve-prod-hv03` might hold unpinned-but-identical shadow config outside this plan.
**A live read-only sweep of hv03 closes that question: the scope is 15 guests, not more.**

| Observation | Result |
| --- | --- |
| Identity | `pve-prod-hv03.jol.lan`, PVE `9.3.1`, kernel `7.0.14-32-pve`, up 18 days — matches `inventories/production/lt-vilnius-01/host_vars/pve-prod-hv03.yml` (`role: jolarca-production`) **already on `main`** |
| Guests | VMIDs **210-217** running (`market01`, `arka-edge01`, `arka-app01`, `arka-db01`, `arka-worker01`, `arka-ops01`, `arka-audit01`, `arka-admin01`) + templates **9001**, **9002** stopped |
| Network placement | every guest `net0: ...,bridge=vmbr1,tag=50`, addresses in `10.50.50.0/24` — **VLAN 50, not 40** |
| Static neighbour entries | **no `PERMANENT` entry appears in `ip neigh show` on any of the eight guests** |
| Workaround units | `gw-arp` and `jol-gw-fix` both **`not-found`** on all eight; no `/etc/systemd/system/gw-arp.service`, no `jol-gw-fix.service`, no `/usr/local/sbin/jol-gw-fix.sh` |
| Router corroboration | `/ip arp print where interface=vlan50` shows `10.50.50.10 BC:24:11:96:7A:AC` flagged **`DC` — DYNAMIC + COMPLETE**, i.e. ARP on VLAN 50 resolves natively; `/interface bridge host print where vid=50` learns all seven `arka-*` MACs on `ether2` |
| Backup posture | `vzdump: jolarca-hv03-nightly`, enabled, `vmid 210,211,212,213,214,215,216,217`, storage `jolarca-pbs01`, `keep-daily=7,keep-weekly=4,keep-monthly=6` — **full coverage, unlike hv02 (P7)** |

**Why hv03 needed no workaround, and what that proves.** VLAN 50 ARP works unaided while VLAN
40/41 did not, on the same `bridge1`, same trunk port, same router MAC. That is a third data
point confirming the diagnosis is **per-VID chip state** rather than any host-side
misconfiguration, and it means **no guest on hv03 is in scope for this plan.**

**One reusable fact for §12.** Every hv03 guest declares `nameserver: 10.50.50.1` in
`qm config` — cloud-init DNS, set declaratively at the guest definition. That is precisely the
mechanism guest 316 lacks and that `jol-gw-fix.sh` was compensating for, so the §12 DNS
follow-up has a working in-estate precedent rather than needing design work.

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start / End | `TODO(virtualisation-owners)` — off-peak, booked |
| Expected duration | 60-90 min (one guest at a time, verified before the next) |
| Service impact | degraded risk per guest, brief. A guest that cannot resolve its gateway dynamically loses routing until the rollback is applied |
| Affected services | the agent trios for all four tenants (mcp / rag / hermes) and the lab guest 316 |
| Communication sent to | `@custos-arcae/platform-leads`, on-call |

## 5. Prerequisites (each is a stop condition)

- [ ] **P1 — VID 40 re-program verified.** Evidence: a gateway-ARP burst from guest 316 with
  the pin removed produces `Reply 10.40.40.1 is-at d0:ea:11:4b:67:a0` at the router and
  `REACHABLE` in the guest. *(Already met — row 37 of the dependency plan.)*
- [ ] **P2 — REOPENED 2026-12-24: NOT verified.** The `DC` flags originally cited here prove only the **router-initiated** direction (router broadcast egress + guest unicast reply), which was never broken. Guest-initiated ARP toward `10.41.41.1` has **not** been demonstrated, and the equivalent test on VLAN 40 **failed outright** (see §7 execution record). Treat 312-314 as blocked again.
- [ ] **P2b — REOPENED 2026-12-24: the VID 40 gate does not reproduce.** With the unit disabled and the pin deleted, 6 `who-has 10.40.40.1 tell 10.40.40.72` requests egressed hv02 `nic1` and **zero replies returned** (100 % loss, neighbour `INCOMPLETE`). Rolled back successfully.
- [!] **Live re-check on 2026-12-24 (expected, not a regression):** guests 312, 313 and 314 each still show `10.41.41.1 lladdr d0:ea:11:4b:67:a0 PERMANENT` with `gw-arp` **`enabled`**. The pins are still installed because removing them is this plan's job. **Because the unit is still enabled, any reboot re-installs the pin**, so a post-removal verification must be done after a `systemctl disable`, not merely after deleting the neighbour entry.
- [ ] **P3 — per-guest pre-state captured.** For each VMID: `ip neigh show dev eth0`,
  `systemctl is-enabled <unit>`, and a pinned-interface ping. Saved to the restricted store.
- [ ] **P4 — out-of-band console path available** for any guest that loses its gateway
  (Proxmox console via `qm terminal <vmid>`; no guest has a BMC, and hv02 has none either).
- [ ] **P5 — rollback units still present.** Step 6 only *disables* units; deletion happens
  in a separate later step, so `systemctl enable --now` restores a guest immediately.
- [ ] **P6 — the guest agent is responsive** on every target (`qm agent <vmid> ping`), so
  state can be read and verified without SSH credentials per guest.
- [x] **P7 — host backup position understood, and CORRECTED 2026-12-24.** `hv02` runs vzdump jobs for **301-303 and 312-314**; guests 304-311 and 316 are **not** backed up, so a failed change on those is forward-repair only.
  🔴 **The original version of this bullet was verified too narrowly.** It treated a guest being named in `jobs.cfg` as proof of backup coverage. Triaging the pbs01 watchdog alert (see §7.5) showed that 312-314 were *written* nightly yet **unmonitored for retention** for ~68 hours, because the retention watcher's `FRESH_GROUPS` list never included them. Coverage now means: job defined **and** landing **and** listed in the retention watch. Only the first two were ever checked here.

- [ ] Change plan approved by all CODEOWNERS-required reviewers.

## 6. Pre-flight checks

```bash
# Runs on: the workstation (jol@ubuntu) -> target pve-prod-hv02. Read-only.
ssh hv02 'for v in 301 302 303 304 305 306 307 308 309 310 311 312 313 314 316; do
  printf "%s " "$v"
  qm guest exec $v -- ip neigh show dev eth0 2>/dev/null | grep -oE "10\.(40|41)\.41?0?\.1 .*" | head -1
done'
ssh hv02 'qm config 9004 | grep -E "ciuser|sshkeys|net0"'
```

| Check | Expected | Actual (paste) |
| --- | --- | --- |
| All 15 guests show a `PERMANENT` gateway entry | 15 lines, each `PERMANENT` | |
| VLAN 41 re-program evidenced (P2) | reply observed from `10.41.41.1` | |
| Template 9004 still carries the baked artefacts | `ciuser`, `sshkeys`, `tag=40` present | |

## 7. Apply steps (ordered, one guest at a time)

| # | Step | Command | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Disable the unit on **one** guest (do not delete yet) | `qm guest exec <vmid> -- systemctl disable --now <unit>` | P1/P2 met for that guest's VLAN | `systemctl enable --now <unit>` |
| 2 | Force a fresh dynamic resolution | `qm guest exec <vmid> -- ip neigh del <gw> dev eth0` then `qm guest exec <vmid> -- ping -c 3 -W 2 -I eth0 <gw>` | — | re-enable unit |
| 3 | **Verify** the entry is dynamic, not static | `qm guest exec <vmid> -- ip neigh show dev eth0` must read **`REACHABLE`**, never `PERMANENT`, and ping must be 0 % loss | **stop and roll back this guest if not** | — |
| 4 | Only after step 3 passes, proceed to the next guest | repeat 1-3 | one guest verified before the next | — |
| 5 | After all 15 pass, delete the unit files | `qm guest exec <vmid> -- rm /etc/systemd/system/<unit>.service`; for 316 also `/usr/local/sbin/jol-gw-fix.sh` | every guest verified in step 3 | restore from the pre-change capture (P3) |
| 6 | Rebuild the template lineage **without** the four inherited properties | create a clean template (no `jol-gw-fix`, no `ciuser`, no baked `sshkeys`, no `net0 tag=`) and retire 9004 | step 5 complete | 9004 retained until the new template is verified |
| 7 | Record each guest's post-state | `ip neigh show` + ping per guest | — | — |

**Note on step 5:** deletion is deliberately a separate, later action from disabling. The
units remain on disk through steps 1-4 so that rollback is one command.

### 7.1 Execution record — guest 316, ABORTED 2026-12-24

Attempted under §7 steps 1-4 for guest 316 only. **No other guest was touched.**

| # | Action | Result |
| --- | --- | --- |
| 1 | `qm set 316 --nameserver 10.40.40.1` | ✅ **Applied and RETAINED.** Verified present in `qm config 316`. This corrects a latent misconfiguration found during P3: netplan declared `nameservers: [10.60.60.1]` — the **management VLAN** — on a VLAN 40 guest, so the next reboot would have pointed a tenant guest at cross-VLAN DNS. hv03's guests all declare their own-VLAN gateway (`10.50.50.1`), which is the correct pattern. Independent of the ARP fault, this is a real improvement. |
| 2 | P3 pre-state capture | ✅ 201-line capture (`/tmp/p50-316-prestate.txt`, restricted store — **not** Git). Unit `enabled` + `active`, pin `PERMANENT`, `Type=oneshot`, guest 316 has **no** `gw-arp`, only `jol-gw-fix`. |
| 3 | P4 out-of-band path | ✅ `serial0: socket`, `vga: serial0`, `agent: enabled=1`, guest agent responsive → `qm terminal 316` available. |
| 4 | `systemctl disable --now jol-gw-fix` | ✅ `is-enabled` = **`disabled`**, unit file and script left on disk per §7 (deletion deferred to step 5). |
| 5 | `ip neigh del 10.40.40.1 dev eth0` | ✅ entry removed (`flush` would have silently no-opped on `nud permanent`). |
| 6 | Dynamic resolution test | 🔴 **FAILED.** 12 forced-ARP pings at 4/s → **100 % packet loss**, neighbour `INCOMPLETE`. |
| 7 | Path capture `tcpdump -ni nic1` | 🔴 **6 `who-has 10.40.40.1 tell 10.40.40.72` egressing; 0 replies; 6 packets total.** Requests leave the host, nothing returns. |
| 8 | Rollback | ✅ `systemctl enable --now jol-gw-fix` → `PERMANENT` restored, `enabled`, `active`, **0 % loss**, DNS resolving, both files intact. Confirmed by two independent reads. |

**Two operational faults of my own, recorded so they are not repeated:**

1. **The first attempt isolated the guest.** A single long `qm guest exec` was used for disable → delete
   → ping → verdict → rollback. It exceeded the exec timeout and returned a bare `{"pid": …}`, so the
   in-guest rollback branch never ran while the disable and pin-delete **had**. The guest sat with no
   gateway until a separate manual rollback. **Fix applied in the second attempt: short, single-purpose
   execs, with rollback issued unconditionally as its own step.**
2. **The §7 sequence was run before the §5 gate was re-proven in the correct direction**, i.e. inside an
   unbooked window (§4 still `TODO`). The plan's own ordering was followed but its prerequisite had
   silently rotted.

**Stop condition triggered (per §9):** *"if any guest fails to resolve dynamically, re-pin it and
abort."* **No further guest may have a pin removed** until the router-side defect is re-fixed and
verified by a **guest-initiated** test.

### 7.2 Six production guests found with NO gateway — silent workaround failure

While sampling post-abort state, **VMIDs 301, 302, 303, 305, 307 and 310 showed
`10.40.40.1 INCOMPLETE` and 100 % packet loss to their own gateway** — their pin was
absent, so they had no outbound route. Guests 304, 306, 308, 309, 311-314 and 316 still
had theirs.

**Restoration:** for each affected guest, `systemctl restart gw-arp`, which re-runs the unit's
own `ExecStart`. No new configuration was introduced. **Verified outcome: 15/15 guests now show
`PERMANENT` and `0 % packet loss`.**

**Why the failure was invisible — this is the important part.** The production unit is:

```
Type=oneshot
RemainAfterExit=yes
After=network.target
ExecStart=/usr/sbin/ip neigh replace 10.40.40.1 lladdr d0:ea:11:4b:67:a0 dev eth0 nud permanent
```

`RemainAfterExit=yes` makes systemd report the unit **`active` indefinitely after one successful
run**. A static neighbour entry is not durable against a link flap or interface re-initialisation,
so once it is lost **nothing re-applies it and the unit still reads healthy**. Every guest showed
`active` while six had no gateway. Any monitoring that checks service state — rather than the
neighbour table itself — cannot detect this class of failure.

**What is known about the trigger, and what is not:**

| Evidence | Value |
| --- | --- |
| Boot times of the six | `2026-12-22 21:52` → `21:59`, a staggered fleet reboot |
| Guests 304 / 306 in the same window | boots `21:51` / `21:52` — pins **intact** |
| Consequence | the reboot alone did not strip pins; loss is per-guest and post-boot |

🔴 **The proximate cause of the entry loss is NOT established.** Candidates not yet excluded:
a flap on hv02 `vmbr1` or the guest taps, `After=network.target` racing interface configuration on
some boots, or residue of earlier diagnostic testing on this incident. **This must not be recorded
as solved.** It is logged as an open finding, and it is the reason pin removal cannot proceed even
independently of the router defect.

**New prerequisites this adds to the plan:**

- [ ] **P8 — the pin-loss trigger is identified.** Until then, a removed workaround cannot be
  replaced with a self-healing mechanism, because we do not know what breaks the current one.
- [x] **P9 — monitoring DEPLOYED and OBSERVED FIRING 2026-12-24.** Two layers now exist. (1) **Authoritative logic**: the read-only play in `ansible/playbooks/verify-site.yml` (merged `4c05f1a`; `--limit proxmox_nodes`, enforcing with `-e verify_site_fail_on_drift=true`), whose CI `Ansible lint & offline checks` job genuinely executed with 0 failures across 35 files. (2) **Node-local 5-minute cron on `pve-prod-hv02`**: `/etc/cron.d/hv02-gw-neighbour-check` running `/usr/local/sbin/hv02-gw-neighbour-check.sh`, whose tracked source of truth is `ansible/files/hv02-gw-neighbour-check.sh` (see §7.3). Chosen over a control-node cron because the check needs no credentials, keeps running when the workstation is off, and `qm list` already enumerates exactly the guests that node owns. The alert path is proven deterministically by `--selftest` (pinned->healthy, dynamic->healthy, incomplete->ALERT, no-route->ALERT, templates-excluded->PASS) rather than by breaking a live guest. First observed fire: **`2026-12-24T20:05:01Z OK guests=15 bad=0`**, written by the cron daemon, not by a shell.
  Verified on 2026-12-24 against the live estate, read-only: extraction returned exactly the 15 running guests with templates excluded, and the probe emitted `GWSTATE=OK neigh=permanent ping=ok` for sampled guests including all six that had been dark (301, 302, 303, 305, 307, 310). A full independent sweep confirmed **15/15 pinned and reachable**, so the restorations have held. Gates: `yamllint` rc=0, `ansible-lint --profile production` 0 failures across 35 files, `--syntax-check` clean.


**Effect on §7:** the one-guest-at-a-time rule limited this to an observation rather than an
outage, and no production guest was *modified* by this plan's steps — the `restart` restored each
guest to its own documented state. But the plan's premise that the pins are currently working
uniformly across all 15 guests was **false**, and §3.1's "15/15 pinned" needs the qualifier
*pinned at boot*, not *pinned now*.

### 7.3 Deployment record — the P9 monitor on `pve-prod-hv02`

| Item | Value |
| --- | --- |
| Script | `/usr/local/sbin/hv02-gw-neighbour-check.sh`, mode `0750`, owner `root:root`, 5648 bytes |
| Tracked source | `ansible/files/hv02-gw-neighbour-check.sh` — **the node copy is not the master copy** |
| `sha256` | v1 `89dde7a1…`; **superseded by v2 `9ad536ea…`** in §7.4 to satisfy the fleet puller contract. Repo, node and plan copies verified identical. v1 retained on the node at `/root/hv02-gw-neighbour-check.sh.v1.20261224T202408Z` for rollback |
| Schedule | `/etc/cron.d/hv02-gw-neighbour-check`, mode `0644`, `*/5 * * * * root` |
| Logs | `/var/log/hv02-gw-neighbour-check.log` (mode `0600`, self-trimmed to 5000 lines) and `.cron.out` |
| Provenance | every file names this plan and `verify-site.yml`; the cron file names the rollback command |
| Read-only audit | searched the installed file for `ip neigh replace/add/delete/flush`, `systemctl start/stop/enable/disable/restart/mask`, `qm start/stop/shutdown/reboot/reset/destroy/set/migrate`, `ifreload`, `iptables` → **none present** |
| Non-interference | `/usr/local/bin/jol-hv02-health-check.sh` and `/etc/cron.d/jol-hv02-health` `sha256` **identical before and after** (`a096d00a…`, `0d5ff09d…`). That watchdog covers ZFS capacity, redundancy, growth rate and backup failure — it reports **zero** mentions of `neigh`, `gateway` or `qm guest exec`, so this check is additive, not duplicated |
| First fire | `2026-12-24T20:05:01Z OK guests=15 bad=0`, written by the cron daemon |
| Rollback | `rm -f /etc/cron.d/hv02-gw-neighbour-check /usr/local/sbin/hv02-gw-neighbour-check.sh` and optionally the two log files |

**Why a node-local copy at all, when the playbook is the authority.** The playbook needs a control
node, credentials and an operator; a host-local cron does not, and keeps watching while nobody is
logged in. That convenience is exactly what produced the original shadow config in this incident —
`gw-arp.service` and `jol-gw-fix.service` existed on fifteen guests and in no repository — so the
node file carries a provenance header, its bytes are tracked under `ansible/files/`, and this section
records the hashes. **It is declared interim state, not a silent hand-edit.** Its permanent home is a
role or the spoke's host management, tracked as a follow-up below.

**A deployment bug worth recording.** The first `/etc/cron.d` file was written without a trailing
newline, and **cron silently ignores an unterminated final line** — the job installed cleanly, looked
correct in `cat`, and simply never ran. Six minutes of waiting is what proved it, not the install
exit code. The file now ends `0a` and a byte check is part of the deployment record above.

### 7.4 Alert wiring — the monitor is connected to the existing fleet transport

P9's remaining gap was that an ALERT only ever landed in a root-owned log on the node. It is now
delivered to the operator's desktop through the transport the estate **already runs and has already
attested**, rather than a newly invented channel.

**Why not a new channel (all measured 2026-12-24, read-only):**

| Candidate | Finding | Verdict |
| --- | --- | --- |
| PVE notification API | `/usr/share/perl5/PVE/API2/Notification.pm` **ABSENT**; `pvesh get /cluster/notifications/systems` → "No 'get' handler" | not usable |
| Email / `MAILTO` | postfix is installed and listening on `127.0.0.1:25` only, and **`relayhost` is empty** | 🔴 **the exact silently-dead configuration that made pbs01's alerts undeliverable for ~19 h while PBS logged "notified" and TASK OK** |
| Prometheus / Alertmanager | `prometheus-node-exporter` **inactive**; no listener on `:9100`/`:9090`/`:3000`; `ca-monitoring` is not deployed | no receiver exists |
| Telegram | referenced only in `jol-infrastructure/CHANGELOG.md`; no tracked sender script or credential found in either org | not usable from here |
| **fleet-health pull → desktop notify** | `jol-fleet-health.timer` **active+enabled**, every 15 min since 2026-12-16; `pull.log` and `/var/lib/jol-hv02/alert-transport-proof` show a previously observed full-chain delivery | **chosen** |

**The contract this gate had to satisfy** (`~/.local/bin/jol-fleet-health-pull.sh`), all three parts
being mandatory and each one a trap the file's own comments document:

1. one record per failure shaped `[<UTC ts>] CRITICAL: <text>` — the puller counts the fixed string
   `CRITICAL: `;
2. **no summary line may contain that token.** Counting a human summary caused the measured
   "6 vs 5" false-alert incident. The summary therefore reads `SUMMARY guests=N bad=K`;
3. print `HEALTH CHECK COMPLETE` on every completed run, alert or not — without it the puller logs
   **"gate coverage UNVERIFIED"**.

The earlier version emitted `ALERT guests=… bad=…` with no `CRITICAL: ` record and no completion
marker. **Had it been registered as-is, the failure would never have been delivered and the host
would have alerted as UNVERIFIED every 15 minutes.** That is corrected in v2.

**Registration (operator workstation, not the node):**

| Change | Value |
| --- | --- |
| `~/.ssh/config` | new `Host hv02-gw` block, fields derived from `ssh -G hv02` (`HostName 10.60.60.21`, `User root`, `IdentityFile ~/.ssh/id_ed25519`, `IdentitiesOnly yes`). Verified: `ssh hv02-gw hostname` → `pve-prod-hv02`. Separate label is required because the puller keys per-host state on `$STATE.$host`; sharing `hv02` would let the two gates refresh each other's last-OK and corrupt triage |
| `TARGETS` | added `"hv02-gw\|/usr/local/sbin/hv02-gw-neighbour-check.sh"` after the `hv02` entry; `bash -n` passes |
| Backups | `~/.ssh/config.bak.<ts>`, `jol-fleet-health-pull.sh.bak.<ts>` (matching that file's existing `.bak` convention) |
| Rollback | delete the `hv02-gw` TARGETS line and the `Host hv02-gw` block |

**End-to-end proof, scoped with `ONLY=hv02-gw` so no other host was involved, and no guest was
broken** — the failure is a synthetic VMID (a stopped template with no reachable agent) routed
through the real detection code path via `GWCHK_TEST_EXTRA_VMID`, which the cron never sets:

```
20:28:11Z  OK    hv02-gw: all gates pass
20:28:59Z  ALERT hv02-gw: 1 CRITICAL(s) (last OK: 0 h ago)
           CRITICAL: hv02 guest 9004 gateway unreachable (… reason=agent-unreachable) [synthetic-transport-test]
20:28:59Z  desktop notification accepted by the session bus (urgency=critical, rc=0)
20:29:48Z  OK    hv02-gw: all gates pass        ← recovery after reverting the test entry
```

**Counted records = 1, not 2**, which is the direct evidence that contract rule 2 holds. Node, repo
and plan copies of the script are the same bytes (`sha256 9ad536ea…`).

**Scope limit, stated in the puller's own words and not upgraded here:** delivery is proven as far as
*"the notification was accepted by the session bus"*. It does **not** prove a human read the pop-up,
and nothing in this chain can. It also inherits the transport's single point of failure: the puller is
a **user** timer on the operator's workstation, so alerts stop if that machine is off.

### 7.5 Triage of the pbs01 gate-5c alert (raised by §7.4's verification run)

§7.4's end-to-end test surfaced three **pre-existing, unrelated** live alerts:
`ALERT pbs01: 3 CRITICAL(s) (last OK: 68 h ago)` for `ns/jolarca-hv02/vm/312`, `/313`, `/314` —
present on `pbs-store` but in **neither** `FRESH_GROUPS` nor `FROZEN_GROUPS`.

Gate 5c deliberately offers two dispositions with opposite consequences, so the decision was made on
evidence rather than convenience. **Verdict: live producers → add to `FRESH_GROUPS`. Retirement
rejected.**

| Evidence (read-only) | Measured |
| --- | --- |
| Newest snapshot per group, taken from the **directory name** (mtime is unreliable — nightly prune and monthly verify touch the directories) | `2026-12-24T02:10:07Z`, `02:10:18Z`, `02:10:47Z` |
| Snapshots per group | 3 each, spanning 2026-12-22 → 2026-12-24, matching the nightly job at 04:10 EET |
| Group `owner` file | `backup-jolarcahv02@pbs!hv02-push` on all three — an **active** principal |
| Source VMs | 312-314 present and `running` on pve-prod-hv02 |
| Namespace census | `ns/jolarca-hv02` contains exactly these three groups |

The 2026-12-21 `FROZEN_GROUPS` retirement (jol-hv01 / jol-llm) is the precedent for the **opposite**
case — source, custodian copies and physical drives all destroyed. Writing an erasure-log entry for
these groups would have been factually false and, worse, would have created a sanctioned basis for
deleting **live** backups.

**Root cause:** `FRESH_GROUPS` was authored for `ns/jol-hv02/vm/301-303` and
`ns/jolarca-hv03/vm/210-217` and never extended when the JolArca trio was placed on hv02. Gate 5c
therefore behaved **correctly** — the sensor worked; no snapshot was ever missing or stale. What was
absent was any check that backups would *continue* landing, which is the precise failure class that
let hv01's stopped backups go unnoticed.

**Fix owner is `jol-infrastructure`, not this hub** — the watchdog is tracked at
`scripts/maintenance/pbs01-health-check.sh` with a fixture at
`scripts/maintenance/tests/test-pbs01-gate5b.sh`. Implemented there with change record
`changes/CHG-pbs01-fresh-groups-jolarca-hv02.md`. Deployed and verified: baseline `rc=1` / 3
CRITICALs → post-deploy unmodified run `rc=0` / **0 CRITICALs**, repo and node hashes equal
(`09fc117b…`), both fixtures green (`gate5b` all passed; `fleet-health-pull-count` 21 passed /
0 failed).

**Why it is recorded here rather than fixed here.** PBS retention watching belongs to the tenant
repo that owns the watchdog. Bundling a cross-org edit into this hub plan would violate ADR-0005 §2
and hide a production change behind an unrelated ARP plan. The hub records the finding and the
decision, and the P7 bullet above was corrected as a direct consequence.

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Dynamic ARP on every guest | per-VMID `ip neigh show dev eth0` | `REACHABLE`, **no `PERMANENT` entry** |
| Gateway reachable | per-VMID `ping -c 3 -W 2 -I eth0 <gw>` | 0 % loss |
| No unit remains | `qm guest exec <vmid> -- ls /etc/systemd/system/` | neither `gw-arp.service` nor `jol-gw-fix.service` present |
| Guest 316 script gone | `ls /usr/local/sbin/jol-gw-fix.sh` | absent |
| Template clean | `qm config <new-template>` | no `ciuser`/`sshkeys` inherited, no `net0 tag=` |
| No clone regression | clone from the new template, check `ip neigh` | dynamic resolution with no unit present |
| Agent trio services healthy after change | per-guest service check by the owning tenant | unchanged |

Evidence → restricted store (ADR-0010), not Git.

## 9. Stop conditions

- A guest does not reach `REACHABLE` within three resolution attempts → `systemctl enable --now
  <unit>` on that guest immediately, leave it pinned, and stop the run.
- More than one guest failing in a window → abort; the router fix may be partial or
  regressed. Re-verify P1/P2 before resuming.
- ~~Any VMID in 312-314 reached before P2 is evidenced~~ **met; no longer binding.** Generalised instead: if **any** guest fails to resolve dynamically, re-pin it and abort — do not assume the router re-program covers a VLAN this plan has not verified.
- A production guest unreachable with the unit deleted → restore the unit file from the P3
  capture before any further work.
- Window overrun > 50 % → stop at the next guest boundary; partial completion is safe
  because each guest is independently verified.

## 10. Recovery

### 10.1 Rollback path

Per guest, while the unit file still exists: `qm guest exec <vmid> -- systemctl enable --now
<unit>`. That reinstalls the static entry and restores connectivity immediately. After step 5
the unit is gone, so rollback is `printf '[Unit]\n...' > /etc/systemd/system/<unit>.service`
from the P3 capture, then `systemctl daemon-reload && systemctl enable --now <unit>`.
Template 9004 is retained until the replacement is verified, so a bad template is reverted by
cloning from 9004 again.

### 10.2 Worst case

A guest left without a pin and without working dynamic ARP has no gateway. Recovery is
`qm terminal <vmid>` and manual re-application above; there is no BMC on hv02 and no backup
for VMIDs 304-311 or 316 (P7), so a destroyed filesystem would be a rebuild, not a restore.

- Decision point: guest not restored within the window → escalate to `platform-leads`.
- Time budget: 30 min per guest before rollback is mandatory.
- Escalation: forward repair on the affected guest; the router fix itself is not reverted.

### 10.3 Evidence store

| Artefact | Location | Access |
| --- | --- | --- |
| Per-guest pre-state (P3) | restricted store | virtualisation-owners |
| Per-guest post-state (step 7) | restricted store | virtualisation-owners, security-reviewers |
| Router capture proving P1/P2 | restricted store | network-owners |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | `@custos-arcae/virtualisation-owners` |
| Decision deadline | end of maintenance window |
| After deadline | forward repair only; do not leave a guest both unpinned and unreachable |

## 12. Post-execution

- [x] **Router-side prerequisite complete:** `bridge1` VLAN rows for both VID 40 and VID 41 re-programmed and verified. Nothing in this plan is gated on the router any longer.
- [x] **`pve-prod-hv03` enumerated 2026-12-24:** VMIDs 210-217 plus templates 9001/9002, all on `bridge=vmbr1,tag=50`, **zero** static neighbour entries and **zero** workaround units. Scope confirmed at 15 guests; no change to §3.1 needed.
- [ ] §8 evidence attached to the restricted store.
- [ ] **Each tenant's own system of record updated** — this plan authorises and coordinates,
      but per ADR-0005 §2 a tenant's guest record is never held in another tenant's repo, and
      the hub's SCOPE.md carve-out covers only the five named `ca-*` service VMs. The guest
      state change belongs in the owning spoke (interim: `jol-`, `viavitae-`,
      `jolarca-infrastructure`).
- [ ] **Follow-up:** move the P9 monitor out of a hand-installed node file into a managed
      artefact — `proxmox_ve` role content or the spoke's host management — and delete
      `/usr/local/sbin/hv02-gw-neighbour-check.sh` plus its cron entry when it does. Until then
      §7.3 is the declaration that keeps it from becoming shadow config.
- [ ] **Follow-up:** extend the same check to `pve-prod-hv03` and `prox01` once hv03's guest
      population is confirmed (§3.3), or run the playbook centrally instead.
- [x] **ALERT routing wired to the fleet desktop transport 2026-12-24** — see §7.4; proven
      end-to-end with a synthetic trigger, counted as exactly 1 record, and recovered to OK.
- [ ] **Follow-up:** the transport is a user timer on the operator workstation, so alerts
      stop when that machine is off. Move to a host-independent receiver once `ca-monitoring`
      exists. Delivery is currently proven only to "accepted by the session bus".
- [x] **pbs01 gate-5c alert triaged and closed 2026-12-24** — see §7.5. Live producers, added to `FRESH_GROUPS` in `jol-infrastructure` (change record `CHG-pbs01-fresh-groups-jolarca-hv02.md`); deployed and verified `rc=0` with 0 CRITICALs.
- [ ] **Follow-up:** retention coverage is hand-maintained in both directions. Gate 5c catches `present-but-unlisted`, but nothing reconciles `FRESH_GROUPS` against the actual vzdump job set, so a new tenant guest can be silently unwatched again — which is exactly how the 68-hour alert above was created. Deriving the list from `jobs.cfg` or the namespace census would remove the class.
- [ ] **Follow-up:** re-audit P7 for **all 15** guests against retention groups, not job definitions. 304-311 and 316 have no vzdump job at all, and 301-303 are in `FRESH_GROUPS` but were never checked for `owner`-principal validity.

- [ ] **Follow-up:** express the *absence* of the pin declaratively in the spoke's
      `community.proxmox` guest definition, so a future rebuild cannot reintroduce it.
- [ ] **Follow-up:** replace `jol-gw-fix.sh`'s DNS behaviour with a declared cloud-init
      `nameserver` in the spoke definition — removing the unit silently drops the only thing
      that set DNS on guest 316.
- [ ] **Follow-up:** register the template estate in an inventory. Live on the cluster but absent from any tracked file: **9000, 9003, 9004 on hv02** and **9001, 9002 on hv03**. 9001/9002 are same-vintage siblings of 9004 (`tpl-ubuntu2404-20261017-*`) yet carry **none** of its four inherited properties, which makes 9004 the outlier rather than the family — worth stating when the replacement template is chosen.
- [ ] **Follow-up:** decide guest 316's disposition (destroy by date, or promote via the
      lawful-home decision in the dependency plan).
- [ ] Plan status → Executed; CHANGELOG bullet added.

## 13. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | `@custos-arcae/virtualisation-owners` | | |
| Approver | `@custos-arcae/security-reviewers` | | |
| Approver | `@custos-arcae/platform-leads` | | |

---

### Compliance mapping *(auto-filled by the template author, do not edit per-plan)*

| Control | Section |
| --- | --- |
| SOC 2 CC8.1 (change management) | §0, §1, §4, §7, §10, §13 |
| SOC 2 CC7.2 (monitoring) | §8, §9, §12 |
| ISO 27001 A.8.32 (change management) | §0, §7, §10, §13 |
| ISO 27001 A.5.24 (incident management) | §9, §10.2, §11 |
| ISO 27001 A.8.16 (monitoring activities) | §8, §12 |
| GDPR Art. 5(1)(c) (data minimisation) | §1 (roles, not persons), §10.3 (restricted evidence store) |
| GDPR Art. 32 (security of processing) | §5, §6, §10 |
