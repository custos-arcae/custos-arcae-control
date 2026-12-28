# proxmox_ve

Declaratively provision a Proxmox VE **guest** from a template, delivering all
first-boot configuration through **cloud-init** rather than imperative `qm`
commands. First consumer: the `ca-vault` control-plane VM on `prox01`
(ADR-0006(b) interim single node for the `ca-*` control plane; ADR-0005 §3 named
exception that lets this hub *record* the provisioning definition for `ca-vault`).

## Why cloud-init, not `qm fileput` / a pre-baked template

- `qm` has **no `fileput`** verb (that is `pct`); earlier hand-provisioning tried
  it and failed. File delivery to a QEMU guest is done with cloud-init
  `write_files`.
- The stock Ubuntu cloud image behind template 9010 has **no `qemu-guest-agent`**
  and the management VLAN (10.60.60.0/24) has **no DHCP**. `agent: enabled=1` on
  a template only opens the host virtio-serial channel; the guest OS must run the
  package. Baking the agent into a bare template is the proven-wrong approach
  (it needs guest network at install time). This role installs
  `qemu-guest-agent` **at provisioning time**, over the guest's own static
  cloud-init network.

## Inputs (all supplied in inventory — the role is site-agnostic, AGENTS §3)

| Variable | Meaning |
| --- | --- |
| `proxmox_ve_guest` | Guest dict: `vmid`, `name`, `node`, `template`, `storage`, `cloudinit_storage`, `bridge`, `ipconfig0`, `nameserver`, `ciuser`, `sshkeys_ref`, `cores`, `memory`, `vault_listener_address`, optional `vault_api_addr`/`vault_cluster_addr`/`vault_self_addr`. |
| `proxmox_ve_api_token_id` | Proxmox API token reference **name** (operator-confirmed; never a value). |
| `proxmox_ve_api_token_secret_var` | Env/Vault key **name** holding the token secret. |
| `proxmox_ve_apply` | Gate for any node/guest mutation (default `false`). |
| `proxmox_ve_offline` | CI affordance: render + assert only, zero API calls (default `false`). |
| `custos_production_change_enabled` | Production gate (default `false`). |

## Outputs / effects

- Renders `#cloud-config` user-data that: `package_update`, installs
  `qemu-guest-agent`, writes `/etc/vault.d/vault.hcl` and
  `/etc/systemd/system/vault.service.d/10-prox01.conf`, and enables the agent on
  first boot.
- When `proxmox_ve_apply`: clones the template, attaches a cloudinit drive with
  the static `ipconfig0`/`nameserver` + `cicustom` user-data, and boots the guest.

## Verification (offline, CI-safe)

`ansible/tests/offline/ca-vault-offline.yml` runs the role with
`proxmox_ve_offline=true`: it asserts the guest contract, asserts offline/apply
mutual exclusion, renders the user-data and asserts it contains the agent package,
both Vault file paths and the listener address, and asserts **no secret material**
appears. No Proxmox API session is opened.

## Verification (online, human, booked window)

After apply, the executor confirms on `prox01`: `qm agent <vmid> ping` returns a
payload, `qm guest cmd <vmid> network-get-interfaces` shows `10.60.60.40`, and
`curl -sf http://10.60.60.40:8200/v1/sys/seal-status` answers. `vault operator
init`/`unseal` are **human-only, offline-custody** steps and are intentionally not
part of this role.

## Rollback

Worst case the guest is destroyed with no cluster impact (single VM on prox01):
`qm stop <vmid>; qm destroy <vmid>` (owner-executed; AGENTS §1.3). The declarative
change itself rolls forward by re-running the role. The VM holds no data before
`vault operator init`, so destruction is non-destructive to any secret.

## Scope / governance

- Provisioning definition only. This hub does **not** run production Ansible; an
  authorized human applies it (AGENTS §1.3, §5.1).
- Editing `inventories/production/**` for the guest definition requires a change
  plan declaring change class **`proxmox-ve`** (`.github/scripts/check_change_plan.py`
  `CLASS_BY_PATH`).
