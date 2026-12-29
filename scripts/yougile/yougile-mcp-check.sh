#!/usr/bin/env bash
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/yougile-mcp-check.sh
# PURPOSE      : read-only: report whether the yougile entry reached config, store and loader output
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/yougile-mcp-check.sh
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
# yougile-mcp-check.sh - read-only: did the yougile entry reach the plugin?
# RUNS ON: operator workstation (ubuntu). Changes nothing. Exit 0 only when LOADED.
set -uo pipefail
[ "$(hostname)" = "ubuntu" ] || { echo "WRONG HOST: $(hostname)"; exit 1; }
MD=/home/jol/.qoder/shared_client/projects/-opt-projects-custosarcae-repos-custos-arcae-control/mcps
python3 - <<'PY'
import hashlib, json, os, time
U="/home/jol/.qoder/shared_client/mcp.json"
L="/home/jol/.qoder/shared_client/extension/local/mcp.json"
raw=open(U,"rb").read(); u=json.loads(raw); loc=json.load(open(L))
in_user="yougile" in u.get("mcpServers",{})
in_loc="yougile" in loc.get("mcpServers",{})
md5=hashlib.md5(raw).hexdigest(); stored=loc.get("userConfigMD5")
print("1 staged in user config   :", in_user, "(%d entries)" % len(u.get("mcpServers",{})))
print("2 imported to local store :", in_loc, "(%d entries)" % len(loc.get("mcpServers",{})))
print("3 drift signal present    :", md5 != stored, "  md5=%s stored=%s" % (md5[:12], (stored or "")[:12]))
print("  local store last written:", time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(os.stat(L).st_mtime)))
PY
echo "4 loader output dir        : $(ls -1 "$MD" 2>/dev/null | tr '\n' ' ')"
if [ -d "$MD/yougile" ]; then echo "VERDICT: LOADED"; exit 0; fi
echo "VERDICT: NOT LOADED (restart or reload the IDE; the plugin imports on load)"
exit 1
