# YouGile configuration audit — self-serve tooling
> **Provenance**: tracked copy of workstation tooling under audit; authored
> 2026-12-29. Deployed byte-identical to
> `/opt/projects/custosarcae/scripts/README-audit.md`; sha256 in `MANIFEST.sha256`.
> `README-audit.md`: guide to the YouGile audit tooling: entry points, exit codes, boundaries, rollback


## What is here

| Path | Purpose |
|---|---|
| `yougile-audit.sh` | Runs all nine checks (C1–C9) and prints the markdown table. **Single source of truth** for the audit state. |
| `yougile-audit-daily.sh` | Wrapper used by the systemd service: adds ISO timestamps, appends to the log, always exits 0. |
| `C6-C7-owner-actions.md` | Copy-paste checklist for the only two outstanding checks. Both are owner-only. |
| `~/.config/systemd/user/yougile-audit.{service,timer}` | Daily run at 06:00, `Persistent=true`, log only. |
| `/opt/projects/custosarcae/logs/yougile-audit.log` | Append-only audit history. |
| `/opt/projects/custosarcae/logs/yougile-audit-YYYYMMDD.json` | Machine-readable result (`--json`). |

## Reading the result

Exit codes: **0** = 9/9 PASS · **2** = only owner-blocked checks outstanding (C6/C7)
· **1** = any other failure, **or a probe could not run**. A check that could not be
measured reports `ERROR`, never `PASS`.

Verdict line: `YouGile is <N> of 9 PASS`.

## Flags

- `--verbose` — per-project detail
- `--json` — also write the dated JSON into `logs/`
- `--skip-agent` — omit the C5 live agent-turn probe. **The timer uses this**, so a
  scheduled run never depends on model credits; paid models on this account have no
  balance and only `upstage/solar-mini-4-5:free` can execute a Hermes turn.

## Reaching 9/9

When the verdict reads `YouGile is 9 of 9 PASS` and the script exits 0, **no agent
work remains on this task**. The timer keeps logging daily; that is the whole
maintenance model. Do not open further YouGile audits, records or percentage
reports while 9/9 holds — the standing rule is that new records are written only
when a check fails or a record needs correcting.

## Systemd units (tracked here)

`scripts/yougile/systemd/` holds the four user units that drive the checks. They are
tracked because a transient `systemd-run` unit lives only under `/run/user/1000/` and
**disappears on logout or reboot**, so `Persistent=true` on it cannot catch up after the
machine is off. On-disk units do.

| Unit | Deployed to | Schedule |
|---|---|---|
| `verify-push.timer` / `.service` | `~/.config/systemd/user/` | daily `03:20:00 UTC`, `Persistent=true`, jitter 120 s |
| `yougile-audit.timer` / `.service` | `~/.config/systemd/user/` | daily `06:00` local, `Persistent=true` |

Drift check for the whole set (15 tracked files, both deployed locations):

```bash
cd /opt/projects/custosarcae/repos/custos-arcae-control/scripts/yougile && sha256sum -c MANIFEST.sha256
```

Rollback: `systemctl --user disable --now verify-push.timer yougile-audit.timer`, then remove
the unit files. Neither unit mutates anything - both only run read-only audits and append logs.

## Deliberate boundaries

- **This tooling never fixes anything.** It does not mint, revoke, edit `mcp.json`,
  write Hermes config, or touch the IDE cache.
- Do **not** edit the incident record from here — it lives in hub **PR #65**
  (`docs/incidents/2026-12-29-apikey-disclosure.md`).
- Do **not** edit the spoke correction from here — it lives in spoke **PR #359**
  (`docs/dev-setup/qoder-setup.md`).
- C6 is judged from the IDE loader's generated `mcps/yougile/` artefact, reported
  `ERROR` if it is older than 7 days. That directory is a **per-reload view, not a
  cumulative list**: measured 2026-12-29 20:35:54 it held only `yougile` after the
  import, having held `browser-use` and `jb-helper` minutes earlier while both kept
  working. Never infer another server's absence from it. The authoritative signal is
  the runtime status view reporting `connected` with a tool list.
- C7 is judged three ways — `users/me` status, the server's own key-registry mtime,
  and a byte-comparison of the stored value against the disclosed one. The registry
  check exists because a client-side file change alone is a cosmetic rotation.
- No output of this tooling, log or JSON contains a key value; verified by
  byte-search of the produced artefacts.

## Rollback

```bash
systemctl --user disable --now yougile-audit.timer
rm ~/.config/systemd/user/yougile-audit.service ~/.config/systemd/user/yougile-audit.timer
rm /opt/projects/custosarcae/scripts/yougile-audit.sh \
   /opt/projects/custosarcae/scripts/yougile-audit-daily.sh \
   /opt/projects/custosarcae/scripts/C6-C7-owner-actions.md \
   /opt/projects/custosarcae/scripts/README-audit.md
```
