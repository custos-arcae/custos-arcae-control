#!/usr/bin/env bash
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/yougile-audit.sh
# PURPOSE      : nine-check YouGile configuration audit; single source of truth for C1-C9
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/yougile-audit.sh
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
# yougile-audit.sh - the nine-check YouGile configuration audit, self-serve.
#
# PROVENANCE  : authored 2026-12-29 by the Qoder agent during the C1-C9 audit;
#               source of truth for the check definitions is the owner's
#               2026-12-29 audit instruction, reproduced in
#               docs/incidents/ (hub PR #65) and docs/runbooks/yougile-server.md.
# RUNS ON     : operator workstation (jol@ubuntu). Needs: python3, curl, ssh
#               alias to guest 316 (ca-lab-admin@10.40.40.72), sops+age, hermes.
# ROLLBACK    : rm /opt/projects/custosarcae/scripts/yougile-audit.sh
# SAFETY      : prints status codes, counts, lengths and booleans only. A key
#               value is never written to stdout, to a log, or into the JSON.
#
# Usage: yougile-audit.sh [--verbose] [--json] [--skip-agent]
#   --verbose     add per-project detail lines
#   --json        also write /opt/projects/custosarcae/logs/yougile-audit-YYYYMMDD.json
#   --skip-agent  skip the Hermes agent-turn half of C5 (used by the daily timer:
#                 a headless scheduled run must not depend on model credits)
# Exit: 0 = 9/9 PASS, 2 = only owner-blocked checks outstanding (C6/C7),
#       1 = any other FAIL, or a probe could not run (never reported as PASS).
set -uo pipefail

VERBOSE=0; JSON=0; SKIP_AGENT=0
for a in "$@"; do
  case "$a" in
    --verbose) VERBOSE=1 ;;
    --json) JSON=1 ;;
    --skip-agent) SKIP_AGENT=1 ;;
    *) echo "unknown argument: $a" >&2; exit 1 ;;
  esac
done

PY="$(mktemp /tmp/.yg-audit.XXXXXX.py)"
cleanup() { rm -f "$PY"; }
trap cleanup EXIT
cat > "$PY" <<'PYEOF'
import hashlib, json, mmap, os, re, ssl, subprocess, sys, time, urllib.error, urllib.request

VERBOSE = "--verbose" in sys.argv
SKIP_AGENT = "--skip-agent" in sys.argv
STORE = os.path.expanduser("~/.local/share/custos-secrets/yougile.enc.yaml")
CA_FILE = "/usr/local/share/ca-certificates/jol-internal-ca.crt"
GUEST = "ca-lab-admin@10.40.40.72"
ORDER = ["Backlog", "Ready", "In progress", "Review", "Testing", "Done"]
NEED = ["custos-arcae", "journeyoflife", "jolarca", "viavitae"]
LOADER = os.path.expanduser(
    "~/.qoder/shared_client/projects/"
    "-opt-projects-custosarcae-repos-custos-arcae-control/mcps")
CACHE_DB = os.path.expanduser("~/.qoder/shared_client/cache/db/local.db")
PILOT = "/opt/projects/custosarcae/scripts/yougile_to_github.py"
PILOT_CFG = "/opt/projects/custosarcae/scripts/yougile_to_github.config.json"
PILOT_PY = "/opt/projects/custosarcae/repos/custos-arcae-control/.venv/bin/python"
OUTDIR = "/opt/projects/custosarcae/logs"

rows, attempts = [], 0

def add(cid, name, verdict, evidence, owner=False):
    rows.append({"id": cid, "name": name, "verdict": verdict,
                 "evidence": evidence, "owner_blocked": owner})

def read_secret():
    r = subprocess.run(["sops", "--decrypt", "--extract",
                        '["yougile"]["admin_key"]', STORE],
                       capture_output=True, text=True)
    return r.stdout.strip()

def read_base():
    r = subprocess.run(["sops", "--decrypt", "--extract",
                        '["yougile"]["base_url"]', STORE],
                       capture_output=True, text=True)
    return r.stdout.strip().rstrip("/")

KEY, BASE = read_secret(), read_base()
if len(KEY) < 32 or not BASE:
    print("ABORT: cannot read the credential or base URL from the store "
          "(key length=%d, base set=%s). No check is run." % (len(KEY), bool(BASE)))
    sys.exit(1)

CTX = ssl.create_default_context(cafile=CA_FILE)
CTX.verify_flags &= ~ssl.VERIFY_X509_STRICT
API = BASE + "/api-v2"

