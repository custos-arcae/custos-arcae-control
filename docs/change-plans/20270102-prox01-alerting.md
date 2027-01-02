# Change plan: prox01 alert path is dead — prove it, decide the transport

| Field | Value |
| --- | --- |
| Change plan ID | `20270102-prox01-alerting` |
| Title | Replace prox01's silently-failing mail alerting with a working transport |
| Change class | monitoring / proxmox-ve |
| Environment | production/lt-vilnius-01 |
| Runbook | none — no runbook covers PVE notification targets |
| ADR | not required |
| Related | `20270102-prox01-backup-job.md` §13.2/§13.3, `20261224-hv02-arp-pin-removal.md` §7.4 (precedent) |
| Filed | 2027-01-02 |
| Status | Blocked on operator input (§6) |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `virtualisation-owners` |
| Approver | `platform-leads`; `security-reviewers` for any new egress |
| Rollback owner | `virtualisation-owners` |

## 2. Objective

`prox01-nightly` (and every future job on this host) currently **cannot report a failure**.
PVE prints `INFO: notified via target 'mail-to-root'`, which reads as success and is only a
handoff to the local MTA. A nightly failure would therefore be invisible until someone
noticed stale backups. This plan records the proof and the decision that must be taken
before any fix is applied.

## 3. Scope

`prox01` only: notification endpoint configuration, `/etc/pve/user.cfg` contact field,
optionally postfix `relayhost`. Out of scope: the router, `pbs01`'s own alerting (which has
its own documented ~19 h queueing defect), and any monitoring *content* — this is transport only.

## 4. Evidence (read-only, captured 2027-01-02)

Full record: `/root/evidence/prox01-9010-fix-20270102/mail-alert-test.txt` (`0600 root`).

Dead at **three independent layers** — fixing one alone does not restore alerting:

1. **No endpoint exists.** `/etc/pve/notification/` is absent; `pvesh get /cluster/notifications`
   lists zero endpoints. `rsyslog` is **not installed**, so `/var/log/mail.log` is not written —
   and in fact the file that held the original 01:12 evidence was **gone** 30 minutes later. The
   finding had to be re-derived from journald (`-t postfix/smtp -t postfix/bounce`), which is why
   `-u postfix` and `-o short-utc` are both wrong selectors on this build.
2. **External delivery bounces.** Repeated `status=bounced dsn=5.7.26` from Gmail:
   `DKIM = did not pass`, `SPF [prox01.jol.lan] with ip: [<site-egress-ip>] = did not pass`.
   The literal egress address is held only in the host evidence file (`0600`, restricted store
   per ADR-0010) and is **deliberately not recorded in Git**: this repository is still public,
   and `main` has never published a routable estate address — RFC1918 detail is inherent to the
   hub's purpose (ADR-0007 rejected "public with a scrub"), but a WAN address is a different
   class of disclosure. The finding does not depend on it.
   Additionally `connect to gmail-smtp-in…[2a00:1450::]:25: Network is unreachable` — no IPv6
   route, so the AAAA attempt always fails first. The `root@pam` contact is a personal
   consumer-domain mailbox; the address is **not recorded in Git** (GDPR, AGENTS §1).
3. **Local delivery cannot work either.** `postfix/local` logs
   `status=sent (delivered to command: /usr/libexec/proxmox-mail-forward)` — PVE substitutes its
   own forwarder for mailbox delivery, so nothing is ever stored. `/var/mail` and `/var/spool/mail`
   stayed empty after two explicit probes; `/etc/aliases` has no `root:` line.

**No internal relay exists.** tcp/25 is closed on `10.60.60.1`, `10.10.10.30`, `10.60.60.10`
(only `127.0.0.1:25`, postfix itself), and `jol.lan` has no MX record. Therefore the option
"configure `relayhost` to an internal SMTP" is **not available on this estate today**.

## 5. Options considered

| Option | Requires | Verdict |
| --- | --- | --- |
| (a) `relayhost` → internal SMTP | an SMTP relay | **Unavailable** — none exists (§4) |
| (b) PVE notification target `mail` | a relay + a role mailbox | Blocked on the same missing relay |
| (c) notification target `webhook` / `gotify` | a reachable endpoint | ca-monitoring is not deployed → no endpoint yet |
| (d) notification target `script` | a script tracked in this repo, deployed to the node | Feasible; must follow the `ansible/files/` master-copy pattern or it becomes the shadow-config class this estate already hit once |
| (e) **Workstation pull model** (`jol-fleet-health-pull.sh` + desktop notify) | ssh reachability + a compliant check script | **Precedent-backed**: chosen for `hv02` in `20261224-hv02-arp-pin-removal` §7.4 for exactly this reason, proven end-to-end there |
| (f) Replace `root@pam` personal contact with a role address | an authoritative role address | Necessary but **not sufficient** — still no relay; and inventing an address is forbidden (AGENTS §1.5) |

**Recommended:** (e) now for failure visibility, plus (f) as a hygiene change once the operator
supplies the role address, plus (c) revisited when ca-monitoring exists. Email stays an
accepted gap until a relay exists.

## 6. Blocking input required (do not fabricate)

- `TODO(platform-leads):` authoritative alert destination (role address, or relay host+port, or
  webhook URL) — none may be invented.
- `TODO(platform-leads):` decision on whether prox01 may send mail directly to a consumer
  provider at all, given it fails SPF regardless.

## 7. Apply steps (once §6 is answered)

| # | Step | Gate variable | Reversible? |
| --- | --- | --- | --- |
| 1 | Capture `/etc/pve/user.cfg` + `/etc/pve/notification/` state to the evidence dir | — | yes (copy) |
| 2 | Define the chosen endpoint under `/etc/pve/notification/` (or register the node target in the workstation puller) | operator-approved destination | yes (remove file / TARGETS line) |
| 3 | Replace the personal contact on `root@pam` with the role address | `TODO` resolved | yes |
| 4 | **Prove delivery by effect, not by the `notified via` line**: trigger one real notification and observe it at the destination (puller log / notify / target log) | — | n/a |
| 5 | Add the result to this plan and to `CHANGELOG.md` | — | yes |

Verification must never accept `notified via target` as success — this session proved that line
prints while every message bounces.

## 8. Stop conditions

- If the destination would have to be invented → stop (§6).
- If a script target is chosen but no tracked master copy exists in `ansible/files/` → stop;
  deploying node-local-only code is the defect class this estate already recorded once.
- If any change requires opening new egress from prox01 → security review first.

## 9. Recovery

Remove the notification endpoint file and/or restore `user.cfg` from the §7.1 copy;
`postconf -n` diff if `relayhost` was touched. No service restart is needed for `/etc/pve`
files; postfix reload only if `main.cf` changed. Worst case: alerting remains dead, which is
the current state, so rollback cannot make detection worse.

## 10. Approval

Applied: **nothing yet**. This document records the diagnosis and the decision required.
