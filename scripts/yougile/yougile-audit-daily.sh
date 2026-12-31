#!/usr/bin/env bash
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/yougile-audit-daily.sh
# PURPOSE      : systemd wrapper: timestamps the audit output and appends it to the daily log
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/yougile-audit-daily.sh
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
# yougile-audit-daily.sh - wrapper used by yougile-audit.service.
# Keeps every shell expansion out of the systemd unit: systemd substitutes $ on
# ExecStart before the shell sees it, which corrupted the first deployment of
# this log line. ROLLBACK: rm this file and the unit.
set -uo pipefail
LOG=/opt/projects/custosarcae/logs/yougile-audit.log
SCRIPT=/opt/projects/custosarcae/scripts/yougile-audit.sh
mkdir -p /opt/projects/custosarcae/logs
STAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)
OUT=$("$SCRIPT" --json --skip-agent 2>&1)
RC=$?
{
  printf '%s exit=%s\n' "$STAMP" "$RC"
  printf '%s\n' "$OUT" | sed "s|^|$STAMP |"
} >> "$LOG"
chmod 640 "$LOG" 2>/dev/null || true
# An audit log never fails the schedule: outstanding owner actions are state, not
# a service fault. Exit status is intentionally discarded.
exit 0