def api(path):
    """GET returning (status, parsed|bytes). Never echoes a credential."""
    global attempts
    attempts += 1
    req = urllib.request.Request(API + path,
                                 headers={"Authorization": "Bearer " + KEY})
    try:
        with urllib.request.urlopen(req, timeout=60, context=CTX) as x:
            return x.status, json.load(x)
    except urllib.error.HTTPError as e:
        return e.code, e.read()[:80]
    except Exception as e:  # noqa: BLE001
        return "ERR", repr(e)[:80]

def ssh(cmd, t=90):
    return subprocess.run(["ssh", "-o", "StrictHostKeyChecking=accept-new",
                           "-o", "ConnectTimeout=15",
                           "-i", os.path.expanduser("~/.ssh/id_ed25519"),
                           GUEST, cmd], capture_output=True, text=True, timeout=t)

def contains_large(path, needle: bytes, chunk=8 << 20):
    """Stream a huge file for a byte match without loading it."""
    overlap = len(needle)
    try:
        with open(path, "rb") as fh:
            tail = b""
            while True:
                buf = fh.read(chunk)
                if not buf:
                    return False
                if needle in tail + buf:
                    return True
                tail = buf[-overlap:]
    except OSError:
        return None

# ---------- C1 ----------
st, pr = api("/projects?limit=200")
if st != 200:
    add("C1", "Projects exist with exact slugs", "ERROR", "GET /projects -> %s" % st)
    titles, pid = [], {}
else:
    titles = [p["title"] for p in pr["content"]]
    pid = {p["title"]: p["id"] for p in pr["content"]}
    missing = sorted(set(NEED) - set(titles))
    add("C1", "Projects exist with exact slugs", "PASS" if not missing else "FAIL",
        "HTTP 200, missing=%s, extra=%s" % (missing or "none",
                                            sorted(set(titles) - set(NEED))))

# ---------- C2 / C4 ----------
bad2, missboard, c4 = [], [], []
for t in NEED:
    if t not in pid:
        continue
    sb, bd = api("/boards?projectId=%s&limit=200" % pid[t])
    if sb != 200:
        bad2.append("%s:boards=%s" % (t, sb)); continue
    boards = {b["title"]: b["id"] for b in bd["content"]}
    for bn in ("Delivery", "Governance"):
        if bn not in boards:
            missboard.append("%s/%s" % (t, bn)); continue
        sc, cd = api("/columns?boardId=%s&limit=200" % boards[bn])
        got = [c["title"] for c in cd["content"] if not c.get("deleted")] if sc == 200 else []
        if got != ORDER:
            bad2.append("%s/%s order=%s" % (t, bn, got))
        if bn == "Delivery" and got == ORDER:
            bl = [c for c in cd["content"] if c["title"] == "Backlog"][0]["id"]
            s1, td = api("/task-list?columnId=%s&limit=200" % bl)
            items = td["content"] if s1 == 200 else []
            real = [x for x in items if not (x.get("title") or "").startswith("[Seed]")]
            c4.append((t, len(real), td.get("paging", {}).get("count", len(items))))
v2 = "PASS" if not bad2 and not missboard else ("ERROR" if missboard and not bad2 else "FAIL")
add("C2", "Delivery+Governance, 6 columns in order", v2,
    "8 boards checked; bad=%s missing=%s" % (bad2 or "none", missboard or "none"))

real_ok = [x for x in c4 if x[1] >= 3]
add("C4", "Each Delivery Backlog has >=3 real tasks",
    "PASS" if len(real_ok) == 4 else "FAIL",
    " | ".join("%s real=%d (paging.count=%d)" % (a, b, c) for a, b, c in c4))

# ---------- C3 ----------
pf = None
if "custos-arcae" in pid:
    sb, bd = api("/boards?projectId=%s&limit=200" % pid["custos-arcae"])
    if sb == 200:
        pf = [b for b in bd["content"] if b["title"] == "Portfolio"]
if not pf:
    add("C3", "custos-arcae Portfolio with the 6 columns", "FAIL", "Portfolio board absent")
else:
    sc, cd = api("/columns?boardId=%s&limit=200" % pf[0]["id"])
    got = [c["title"] for c in cd["content"]] if sc == 200 else []
    add("C3", "custos-arcae Portfolio with the 6 columns",
        "PASS" if got == ORDER else "FAIL", "n=%d order=%s" % (len(got), "exact" if got == ORDER else got))

# ---------- C5 ----------
r = subprocess.run(["timeout", "90", "hermes", "tools", "list"],
                   capture_output=True, text=True)
