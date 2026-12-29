#!/usr/bin/env bash
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/verify-push.sh
# PURPOSE      : confirm the nightly 02:50Z push of VM 316 landed, judged by snapshot directory name on pbs01
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/verify-push.sh
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
# verify-push.sh - confirm the 02:50Z nightly push of VM 316 landed in namespace
# jol-hv02 on pbs01, judged by SNAPSHOT DIRECTORY NAME (not mtime: a restored or
# re-listed tree can carry a fresh mtime with no new backup).
#
# RUNS ON: operator workstation (ubuntu). It reads pbs01 over ssh as root - PBS
#          has no sudo and /backup-pool exists only there. Running the listing
#          locally would always report "missing": that is a wrong-host no-op.
# ROLLBACK: rm this file; systemctl --user cancel verify-push-once
# Exit: 0 = push present, 1 = push missing, 2 = could not determine (host/token)
set -uo pipefail
[ "$(hostname)" = "ubuntu" ] || { echo "WRONG HOST: $(hostname)"; exit 2; }
EXPECT="${1:-$(date -u +%Y-%m-%d)}"          # YYYY-MM-DD of the expected nightly
LOG=/opt/projects/custosarcae/logs/push-verify.log
mkdir -p "$(dirname "$LOG")"

OUT=$(timeout 60 ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 \
      -i ~/.ssh/id_ed25519 root@pbs01 \
      "ls -1 /backup-pool/pbs-store/ns/jol-hv02/vm/316/ 2>/dev/null" 2>/dev/null)
SSH_RC=$?
STAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

if [ "$SSH_RC" -ne 0 ] || [ -z "$OUT" ]; then
  echo "$STAMP EXPECT=$EXPECT INCONCLUSIVE (ssh rc=$SSH_RC, listing empty)" >> "$LOG"
  echo "INCONCLUSIVE: cannot read pbs01 namespace listing (rc=$SSH_RC)"
  exit 2
fi

MATCH=$(printf '%s\n' "$OUT" | grep -E "^${EXPECT}T" | sort | tail -1)
PREV=$(printf '%s\n' "$OUT" | grep -E '^20' | sort | tail -1)
COUNT=$(printf '%s\n' "$OUT" | grep -cE '^20')
if [ -n "$MATCH" ]; then
  echo "$STAMP EXPECT=$EXPECT PRESENT snapshot=$MATCH total_snapshots=$COUNT" >> "$LOG"
  echo "PUSH OK: $MATCH present ($COUNT snapshots total)"
  exit 0
else
  # Distinguish "the push failed" from "the job never ran": if an earlier nightly
  # exists, the cadence broke at this one; the ACL grant is not required for push
  # (only the namespace DatastorePowerUser row is), so a break here is not evidence
  # of the audit grant.
  echo "$STAMP EXPECT=$EXPECT MISSING newest_present=$PREV total_snapshots=$COUNT" >> "$LOG"
  echo "PUSH MISSING: no ${EXPECT}T* snapshot; newest is ${PREV:-none} ($COUNT total)"
  exit 1
fi
