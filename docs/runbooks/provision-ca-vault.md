# Runbook: Provision the ca-vault control-plane guest

Change class: **proxmox-ve**. Playbook: `ansible/playbooks/provision-ca-vault-vm.yml`.
Role: `ansible/roles/proxmox_ve`. Change plan:
`docs/change-plans/20261228-ca-vault-provisioning-build.md` (record) and a
separate apply plan for creation. Read end-to-end before executing.

This runbook is the reusable form for provisioning a single ca-* control-plane
VM on `prox01` declaratively. It instantiates a change plan for a specific
VMID/window.

## 1. What this changes

Declares and (when applied) creates the `ca-vault` guest:
- cloned from template `tpl-ubuntu2404` (9010) on `prox01`, storage `vmdata`;
- cloudinit drive on storage `local`, static `ipconfig0` `10.60.60.40/24` gw
  `10.60.60.1`, nameserver `10.60.60.1`;
- first-boot `#cloud-config` that installs `qemu-guest-agent` and writes
  `/etc/vault.d/vault.hcl` + `/etc/systemd/system/vault.service.d/10-prox01.conf`.

## 2. Why cloud-init (and not `qm fileput` / template bake)

`qm` has no `fileput` verb. `agent: enabled=1` on a template only opens the host
channel; the guest must run the package, and this image lacks it with no DHCP on
the management VLAN. Installing the agent at provisioning time over the guest's
own cloud-init network is the verified-correct sequence. Do **not** bake the
agent into the bare template.

## 3. Prerequisites (human-confirmed)

1. `proxmox_ve_api_token_id` set to the operator-confirmed token reference name
   (name only). The secret value lives in the store / `CUSTOS_PVE_API_TOKEN`.
2. IPAM confirms `10.60.60.40` reserved + free (old shadow removed).
3. `community.proxmox` collection installed and pinned (see §6).
4. Console path to `prox01` tested independently (iDRAC/idrac_ip 10.10.10.11).

## 4. Verification (offline, no device)

```
cd ansible
ansible-playbook -i tests/offline/ca-vault-inventory.yml tests/offline/ca-vault-offline.yml
```
Must pass all asserts with **changed=0** and open **no** Proxmox session.

## 5. Pre-flight (device, read-only)

```
# on prox01
qm list
qm config 9010 | grep -E 'name:|agent:'
pvesh get /cluster/resources --type vm --output-format json | jq '.[] | select(.vmid==400)'
```
Confirm VMID 400 is free and no stale guest holds 10.60.60.40.

## 6. Apply (human-executed, booked window, production gate on)

```
cd ansible
export CUSTOS_PVE_API_TOKEN=<from store>   # value never logged/committed
ansible-playbook -i ../inventories/production/lt-vilnius-01/hosts.yml \
  playbooks/provision-ca-vault-vm.yml --limit prox01 \
  -e proxmox_ve_apply=true \
  -e custos_production_change_enabled=true \
  -e custos_change_plan=docs/change-plans/<apply-plan>.md
```
Agents (including this assistant) must **not** run this against production
(AGENTS §1.3).

## 7. Post-apply verification

```
# on prox01
qm agent 400 ping
qm guest exec 400 -- cloud-init status --long
qm guest exec 400 -- systemctl is-active qemu-guest-agent
curl -sf http://10.60.60.40:8200/v1/sys/seal-status
```
Success: agent pings, cloud-init `done`, agent active, seal-status endpoint answers
(`sealed: true` expected before init).

## 8. Vault init / unseal — OUT OF SCOPE here

`vault operator init` produces the crown-jewel unseal keys + root token. These
are created in an **offline, human-only** session and placed in offline custody
(ADR-0009/0010). They never pass through a transcript, Git or CI. This role
delivers config only.

## 9. Stop conditions

- Agent never answers `qm agent 400 ping` after cloud-init `done` → the guest
  network/static IP did not apply; stop, inspect `cloud-init status --long`,
  netplan, ARP. Do not proceed to Vault.
- Any secret value observed in logs → abort, rotate, escalate.

## 10. Rollback

```
# on prox01 (owner-executed)
qm stop 400; echo y | qm destroy 400
```
Safe pre-init: the guest holds no secret material. Re-run forward to rebuild.

## 11. Evidence

Capture §5/§7 command output into the restricted evidence store (ADR-0010), not
Git.
