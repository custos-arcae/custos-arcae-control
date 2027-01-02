# Change plan: rebuild `prox01` template 9010 so clones are agent-capable, nested-virt capable and UUID-unique

| Field | Value |
| --- | --- |
| Change plan ID | `20270102-prox01-template-9010-rebuild` |
| Title | Replace template `tpl-ubuntu2404` (9010) with a rebuilt template 9020 |
| Change class | proxmox-ve |
| Environment | production/lt-vilnius-01 |
| Runbook | [`docs/runbooks/commission-dell-host.md`](../runbooks/commission-dell-host.md) — does **not** cover templates; no PVE template runbook exists |
| ADR | not required |
| Related | [`20261219-ca-deployment-prox01.md`](20261219-ca-deployment-prox01.md) (the guests this must not break) · [`20270102-prox01-backup-job.md`](20270102-prox01-backup-job.md) · [`20270102-guest-gateway-arp.md`](20270102-guest-gateway-arp.md) |
| Filed | 2027-01-02 |
| Status | Planned — **nothing executed**. Gated on Blocks 1-6 of the 2027-01-02 remediation round closing |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `virtualisation-owners` |
| Approver | `platform-leads` |
| Rollback owner | `virtualisation-owners` |

## 2. Objective

Template 9010 was repaired once (`scsihw: lsi` → `virtio-scsi-pci`) but never rebuilt, so
every new clone still inherits four defects that cost an hour of manual repair each time.
This plan schedules the rebuild and records what was actually measured, because two of the
residuals are not what the tasking assumed.

## 3. Measured residuals (read-only, 2027-01-02)

Source: `/root/evidence/prox01-9010-fix-20270102/template-9010-residuals.txt` (`0600 root`).

Current 9010 keys: `agent: enabled=1`, `boot: order=scsi0`, `cores: 2`, `memory: 2048`,
`net0: virtio=…,bridge=vmbr0`, `ostype: l26`, `scsi0: vmdata:base-9010-disk-0,size=3584M`,
`scsihw: virtio-scsi-pci`, `smbios1: uuid=…`, `template: 1`, `vmgenid: …`,
`meta: creation-qemu=11.0.0`. Disk is a read-only ZFS zvol
`/dev/zvol/data_pool/vm-data/base-9010-disk-0`. Status: stopped.