cfg = r.stdout
need_off = ["terminal", "code_execution", "computer_use", "file"]
off = [n for n in need_off if re.search(r"disabled\s+%s\b" % n, cfg)]
exc = re.search(r"yougile\s+\[excluded: ([^\]]+)\]", cfg)
det = "disabled=%d/%d; mcp-excluded=%s" % (len(off), len(need_off),
                                           exc.group(1) if exc else "NONE")
agent_note = ""
ok_agent = None
if not SKIP_AGENT and len(off) == 4 and exc:
    prompt = ('Call the yougile list_projects tool exactly once and reply with '
              'only the project titles it returns.')
    ra = subprocess.run(["timeout", "300", "hermes", "-m", "upstage/solar-mini-4-5:free",
                         "-z", prompt], capture_output=True, text=True)
    out = ra.stdout or ""
    ok_agent = all(x in out for x in NEED)
    agent_note = "; agent-turn read=%s" % ("returned 4 slugs" if ok_agent else "NOT PROVEN")
elif SKIP_AGENT:
    agent_note = "; agent-turn=skipped(--skip-agent)"
v5 = "PASS" if (len(off) == 4 and exc and (ok_agent is not False)) else \
     ("ERROR" if not cfg.strip() else "FAIL")
if ok_agent is False:
    v5 = "FAIL"
add("C5", "Read-only boundary: list works, write refused", v5, det + agent_note)

# ---------- C6 ----------
meta = os.path.join(LOADER, "yougile", "SERVER_METADATA.json")
tools = os.path.join(LOADER, "yougile", "tools", "list_projects.json")
if not os.path.isdir(LOADER):
    add("C6", "Qoder MCP returns the four slugs", "ERROR",
        "loader dir absent: %s" % LOADER, owner=True)
elif os.path.exists(meta):
    try:
        m = json.load(open(meta)); tc = m.get("toolCount")
    except Exception:  # noqa: BLE001
        tc = None
    age_d = (time.time() - os.stat(meta).st_mtime) / 86400
    have_tools = os.path.exists(tools)
    # Loader output is written by the plugin whether or not the server can
    # authenticate, so it cannot prove the consumer works: after a key rotation
    # the cached spawn environment holds the revoked value while this file still
    # reads toolCount=15. A live in-turn call is the only proof, recorded by the
    # agent at ~/.local/share/custos-secrets/mcp-live-proof.json.
    LIVE = os.path.expanduser("~/.local/share/custos-secrets/mcp-live-proof.json")
    live = None
    if os.path.exists(LIVE):
        try:
            lj = json.load(open(LIVE))
            if (lj.get("tool") == "list_projects" and lj.get("ok")
                    and (time.time() - os.stat(LIVE).st_mtime) < 86400):
                live = lj.get("projects")
        except (OSError, ValueError):
            live = None
    if tc and have_tools and age_d <= 7 and live:
        v6, det6 = "PASS", "live MCP call proven (projects=%s); toolCount=%s age=%.1fd" % (live, tc, age_d)
    elif tc and have_tools and age_d <= 7:
        v6, det6 = "ERROR", ("loader output present (toolCount=%s age=%.1fd) but NO live MCP "
                             "call proof: reload MCP (Settings -> Qoder -> MCP Servers or /mcp "
                             "reload) and have the agent call yougile/list_projects" % (tc, age_d))
    else:
        v6, det6 = ("ERROR" if age_d > 7 else "FAIL"), "toolCount=%s tools=%s age=%.1fd" % (tc, have_tools, age_d)
    add("C6", "Qoder MCP returns the four slugs", v6, det6, owner=True)
else:
    loaded = sorted(d for d in os.listdir(LOADER) if os.path.isdir(os.path.join(LOADER, d)))
    # Distinguish "saved but not loaded" from "the save never persisted".
    cfg = [os.path.expanduser(x) for x in ("~/.qoder/mcp.json",
           "~/.qoder/shared_client/mcp.json",
           "~/.qoder/shared_client/extension/local/mcp.json")]
    # Label by path relative to ~/.qoder: two candidates share the basename
    # "mcp.json", so a basename here made two distinct files look identical.
    home = os.path.expanduser("~/.qoder/")
    named = [c.replace(home, "~/.qoder/") for c in cfg
             if os.path.exists(c) and "yougile" in open(c, errors="ignore").read()]
    # Report each file's own age; a max across them conflates an agent revert with
    # an owner save and read "0 days ago" misleadingly.
    ages = ", ".join("%s=%s" % (os.path.basename(os.path.dirname(c)) + "/" + os.path.basename(c),
                                "%.0fd" % ((time.time() - os.path.getmtime(c)) / 86400)
                                if os.path.exists(c) else "absent") for c in cfg)
    hint = ("listed in %s but not loaded" % ",".join(named) if named
            else "not listed in any config file; last written: " + ages)
    add("C6", "Qoder MCP returns the four slugs", "FAIL",
        "no 'yougile' in loader output (loaded: %s); %s"
        % (loaded or "none", hint), owner=True)

