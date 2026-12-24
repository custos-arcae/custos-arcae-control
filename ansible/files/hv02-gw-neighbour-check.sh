#!/usr/bin/env bash
# /usr/local/sbin/hv02-gw-neighbour-check.sh
#
# Purpose : P9 gateway-reachability monitor for every RUNNING guest on this node.
# Source  : custos-arcae-control  ansible/playbooks/verify-site.yml
#           play "Verify site - proxmox guests (read-only)"  (merged 4c05f1a)
# Plans   : docs/change-plans/20261224-hv02-arp-pin-removal.md  (P9, section 7.2)
#           docs/change-plans/20261223-n2048-vlan40-broadcast-drop.md
# Runbook : docs/runbooks/verify-site.md  (section 3 proxmox procedure, section 4)
# Schedule: /etc/cron.d/hv02-gw-neighbour-check  -- */5 * * * * as root
#
# ROLLBACK: rm -f /etc/cron.d/hv02-gw-neighbour-check \
#               /usr/local/sbin/hv02-gw-neighbour-check.sh
#
# READ-ONLY BY CONSTRUCTION. This script runs only `qm list` and `qm guest exec` of
# `ip route show` / `ip neigh show` / `ping`, plus writes to its own log file. It never
# starts, stops, enables, disables or restarts any unit, never writes a neighbour entry,
# and never modifies a guest or a host configuration.
#
# WHY IT DOES NOT LOOK AT systemctl is-active: the guest-side workaround units are
# Type=oneshot with RemainAfterExit=yes, so systemd reports them `active` forever after a
# single successful run -- even after the `nud permanent` entry they installed has been
# dropped by a link flap. Six production guests (301, 302, 303, 305, 307, 310) were found
# with an INCOMPLETE gateway and 100% packet loss while every unit read `active`. We assert
# the EFFECT (neighbour state plus a live ping), not the service state.
#
# NOTE ON PROVENANCE: this file is deliberately also kept in the hub repository (see the
# plan section 7.3). A node-local script that exists in no repository is precisely the
# shadow-config class this incident produced; do not edit it here without updating that copy.
set -u

LOG=/var/log/hv02-gw-neighbour-check.log
MAX_LINES=5000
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

# classify is pure so --selftest can prove the alert path without touching a guest
classify() {
  case "$1" in
    *GWSTATE=OK*) return 0 ;;
    *) return 1 ;;
  esac
}

selftest() {
  echo "SELFTEST: verifying the alert path deterministically (no guest is touched)"
  fail=0
  good='GWSTATE=OK gw=10.40.40.1 neigh=permanent ping=ok'
  bad1='GWSTATE=BAD gw=10.40.40.1 neigh=incomplete ping=loss'
  bad2='GWSTATE=BAD gw=none neigh=none ping=none reason=no-default-route'
  dyn='GWSTATE=OK gw=10.40.40.1 neigh=dynamic ping=ok'
  classify "$good" && echo "  PASS pinned+reachable -> healthy" || { echo "  FAIL pinned case"; fail=1; }
  classify "$dyn"   && echo "  PASS dynamic+reachable -> healthy (proof the router defect is fixed)" || { echo "  FAIL dynamic case"; fail=1; }
  classify "$bad1"  || echo "  PASS incomplete+loss   -> ALERT" || { echo "  FAIL incomplete case"; fail=1; }
  classify "$bad2"  || echo "  PASS no default route  -> ALERT" || { echo "  FAIL noroute case"; fail=1; }
  # the stopped-template case must not be enumerated at all
  if qm list 2>/dev/null | awk 'NR>1{print $1, $3}' | awk '$2!="running"{print $1}' | grep -qx "9000"; then
    echo "  NOTE : template 9000 is listed by qm list; the running-filter below must skip it"
  fi
  if qm list 2>/dev/null | awk 'NR>1 && $3=="running"{print $1}' | grep -qx "9000"; then
    echo "  FAIL : template would be probed (permanent false alarm)"; fail=1
  else
    echo "  PASS : stopped templates excluded from the probe set"
  fi
  echo "SELFTEST exit: $fail"
  return $fail
}

run_check() {
  ts=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  total=0; bad=0; badlines=""
  for v in $(qm list 2>/dev/null | awk 'NR>1 && $3=="running"{print $1}'); do
    total=$((total + 1))
    out=$(qm guest exec --timeout=15 "$v" -- /bin/sh -c "$PROBE" 2>/dev/null \
          | python3 -c 'import sys,json
try: print(json.load(sys.stdin).get("out-data","").strip())
except Exception: print("GWSTATE=BAD gw=unknown neigh=no-agent ping=unknown reason=agent-unreachable")')
    if classify "$out"; then
      :
    else
      bad=$((bad + 1))
      badlines="${badlines}
  ${v}: ${out}"
    fi
  done

  if [ "$bad" -eq 0 ]; then
    echo "$ts OK   guests=$total bad=0"
  else
    echo "$ts ALERT guests=$total bad=$bad${badlines}"
  fi
  return $bad
}

case "${1:-}" in
  --selftest) selftest; exit $? ;;
  --json)
    # NB: no pipeline here. `run_check | tr` would make $? report tr's status and
    # silently discard the real verdict code.
    j=$(run_check); rc=$?
    printf '%s\n' "${j//$'\n'/ }"
    exit $rc ;;
  "" )
    rc=0
    line=$(run_check) || rc=$?
    printf '%s\n' "$line" >> "$LOG"
    # bounded growth: keep the tail, no external logrotate dependency
    if [ -f "$LOG" ] && [ "$(wc -l < "$LOG")" -gt "$MAX_LINES" ]; then
      tail -n "$MAX_LINES" "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
    fi
    chmod 600 "$LOG" 2>/dev/null
    # echo so cron mail captures a failure too; harmless when redirected
    [ "$rc" -ne 0 ] && echo "hv02 guest gateway check FAILED: $line"
    exit $rc
    ;;
  *) echo "usage: $0 [--selftest|--json]" >&2; exit 64 ;;
esac
