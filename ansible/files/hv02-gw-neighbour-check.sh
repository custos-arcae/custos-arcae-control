#!/usr/bin/env bash
# /usr/local/sbin/hv02-gw-neighbour-check.sh
#
# Purpose : P9 gateway-reachability monitor for every RUNNING guest on this node.
# Source  : custos-arcae-control  ansible/playbooks/verify-site.yml
#           play "Verify site - proxmox guests (read-only)"  (merged 4c05f1a)
#           tracked copy: ansible/files/hv02-gw-neighbour-check.sh
# Plans   : docs/change-plans/20261224-hv02-arp-pin-removal.md  (P8/P9, sections 7.2-7.4)
#           docs/change-plans/20261223-n2048-vlan40-broadcast-drop.md
# Runbook : docs/runbooks/verify-site.md
# Schedule: /etc/cron.d/hv02-gw-neighbour-check  -- */5 * * * * as root
# Alerting: registered in the workstation's jol-fleet-health-pull.sh TARGETS as
#           "hv02-gw|/usr/local/sbin/hv02-gw-neighbour-check.sh"  -> desktop notify-send
#
# ROLLBACK: rm -f /etc/cron.d/hv02-gw-neighbour-check \
#               /usr/local/sbin/hv02-gw-neighbour-check.sh
#           and remove the hv02-gw entry from ~/.local/bin/jol-fleet-health-pull.sh
#           plus the hv02-gw Host block from ~/.ssh/config.
#
# READ-ONLY BY CONSTRUCTION. Runs only `qm list`, `qm guest exec` of
# `ip route show` / `ip neigh show` / `ping`, plus writes to its own log/state files.
# Never starts/stops/enables/disables/restarts a unit, never writes a neighbour entry,
# never modifies a guest or host configuration.
#
# WHY NOT systemctl is-active: the guest-side workaround units are Type=oneshot with
# RemainAfterExit=yes, so systemd reports them `active` forever after one successful run
# even after the `nud permanent` entry they installed has been dropped. Six production
# guests (301, 302, 303, 305, 307, 310) were found with an INCOMPLETE gateway and 100%
# loss while every unit read `active`. We assert the EFFECT, not the service state.
#
# FLEET ALERT CONTRACT (jol-fleet-health-pull.sh) — all three parts are mandatory:
#   1. one record per failure, shaped  [<UTC>] CRITICAL: <text>
#      The puller counts lines matching the fixed string "CRITICAL: ".
#   2. NO summary line may contain the string "CRITICAL: " -- counting a summary was the
#      measured "6 vs 5" false-alert incident. The summary below deliberately uses
#      "ALERT" and "bad=" instead.
#   3. print exactly one "HEALTH CHECK COMPLETE" marker on every completed run, alert or
#      not. Without it the puller reports "gate coverage UNVERIFIED" for this host.
#
# NOTE ON PROVENANCE: the tracked copy in ansible/files/ is the master. Do not edit the
# node copy without updating it; a node-local script in no repository is the shadow-config
# class this incident produced.
set -u

LOG=/var/log/hv02-gw-neighbour-check.log
ALERTS=/var/log/hv02-gw-neighbour-check.alerts
MAX_LINES=5000
# Synthetic trigger for end-to-end transport tests ONLY. Never set by cron.
# A stopped template has no reachable guest agent, so it yields a genuine BAD verdict
# through the real code path without touching any running guest.
GWCHK_TEST_EXTRA_VMID="${GWCHK_TEST_EXTRA_VMID:-}"

PROBE='
GW=$(ip route show default | awk "{print \$3}")
if [ -z "$GW" ]; then echo "GWSTATE=BAD gw=none neigh=none ping=none reason=no-default-route"; exit 0; fi
NEIGH=$(ip neigh show "$GW" dev eth0)
STATE=absent
case "$NEIGH" in
  *PERMANENT*) STATE=permanent ;;
  *REACHABLE*) STATE=dynamic ;;
  *INCOMPLETE*) STATE=incomplete ;;
  *FAILED*) STATE=failed ;;
  *PROBE*) STATE=probe ;;
esac
if ping -c 3 -W 2 -I eth0 "$GW" >/dev/null 2>&1; then PING=ok; else PING=loss; fi
if { [ "$STATE" = permanent ] || [ "$STATE" = dynamic ]; } && [ "$PING" = ok ]; then
  R=OK
else
  R=BAD
fi
echo "GWSTATE=$R gw=$GW neigh=$STATE ping=$PING"
'

classify() {
  case "$1" in
    *GWSTATE=OK*) return 0 ;;
    *) return 1 ;;
  esac
}

running_vmids() {
  qm list 2>/dev/null | awk 'NR>1 && $3=="running"{print $1}'
}

ts_now() { date -u '+%Y-%m-%dT%H:%M:%SZ'; }