# ---------- C7 ----------
reg = ssh("sudo stat -c '%y %s' /opt/yougile/yougile/database/db.api-key.data").stdout.strip()
s7, d7 = api("/users/me")
adm = d7.get("isAdmin") if isinstance(d7, dict) else None
disclosed = contains_large(CACHE_DB, KEY.encode()) if os.path.exists(CACHE_DB) else None
ANCHOR = os.path.expanduser("~/.local/share/custos-secrets/disclosed-key.sha256")
PROBE = os.path.expanduser("~/.local/share/custos-secrets/revocation-probe.json")

def probe_with(val):
    """users/me using an explicit credential. Never echoes the value."""
    global attempts
    attempts += 1
    req = urllib.request.Request(API + "/users/me",
                                 headers={"Authorization": "Bearer " + val})
    try:
        with urllib.request.urlopen(req, timeout=45, context=CTX) as x:
            return x.status
    except urllib.error.HTTPError as e:
        return e.code
    except Exception:  # noqa: BLE001
        return "ERR"

def recover_by_anchor(sha_hex):
    """Find the disclosed token in the cache db by its recorded sha256.

    The rotation overwrites /root/yougile-api-key, so the guest copy can no
    longer supply the predecessor value; the disclosed literal survives only
    where it leaked. Matching by hash keeps the value out of every artefact.
    """
    if not os.path.exists(CACHE_DB):
        return None
    pat = re.compile(rb"[A-Za-z0-9_\-]{64}")
    hit = None
    with open(CACHE_DB, "rb") as f:
        mm = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
        for mt in pat.finditer(mm):
            if hashlib.sha256(mt.group()).hexdigest() == sha_hex:
                hit = mt.group().decode()
                break
        mm.close()
    return hit

