# From version 1.0 to 2.0, and later updates

If you have Nyxus Suxyn 1.0, there are two ways to 2.0: **update** the computer you have, or **install again** from the new
image. Updating keeps your files, your apps and your settings.

**You have to switch the updates on once.** Nyxus has an update channel of its own, a place that its packages come from. In the
1.0 image it was switched off. So Settings > Updates on 1.0 brings the updates of Arch Linux, but none of Nyxus itself. In 2.0 it
is on from the start.

[Update, step by step](#update-step-by-step) · [What stays as it was](#what-stays-as-it-was) ·
[If something goes wrong](#if-something-goes-wrong) · [Later updates](#later-updates) · [Install again instead](#install-again-instead) ·
[What was tried](#what-was-tried)

## Update, step by step

You need the internet, about 30 minutes, and the password of an administrator account (the one you made during the install is
one). Copy your important files to another disk first. On a laptop, plug in the charger. Type the commands in a terminal
(**Super + Return**).

### 1. Switch the channel on

<!-- release:channel -->
```bash
sudo cp --update=none /etc/pacman.conf /etc/pacman.conf.before-nyxus   # a copy to go back to
sudo sed -i -e 's|^#\[nyxus\]$|[nyxus]|' \
  -e 's|^#SigLevel = Required DatabaseRequired$|SigLevel = Required DatabaseRequired|' \
  -e 's|^#Server = NYXUS_CHANNEL_SERVER$|Server = https://joeythekidd.github.io/nyxus-repo/$arch|' /etc/pacman.conf
pacman-conf --repo=nyxus   # shows the address, and that signatures are required
```
<!-- /release:channel -->

The last command must show `Server =` with that address, and `SigLevel = PackageRequired`. That means that a package without a
valid signature is refused. The key that signs them is on your computer already: 1.0 has it.

### 2. Update

```bash
nyxus-update
```

**Stay near the computer: this run asks for your password three times**, and it waits until you answer. In this order: *Continue?*
(**Y**), your password for the restore point, your password for the update, *Proceed with installation?* (**Y**), and at the very
end your password once more, for a second restore point. Here it took about 15 minutes. If the screen locks itself meanwhile, unlock
it: the question is still there. If nobody answers the last one, it gives up after a while and says *not taken (helper refused,
continuing without one)*. The update is fine all the same.

A notice may now say "Restart to finish updating". Do the second run and step 3 first, then restart.

Type the command **again, until it
ends with "up to date"**, or with "Only the held Qt set is pending - nothing to update" (then an update of Qt waits until Nyxus is
ready for it, and you have nothing to do). The first run brings the new updater, and only the new one knows the packages that are new in 2.0:
the wallpapers, the look and the settings for new accounts.

If it stops and says that the update does not fit Hyprland, do not force it. Wait a day and try again.

### 3. Use the updated desktop

In 1.0 every account runs its own copy of the desktop, and an update never touches that copy. Switch to the one that is updated:

```bash
nyxus-shell-mode use-system
```

This moves your copy to `~/.config/quickshell.own-` and the date, and keeps it. Each person does this in their own account.

### 4. Restart

Restart the computer and sign in. Settings > Updates now shows the version of the desktop.

### 5. Change your passwords

The two published 1.0 images had a mistake: on an installed computer every account, and every program, could read the files that
hold the passwords in scrambled form. A weak password can be guessed from that. The update repairs the files and reminds you when you sign in. It cannot know
whether somebody has read them. So change the password of every account.

**Keep the old password at hand.** It also opens the "login" keyring, where the mail and browser passwords that you saved are kept,
and the next command does not change that. From then on, a window asks for the password of the "login" keyring after you sign in. Type the
**old** one there, and everything you saved is back. Never make a new keyring in its place: what you saved is not in that one.

Each person does this in their own account:

```bash
passwd
```

The account `root` got a password during the install too: `sudo passwd root` changes that one.

To be rid of the question, give the keyring the new password as well: install Passwords and Keys (`seahorse`) from the Store, right-click
**Login** there, and choose **Change Password**.

Change the password too wherever else you use the same one. You do not want to update yet? Then at least close the files now, and change the
passwords after that:

```bash
sudo chmod 600 /etc/shadow /etc/gshadow /etc/shadow- /etc/gshadow-
```

## What stays as it was

An update does not write into your home folder. Your files, wallpapers, accounts and settings stay. So do the settings files that 1.0 put into
your account for the window manager, Hyprland, and that means **some things new in 2.0 are missing** until you take the new
files:

- the black terminal (only its header, the large NYXUS, comes with the update; the commands for the rest are at the end of this
  section);
- the question before a program copies the screen or types through a virtual keyboard;
- the way Super + L and the lid lock the screen even when the service that watches for idle time has stopped;
- the pause of the clipboard history that lasts through a restart;
- Game Mode's rules for the windows of games (Game Mode itself works, and puts your own settings back);
- on battery, the screen that goes off after 5 minutes and the sleep after 20.

**You can leave it at that.** Everything you had goes on working. If you want the new files and never changed the old ones by hand, these commands
take them, all but the first and the last point of the list. They keep a copy of the old folder first:

```bash
cp -a ~/.config/hypr ~/.config/hypr.before-2.0 &&
cd /etc/skel/.config/hypr &&
cp hyprland.conf ~/.config/hypr/ &&
cp conf.d/nyxus-gamemode.conf conf.d/nyxus-hyprland-flair.conf conf.d/nyxus-services.conf conf.d/nyxus-window-mode.conf ~/.config/hypr/conf.d/
```

Then sign out and in. Your screen layout is in `nyxus-monitors.conf`, and the commands leave that one alone. If you did
change something in those files, compare the two folders first and copy your lines over: `diff -r ~/.config/hypr /etc/skel/.config/hypr`.

**The times for the screen and for sleep** are in one more file, `hypridle.conf`, and Settings > Power writes your choices into it. The
commands above leave it alone: your times stay as you set them.

To go back to the old folder:

```bash
ls -d ~/.config/hypr.before-2.0 &&
mv -T ~/.config/hypr ~/.config/hypr.from-2.0 &&
mv -T ~/.config/hypr.before-2.0 ~/.config/hypr
```

**The black terminal** is in a folder of its own. These commands take it and keep a copy of the old folder:

```bash
mv -T ~/.config/ghostty ~/.config/ghostty.before-2.0 &&
cp -r /etc/skel/.config/ghostty ~/.config/
```

Then open Settings > Apps > Terminal once, and after that a new terminal. What you chose on that page stays. To go back, move the
two folders the other way round. You do not want the header? Write `NYXUS_BANNER=0` into `~/.bashrc`.

## If something goes wrong

- **Your own copy of the desktop again**, the one that step 3 moved away. Type this, then sign out and in:

  ```bash
  ls -d ~/.config/quickshell.own-* &&
  mv -T ~/.config/quickshell ~/.config/quickshell.links-2.0 &&
  mv -T ~/.config/quickshell.own-* ~/.config/quickshell
  ```

  Step 3 left a small folder with two links in the old place, and the second line moves it aside. Is there more than one copy? Then the last
  line stops with an error: type it again with the full name of the copy you want.
- **Undo the last update.** First put the own copy of the desktop back, as above, **in every account that did step 3**. The desktop
  those accounts use now came with the update and goes away with it: without a copy of their own they have none. Then
  `nyxus-update --rollback --dry-run` shows what would change, and `nyxus-update --rollback` does it. You
  ran the update more than once? Then each run is undone on its own, the last one first. After going back, sign out and in once:
  until then, new terminals do not read your `~/.bashrc`.
- **The desktop does not start:** Ctrl + Alt + F2 opens a text screen where you can sign in and type the same commands, in the same order. In the
  menu when the computer starts, **Nyxus Suxyn (recovery)** has a safe mode.
- **Switch the channel off again:** `sudo cp /etc/pacman.conf.before-nyxus /etc/pacman.conf`.

## Later updates

- Settings > Updates shows what is waiting, for Arch and for Nyxus, and **Install updates** installs it. `nyxus-update` does the
  same in a terminal, and `nyxus-update --check` only looks.
- It looks about 20 minutes after you sign in, and then every 6 hours. It tells you, and installs nothing by itself.
- Before each update it makes a restore point, so there is a way back.

## Install again instead

Take this way if you want to start clean, or want to encrypt the disk: that can only be chosen while installing. **"Erase disk"
removes everything on the disk**, so copy your files to another disk first. Then follow [`ISO.md`](ISO.md) and the
[user guide](USER-GUIDE.md#install).

## What was tried

**In a virtual machine**, on December 24, 2026: the published 1.0 image was installed and updated with the commands of this page, over a
private copy of the channel. The channel went on. The first run brought 97 packages, Arch's own updates among them, with the password
windows and the restore points. The second brought the wallpapers, the look and the settings for new accounts, and the third said
"up to date". The account moved to the updated desktop, and after a restart the sign-in led into the 2.0 desktop, with the reminder to
change the password.

**In a sealed copy of the 1.0 system without a screen**, with a test channel: the home folder stayed the same, the password files were
closed, the new Hyprland files went in and out again, and the own copy of the desktop went back. What a new password does to the
"login" keyring was tried on its own, with the same program.

**Not tried yet:** the public channel, `passwd`, Passwords and Keys, really going back to a restore point, and a real computer.