| # | Residual | Measured evidence | Consequence |
| --- | --- | --- | --- |
| R1 | **`qemu-guest-agent` is not in the image.** It was installed per-guest after cloning, never baked | all four guests: `agent_installed=1`, `agent_pkg=8.0.0-0ubuntu4`, `agent_svc=active` — installed *post hoc*; the template has `agent: enabled=1`, which only opens the host-side virtio channel | a fresh clone answers no `qm guest` command; the host cannot read its real address; `verify-site.yml` reports `no-agent` |
| R2 | **Nested virtualisation impossible.** No `cpu:` key → generic exposed CPU | guests: `virt_flags=0`, `/dev/kvm` **ABSENT**. Host: `AMD Ryzen 7 3700X`, `host_virt_flags=32`, `kvm_loaded=1` | guest 1004 (`jol-k8s-lab01`) cannot run kind/minikube/nested VMs; the capability exists on the host and is simply not passed through |
| R3 | **Duplicate root filesystem UUID across clones** | 1002 and 1003 both report `8ca6554e-a67e-47e9-9893-52c8139e115f` on `ext4 /dev/sda3`. 1001 and 1004 returned `MEASURE_FAIL` via `blkid -s UUID` (1004's root is on `nvme0n1p3`), so the fleet extent is **not fully quantified** | UUID-addressed mounting, `fstab`, backup tooling and any restore path cannot distinguish clones; a restore can mount another guest's root. `qm clone --full` does **not** regenerate it |
| R4 | **No cloud-init drive attached** | `CLOUDINIT_DRIVE=absent`; no `ide2`/`ciuser`/`ipconfig0`/`nameserver` lines on 9010 | `qm set --ipconfig0` on a clone is inert unless `--ide2 local:cloudinit` is added explicitly — already recorded in `20261219-proxmox-node-registration` |
| R5 | No `package_update` in cloud config | `apt_pkgupdate=[]` — no `package_update` key in `/etc/cloud/cloud.cfg*` | first boot leaves the package index stale; unattended-upgrades is `inactive` on every guest |
| R6 | Guest drift | kernels differ across clones: 1001 `7.0.0-28-generic`, 1002/1003/1004 `6.8.0-41-generic` | clones diverge immediately after build; no golden state |
| R7 | Scratch guest 9099 `tpl-fix-ubuntu2404` still on the node | `template: 0`, stopped, `scsi0: vmdata:vm-9099-disk-0,size=3584M` | it is a **plain VM whose name claims to be a template**; it is not in `qm list`'s template set and will confuse the next operator |
| R8 | Machine type not asserted | no `machine:` key on 9010. `qm showcmd 9010` emitted **no** `-machine`/`-cpu` token, so the *effective* type was **not determined** for a stopped template | the rebuild must read the effective value from a **running** guest rather than infer it from the template |

**Two corrections to the tasking's assumptions.** R2 is not a "change machine to q35" item —
q35 is not what blocks the K8s guest; the missing `cpu: host` is. And the tasking's
"add `apt-get update` to user-data (or fix `package_update: true`)" is unnecessary as
written: `package_update` is absent rather than false, and the correct fix belongs in the
image, not in every clone's user-data.

## 4. Design decisions

1. **Build a new template as VMID 9020. Do not mutate 9010 in place, and do not delete it.**
   9010 is the only source for future clones until 9020 is boot-verified (guardrail).
2. Regenerate **both** identity sources in the image before templating: filesystem UUID
   (`tune2fs -U random`) and `/etc/machine-id` — a clone must be distinguishable at every
   layer, not just by hostname.
3. `cpu: host` is required for R2; `machine: q35` is applied for chipset modernity, not as
   the fix for nested virt. State which item each resolves so a later reader does not
   remove `cpu: host` believing q35 covers it.
4. Bake `qemu-guest-agent` **into the disk image**, not via first-boot cloud-init — a
   first-boot install leaves the guest blind during provisioning, which is exactly when the
   operator needs the agent.
5. Keep `scsihw: virtio-scsi-pci` (the A/B-proven value from `20270102-prox01-backup-job`
   evidence `armA-clean.log` / `armB-clean.log`).
6. Existing guests 1001-1004 are **not** re-cloned. They carry production state and backups.

## 5. Prerequisites (each is a stop condition)

- [ ] Blocks 1-6 of the remediation round closed (tasking constraint).
- [ ] A protected snapshot exists for every guest 1001-1004 — **done 2027-01-02**, see
      `20270102-pbs01-namespace-leastpriv` §3; re-verify before starting.
- [ ] `pbs01` reachable and the nightly job healthy, so the rebuild window is covered.
- [ ] The Ubuntu `noble` server cloud image **version and sha256 recorded at download time**
      — never invent a vendor version (AGENTS §1.5).
- [ ] Decision recorded on whether 9020 replaces 9010's VMID eventually or coexists.

## 6. Apply steps (ordered, gated)

| # | Step | Gate | Reversible? |
| --- | --- | --- | --- |
| 1 | Download the current `noble` server cloud image; record name, version, sha256 to the evidence dir | §5 | yes (delete file) |
| 2 | `qm create 9020 --machine q35 --cpu host --scsihw virtio-scsi-pci --agent enabled=1 --net0 virtio,bridge=vmbr0 --serial0 socket --vga serial0 --memory 2048 --cores 2 --ostype l26` | step 1 | `qm destroy 9020` (new VMID, nothing depends on it) |
| 3 | `qm importdisk 9020 <image> vmdata`, attach as scsi0 | step 2 | yes |
| 4 | Attach a **temporary** cloud-init drive that installs `qemu-guest-agent`, enables `package_update: true`, and sets no personal identity | step 3 | detach |
| 5 | Boot once, wait for the agent, and **prove the agent from inside**: `qm guest exec 9020 -- dpkg -l qemu-guest-agent` | step 4 | stop |
| 6 | Inside the guest: regenerate the root filesystem UUID (`tune2fs -U random /dev/<root>`), regenerate `/etc/machine-id`, fix `fstab` if it addresses by UUID | step 5 | **snapshot first** |
| 7 | Verify no SSH host keys, no machine id, no baked MAC/UUID remain from the build boot | step 6 | — |
| 8 | Detach the temporary cloud-init drive, `qm stop 9020`, `qm template 9020` | step 7 | untemplate |
| 9 | **Clone-test**: build a throwaway 9098 from 9020, confirm agent answers *before* any manual package install, confirm unique FS UUID and machine-id differ from 9020's and from every production guest, confirm `/dev/kvm` present | step 8 | destroy 9098 |
| 10 | Only after step 9 passes: update `docs/runbooks/` and the deployment plan to name 9020 as the source template; leave 9010 stopped and untouched | step 9 | revert docs |
| 11 | Destroy scratch 9099 (R7) as its **own** authorised step | operator sign-off | **irreversible** |

## 7. Verification / success criteria

- A clone of 9020 answers `qm guest exec` with no manual intervention (R1 closed).
- `/dev/kvm` exists and `virt_flags > 0` inside a clone (R2 closed).
- Two clones have **different** root FS UUIDs and different machine-ids (R3 closed).
- `qm config 9020` shows `machine: q35`, `cpu: host`, `scsihw: virtio-scsi-pci`,
  `agent: enabled=1`, and no `ciuser`/`sshkeys` (no personal identity baked).
- Nothing about 9010-9004 changed during the work: re-run the guest list and the protected
  snapshot census before/after.

## 8. Stop conditions

- 9010 must not be deleted or converted while any guest depends on it, and never before
  9020 is boot-verified (guardrail).
- If step 6 cannot regenerate the UUID safely (unmountable root, unexpected layout) → stop;
  do not force `tune2fs` on a mounted root.
- If the clone-test in step 9 shows the agent present only after a manual install → the
  bake failed; do not proceed to step 10.
- Never put a personal SSH key, `ciuser` or password into the template (AGENTS §1).
- Do not fold step 11 (destroy 9099) into this PR.

## 9. Recovery

Rolling back is trivial until step 10: `qm stop 9020; qm destroy 9020 --purge` and 9010 is
untouched and still usable. After step 10, revert the documentation commit. Worst case: an
unused scratch template exists on `vmdata` consuming ~3.5 GB; no production guest is
affected at any point because no existing guest is rebuilt by this plan.

## 10. Out of scope

- Re-cloning or rebuilding 1001-1004.
- Encryption at rest on `pbs-main` (own plan, needs key custody).
- The alert transport (`20270102-prox01-alerting`).
- The `verify-site.yml` classifier fix (`20270102-guest-gateway-arp` §7).

## 11. Method note

Two earlier probe attempts produced no data while writing a tidy transcript:

- one guarded on `qm guest status`, which is not a verb on this build (`ERROR: unknown
  command`), so every guest was skipped and only a failure label was emitted;
- the other passed `--output-format=json` to `qm guest exec`. Tested directly on the CLI at
  02:05Z, **both option positions are rejected** (`Unknown option: output-format` → rc 255)
  and the plain form works because the default output is already JSON.

**Unresolved discrepancy, recorded rather than smoothed over:** the Block 4 probe at 01:57Z
used the same `--output-format=json` form through a `subprocess` call list and *did* return
parsed per-guest data (that transcript is intact in `gw-arp-prox01-check.txt`). The option
was therefore accepted then and refused later, and the reason has not been established. It
does not affect this plan's conclusion, which rests on a direct read of the shipped source
(`hv02-gw-neighbour-check.sh` L56 precedes L65) rather than on that transcript. Until the
discrepancy is understood, use the plain form.

## 12. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | `virtualisation-owners` | not started | |
| Approver | `platform-leads` | | |

---

### Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.8 / CC8.1 | §4.1 (new VMID, no in-place mutation), §5, §6 |
| SOC 2 CC7.1 | R1, R2 — an unrecoverable clone is a detection gap |
| ISO 27001 A.8.9 / A.8.32 | R3 (unique identity), §4.2 |
| ISO 27001 A.5.10 (acceptable use) | §6 step 11 kept separate |
| GDPR Art. 5(1)(c) | §8 — no personal keys or identities in a template |