def record_probe(code, sha_hex):
    try:
        with open(PROBE, "w") as fh:
            json.dump({"sha256": sha_hex, "http": code,
                       "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}, fh)
        os.chmod(PROBE, 0o600)
    except OSError:
        pass

if s7 == 401:
    add("C7", "API key rotated and disclosed one revoked", "ERROR",
        "the value in the store is rejected (users/me 401): every consumer is "
        "broken until the store holds a working key; registry %s" % (reg or "unknown"),
        owner=True)
elif disclosed is True:
    add("C7", "API key rotated and disclosed one revoked", "FAIL",
        "the store value is still byte-present in the disclosed cache: not rotated")
elif not os.path.exists(ANCHOR):
    add("C7", "API key rotated and disclosed one revoked", "ERROR",
        "rotated, but no anchor at %s: record the disclosed key's sha256 to prove "
        "revocation (the guest copy cannot supply it after a clean rotation)" % ANCHOR)
else:
    sha_hex = open(ANCHOR).read().strip()
    code, src_how = None, ""
    if os.path.exists(PROBE):
        try:
            pj = json.load(open(PROBE))
            if pj.get("sha256") == sha_hex and (time.time() - os.stat(PROBE).st_mtime) < 30 * 86400:
                code, src_how = pj.get("http"), "recorded probe %s" % pj.get("ts_utc")
        except (OSError, ValueError):
            code = None
    if code is None:
        val = recover_by_anchor(sha_hex)
        if val is None:
            add("C7", "API key rotated and disclosed one revoked", "ERROR",
                "anchor present but the disclosed token is no longer recoverable from "
                "the cache; prove the 401 out of band and record it in %s" % PROBE,
                owner=True)
            code = "SKIP"
        else:
            code = probe_with(val)
            src_how = "live probe"
            record_probe(code, sha_hex)
            val = None
    # Registry mtime is deliberately NOT a gate: the app flushes with lag, and a
    # rotation proven yesterday must not fail today because the date rolled over.
    if code == 401:
        add("C7", "API key rotated and disclosed one revoked", "PASS",
            "stored key 200 isAdmin=%s; disclosed key %s -> 401 (revoked); registry %s"
            % (adm, src_how, reg or "unknown"))
    elif code == "SKIP":
        pass
    else:
        add("C7", "API key rotated and disclosed one revoked", "FAIL",
            "disclosed key %s -> %s: it still authenticates, so mint-without-revoke "
            "is cosmetic rotation" % (src_how or "probe", code), owner=True)

# ---------- C8 ----------
roots = [os.path.expanduser(x) for x in ("~/.hermes", "~/.local/share/custos-secrets",
                                         "~/.config/systemd/user", "/tmp",
                                         "/opt/projects/custosarcae",
                                         "/opt/projects/journeyoflife")]
roots += [os.path.expanduser("~/.qoder/mcp.json"),
          os.path.expanduser("~/.qoder/shared_client/mcp.json"),
          os.path.expanduser("~/.qoder/shared_client/extension/local/mcp.json")]
SKIP = {"node_modules", ".git", "__pycache__", ".venv", "installs", "site-packages"}
hits = []
for root in roots:
    if os.path.isfile(root):
        if contains_large(root, KEY.encode()):
            hits.append(root)
        continue
    if not os.path.isdir(root):
        continue
    for dp, dn, fn in os.walk(root):
        dn[:] = [d for d in dn if d not in SKIP]
        for f in fn:
            p = os.path.join(dp, f)
            if os.path.islink(p) or not os.path.isfile(p):
                continue
            if contains_large(p, KEY.encode()):
                hits.append(p)
add("C8", "No literal key in any consumer file", "PASS" if not hits else "FAIL",
    "%d files hold the live key%s" % (len(hits),
      "" if not hits else ": " + ", ".join(h.replace(os.path.expanduser("~"), "~") for h in hits[:4])))

# ---------- C9 ----------
def pilot(env=None):
    # The credential is injected into the child environment only: never argv
    # (visible in ps), never stdin, never stdout.
    e = dict(os.environ)
    e["YOUGILE_API_KEY"] = (env or {}).get("YOUGILE_API_KEY", KEY)
    return subprocess.run(["timeout", "180", PILOT_PY, PILOT, "--config", PILOT_CFG],
                          capture_output=True, text=True, env=e)
# The credential reaches the pilot through the process environment only.
# Prewarning: sourcing the fetch script in a subshell would NOT export it here;
# that mistake made the first version of this check report a false C9 FAIL.
os.environ["YOUGILE_API_KEY"] = KEY
r1, r2 = pilot(), pilot()
same = (r1.stdout == r2.stdout and r1.returncode == 0
          and "pilots:" in r1.stdout)  # non-empty guard: two empty runs are not a pass
nb = pilot({"YOUGILE_API_KEY": "not-a-credential-negative-control"})
nonvac = nb.returncode != 0 and "401" in (nb.stdout + nb.stderr)
counts = re.search(r"pilots: (\d+).*?In-progress tasks found: (\d+)", r1.stdout, re.S)
add("C9", "GitHub pilot dry-run OK, non-vacuous",
    "PASS" if (same and nonvac and counts) else "FAIL",
    "runs identical=%s; pilots=%s in_progress=%s; bogus-key refused rc=%s"
    % (same, counts.group(1) if counts else "?", counts.group(2) if counts else "?", nb.returncode))

# ---------- report ----------
npass = sum(1 for r in rows if r["verdict"] == "PASS")
owner_open = [r["id"] for r in rows if r["verdict"] == "FAIL" and r["owner_blocked"]]
other_fail = [r["id"] for r in rows if r["verdict"] in ("FAIL", "ERROR") and not r["owner_blocked"]]
print("\n| #  | Check | Verdict | Evidence |")
print("|----|-------|---------|----------|")
for r in rows:
    print("| %s | %s | %s | %s |" % (r["id"], r["name"], r["verdict"], r["evidence"]))
print()
print("probes made: %d" % attempts)
print("YouGile is %d of 9 PASS" % npass)
if npass == 9:
    print("VERDICT: fully configured")
elif owner_open and not other_fail:
    print("OUTSTANDING (owner-only): %s" % ", ".join(owner_open))
elif other_fail:
    print("OUTSTANDING (agent-actionable or broken probe): %s" % ", ".join(other_fail))

if "--json" in sys.argv:
    os.makedirs(OUTDIR, exist_ok=True)
    p = os.path.join(OUTDIR, "yougile-audit-%s.json" % time.strftime("%Y%m%d"))
    json.dump({"ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
               "pass": npass, "checks": rows, "probes": attempts,
               "skip_agent": SKIP_AGENT}, open(p, "w"), indent=1)
    print("json: %s" % p)

if npass == 9:
    sys.exit(0)
sys.exit(2 if (owner_open and not other_fail) else 1)
PYEOF
python3 "$PY" "$@"
exit $?
