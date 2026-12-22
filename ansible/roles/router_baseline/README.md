# router_baseline

Model and verify the shared **MikroTik RB5009** inter-VLAN router declaratively,
driven from inventory. Implements ADR-0012 §Decision 2 (the hub represents the
router as data, not as an imported RouterOS export). It is the **L3** counterpart
of `switch_baseline` (`switch_baseline` owns L2 VLANs/ports; this owns inter-VLAN
routing, NAT, firewall filter, management access).

> **Status: build/gated.** The apply path is **off by default** and refused until
> the RouterOS command/API surface is lab-validated
> (`router_baseline_validated=true`) under a filed change plan (ADR-0012 open
> Q2). Offline mode exercises the logic device-free in CI.

## Inputs (inventory)

| Variable | Required | Purpose |
| --- | --- | --- |
| `asset_id` | yes | Stable device identity (AGENTS §4). |
| `router_management.address` | yes | Device management address (site data, never in the role). |
| `router_baseline_routed_interfaces` | desired model | List of `{vlan, name, address}` (inter-VLAN routing SVIs). |
| `router_baseline_nat` | desired model | List of `{name, action, …}`. |
| `router_baseline_firewall` | desired model | List of `{name, chain, action, …}`. |
| `router_baseline_offline` | test seam | `true` ⇒ no device calls; actual read from `router_baseline_fixture_actual`. |
| `router_baseline_apply` | gate | `true` ⇒ push the drift diff. Requires `router_baseline_validated`. |
| `router_baseline_validated` | gate | Lab-validated RouterOS command surface. Blocks apply while false. |
| `router_baseline_allow_reboot` | gate | Allow a device reboot. Default false; rarely correct. |

Credentials are **never** inventory values. The connection resolves them from
env-var names / Vault references set by the operator (see
`docs/runbooks/baseline-router.md`). No secret is declared in this role. Raw
RouterOS `export` dumps are **not** imported into the hub (ADR-0012 §Decision 2).

## Outputs

- `router_baseline_desired` — the built config model (list of RouterOS command lines).
- `router_baseline_actual` — device (or fixture) current config lines.
- `router_baseline_drift` — desired lines not present on the device.
- An audit event `router_baseline.complete` written to
  `router_baseline_audit_log_path`.

## Verification

```bash
# Device-free CI logic (offline):
cd ansible
ansible-playbook -i tests/offline/router-inventory.yml tests/offline/router-offline.yml
# Expect: drift_lines reported, changed=0 for the mutation tasks, no device contact.
```

`docs/runbooks/baseline-router.md` defines the operator verification against a
real device (read-only drift check via `verify-site.yml`).

## Rollback

- **Code:** revert the change PR; the role mutates nothing unless gated.
- **Device:** a live-routing shared router has **no reliable per-rule rollback** —
  a mis-applied firewall/route/NAT change can sever every estate VLAN and the
  management plane at once. Any apply must first stage a saved config plus a
  **timer-guarded whole-config revert** and a tested **console** path
  (`/system reset-configuration` is a last resort, not a rollback). This is why
  apply stays gated off until lab-validated (ADR-0012 §5, open Q2).

## Compliance

SOC 2 CC6.1 / CC8.1; ISO 27001 A.5.3 / A.8.22 / A.8.32; GDPR Art. 5(1)(c). See
`docs/adr/0012-rb5009-ownership.md`.
