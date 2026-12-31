# C6 / C7 — owner actions (no agent involvement possible)
> **Provenance**: tracked copy of workstation tooling under audit; authored
> 2026-12-29. Deployed byte-identical to
> `/opt/projects/custosarcae/scripts/C6-C7-owner-actions.md`; sha256 in `MANIFEST.sha256`.
> `C6-C7-owner-actions.md`: owner copy-paste checklist for checks C6 (Qoder MCP) and C7 (admin key rotation)


Everything runs on the **operator workstation** (`ubuntu`) unless labelled.
Each block asserts the host and ends with a line whose output differs between a
real change and a no-op. Verify each result before moving on.
Current state: `7 of 9 PASS` — C6 and C7 are the only outstanding checks.

Re-audit at any time:

```bash
[ "$(hostname)" = "ubuntu" ] || { echo "WRONG HOST: $(hostname)"; exit 1; }
/opt/projects/custosarcae/scripts/yougile-audit.sh --verbose
echo "exit=$?  (0=9/9, 2=owner actions outstanding, 1=something else failed)"
```

---

## C6 — Qoder MCP registration (about 5 minutes, UI only)

Editing any `mcp.json` by hand does **not** work: the plugin does not read
`~/.qoder/mcp.json`, and the two files that match the loaded set are not
identified as authoritative. Use the settings page.

1. **Settings → Qoder → MCP Servers → Add server**
2. Name: `yougile`
3. Paste this configuration. **Before pasting, confirm all four conditions:**
   `YOUGILE_BASE_URL` is the site root with **no** `/api-v2` suffix (the server
   appends it itself, so a suffixed value doubles the path); the CA path is
   `/usr/local/share/ca-certificates/jol-internal-ca.crt`; there is **no** key
   value anywhere in it; and the fetch script still exists at
   `/home/jol/.hermes/fetch-secrets.sh`.

   ```json
   {
     "mcpServers": {
       "yougile": {
         "command": "/opt/projects/custosarcae/scripts/yougile-mcp-launchprobe.sh",
         "args": [],
         "env": {
           "YOUGILE_BASE_URL": "https://yougile.jol.lan",
           "YOUGILE_SSL_CA_CERT": "/usr/local/share/ca-certificates/jol-internal-ca.crt"
         }
       }
     }
   }
   ```

   The `/bin/bash -lc` form was staged twice on 2026-12-29 and never produced a
   connection. This direct-executable form connected at 20:38 and enumerated 15
   tools. The two variables (command form, and elapsed time since the import) are
   confounded - the plugin only spawns at import time - so this is recorded as
   observation, not as a proven cause. The wrapper appends each spawn's environment
   to `logs/yougile-mcp-launch.log` (lengths and booleans only, never a key value),
   which is what finally showed the earlier failures were spawn-side, not config-side.

4. Save, then confirm the entry reads **connected**, not `MCP_CONNECTION_FAILED`.
   The five pre-existing user entries on that page are all failing; do not read
   their state as belonging to `yougile`.

   **What a committed save actually looks like.** The plugin writes the two
   `shared_client` MCP files **as a pair, within milliseconds of each other** —
   measured on the last successful save: `2026-11-23 12:34:56.675688251` and
   `.676688258`. So after pressing Save, both mtimes must move to now and both must
   contain `yougile`. If neither moved, the dialog never committed (dismissed
   without Apply, a validation error, or the Market tab instead of MCP Servers). If
   only one moved, report it as a defect rather than retrying. Two failed attempts
   on 2026-12-29 wrote **nothing** while the IDE kept refreshing other servers'
   loader output, which is why the mtime pair — not the UI's own message — is the
   evidence to trust.
5. In chat: `List YouGile projects`
6. Expect: `custos-arcae, journeyoflife, jolarca, viavitae` (plus `Example Project`).
7. Confirm the loader produced its artefact, then re-audit:

   ```bash
   [ "$(hostname)" = "ubuntu" ] || { echo "WRONG HOST: $(hostname)"; exit 1; }
   ls ~/.qoder/shared_client/projects/-opt-projects-custosarcae-repos-custos-arcae-control/mcps/
   /opt/projects/custosarcae/scripts/yougile-audit.sh | tail -4
   ```

   Expect `yougile` in that listing and `C6 ... PASS`.
   Verdict should read **`YouGile is 8 of 9 PASS`**, or `9 of 9` if C7 is done.

---

## C7 — Rotate and revoke the admin key (about 10 minutes)

### WARNING — read before doing anything

- Four earlier `POST /api-v2/auth/keys` attempts from this workstation all
  returned **401** (`17:01:25`, `17:01:25`, `17:02:04`, `17:03:44` in the guest's
  nginx access log). None returned 201, so no key has ever been minted.
- This instance has **one** admin seat and **no** password-reset channel
  (`smtp` is empty in `conf.json`).
- A lockout is recoverable **only** by restoring VM 316 from backup.
- **Do not attempt the mint until browser sign-in has succeeded.** A 401 does not
  distinguish a wrong login from a wrong password, so guessing is not cheap here.