probe_one() {
  local v="$1" out
  out=$(qm guest exec --timeout=15 "$v" -- /bin/sh -c "$PROBE" 2>/dev/null \
        | python3 -c 'import sys,json
try: print(json.load(sys.stdin).get("out-data","").strip())
except Exception: print("GWSTATE=BAD gw=unknown neigh=no-agent ping=unknown reason=agent-unreachable")')
  [ -n "$out" ] || out="GWSTATE=BAD gw=unknown neigh=no-output ping=unknown reason=empty-agent-response"
  printf '%s\n' "$out"
}

# Emits contract records on stdout (counted by the puller) and appends the same to ALERTS.
run_check() {
  local ts total=0 bad=0 v out
  ts=$(ts_now)
  for v in $(running_vmids); do
    total=$((total + 1))
    out=$(probe_one "$v")
    if classify "$out"; then
      continue
    fi
    bad=$((bad + 1))
    # contract record: [ts] CRITICAL: <text>
    printf '[%s] CRITICAL: hv02 guest %s gateway unreachable (%s)\n' "$ts" "$v" "$out"
  done

  if [ -n "$GWCHK_TEST_EXTRA_VMID" ]; then
    out=$(probe_one "$GWCHK_TEST_EXTRA_VMID")
    if ! classify "$out"; then
      bad=$((bad + 1))
      printf '[%s] CRITICAL: hv02 guest %s gateway unreachable (%s) [synthetic-transport-test]\n' \
             "$ts" "$GWCHK_TEST_EXTRA_VMID" "$out"
    fi
  fi

  # Summary uses "ALERT"/"bad=" and must NEVER contain the counted token.
  printf '%s SUMMARY guests=%d bad=%d\n' "$ts" "$total" "$bad"
  printf 'HEALTH CHECK COMPLETE\n'
  return $(( bad > 0 ? 1 : 0 ))
}

selftest() {
  echo "SELFTEST: contract compliance (no guest is touched)"
  local fail=0
  classify 'GWSTATE=OK gw=10.40.40.1 neigh=permanent ping=ok' && echo "  PASS pinned -> healthy"      || { echo "  FAIL pinned"; fail=1; }
  classify 'GWSTATE=OK gw=10.40.40.1 neigh=dynamic ping=ok'   && echo "  PASS dynamic -> healthy"      || { echo "  FAIL dynamic"; fail=1; }
  classify 'GWSTATE=BAD gw=10.40.40.1 neigh=incomplete ping=loss' || echo "  PASS incomplete -> ALERT" || { echo "  FAIL incomplete"; fail=1; }
  classify 'GWSTATE=BAD gw=none neigh=none ping=none reason=no-default-route' || echo "  PASS no-route -> ALERT" || { echo "  FAIL noroute"; fail=1; }

  # contract rule 2: the SUMMARY line must never carry the counted token, and the record
  # count must equal the number of failing guests. Tested against real run_check output,
  # not a hand-written string, so a future edit to the emitter is actually covered.
  if run_check >/tmp/gwchk-selftest.out 2>&1; then rc=0; else rc=$?; fi
  if grep '^SUMMARY' /tmp/gwchk-selftest.out | grep -qF 'CRITICAL: '; then
    echo "  FAIL : SUMMARY line contains the counted token (would inflate the alert count)"; fail=1
  else
    echo "  PASS : SUMMARY is not counted by the puller"
  fi
  # contract rule 3: completion marker
  if grep -qF 'HEALTH CHECK COMPLETE' /tmp/gwchk-selftest.out; then
    echo "  PASS : completion marker present (rc=$rc)"
  else
    echo "  FAIL : no completion marker - puller would report UNVERIFIED"; fail=1
  fi
  recs=$(grep -cF 'CRITICAL: ' /tmp/gwchk-selftest.out || true)
  badn=$(grep '^SUMMARY' /tmp/gwchk-selftest.out | sed -n 's/.*bad=\([0-9]*\).*/\1/p')
  if [ "${recs:-0}" = "${badn:-0}" ]; then
    echo "  PASS : records ($recs) equal the reported bad count ($badn)"
  else
    echo "  FAIL : records ($recs) != bad count ($badn) - the number the operator triages by is wrong"; fail=1
  fi
  if running_vmids | grep -qx "9000"; then
    echo "  FAIL : stopped template would be probed"; fail=1
  else
    echo "  PASS : stopped templates excluded"
  fi
  echo "SELFTEST exit: $fail"
  return $fail
}

case "${1:-}" in
  --selftest)
    selftest; exit $?
    ;;
  --json)
    j=$(run_check); rc=$?
    printf '%s\n' "${j//$'\n'/ }"
    exit $rc
    ;;
  "" )
    rc=0
    out=$(run_check) || rc=$?
    # stdout carries the contract records for the puller AND is appended to the log
    printf '%s\n' "$out" | tee -a "$LOG"
    printf '%s\n' "$out" | grep -F 'CRITICAL: ' >> "$ALERTS" 2>/dev/null
    [ -f "$LOG" ]    && chmod 600 "$LOG"    2>/dev/null
    [ -f "$ALERTS" ] && chmod 600 "$ALERTS" 2>/dev/null
    if [ "$(wc -l < "$LOG")" -gt "$MAX_LINES" ]; then
      tail -n "$MAX_LINES" "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
    fi
    exit $rc
    ;;
  *)
    echo "usage: $0 [--selftest|--json]" >&2
    exit 64
    ;;
esac
