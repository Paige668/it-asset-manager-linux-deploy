# Ubuntu 24.04 does not boot in Multipass on an Intel Mac

Seen with Multipass 1.17.2 on macOS 26.3 and an Intel Core i7-1068NG7.

**Symptom.** `multipass launch 24.04` ends with `timed out waiting for response`. The machine stays in the state `Unknown` and never gets an IP address.

**Narrowing it down**

1. The macOS firewall was off and the DHCP service was ready, but it never received a request. The virtual machine had sent only two packets.
2. Multipass hides the console, so the same image was started directly with the QEMU that comes with Multipass and with the serial console written to a file:

   ```
   invalid opcode: 0000 [#1] PREEMPT SMP PTI
   Comm: modprobe
   RIP: 0010:raid6_avx5124_gen_syndrome+0x38/0x260 [raid6_pq]
   ```

3. With `-cpu host,-avx512f` the same image booted normally.

**Cause.** QEMU tells the guest that the CPU supports AVX-512, but the guest cannot use those instructions. The kernel module `raid6_pq` tries them during boot and crashes.

**Fix.** Multipass has no setting for CPU flags, so the kernel is told to ignore the feature. This file was added to a copy of the official image, followed by `update-grub`:

```
# /etc/default/grub.d/99-disable-avx512.cfg
GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX clearcpuid=avx512f"
```

To make the change, the image was booted once with AVX-512 turned off, and then reset with `cloud-init clean --machine-id`. The virtual machine is created from that file:

```bash
multipass launch file://$HOME/itam-vm/ubuntu-24.04-itam.img --name itam --cpus 4 --memory 6G --disk 30G --cloud-init cloud-init.yaml
```

The setting stays in place after kernel updates, because `update-grub` reads the file every time. SQL Server and .NET run normally with it.