### Step 1 — confirm the password in a browser

1. Open `https://yougile.jol.lan` and sign in with the admin account.
2. **If sign-in fails: STOP.** The password is wrong and the mint will also fail.
   Recover the password first; do not test it against the mint endpoint.
3. If it succeeds, the credential pair is confirmed and you may proceed.

### Step 2 — mint

```bash
[ "$(hostname)" = "ubuntu" ] || { echo "WRONG HOST: $(hostname)"; exit 1; }
umask 077
curl -sS -o /tmp/yg-mint.json -w 'mint HTTP=%{http_code}\n' -X POST \
  https://yougile.jol.lan/api-v2/auth/keys \
  --cacert /usr/local/share/ca-certificates/jol-internal-ca.crt \
  -H 'Content-Type: application/json' \
  -d '{"login":"<ADMIN_EMAIL>","password":"<ADMIN_PASSWORD>","companyId":"c56123b5-2ea2-4f79-999d-55401876e154"}'
# accept ONLY 201. Any 401 = credential rejected: STOP, do not retry blindly.
python3 -c "import json;d=json.load(open('/tmp/yg-mint.json'));print('mint returned a key:',bool(d.get('key') or d.get('data')))"
```

Server-side proof that the mint actually landed (`/opt/projects/journeyoflife`
shell, ssh alias `hv02` hops to the guest; shown here as the direct ssh call):

```bash
ssh ca-lab-admin@10.40.40.72 "sudo stat -c '%y %s' /opt/yougile/yougile/database/db.api-key.data"
```

Expect the date to be **today** and the size to differ from `504`. If it still
reads `2026-12-28 17:51:34 ... 504`, nothing was created and no later step will work.

### Step 3 — store the new key

```bash
sops --edit ~/.local/share/custos-secrets/yougile.enc.yaml   # set yougile.admin_key
# verify without printing the value:
python3 -c "
import subprocess,json
k=subprocess.run(['sops','--decrypt','--extract','[\"yougile\"][\"admin_key\"]',
  '/home/jol/.local/share/custos-secrets/yougile.enc.yaml'],capture_output=True,text=True).stdout.strip()
print('stored key length:',len(k))"
shred -u /tmp/yg-mint.json
```

### Step 4 — restart the consumer

```bash
systemctl --user restart hermes-gateway.service
systemctl --user is-active hermes-gateway.service    # expect: active
timeout 120 hermes mcp test yougile 2>&1 | grep -E "Connected|discovered"
```

### Step 5 — revoke the disclosed key

```bash
NEW=$(python3 -c "import subprocess;print(subprocess.run(['sops','--decrypt','--extract','[\"yougile\"][\"admin_key\"]','/home/jol/.local/share/custos-secrets/yougile.enc.yaml'],capture_output=True,text=True).stdout.strip())")
curl -sS -o /dev/null -w 'revoke HTTP=%{http_code}\n' -X DELETE \
  "https://yougile.jol.lan/api-v2/auth/keys/<OLD_KEY>" \
  --cacert /usr/local/share/ca-certificates/jol-internal-ca.crt \
  -H "Authorization: Bearer $NEW"
unset NEW
```

The DELETE URL contains the old key, so it is written into
`/var/log/nginx/access.log` on guest 316. Scrub or fence that log afterwards.

### Step 6 — prove revocation (the only acceptable evidence)

```bash
# OLD must 401, store value must 200 with isAdmin=true
python3 - <<'PY'
import json,os,ssl,subprocess,urllib.request,urllib.error
ctx=ssl.create_default_context(cafile="/usr/local/share/ca-certificates/jol-internal-ca.crt")
ctx.verify_flags &= ~ssl.VERIFY_X509_STRICT
def probe(k,label):
    r=urllib.request.Request("https://yougile.jol.lan/api-v2/users/me",
                             headers={"Authorization":"Bearer "+k})
    try:
        with urllib.request.urlopen(r,timeout=45,context=ctx) as x:
            print("%-12s -> HTTP %d isAdmin=%s"%(label,x.status,json.load(x).get("isAdmin")))
    except urllib.error.HTTPError as e: print("%-12s -> HTTP %d"%(label,e.code))
NEW=subprocess.run(['sops','--decrypt','--extract','["yougile"]["admin_key"]',
   '/home/jol/.local/share/custos-secrets/yougile.enc.yaml'],capture_output=True,text=True).stdout.strip()
probe(NEW,"stored key")
print("expect: stored key 200, and the OLD key 401 (paste it yourself to test).")
PY
```

Rotation is **not** complete until the old value returns 401. Replacing the file
without revoking leaves the disclosed credential live.

Also replace or delete the guest copy, which is still the disclosed value:

```bash
ssh ca-lab-admin@10.40.40.72 "sudo stat -c '%y %s' /root/yougile-api-key"   # was 2026-12-26 20:23, 64 bytes
```

### Step 7 — re-audit

```bash
/opt/projects/custosarcae/scripts/yougile-audit.sh --verbose | tail -6
```

Expect `YouGile is 9 of 9 PASS` and `exit=0`.
