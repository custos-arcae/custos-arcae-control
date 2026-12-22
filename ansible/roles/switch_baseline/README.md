# switch_baseline

Model and verify the shared **Dell EMC Networking N2048** access switch
declaratively, driven from inventory. Implements ADR-0004 §Decision 2 (the hub
represents the switch as data, not as an imported running-config dump).

> **Status: build/gated.** The apply path is **off by default** and refused
> until the NOS 6.7.x command surface is lab-validated
> (`switch_baseline_validated=true`) under a filed change plan (ADR-0004 open
> Q2). Offline mode exercises the logic device-free in CI.

## Inputs (inventory)

| Variable | Required | Purpose |
| --- | --- | --- |
| `asset_id` | yes | Stable device identity (AGENTS §4). |
| `switch_management.address` | yes | Device management address (site data, never in the role). |
| `switch_baseline_vlans` | desired model | List of `{id, name}`. |
| `switch_baseline_ports` | desired model | List of `{interface, mode, description, …}`. |
| `switch_baseline_offline` | test seam | `true` ⇒ no device calls; actual read from `switch_baseline_fixture_actual`. |
| `switch_baseline_apply` | gate | `true` ⇒ push the drift diff. Requires `switch_baseline_validated`. |
| `switch_baseline_validated` | gate | Lab-validated NOS command surface. Blocks apply while false. |
| `switch_baseline_allow_reload` | gate | Allow a config reload. Default false. |

Credentials are **never** inventory values. The connection resolves them from
env-var names / Vault references set by the operator (see
`docs/runbooks/baseline-switch.md`). No secret is declared in this role.

## Outputs

- `switch_baseline_desired` — the built config model (list of lines).
- `switch_baseline_actual` — device (or fixture) current config lines.
- `switch_baseline_drift` — desired lines not present on the device.
- An audit event `switch_baseline.complete` written to
  `switch_baseline_audit_log_path`.

## Verification

```bash
# Device-free CI logic (offline):
cd ansible
ansible-playbook -i tests/offline/switch-inventory.yml tests/offline/switch-offline.yml
# Expect: drift_lines reported, changed=0 for the mutation tasks, no device contact.
```

`docs/runbooks/baseline-switch.md` defines the operator verification against a
real device (read-only drift check via `verify-site.yml`).

## Rollback

- **Code:** revert the change PR; the role mutates nothing unless gated.
- **Device:** the N2048 has **no reliable per-port rollback**. Any apply must
  first stage a saved running-config plus a **timer-guarded whole-config revert**
  and a tested console path (see `docs/runbooks/rotate-switch-credential.md`).
  A mis-applied port/trunk setting can isolate the management path with no
  in-band recovery — this is why apply stays gated off.

## Compliance

SOC 2 CC6.1 / CC8.1; ISO 27001 A.8.22 / A.8.32; GDPR Art. 5(1)(c). See
`docs/adr/0004-shared-n2048-switch-ownership.md`.
