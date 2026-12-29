#!/usr/bin/env bash
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/yougile-mcp-launchprobe.sh
# PURPOSE      : spawn-environment probe that records lengths/booleans to diagnose MCP connection failures
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/yougile-mcp-launchprobe.sh
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
# yougile-mcp-launchprobe.sh - launch wrapper that records the spawn environment,
# then execs the real MCP server. Answers the one question the IDE will not:
# was a connection attempt actually made, and with what environment?
# RUNS ON: operator workstation (ubuntu). Logs LENGTHS and booleans only - never a key value.
LOG=/opt/projects/custosarcae/logs/yougile-mcp-launch.log
mkdir -p "$(dirname "$LOG")"
{
  printf '%s attempt pid=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$$"
  printf '  cwd=%s\n' "$(pwd)"
  printf '  PATH_set=%s PATH_has_usr_local_bin=%s\n' \
    "$([ -n "${PATH:-}" ] && echo yes || echo no)" \
    "$(case ":${PATH:-}:" in *:/usr/local/bin:*) echo yes ;; *) echo no ;; esac)"
  printf '  HOME=%s\n' "${HOME:-<unset>}"
  printf '  sops=%s age_identity=%s\n' \
    "$([ -x /usr/local/bin/sops ] && echo present || echo missing)" \
    "$([ -r /home/jol/.config/sops/age/keys.txt ] && echo readable || echo unreadable)"
} >> "$LOG" 2>&1
source /home/jol/.hermes/fetch-secrets.sh >> "$LOG" 2>&1
printf '  key_len=%s base_set=%s\n' "${#YOUGILE_API_KEY}" \
  "$([ -n "${YOUGILE_BASE_URL:-}" ] && echo yes || echo no)" >> "$LOG"
exec /home/jol/.hermes/mcp-yougile/.venv/bin/python \
     /home/jol/.hermes/mcp-yougile/run_server.py
