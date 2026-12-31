#!/usr/bin/env bash
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/yougile-mcp-rollback.sh
# PURPOSE      : restore the pre-staging backup of the Qoder user config (the UNDO, not a check)
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/yougile-mcp-rollback.sh
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
# yougile-mcp-rollback.sh - REMOVE the staged yougile entry by restoring the backup.
# This is the UNDO. Do not run it to "check" anything - use yougile-mcp-check.sh.
set -uo pipefail
[ "$(hostname)" = "ubuntu" ] || { echo "WRONG HOST: $(hostname)"; exit 1; }
U=/home/jol/.qoder/shared_client/mcp.json
BAK="$U.bak-20261229T183742"
[ -f "$BAK" ] || { echo "ABORT: backup missing: $BAK"; exit 1; }
cp -p "$BAK" "$U"
echo "restored from $BAK"
md5sum "$U"
grep -c yougile "$U"
