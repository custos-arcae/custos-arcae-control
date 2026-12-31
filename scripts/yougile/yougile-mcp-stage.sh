#!/usr/bin/env bash
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/yougile-mcp-stage.sh
# PURPOSE      : idempotently stage the yougile MCP entry in the Qoder JetBrains user config
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/yougile-mcp-stage.sh
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
# yougile-mcp-stage.sh - idempotently stage the yougile MCP entry in the Qoder
# user config so the plugin re-imports it on reload/restart.
# RUNS ON: operator workstation (ubuntu). Writes one file; never deletes anything.
# UNDO:    yougile-mcp-rollback.sh        CHECK: yougile-mcp-check.sh
set -uo pipefail
[ "$(hostname)" = "ubuntu" ] || { echo "WRONG HOST: $(hostname)"; exit 1; }
U=/home/jol/.qoder/shared_client/mcp.json
BAK="$U.bak-20261229T183742"
if [ ! -f "$BAK" ]; then
  cp -p "$U" "$BAK" && chmod 600 "$BAK" && echo "backup created: $BAK"
fi
python3 - "$U" <<'PY'
import json, sys

p = sys.argv[1]
raw = open(p).read()
before = json.loads(raw)
if "yougile" in before["mcpServers"]:
    print("already staged: %d entries, nothing written" % len(before["mcpServers"]))
    sys.exit(0)

entry = {
    "command": "/bin/bash",
    "args": ["-lc",
             "source /home/jol/.hermes/fetch-secrets.sh && exec "
             "/home/jol/.hermes/mcp-yougile/.venv/bin/python "
             "/home/jol/.hermes/mcp-yougile/run_server.py"],
    "env": {
        "YOUGILE_BASE_URL": "https://yougile.jol.lan",
        "YOUGILE_SSL_CA_CERT": "/usr/local/share/ca-certificates/jol-internal-ca.crt",
    },
}

# Textual insertion so the five existing entries keep their exact bytes; only the
# new member is generated. Two nesting levels: keys at 4 spaces, fields at 6.
L = ['    "yougile": {', '      "command": %s,' % json.dumps(entry["command"]), '      "args": [']
L += ['        %s,' % json.dumps(a) for a in entry["args"][:-1]]
L += ['        %s' % json.dumps(entry["args"][-1]), '      ],', '      "env": {']
env = list(entry["env"].items())
L += ['        %s: %s,' % (json.dumps(k), json.dumps(v)) for k, v in env[:-1]]
L += ['        %s: %s' % (json.dumps(env[-1][0]), json.dumps(env[-1][1])), '      }', '    },']
block = "\n".join(L) + "\n"

anchor = '{\n  "mcpServers": {\n'
assert raw.startswith(anchor), "unexpected file head; refusing to write"
new = raw.replace(anchor, anchor + block, 1)

after = json.loads(new)                                  # must parse
assert "yougile" in after["mcpServers"]
for k, v in before["mcpServers"].items():                # originals untouched
    assert after["mcpServers"][k] == v, "original entry %s mutated" % k
assert "/api-v2" not in json.dumps(after["mcpServers"]["yougile"]), "base url must be site root"
assert "YOUGILE_API_KEY" not in new, "no credential belongs in this file"

open(p, "w").write(new)
print("staged: %d -> %d entries" % (len(before["mcpServers"]), len(after["mcpServers"])))
PY
/opt/projects/custosarcae/scripts/yougile-mcp-check.sh
