# Secure Boot

Secure Boot is a switch in your computer's firmware. When it is on, the computer only starts programs
that carry a signature the firmware trusts.

**For installing, Secure Boot must be off.** The Nyxus Suxyn USB is not signed. Once installed, you can
turn it on with keys of your own, using `nyxus-secureboot`. You do not need it for anything else to work.

**It needs a security chip (TPM) that is switched on**, which almost every computer since 2016 has (`fTPM` or
`PTT` in the firmware's setup screen). Without one GRUB refuses every kernel, signed or not, once Secure Boot is
on. `nyxus-secureboot` checks this first and does not go ahead without it.

## What you get, and what you do not

| | |
|---|---|
| Checked by the firmware at every start | the boot loader (GRUB, one file with everything it needs inside) and the kernel |
| **Not** checked | the initramfs, GRUB's menu file, and the rest of the system |

So on its own it stops a swapped boot loader or kernel, but not somebody who can write to your disk. Turn on
**Encrypt system** in the installer as well. The boot files then live on the encrypted disk, out of reach
without the passphrase, and GRUB is the only thing left in the open, which is what Secure Boot checks.

This is Arch's usual way, with your own keys (`sbctl`). It is not the Microsoft-signed "shim" some systems
use, so there is no way to leave Secure Boot on while installing. One signed file for kernel, initramfs and
command line, and unlocking the disk from the computer's security chip (TPM), are planned for a later
version: they would break starting from a snapshot today.

## Turning it on

1. **Have a way back.** Keep the Nyxus USB at hand. On Windows machines with BitLocker, save the recovery
   key first: changing Secure Boot makes Windows ask for it.
2. **See where you are.** `nyxus-secureboot` needs no password and changes nothing.
3. **Put the firmware in Setup Mode.** Restart into the firmware's setup screen
   (`systemctl reboot --firmware-setup`), find the Secure Boot page, and choose *Clear Secure Boot keys*,
   *Delete all keys* or *Reset to Setup Mode*. The name differs per maker. Save, and start Nyxus again.
4. **Look at the steps, then do them:**

   ```
   nyxus-secureboot --setup
   sudo nyxus-secureboot --setup --apply
   ```

   It makes your keys, rebuilds GRUB as one file, signs GRUB and the kernels, checks every signature, and
   only then hands the keys to the firmware. If a step before that fails, the old boot loader goes back,
   with its spare copy (`EFI/BOOT/BOOTX64.EFI`, which the firmware starts when it loses its own list). If even
   that cannot be done, it says which files to copy back before you restart.
5. **Turn Secure Boot on** in the firmware's setup screen. Some firmware does this by itself.
6. **Check:** `nyxus-secureboot` should say `Secure Boot : on`.

Your keys are in `/var/lib/sbctl/keys`. Anyone with a copy of them can sign a boot loader your computer
will trust.

### Microsoft's keys stay

`nyxus-secureboot` always adds Microsoft's certificates next to yours. Graphics and network cards can carry
small programs signed only by Microsoft, and without those certificates such a computer may start with no
picture. They also keep Windows starting on a dual-boot machine. The price is that anything Microsoft has
signed is trusted too.

## Afterwards

* **Updates** need nothing from you. `sbctl` signs new kernels when `pacman` installs them.
* **`grub-install` by hand** undoes the setup: it writes a GRUB without its modules inside, and with Secure
  Boot on that one is refused, or stops at a `grub rescue>` prompt. Use the steps under *After a firmware update* instead.
* **Leave the security chip (TPM) on.** Switching it off in the firmware stops GRUB from starting any kernel.
* **Snapshots** from before the setup hold unsigned kernels. To start one, turn Secure Boot off first.
* **Other boot programs** (memory test, a second Linux) must be signed too:
  `sudo sbctl sign -s /path/to/file.efi`.

## When it does not start

**Turn Secure Boot off in the firmware's setup screen.** Nothing on the disk depends on it, so the system
starts as before.

| You see | Why | What to do |
|---|---|---|
| "Access Denied", "Security violation", "No bootable option", or the firmware skips the disk | GRUB's signature is not trusted: the firmware lost your keys, or GRUB was changed or replaced | Secure Boot off, then the steps below |
| GRUB's menu comes straight back when you choose a system | that kernel is not signed | choose another entry, or Secure Boot off; then `sudo sbctl sign-all` and `sudo sbctl verify` |
| "verification requested but nobody cares" and "you need to load the kernel first" | the security chip (TPM) is switched off | switch it on again in the firmware, or Secure Boot off |
| "prohibited by secure boot policy" and `grub rescue>` | GRUB was reinstalled by hand, without its modules inside | Secure Boot off, then the steps below |

### After a firmware update

Some updates put the maker's own keys back. Turn Secure Boot off, clear the keys again (step 3) and run step 4
again. Keys you already have are used as they are, and the spare copy it signed last time is renewed with GRUB.
A spare copy that another system put there is left alone.
