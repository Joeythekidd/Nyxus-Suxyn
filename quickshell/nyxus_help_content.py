#!/usr/bin/env python3
"""
nyxus_help_content — the NYXUS Help book. Content, not chrome.

WIP-461. The build had no help system of any kind: no `yelp`, no
`gnome-user-docs`, no user documentation anywhere in the profile. The
first-run wizard (`nyxus_welcome.py`) and the tour (`nyxus-tour`) are both
`NoDisplay=true` and both linear — neither is something a person can look a
question up in three weeks after install, which is the whole ask.

Ruled native rather than `yelp` on 2026-08-12: `gnome-user-docs` documents
GNOME's Activities overview and GNOME Settings, and this desktop has
neither. Shipping it would actively misinform the exact person it exists to
help.

━━ WHY THE TEXT LIVES IN ITS OWN MODULE ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Because content is the deliverable and chrome is not. `nyxus_help.py` is a
reader — a sidebar, a search box and a Markdown renderer it borrows from
`nyxus_notepad`. This file is the book. Keeping them apart means:

  * the gate can assert that the CONTENT is real — a minimum topic count
    and a minimum body length per topic — so a future refactor cannot
    hollow the app into a shell of stub pages while every gate stays green.
  * a correction to a sentence never touches the app that renders it.
  * it ships by the same `nyxus_*.py` glob at build-iso.sh:874 as every
    other module, so there is no new staging path to get wrong.

━━ THE RULES THIS TEXT FOLLOWS ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

1. **Every claim is checked against the shipped tree**, not remembered.
   The keybinds come from `hyprland.conf`, the Settings page names from
   `nyxus_settings.SECTIONS`, the app names from the 13q13 roster, the
   (retired) scramble behaviour from `nyxus_chrome.py`. A help page that is wrong is
   worse than no help page, because the reader trusts it.
2. **No terminal.** The owner's standing rule is that a non-technical user
   never has to open one. Where a command genuinely is the only route, the
   page says so plainly instead of pretending a button exists.
3. **Say what is not there.** Where the build does not do something —
   automatic pre-update snapshots without snapper configured, DRM video —
   the page says so rather than leaving the reader hunting.
4. **No colour literals.** Gate 13q11 rejects any hex the palette does not
   name, and this file has no business carrying one anyway.

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

from typing import Dict, List, Optional, Tuple


class Topic:
    """One page of the book.

    `slug`     stable id — deep links and the gate both key on it
    `title`    what the sidebar shows
    `category` the sidebar group it sits under, in CATEGORIES order
    `summary`  one line under the title in the list and at the top of the page
    `keywords` extra search terms a person might type that the body does not
               contain (other distros' vocabulary, mostly)
    `body`     Markdown. Rendered by nyxus_notepad.md_to_pango.
    """

    __slots__ = ("slug", "title", "category", "summary", "keywords", "body")

    def __init__(self, slug: str, title: str, category: str, summary: str,
                 keywords: str, body: str) -> None:
        self.slug = slug
        self.title = title
        self.category = category
        self.summary = summary
        self.keywords = keywords
        self.body = body.strip()

    def matches(self, needle: str) -> bool:
        """Case-insensitive search over everything a person might type."""
        n = needle.strip().lower()
        if not n:
            return True
        hay = " ".join((self.title, self.summary, self.keywords,
                        self.slug, self.body)).lower()
        return all(word in hay for word in n.split())


# The sidebar order. A category with no topics is never drawn.
CATEGORIES: Tuple[str, ...] = (
    "What's new",
    "Start here",
    "Everyday",
    "Apps",
    "Your machine",
    "Look and feel",
    "Safety and repair",
    "Reference",
)


TOPICS: Tuple[Topic, ...] = (

    # ══ Start here ══════════════════════════════════════════════════════
    Topic(
        "what-is-this", "What am I looking at?", "Start here",
        "The name of every part of the screen, and what it is for.",
        "start,begin,new,first,intro,introduction,orientation,desktop,"
        "screen,panel,taskbar,tour",
        """
# What am I looking at?

This is **Nyxus Suxyn**. The short version: it is a complete desktop
operating system, and everything on the screen belongs to it.

## The bar

The strip along the bottom edge is the **bar**. It carries the clock, the
workspace indicators, your open windows, and the tray with volume,
network and battery. The colour moving quietly behind it is not a video —
see *The moving colour* for what it is and how to change it.

## The Start menu

Press **Super** + **Space**, or click the NYXUS mark at the left end of the
bar. That is the launcher: every installed app, searchable by typing.
"Super" is the key with the Windows logo on most keyboards.

## The side panel

Press **Super** + **A**. Notifications, the clipboard history, quick toggles
and your account live there.

## The pull-down

Press **Super** + **N**, or hold the pointer on the middle of the top edge. It
is a small place to work: a scratch pad, quick files, the clipboard and the
notification history.

## The desktop itself

Right-click anywhere on the wallpaper for a short menu.
**Change wallpaper…**, **Display settings** and **Personalize…** are on it.

## Settings

One app runs the whole system: **Settings**. It opens from the Start menu,
from the gear in the side panel, or by pressing **Super** + **I**. There is no second control panel hiding
somewhere; if a thing can be configured, it is in Settings.

## If you get stuck

**Super** + **/** shows every keyboard shortcut this machine actually has —
it is generated from your own configuration, so it is never out of date.
And you are reading the other answer right now: this Help app is in the
Start menu under **Help**, permanently.
""",
    ),

    Topic(
        "desktop-name", "What this desktop is called", "Start here",
        "NYXUS, Suxyn, Aether, Hemera, Hyprland, Arch — which name means what.",
        "name,called,distro,distribution,arch,linux,hyprland,quickshell,"
        "horizon,gnome,kde,which,version,base",
        """
# What this desktop is called

People will ask you what you are running, and search results will make more
sense once these names are sorted out.

## Nyxus Suxyn

The whole thing. **NYXUS** is the family; **Suxyn** is this build's own name
— Nyx, the night, spelled backwards and turned into a word. Settings ▸
**About** calls this the birth certificate and lists all of it, including
the date the image you installed was baked.

## Aether

The kernel line. Settings ▸ About shows the exact version running now.

## Hemera

The security side of the build — the firewall, the application sandboxing
and the watch it keeps while you work. Settings ▸ **Security** is its page.

## Hyprland

The **compositor** — the part that actually draws windows, moves them and
handles your keyboard and mouse. If you are searching the web for how to do
something with windows or workspaces, "Hyprland" is the useful search term.

## Quickshell

The bar, the Start menu, the side panel and the lock screen are one program
built on Quickshell. You will rarely need this name.

## Arch Linux

The base. Packages come from Arch's repositories, so an instruction written
for Arch is an instruction that works here. What does **not** apply is
anything written for GNOME or KDE — there is no Activities overview here and
no GNOME Settings, and following those guides will send you looking for
things that do not exist.
""",
    ),

    Topic(
        "moving-around", "Opening things and moving around", "Start here",
        "Launching apps, switching windows, and what workspaces are for.",
        "open,launch,switch,window,workspace,desktop,alt tab,minimise,"
        "minimize,maximise,maximize,close,tile,move,resize,taskview",
        """
# Opening things and moving around

## Opening an app

Three ways, all equal:

* **Super** + **Space** opens the Start menu — start typing the name.
* Click the NYXUS mark at the left of the bar.
* **Super** + **E** for Files, **Super** + **Return** for a terminal,
  **Super** + **B** for the browser. Those three have their own keys because
  they are the three most opened.

## Switching between open windows

**Super** + **Tab** opens the window overview: every open window as a
picture, click the one you want. The bar also lists your open windows —
clicking one brings it forward.

## Workspaces

A workspace is a separate screenful of windows. **Super** + **1** through
**Super** + **0** switch to workspaces 1–10; the bar shows which ones have
something on them. **Super** + **Shift** + a number *moves the window you
are using* to that workspace.

This is the single biggest habit worth picking up. Mail and chat on
workspace 2, the thing you are actually doing on workspace 1, and you stop
hunting through a pile of overlapping windows.

**Super** + **S** toggles the scratchpad — a hidden workspace for the one
window you want to flick in and out of.

## Windows

* **Super** + **Q** closes the window you are using.
* **Super** + **F** makes it fill the screen; press again to undo.
* **Super** + **Shift** + **V** floats or unfloats it.
* Hold **Super** and drag with the left mouse button to move a window,
  with the right button to resize it.

Windows float by default: each one opens where you can move and resize it.
**Super** + **Left** / **Right** snaps it to half the screen and **Super** +
**Up** maximises it. If you prefer tiling, **Super** + **Alt** + **T** switches
the session to tiling (and back); in tiled mode **Super** + **J** flips whether
the next split is side-by-side or stacked.

## Locking and logging out

**Super** + **L** locks the screen. **Super** + **X** opens the power menu
(lock, suspend, log out, restart, shut down).

While a backup, a restore or an update is running, *Log out*, *Restart* and
*Shut down* ask first and say which one it is. *Wait* leaves everything as it
is and the job goes on. *Stop it* ends a backup or a restore cleanly; an update
can't be stopped part way.
""",
    ),

    # ══ Everyday ════════════════════════════════════════════════════════
    Topic(
        "installing-apps", "Installing apps", "Everyday",
        "The App Store, what it can reach, and what to do when something is missing.",
        "install,app,software,program,store,pacman,aur,flatpak,add,remove,"
        "uninstall,download,package,apt,yum,dnf,exe,setup,"
        "netflix,prime,disney,spotify,streaming,stream,drm,widevine,"
        "play,playback,video,firefox,chromium,browser",
        """
# Installing apps

Open **Store** from the Start menu. That is the whole answer for almost
everything.

## What the Store is

It reads the same catalogue every Arch machine carries, so apps arrive with
a real name, a description, screenshots and an icon — not a package name and
a version string. Browse the shelves (Essentials, Communication, Developer, Media,
Creative, Games and Notes & docs), or search in plain words: typing *photo editor* finds GIMP.

Click an app, read the page, press **Install**. Once it is installed the
same page shows an **Open** button, so you can start it straight away.
Removing is the same page with a different button. The Store also handles updates, though
**Settings ▸ Updates** is the place that tells you when there are any.

## Three sources, one list

The Store installs from three places and labels which is which:

* **Repositories** — Arch's own, tested, the default and the safest.
* **AUR** — community build recipes. Far more software, built on your
  machine, and nobody has reviewed it for you. Fine for well-known
  packages; read the page first.
* **Flatpak** — self-contained apps that bring their own libraries. Larger
  on disk, more isolated from the rest of the system.
  Settings ▸ **Privacy** shows what apps may reach, such as the camera.

## If an app is not there

Anything written for Arch Linux works here, because this *is* Arch
underneath. A guide that says "install it with pacman" is describing the
same repositories the Store is showing you — search the Store for the
package name and it will be there.

Windows programs (`.exe`) do not run directly. **Steam** is in the Store
(under Games); once installed it runs a great many Windows games through
Proton. For other Windows software, look up Wine or Bottles in the Store.

## Why Netflix will not play — and what to do about it

Netflix, Prime Video, Disney+ and Spotify Web will **not** play in
**Chromium**, which is the browser a web link opens in by default. Those
sites need a licensing component called Widevine. This image is not allowed
to hand that component out with it — Google licenses Widevine "to use it
without modification or redistribution", and putting it in the ISO *is*
redistribution. Chromium fails to play rather than explaining itself.
Nothing is broken.

**Chromium is the browser this build uses.** To play those sites, fetch
Widevine **on this machine**, the same way Arch's AUR `chromium-widevine`
package does: download Google Chrome's own `.deb` here, extract the CDM,
and place it where Chromium looks. That is a use of the component on your
computer, not a redistribution in the image.

A Chromium tab on Netflix, Prime, Disney+ or Spotify shows a bar that
opens this page. Help is the honest answer until the CDM is on the machine.
This image does **not** bake Widevine into Chromium, and it does **not**
send you to a second browser to work around that.
""",
    ),

    Topic(
        "your-files", "Where your files are", "Everyday",
        "The Files app, your home folder, USB sticks, and the Trash.",
        "file,files,folder,directory,home,documents,downloads,usb,drive,"
        "mount,eject,trash,delete,recycle,explorer,finder,nautilus,disk",
        """
# Where your files are

Open **Files** from the Start menu.

**Super** + **E** opens the same app from the keyboard.

## Your home folder

Everything of yours lives in one folder named after your username. Inside it
are the usual rooms — **Documents**, **Downloads**, **Pictures**, **Music**,
**Videos**, **Desktop**. Nothing outside that folder is yours to worry
about, and nothing in it can break the system.

Files whose names begin with a dot are configuration and are hidden. Press
**Ctrl** + **H** to show them; leave them alone unless you know why you are
there.

## USB sticks and external drives

Plug one in and it appears in the sidebar of Files. Click to open. Use the
eject arrow next to it before pulling the stick out — that is what makes
sure everything you copied has actually been written.

Settings ▸ **Storage** shows every disk in the machine, how full each one
is, and a health report for drives that can produce one.

## The Trash

**Delete** moves a file to the Trash, which is in the Files sidebar. It is
not emptied automatically. Empty it from there when you want the space back;
Settings ▸ **Storage** also has a cleanup pass that offers to.

**Ctrl** + **Z** puts back the last thing you deleted, in the folder it came
from. It also undoes a rename or a move, going back up to 20 steps. See
*Undo in Files*.

## Finding and previewing

Files can search every folder below the one you are in (**Ctrl** + **Shift**
+ **F**), show a grid of pictures, take a typed address (**Ctrl** + **L**),
and preview a file when you press **Space**. See *Files* for the full tour.

## Opening a file with something else

Right-click ▸ **Open With**. To change what *every* file of that type opens
in, use Settings ▸ **Apps & defaults** — that is also where the default
browser, terminal and mail client are set.

## Sending a file to another device

Settings ▸ **Phone** pairs this machine with a phone through KDE Connect and
sends files and other things between them. A pairing request shows the
device's name, and nothing is paired until you press **Accept**. (The phone
needs the KDE Connect app.) Settings ▸ **File sharing** is the other
direction: it opens shares from other computers on your network and shows what
is missing before this machine could offer its own.
""",
    ),

    Topic(
        "internet", "Getting online", "Everyday",
        "Wi-Fi, wired, VPN, encrypted DNS, and sharing your connection.",
        "wifi,wi-fi,wireless,network,internet,ethernet,wired,lan,vpn,"
        "wireguard,openvpn,dns,doh,hotspot,tether,proxy,connect,password,ssid",
        """
# Getting online

Click the network icon in the bar's tray, or open Settings ▸ **Wi-Fi**.

## Wi-Fi

The Network page opens on the answer to the only question that matters —
whether you are connected, to what, how strong the signal is and what
address you have. Below that are the networks in range, each showing its
signal and whether it is secured or open. Click one, type the password,
done. Networks you have joined before are in their own list, with a
**Forget** option for the café you will never visit again.

## Wired

Plug the cable in. There is nothing to configure; the Network page's
headline will switch to **Wired**.

## VPN

Settings ▸ **Wi-Fi** (in the *Network & internet* room) lists your VPN
connections. You can import a WireGuard or OpenVPN (.ovpn) file there, then
connect and disconnect it.

## Sharing this machine's connection

The Network page can turn the Wi-Fi adapter into a **hotspot** so a phone or
another laptop can use this machine's connection.

## Hiding the Wi-Fi address

Settings ▸ **Security** has an **Address hiding** switch (it is off until you
turn it on). It randomises the hardware address your machine broadcasts when
it scans for networks, so a public Wi-Fi cannot track the same device across
visits.

## When nothing works

Check the physical Wi-Fi switch or **Fn** key on a laptop first — it is the
most common cause by a wide margin. Then press **Rescan** on the Wi-Fi page. If the Network page says NetworkManager is not
running, that is a real fault worth reporting rather than a setting you got
wrong.
""",
    ),

    Topic(
        "bluetooth", "Bluetooth devices", "Everyday",
        "Pairing headphones, keyboards and speakers, and fixing the usual problems.",
        "bluetooth,bt,pair,pairing,headphone,headset,earbud,speaker,mouse,"
        "keyboard,controller,audio,connect,discoverable",
        """
# Bluetooth devices

Settings ▸ **Bluetooth**, or the Bluetooth icon in the bar's tray.

## Pairing

1. Turn Bluetooth on if it is off.
2. Put the device into pairing mode — usually holding its power button
   until a light flashes. Check its own instructions; every make differs.
3. The device appears in the list. Click it and confirm any code shown.

Once paired, it reconnects on its own whenever it is switched on and in
range.

## Headphones that sound thin or muffled

This is a Bluetooth quirk, not a fault. A headset can run either as a
high-quality speaker (**A2DP**) or as a speaker *and* microphone at lower
quality (**HSP/HFP**). Anything that opens the microphone — a video call —
drags the whole device into the low-quality mode.

Settings ▸ Bluetooth lets you pick the profile per device, and Settings ▸
**Sound** lets you set the input to the laptop's own microphone while the
headset stays in high-quality mode for output. That combination is usually
what people actually want.

## When a device will not connect

* **Forget** it in the list and pair again — stale pairings are the most
  common cause.
* Make sure it is not still connected to a phone. Most devices only hold
  one connection at a time.
* Turn Bluetooth off and on from Settings ▸ Bluetooth. That restarts the
  radio without restarting the machine.
""",
    ),

    Topic(
        "printers", "Printers and scanners", "Everyday",
        "Adding a printer, printing a test page, and scanning.",
        "print,printer,printing,scan,scanner,cups,paper,queue,driver,ipp,"
        "airprint,usb printer,network printer,test page",
        """
# Printers and scanners

Settings ▸ **Printers & scanners**.

## Adding a printer

Most modern printers need nothing but the network. Plug the printer in, or
put it on the same Wi-Fi, and it should appear in the list on its own — this
build uses the standard driverless printing protocol that Apple calls
AirPrint and everyone else calls IPP Everywhere.

Click it, then **Test page**. If the page comes out, you are done —
no driver hunting, no manufacturer software.

## When it does not appear

* USB printers: unplug and replug after opening the page.
* Network printers: confirm the printer and this machine are on the same
  network. A printer on a guest Wi-Fi is invisible to a machine on the main
  one.
* Older printers may need a driver: you can choose one on the same page. If it is
  not in the list, search the Store for
  the manufacturer's name — `hplip` for HP, `gutenprint` for a wide range
  of older models.

## Setting the default

Press **Make default** on a printer; that is the one every app offers first.
The page also shows the print queue (with **Cancel** for a job) and, where the
printer reports them, its ink or toner levels.

## Scanning

Scanners on the same page are handled by the standard scanning service.
Once a scanner is detected, any scanning app from the Store — Document
Scanner is the obvious one — will find it without further setup.
""",
    ),

    Topic(
        "screenshots", "Screenshots and screen recording", "Everyday",
        "Grabbing part of the screen, all of it, or a video.",
        "screenshot,screen shot,capture,print screen,prtsc,snip,record,"
        "recording,video,screencast,wf-recorder,clip,save,image",
        """
# Screenshots and screen recording

## Screenshots

* **Print Screen** — opens the capture menu, so you can pick region, window
  or whole screen.
* **Shift** + **Print Screen** — drag a box around the part you want.
* **Super** + **Shift** + **Print Screen** — the whole screen at once.
* **Alt** + **Print Screen** — just the window under the pointer.

Every shot is saved into **Pictures ▸ Screenshots** as a PNG named with the
date and time, and the picture is also copied to the clipboard, so you can
paste it straight into a chat or a document.

The **Screenshot** app (in the Start menu, and what **Print Screen** opens)
does the same things with buttons: **Region**, **Window** and **Full
screen**. It also has a **Colour** button that picks a colour off the screen,
and a **Recents** list of today's shots.

## Screen recording

**Super** + **Alt** + **Print Screen** starts recording, and the same chord
stops it. While it is running a small recording marker shows on the screen.

In the **Screenshot** app, the **Record** row has **Region**, **Window**,
**Screen** and **Stop**, so you do not have to remember the keys.

## Sharing your screen in a call

Screen sharing works in browsers and in apps like Zoom and Discord through
the standard desktop portal, which ships enabled. When an app asks to share,
a picker appears asking which screen or window to hand over — nothing is
shared until you choose.
""",
    ),

    # ══ Your machine ════════════════════════════════════════════════════
    Topic(
        "sound-display", "Sound, screens and devices", "Your machine",
        "Volume and outputs, resolution and scaling, keyboard, mouse and camera.",
        "sound,audio,volume,speaker,microphone,headphone,output,input,"
        "display,monitor,screen,resolution,refresh,scale,hidpi,brightness,"
        "keyboard,layout,mouse,touchpad,camera,webcam,external,projector,hdmi",
        """
# Sound, screens and devices

## Sound

The volume keys on your keyboard work. So does the speaker icon in the bar's
tray, which also lets you pick which output to use.

Settings ▸ **Sound** goes further: choose the output and input device, set
levels per running application (each application keeps its own level), and
play a test tone to check the speakers. If a video call
takes over your headphones and the music sounds worse afterwards, see
*Bluetooth devices*.

## Screens

Settings ▸ **Display** has resolution, refresh rate, scale and brightness.
Brightness also has its own keyboard keys on a laptop.

**Scaling** is the setting for a screen whose pixels are small — a laptop
display where text looks tiny at its native resolution. Raise the scale
rather than lowering the resolution; the result is sharp instead of blurry.

Plug in an external monitor and it is picked up straight away. The Display
page lets you arrange the screens relative to each other, mirror one onto
another, and turn on **Night Light** to warm the screen in the evening.

## Keyboard

Settings ▸ **Keyboard** for layout — including a second layout you can
switch between — and for how fast a held key repeats. The system shortcuts
themselves are listed under *Keyboard shortcuts* in this book, and
**Super** + **/** shows the live list from your own configuration.

## Mouse and touchpad

Settings ▸ **Mouse & touchpad**: pointer speed, acceleration, natural
scrolling, tap-to-click.

""",
    ),

    Topic(
        "accounts", "Your account and signing in", "Your machine",
        "Your picture and name, your password, fingerprint, and other people's accounts.",
        "account,user,login,sign in,password,change password,fingerprint,"
        "biometric,face,avatar,picture,photo,admin,administrator,sudo,root,"
        "add user,family",
        """
# Your account and signing in

Settings ▸ **Your account**.

## Your picture

The **Account picture** is saved as `~/.face`, and the Start menu and the side
panel show it. Pick one of the ones offered or use **Browse for a picture…**
(a PNG, JPEG or WebP file).

The page also tells you honestly whether you are an administrator. An
administrator can install software and change system settings; a standard
user cannot, and will be asked for an administrator's password instead.

## Your password

**Change password** is on the same page: type the new one twice.

## Fingerprint and face

Settings ▸ **Security** ▸ **Sign-in and lock** has **Add fingerprint**, if the
machine has a reader, and a **PIN**. Either one can unlock the lock screen; your
password always works. Face unlock is not part of sign-in on this image.

## Other people

The same page adds and removes accounts (**Add user…**, **Remove**), sets or
replaces someone's password (**Set password…** — it does not ask for their old
one) and decides which accounts are administrators. The machine always keeps
at least one administrator, and you cannot remove the account you are signed
in with. Removing an account leaves its home folder on the disk. Each person
gets their own home folder, their own settings and their own wallpaper —
nothing is shared unless you put it somewhere shared on purpose.
""",
    ),

    Topic(
        "updates-backup", "Updates and restore points", "Your machine",
        "Keeping the system current, and being able to undo it.",
        "update,updates,upgrade,patch,pacman,aur,snapshot,restore,rollback,"
        "backup,snapper,btrfs,reboot,security update,revert",
        """
# Updates and restore points

## Updates

Settings ▸ **Updates** is the page. It says how many updates are waiting (or
that everything is up to date), has **Check again**, and an **Install
updates** button that takes a restore point first and then installs the
packages. Below that are the update history, the live output of the update,
and any firmware updates the vendor offers. No terminal is involved at any
point.

Updates cover the whole machine at once: the system, the drivers, the
libraries, the applications, and Nyxus itself with its look and wallpapers. There is no separate app-update chore.

**Restart after a kernel update.** Programs that are already open keep the
old version until you restart them, and after a kernel update the machine
keeps running the old kernel until you restart. Nothing dramatic happens if
you delay.

**Undo the last update.** The same page can put back exactly what the last
package change altered. It shows what would change first, takes a fresh
restore point (so the undo can itself be undone) and asks for your password.

## Restore points

Settings ▸ **Backup & rollback** lists the **Restore points**: snapshots of
the system on this disk, one every hour and a pair around every package
change. Each row has a **Roll back** button, and **Take a snapshot now** makes
one before you change something you are unsure about.

Rolling back returns the *system* to how it was at that snapshot. It shows
what would change, takes a fresh restore point first, asks for your password
and finishes when you restart. Your own files in your home folder are not
touched by it, in either direction — a restore point is not a backup of your
documents, and should not be treated as one. You can also browse a snapshot's
files read-only and copy back what you need.

## When restore points are not available

Restore points are btrfs snapshots made with snapper. If snapper is missing,
or the machine's system disk is not btrfs, the page says the snapshots could
not be listed instead of showing an empty list you might mistake for
"nothing has gone wrong yet". This build installs btrfs by default.

## Backing up your own files

Restore points are not backups. A backup lives on a different disk. The same
Backup & rollback page has the off-disk side: choose a drive or folder for
backups and switch on **Back up every day**. It is off until you do; see
*Backups*. Updates are never installed behind your back; see
*Automatic updates* for the background check.
""",
    ),

    Topic(
        "security", "What is protecting you", "Your machine",
        "Hemera: the firewall, sandboxing, and the honest state of each.",
        "security,hemera,firewall,firewalld,apparmor,antivirus,virus,"
        "malware,privacy,permission,camera,microphone,location,encryption,"
        "luks,panic,protect,safe",
        """
# What is protecting you

Settings ▸ **Security** is the page. It is called **Hemera** — the day
watch, in the family this build takes its names from.

## The score

At the top of the page is a ring with a score from 0 to 100. It comes from
twelve checks of this computer, such as the firewall, disk encryption and open
ports. When something is missing, the page says **Needs attention**, and what it
says below tells you what to improve.

The page never guesses. If it cannot read something — because reading it
needs a permission it will not ask you for just to draw a page — it says so
rather than colouring it green. A security display that lies optimistically
is worse than none.

## The protections you can switch

Under **Who may reach this machine** are four switches: **Firewall**,
**System Shield**, **Encrypted DNS** and **Address hiding**. The firewall
and System Shield arrive switched on from the installer; encrypted DNS and
address hiding are off until you turn them on. Address hiding changes
the hardware address your machine shows when it scans for Wi-Fi, so a public
network cannot follow the same device from visit to visit.

## The firewall

Settings ▸ **Firewall** has the detail. It blocks unsolicited connections
coming in from the network while leaving everything you start yourself alone.
On a laptop that joins other people's Wi-Fi, this is the single most useful
protection on the list.

## System Shield

AppArmor confines what individual programs are allowed to touch, so a
compromised app stays inside its own lane and cannot reach the rest of your
machine.

## Scanning for malware

There is a scanner: **Scan now** at the top of the page uses ClamAV through
Hemera. A **quick scan** looks through the places malware usually lands, and
anything it finds is moved to **Quarantine** rather than deleted. It needs
virus definitions first; the page downloads them only with your consent (the
download is large, about 300 MB). There is no always-on scanner watching
every file as it is opened — scanning happens when you ask for it.

The honest advice still matters more than any scanner: install software from
the Store rather than from a web page.

## Permissions

Settings ▸ **Privacy** controls what may reach the camera, the microphone,
your location and screen recording. Its **App permissions** section lists
what each app was allowed or refused when it asked through the desktop
portal, with a **Reset** button for each app. (It needs the flatpak tool to
read that list.)

## Fingerprint, face and sign-in

Under **Sign-in and lock** you can add a fingerprint, if the machine has a
reader, and set a **PIN**. Both unlock the lock screen beside your password; they
do not replace it. Face unlock is not part of sign-in on this image.

## Disk encryption

The installer encrypts the disk by default: **Encrypt system** starts ticked
where you choose the disk, and asks you to pick a passphrase. The machine then
asks for that passphrase at every start. You can untick it during install if you
do not want encryption, and it cannot be added later without installing again.
The Security page shows how many encrypted volumes the machine has.

## Secure Boot

Settings ▸ **Secure Boot** is a report only. It tells you whether the firmware
is UEFI, whether Secure Boot is on, and whether a TPM is present. It cannot
turn Secure Boot on or enrol keys: that is done in your firmware setup screen.
""",
    ),

    # ══ Look and feel ═══════════════════════════════════════════════════
    Topic(
        "wallpaper", "Changing the wallpaper", "Look and feel",
        "Picking a picture, the slideshow, and the live star field.",
        "wallpaper,background,desktop picture,image,photo,rotate,rotation,"
        "slideshow,change,live wallpaper,animated,starlight,workspace",
        """
# Changing the wallpaper

Three doors to the same page:

* Right-click the desktop ▸ **Change wallpaper…**
* Settings ▸ **Wallpaper**
* **Super** + **Alt** + **S**

## Picking a picture

Click a picture to preview it on the page, then press **Set wallpaper**;
double-click sets it straight away. **Surprise me** picks one at random and
**Back to previous** returns to the last one. The pictures that come with the
system were made for its palette, so the bar and the menus look right on top
of them.

## Your own pictures

Press **Add pictures…**, or drop PNG, JPEG or WebP files on the page. They are
listed under **Yours**. One you no longer want can go to the Trash from the
same page, unless it is the picture in use.

## The desktop sky

The **Desktop sky** card on the same page sets what is behind your windows.
**Starlight** is a living sky of fine stars, drawn in place of your picture.
**Picture** is the picture on its own. **Layers** cuts a picture in depth, so
your widgets sit inside it; it needs a picture that has layers. Setting a
picture switches the sky from Starlight to Picture, and you can choose
Starlight again at any time.

## The screensaver

The **Screensaver** card on the same page switches it on or off and sets how
long the computer sits idle before it starts (five minutes unless you change
it). The **Screensaver style** card under it chooses what it shows, and its
**Preview** shows that style straight away.

## Slideshow and workspaces

**Change picture automatically** swaps the picture on a timer, from every five
minutes to every six hours. **Different picture per workspace** gives each
workspace its own.

From the keyboard, **Super** + **Alt** + **W** moves to the next wallpaper,
and **Super** + **Alt** + **Shift** + **W** starts or stops automatic cycling.

## The lock screen

The lock screen keeps its own look, set in Settings ▸ **Lock screen**.
Changing one does not change the other.
""",
    ),

    Topic(
        "living-paint", "The moving colour", "Look and feel",
        "What the drifting colour behind the bar is, and how to change or stop it.",
        "swirl,swirls,living paint,paint,animation,motion,colour,color,"
        "smoke,wine,black,ambient,battery,performance,speed,"
        "background,effect,fluid",
        """
# The moving colour

The slow smoke behind the bar is called **living paint**: black, with two thin
threads of dark wine. It moves, and it reacts when your pointer passes through
it. It is drawn live on the graphics card, not played from a video, which is why
it never repeats.

Settings ▸ **Appearance** ▸ **Living paint** is where it is controlled.

## What you can change

* **Living paint** — on or off.
* **Motion** — **Always** moves all the time; **On hover** only moves while the
  pointer is over the bar.
* **Paint strength** — **Soft**, **Standard** or **Bold**: how strong the smoke
  is.
* **Swirl speed** — **Slow**, **Gentle** or **Standard**.
* **Filaments** — how dark the thin filaments are: **Paint**, **Black shadow**,
  **Dimmer**, **Darkest**.

## If it is costing you battery

Turn **Living paint** off, or set **Motion** to **On hover**. Off is off, and
nothing is cheaper than that. **Pause the bar animation when you're away**
stops it while nobody is looking.
""",
    ),

    Topic(
        "scramble", "Why text scrambles when I hover", "Look and feel",
        "The letter-shuffle is gone. If you still see it, that is a bug.",
        "scramble,scrambles,glitch,letters,random,characters,hover,mouse "
        "over,text,label,animation,bug,broken,weird,shuffle,cipher",
        """
# Why text scrambles when I hover

**The shuffle is gone.** If you still see letters cycling when the pointer
moves over a word, that is a bug, not something the desktop is doing on
purpose.

Hovering words in the wizard and other apps used to shuffle through random
characters for about half a second, then settle back into the real text.
That was leftover from a prior NYXUS build. It is not a feature here, and
there is no Settings switch for it: off means off.
""",
    ),

    Topic(
        "make-it-yours", "Making it look how you want", "Look and feel",
        "Accent colour, text size, sounds, the boot splash and the login screen.",
        "theme,accent,colour,color,font,text size,scale,large text,"
        "appearance,sound pack,boot splash,plymouth,login screen,greeter,"
        "lock screen,taskbar,dock,customise,customize,personalise",
        """
# Making it look how you want

Settings ▸ **Appearance** is the front door; several neighbouring pages
carry the rest.

## The look

There is one look for the whole system: black glass, white letters and icons, a
little dark wine, and the star field behind it. Under **Look** you can set two
things:

* **Accent** — the colour of what is on, chosen or playing: **White**, as it
  comes, or **Wine**. Words stay white either way.
* **Panel corners** — **Rounded** or **Cut**.

The card above it has **Black glass**, **Worn spots** (how much of the wine glass
shows through the black) and **White app icons**. A change shows everywhere at
once and never needs applying twice.

**High contrast**, in Settings ▸ **Accessibility**, is the same look made
stronger: pure black, white, and clear outlines round what you can press.

## Text size

Settings ▸ **Fonts & text size** picks the typeface and sets **Text size**
and **Scale**. Settings ▸ **Accessibility** has **Text size** too (Default,
Large, Larger), beside **Reduce motion**, **High contrast**, a colour-vision
filter, and a screen reader and on-screen keyboard if they are installed.

If text is small because the *screen* is dense rather than because the size
is wrong, raise the display scale instead — Settings ▸ **Display**. See
*Sound, screens and devices*.

## Sounds

Settings ▸ **Sound** has the system sounds and the volume of each device.
Everything can be muted from there or from the bar.

## The lock screen

Settings ▸ **Lock screen** is separate from the desktop wallpaper and keeps
its own look. The screensaver is switched on, timed and given its style on
Settings ▸ **Wallpaper** (five minutes unless you change it). Settings ▸
**Keep awake** sets how long the machine waits before it locks itself (ten).
""",
    ),

    # ══ Safety and repair ═══════════════════════════════════════════════
    Topic(
        "recovery", "If something breaks", "Safety and repair",
        "Getting back to a working desktop, in the order to try things.",
        "broken,break,crash,freeze,frozen,hang,black screen,blank,stuck,"
        "recovery,safe mode,rescue,tty,console,rollback,restore,boot,"
        "won't start,help,fix,repair,emergency",
        """
# If something breaks

In order. Stop as soon as one works.

## 1. One app is misbehaving

**Super** + **Q** closes the window you are using. If the app is not
responding, the window overview (**Super** + **Tab**) and the bar still work
— the desktop and the app are separate programs, and one hanging does not
take the other with it.

## 2. The desktop looks wrong

Log out and back in: **Super** + **X** ▸ *Log out*. This restarts the shell
and the compositor together and clears up nearly everything cosmetic.

## 3. The screen is black or nothing responds

Press **Ctrl** + **Alt** + **F2**. That switches to a plain text console
where you can log in with your username and password. **Ctrl** + **Alt** +
**F1** goes back to the desktop.

This is the escape hatch that always exists, and it is worth trying once now
— while things work — so it is familiar when they do not.

## 4. The machine will not reach a desktop at all

Restart. The start-up menu (GRUB) stays hidden in a normal start with a
1-second timeout: press or hold **Esc** right after the maker's logo — or right
after the disk passphrase — to open it. Open **Nyxus Suxyn (recovery)** in it
for three ways in:

* **Safe-mode desktop** — a minimal desktop with no effects.
* **Safe-mode desktop without the GPU driver** — the same, for a black screen
  or a broken graphics driver.
* **Recovery console** — a text screen with no desktop. Type `nyxus-recover`
  there for a menu of repairs.

If the desktop will not start, press **Ctrl** + **Alt** + **F2** for the text
console, log in, and use what is there:

* `nyxus-doctor` prints the health report.
* `nyxus-undo preview` shows what undoing the last package change would
  alter; `sudo nyxus-undo apply --confirm` does it. This is the same thing as
  Settings ▸ **Updates** ▸ *Undo the last update*.

If that does not help, boot the install USB stick. It gives you a working
desktop to repair the installed disk from.

## 5. Undo the change

Settings ▸ **Backup & rollback** ▸ **Roll back** on a restore point from
before the trouble. See *Updates and restore points* for what a rollback
does and does not cover — in short, it returns the system and leaves your
own files alone.

## 6. Check the machine over

Open **Condition** (**Super** + **C**). It gathers updates, health, backups,
protection and crashes in one window and puts whatever needs you at the top.
See *Condition*.

Settings ▸ **Health** (**Super** + **Shift** + **H**) runs the health checks
one by one and says how to fix what fails. Settings ▸ **Storage** adds a
report for each drive.

## What not to do

Do not reinstall as a first move, and do not delete files you did not create
to free space. Settings ▸ **Storage** has a cleanup that knows what is safe.
""",
    ),

    Topic(
        "install-to-disk", "Installing NYXUS onto this machine", "Safety and repair",
        "Running the installer from the live session, and what it will ask.",
        "install,installer,calamares,live,usb,stick,disk,partition,erase,"
        "dual boot,setup,hard drive,ssd,btrfs,uefi,bios",
        """
# Installing NYXUS onto this machine

If you booted from a USB stick, you are in the **live session** — a complete
working desktop running from the stick, with nothing written to the
machine's own disk. You can use it as long as you like, try everything, and
install only when you are sure.

## Starting the installer

The **Install Nyxus Suxyn** icon is on the desktop and in the Start menu.
It only exists in the live session; once installed, it is gone.

## What it asks

1. **Language and region**, then **timezone** and **keyboard layout**.
2. **Where to install.** *Erase disk* wipes the selected drive and uses all
   of it. Read the drive name and size twice before continuing — this step
   is not reversible and it does not ask again.
3. **Your account** — your name, the username you will log in with, and a
   password. This account is an administrator.
4. A summary of everything above, and then it works. Expect roughly twenty
   minutes on a reasonable machine.

## After it finishes

Restart and remove the stick. The first boot brings up a short setup wizard
— your picture, Wi-Fi, a wallpaper, your privacy choices and the keys worth
knowing. Every step can be skipped; skipping leaves
the sensible default in place.

## Things worth knowing before you start

* The install uses **btrfs**, which is what makes restore points possible.
  Leave it as it is unless you have a specific reason not to.
* **Disk encryption is on by default**: **Encrypt system** starts ticked, and
  can be unticked during the install if you do not want it. It cannot be added
  later. See *What is protecting you*.
* Dual-booting alongside an existing operating system is possible but the
  installer will not hold your hand through it. If that is the plan, back
  the other system up first.
* The live session's own temporary account does not survive onto the
  installed machine. The account you create during the install is the only
  one that exists afterwards.
""",
    ),

    # ══ Reference ═══════════════════════════════════════════════════════
    Topic(
        "shortcuts", "Keyboard shortcuts", "Reference",
        "Every chord this build binds, grouped: apps, windows, workspaces, screenshots, sound, system.",
        "shortcut,shortcuts,keyboard,key,keys,hotkey,binding,bind,chord,"
        "super,windows key,cheatsheet,cheat sheet,accelerator",
        """
# Keyboard shortcuts

**Super** is the key with the Windows logo on it. This page is written from
this machine's own key bindings, so what it says is what the keys do.

Press **Super** + **/** (or **Super** + **Shift** + **/**) to open the cheat
sheet, which is read straight from the live configuration.

## Apps and menus

* **Super** + **Space** — Start menu
* **Super** + **Return** (or **Super** + **Shift** + **Return**) — Terminal
* **Super** + **E** — Files
* **Super** + **B** — Browser
* **Super** + **A** — the side panel: notifications, clipboard, quick toggles
* **Super** + **N** — the pull-down: scratch pad, quick files, clipboard
* **Super** + **Tab** or **Super** + **Alt** + **A** — window overview
* **Super** + **C** — Condition, the machine's health at a glance
* **Super** + **.** — emoji picker
* **Super** + **Shift** + **D** — run a command by name
* **Super** + **Ctrl** + **V** — paste as plain text
* **Super** + **I** — Settings (**Super** + **,** does the same)
* **Super** + **Shift** + **I** — colour picker: click any pixel and its
  colour code is copied
* **Super** + **Shift** + **H** — Settings, on the Health page
* **Super** + **Shift** + **Y** — Settings, on the Security page
* **Ctrl** + **Shift** + **Esc** — System Monitor
* **Super** + **Alt** + **S** — Settings, on the Wallpaper page
* **F1** — Help for the app you are in

## Windows

* **Super** + **Q** or **Alt** + **F4** — close the window
* **Super** + **M** — minimise (click its icon on the bar to bring it back)
* **Super** + **F** — fill the screen; **Super** + **Shift** + **F** — maximise
  to the work area
* **Super** + **Left** / **Right** — snap to the left or right half
* **Super** + **Up** — maximise; **Super** + **Down** — restore, then lower
* **Super** + **Shift** + **Left** / **Right** — snap to the top-left or
  top-right corner; **Super** + **Ctrl** + **Left** / **Right** — the
  bottom-left or bottom-right corner
* **Alt** + **Tab** and **Alt** + **Shift** + **Tab** — cycle through windows
* **Super** + **Shift** + **V** — float or unfloat the window
* **Super** + **Shift** + **C** — centre it
* **Super** + left-drag — move the window; **Super** + right-drag — resize it
* **Super** + **Ctrl** + **Alt** + arrows — resize in small steps
* **Super** + **Alt** + **Shift** + arrows — move it in small steps
* **Super** + **Alt** + arrows, or **Super** + **H** / **K** / **;** — move focus
  (left, up, right; down is **Super** + **Alt** + **Down**)
* **Super** + **D** — peek at the desktop; press again to bring it back
* **Super** + **Alt** + **T** — switch the whole session between floating
  and tiling
* **Super** + **J** — flip a tiled split; **Super** + **P** — pseudo-tile
* Groups (tabs): **Super** + **U** makes a group, **Super** + **[** and
  **]** switch tab, **Super** + **Shift** + **U** pulls a window out

## Workspaces

* **Super** + **1** … **0** — go to workspace 1 to 10
* **Super** + **Shift** + **1** … **0** — send the window there
* **Super** + **'** — back to the previous workspace
* **Super** + mouse wheel — next or previous workspace
* **Super** + **S** — show or hide the scratchpad
* **Ctrl** + **Alt** + arrows — walk to the next room
* **Super** + **G** — pick up the window to carry it to another room; press
  again to drop it
* **Super** + **Alt** + **M** — the room map; **Super** + **Alt** + **Return** —
  the room's shelf

## Screenshots and recording

* **Print Screen** — the capture menu
* **Shift** + **Print Screen**, **Super** + **Print Screen**, **Super** + **F10**
  or **Super** + **Shift** + **S** — drag a box around part of the screen
* **Super** + **Shift** + **Print Screen** — the whole screen
* **Alt** + **Print Screen**, **Super** + **Ctrl** + **Print Screen** or
  **Super** + **Alt** + **F10** — just the window
* **Super** + **Alt** + **Print Screen** — start or stop recording
* **Super** + **Shift** + **Q** — read a QR code on the screen;
  **Super** + **Shift** + **T** — copy text from the screen

## Sound, brightness and media

The keys printed on the keyboard work as labelled:

* Volume up, down and mute; microphone mute
* Screen brightness up and down
* Play/pause, next track, previous track
* **Super** + **Shift** + **A** — switch the system sounds on or off
* Keys for the performance mode, the fan mode, the display, Wi-Fi and the
  battery work on laptops that have them

## System

* **Super** + **L** or **Super** + **Ctrl** + **Alt** + **L** — lock
* **Super** + **X**, **Super** + **Shift** + **E** or **Super** + **Shift** +
  **M** — the power menu; it asks before it acts
* **Ctrl** + **Alt** + **Delete** — the security screen: lock, sign out, change
  password
* Closing the laptop lid locks the screen
* **Ctrl** + **Alt** + **F2** — a plain text console; **F1** returns

## Effects and extras

* **Super** + **O** — next screen shader; **Super** + **Shift** + **O** — off;
  **Super** + **Ctrl** + **O** — the ember shader
* **Super** + **T** — tint windows to match the app inside them
* **Super** + **Alt** + **L** — the living theme; **Super** + **Alt** + **B** — the
  beat-reactive glow
* **Super** + **Alt** + **W** — next wallpaper; **Super** + **Alt** + **Shift** +
  **W** — start or stop wallpaper cycling
* **Super** + **Shift** + **P** — wallpaper effects on or off
* **Super** + **Alt** + **F** — focus mode; **Super** + **Alt** + **G** — game mode
* **Super** + **Alt** + mouse wheel, **+** and **−** — zoom the screen; **Super** +
  **Alt** + **Backspace** or the middle button resets it

## If a key does nothing

Some chords belong to a feature that is switched off or an app that is not
installed. If two features want the same chord, the cheat sheet (**Super** +
**/**) shows what this machine actually does.
""",
    ),

    Topic(
        "every-app", "How every NYXUS app behaves", "Reference",
        "The few things that are the same in all of them.",
        "app,apps,window,about,shortcuts,close,quit,geometry,size,remember,"
        "settings,preferences,ctrl w,ctrl q,f1,consistent",
        """
# How every NYXUS app behaves

Every app in this build was written against one shared toolkit, so a few
things are true of all of them and you only have to learn them once.

## The shared keys

**These are bound in every NYXUS app:**

@APPKIT_SHORTCUTS@

## Each app remembers its window

Resize an app and it will be that size next time. Nothing to turn on.

## The ? button, Esc and F1

Every NYXUS app window has a small **?** in its title bar, beside the close
button. It opens Help at that app's page. **F1** does the same. Settings has the
same button. Help itself has no **?**, and neither has Terminal. Pressing **Esc**
closes the window (Notes, Files, Calendar and Reader stay open, so a stray key
never loses your place), unless the app is using Esc for something (closing a
preview, cancelling a rename, clearing a search); then it does that first, and
a second **Esc** closes the window.

## Preferences

Preferences for the NYXUS apps are in Settings ▸ **Apps**. Under *Nyxus
apps* Terminal, Browser, Notes, Calculator, Media, Weather, Hardware and System
Monitor each have a page; the Store has its own page just above them. (There is no Ctrl+, shortcut
inside the apps.)

## Nothing opens a terminal by surprise

No NYXUS app drops you into a command line to finish a job. If something
needs administrator permission it asks for a password in a normal dialog. The
one app that is a text screen on purpose is **Terminal**.
""",
    ),

    Topic(
        "settings-map", "Where everything is in Settings", "Reference",
        "The whole Settings app in one list, so you can stop hunting.",
        "settings,control panel,preferences,configuration,system settings,"
        "where,find,map,index,list,section,page",
        """
# Where everything is in Settings

Settings opens on a **home** page that tells you at a glance whether anything
needs attention. The sidebar lists the rooms below; each room opens a page
with its sections.

There is a search box. When you cannot remember which room something lives in,
type the word; it searches page names and their keywords.

## System

Display · Sound · Notifications · Power · Keep awake · Storage · Drives.
Under *Windows & workspaces*: Multitasking · Rooms · Session Layouts. Then
Health.

## Bluetooth & devices

Bluetooth · Phone · Printers & scanners · USB & removable devices. Under
*Input*: Mouse & touchpad · Keyboard · Keyboard shortcuts.

## Network & internet

Wi-Fi (which also holds wired, VPN and the hotspot) · File sharing.

## Personalization

Appearance · Wallpaper · Lock screen. Under *Text & pointer*: Fonts & text
size · Mouse pointer. Under *Desktop*: Desktop widgets · Taskbar.

## Apps

Apps & defaults · Startup apps · Find & install apps · Store. Under *Nyxus
apps*: Terminal · Browser · Notes · Calculator · Media · Weather · Hardware app ·
System Monitor.

## Accounts, Time & language, Accessibility

Your account · Online accounts. Then Date & time · Language & region, and
Accessibility.

## Privacy & security

Security · Privacy · App permissions · Firewall. Under *Sharing*: Screen Sharing. Under
*Firmware*: Secure Boot.

## Updates & backup

Updates · Backup & rollback. Under *Recovery*: Recovery · Reset.

## About

About this system · This machine's hardware.

## Developer

Services and Logs, and the test benches. You will rarely need these.

## Getting there

Start menu ▸ **Settings**, the gear in the side panel, or **Super** + **I**.
**Super** + **Shift** + **Y** lands directly on Security.
""",
    ),

    Topic(
        "apps-tour", "The apps that come with it", "Reference",
        "What ships, and what each one is for.",
        "apps,application,program,included,bundled,what,which,files,"
        "terminal,notes,calendar,calculator,media,store,weather,reader,"
        "archive,photos,viewer,condition,clock,screenshot,browser,email",
        """
# The apps that come with it

## The NYXUS suite

These were written for this build and all behave the same way — see *How
every NYXUS app behaves*.

* **Files** — your folders, USB sticks, the Trash. Searches, previews,
  undoes. See *Files*.
* **Terminal** — a command line, for when you want one.
* **Settings** — the whole system.
* **Store** — installing and removing software.
* **Notes** — a quick scratchpad.
* **Calendar** — appointments and reminders.
* **Calculator** — a scientific calculator with a tape of past results.
* **Clock** — world clocks, alarms, a stopwatch and a timer. The bar clock
  only tells the time; this is the one that can wake you up.
* **Weather** — the forecast. See *Weather*.
* **Media** — music library, playlists, mixer and equaliser.
* **Photos** — your pictures and clips, with an editor. See *Photos*.
* **Reader** — PDFs.
* **Archive** — zip, tar, 7z and the rest. Opening an archive from Files
  lands here. See *Archive*.
* **Screenshot** — capture with buttons instead of keys.
* **System Monitor** — what is using the processor, the memory and the
  network.
* **Hardware** — what is actually in the machine.
* **Condition** — whether the machine is well, and what needs you. See
  *Condition*.
* **Mail**, **Text Editor** and **Clipboard** — each has its own page here.
* **Help** — this book. Every app's **?** button opens it at that app.

## The larger applications

* **Chromium** — the web browser links open in by default. Streaming
  sites need Widevine fetched on this machine; see *Installing apps*.
* **Thunderbird** — the big desktop mail program. The built-in **Mail** covers
  everyday mail and can be made the default in Settings ▸ Apps & defaults.
* **Steam** — games, including a great many Windows games through Proton. It is
  installed from the Store; it is not on every machine.
* **mpv** — video playback.

## Not included, deliberately or otherwise

There is no painting program and no office suite in the image; both are two
clicks away in the Store, and leaving them out keeps the download smaller
for the people who do not want them. Streaming video from Netflix, Prime,
Disney+ and Spotify Web does not play in Chromium until you fetch Widevine
on this machine — see *Installing apps*.
""",
    ),
    # ══ What's new ═════════════════════════════════════════════════════
    Topic(
        "whats-new", "What's new in version 2.0", "What's new",
        "The parts worth trying first, with a pointer to the page for each.",
        "new,changed,changes,release,notes,update,version,2.0,latest,"
        "changelog,what changed,recent",
        """
# What's new in version 2.0

Here is what is worth trying first, with the page that explains each one.

## The look

* **Black layered glass** everywhere, with white letters, pure white icons and a
  little dark wine. See *Making it look how you want*.
* **Twelve new wallpapers** made for 4K screens, and a second screensaver: only
  the time and the date on pure black. See *Changing the wallpaper*.

## On the desktop

* **Snap Assist** — after you snap a window, your other windows are offered for
  the space that is left. Windows snapped side by side stay together as a group.
* **Quick look** — **Space** previews a file on the desktop and in Start too, with
  every page of a PDF, music and video. See *Quick look*.
* **Touchpad gestures** — Settings ▸ **Mouse & touchpad** has a switch for each.
  They are off until you turn them on.

## In the apps

* **Calendar** has a new layout, with the month in the centre. See *Calendar*.
* **Weather** fills its window with a sky that follows the forecast. See
  *Weather*.
* **Files** shows how full the drive is, and a badge for each type of file in the
  folder. See *Files*.
* **Phone Organizer** copies photos and videos from a phone or a camera into
  dated folders. It starts from Settings ▸ **Phone**.

## Safety

* **Updates of Nyxus itself** now come through Settings ▸ **Updates**, signed,
  and nothing installs by itself. See *Updates and restore points*.
* **A security score** in Settings ▸ **Security**, with what to improve in plain
  words. See *What is protecting you*.
* **A PIN or a fingerprint** can unlock the lock screen, if you set one up. The
  password always works. See *The lock screen*.
* **Condition** lists the settings you changed and the packages that were updated
  before a problem, and can take a change back where that is safe. See
  *Condition*.

If you came from version 1.0, change the password of every account once: 1.0 left
the password files readable for every program.
""",
    ),

    # ══ Apps ═══════════════════════════════════════════════════════════
    Topic(
        "files-app", "Files", "Apps",
        "Browsing, selecting, copying, renaming, the Trash and USB sticks.",
        "files,file manager,folder,copy,paste,move,rename,trash,delete,"
        "select,drag,thumbnail,properties,open with,usb,eject,explorer,finder",
        """
# Files

Open **Files** from the Start menu, or press **Super** + **E**.

## Getting around

The left column lists your **places** (Home, Documents, Downloads and so
on), your **devices** such as USB sticks, and your bookmarks. Click one to
go there. Double-click a folder to open it; **Backspace** or the **‹**
button goes back, and **Alt** + **↑** goes up one level.

## Choosing things

Click a file to select it. **Ctrl**-click adds or removes one, **Shift**-click
selects a range, **Ctrl** + **A** selects everything, and the arrow keys move
the highlight.

## Doing things

* **Copy, cut, paste**: **Ctrl** + **C**, **Ctrl** + **X**, **Ctrl** + **V**.
  They use the system clipboard, so you can paste into other apps too.
* **Drag and drop**: drag files into a folder to move them, or hold **Ctrl**
  to copy. You can also drag them out into other apps.
* **Rename**: **F2**.
* **Move to Trash**: **Delete**. Open **Trash** in the sidebar to **Restore**
  things or **Empty Trash**.
* **New folder**: the **+** button or **Ctrl** + **Shift** + **N**.
* **Open With**: right-click a file to pick a different app.
* **Properties**: right-click, or **Ctrl** + **I**, shows size, dates and
  permissions.
* **Hidden files**: **Ctrl** + **H**.

Pictures and videos show a small preview picture instead of a plain icon.
The window updates by itself when another program adds or removes a file in
the folder you are looking at.

## USB sticks

Plug one in and it appears under devices within a moment. Use the eject
arrow next to it before pulling it out.

## Newer things

Files can also search, show a grid, preview files with Space, and undo. Each
has its own page: *Searching in Files*, *Path bar and grid view*, *Quick
look*, *Undo in Files*.
""",
    ),

    Topic(
        "files-search", "Searching in Files", "Apps",
        "Find a file anywhere below the folder you are in.",
        "search,find,locate,look for,file name,recursive,subfolders,glob,"
        "wildcard,where is,lost file",
        """
# Searching in Files

The box at the top normally **filters** the folder you are looking at, as
you type. Search goes further: it looks inside every folder below this one.

## How to search

1. Open the folder to search in. Starting from **Home** searches
   everything of yours.
2. Click the magnifier button, or press **Ctrl** + **Shift** + **F**.
3. Type part of the name and pause, or press **Enter**.

Results appear as they are found, and each one shows which folder it is
in. Double-click a result to open it. Right-click ▸ **Show in folder** takes
you to where it lives. Press **Esc** (or the magnifier again) to leave
search and go back to the folder.

## What counts as a match

* Words can be in any order and any case: *report final* finds
  "Final-Report.pdf".
* Use a star (`*`) or a question mark (`?`) for patterns: `*.pdf`
  finds every PDF.
* Search looks at **names**, not what is inside files.

## What it skips

Search does not look inside **.git**, **.cache** or **node_modules** folders;
they are enormous and nobody means to search them. Other hidden folders are
skipped unless **Show hidden files** is on.

## Limits

It stops at **500 results** and tells you so; type more of the name to
narrow it down. Typing something new cancels the search that was running, so
there is no waiting for the old one to finish.
""",
    ),

    Topic(
        "files-pathbar", "Path bar and grid view", "Apps",
        "Type a folder's address, and switch between a list and big pictures.",
        "path,address,location,type,goto,go to,ctrl l,tilde,home,grid,"
        "icons,thumbnails,view,list,pictures",
        """
# Path bar and grid view

## Typing an address

The box that shows the folder's name is also an address bar. Click it, or
press **Ctrl** + **L**, and it turns into the full path.

* Type a path and press **Enter** to go there.
* **~** means your home folder: *~/Pictures* works.
* A path that starts without **/** is counted from the folder you are in.
* **..** means one level up.
* If you give the path of a file, Files opens its folder and highlights it.
* Typing *trash:* opens the Trash.

If the place does not exist, Files says so and leaves the box open so you
can fix a typo. **Esc** cancels.

## List or grid

The button next to the magnifier switches between the two views. **Ctrl** + **G**
does the same. The list shows sizes and dates; the **grid** shows large
preview pictures, which is better for photos. Everything else works the
same in both: selecting, dragging, right-click, and the arrow keys (in the
grid, **↑** and **↓** move a whole row).
""",
    ),

    Topic(
        "files-quicklook", "Quick look", "Apps",
        "Press Space on a file to see what is in it without opening an app.",
        "preview,quick look,peek,space,spacebar,view,pdf,image,text,"
        "look inside",
        """
# Quick look

Select a file and press **Space**. A preview opens right in the Files window. It
works on the desktop and on a file in Start's results too.

## What you can preview

* **Pictures** — shown to fit the window; moving ones move.
* **Text and code** — the first part of the file, in a plain font.
* **PDFs** — every page; **Page Down** and **Page Up** turn them.
* **Music and video** — played right there.
* **Folders** — how many things are inside.

Anything else just shows its size and date, with a note that there is no
preview for that kind of file.

## Keys

* **Space**, **Esc** or **Enter** closes it.
* **←** and **→** (or **↑** and **↓**) show the previous or next file, so
  you can flip through a folder of photos quickly.

The preview only reads the file; it never changes it.
""",
    ),

    Topic(
        "files-undo", "Undo in Files", "Apps",
        "Ctrl+Z takes back a trash, a rename or a move.",
        "undo,ctrl z,oops,mistake,restore,put back,undelete,revert,"
        "accidentally deleted,took back",
        """
# Undo in Files

Pressed Delete by accident? Press **Ctrl** + **Z**.

## What it can undo

* **Moving to the Trash** — the file goes back where it came from. If
  something new has taken its name since, the old one comes back as
  "name (2)" rather than replacing anything.
* **Renaming** — the old name returns, as long as nothing else is using it.
* **Moving** files by dragging or cut-and-paste — they go back to the folder
  they started in.

## What it cannot

Copying is not undone, because the originals are still there: delete the
copies yourself. **Empty Trash** is permanent and cannot be undone.
Undo also cannot help with files on another drive's Trash that Files
cannot find any more.

## How far back

Files remembers the **last 20** actions, even after you close the window,
and undoes them newest first. **Ctrl** + **Z** again goes one step further
back. The **⋯** menu also has an **Undo** entry. After each undo, the
bottom of the window says what was undone.
""",
    ),

    Topic(
        "media-app", "Media", "Apps",
        "Your music library, mixes, and playing things.",
        "media,music,songs,library,playlist,mix,mixes,player,album,artist,"
        "play,audio,listen,queue",
        """
# Media

Open **Media** from the Start menu.

## Your library

Media gathers your music into a library you can browse by **Songs**,
**Albums**, **Artists** or **Genres**. When the last song has played, Media
goes on with more of your library; **Keep playing** in Settings switches that
off. Click a song to play it; the controls at the bottom pause, skip, shuffle
and change the volume.

## Mixes

A **mix** is a playlist. The **Mixes** page lists them, and you can make
your own. With **auto mixes** switched on, Media also builds some for you
from what you listen to; switch it off if you would rather make them all
yourself. Mixes are saved, so they are there next time you open the app.

## Sound

**Tone** (the equaliser and the Deep Bass presets) has its own page: *Equaliser and
Deep Bass*.

Media plays through whichever speakers or headphones are chosen in
Settings ▸ **Sound**.
""",
    ),

    Topic(
        "media-eq", "Equaliser and Deep Bass", "Apps",
        "Shape the sound, and boost the low end.",
        "equaliser,equalizer,eq,bass,deep bass,treble,sound,boost,"
        "audio,tone,presets",
        """
# Equaliser and Deep Bass

Both live in the **Media** app, under **Tone**. They change how music sounds
from this computer. They do not change other apps, and they never change the
music files themselves. The line under the controls tells you whether the
sound is **Live on this output** yet.

## Presets

Media starts on **Deep Bass**. The presets are:

* **Deep Bass** — the default. Strong, tidy low end, with room left over so it
  cannot distort even when the music is loud.
* **Bass Max** — as much bass as it can give, with a little extra punch added.
* **Club / Trap** — heavy bass and bright highs.
* **Balanced** — a gentle lift at both ends.
* **Vocal Clarity** — pushes voices forward and trims the rumble.
* **Podcast / Speech** — cuts the low end and favours the voice range.
* **Late Night** — keeps loud parts from being too loud, for quiet hours.
* **Flat** — no changes at all.
* **Custom** — appears by itself the moment you move a slider yourself.

Older presets such as Rock, Jazz, Classical and Hip-Hop are still in the
list below these.

## The Bass slider

**Bass** goes from 0 to 100%. It adds weight to the lowest bands on top of
whatever preset is chosen, and at the high end it adds a little extra
punch so the bass is felt as well as heard.

## "Protected: no distortion"

Boosting bass normally risks crackle, because the sound is pushed past what
the speakers can take. Media avoids that: it turns the overall level down by
the amount you boosted and puts a limiter at the end. The hint under the
slider shows how much (for example *headroom −6.0 dB*). The result may be a
touch quieter than with the boost off; turn the volume up a little instead of
the bass.

## The ten sliders

For finer control, drag any of the ten sliders, from deep bass at the left to
treble at the right. **EQ off** lets you compare with and without, and
**Reset** puts everything back.

If music suddenly sounds too thin or too boomy, check these first. They are
the usual reason.
""",
    ),

    Topic(
        "weather-app", "Weather", "Apps",
        "The forecast for your places: hours, ten days, rain and the details.",
        "weather,forecast,rain,snow,temperature,wind,humidity,uv,sunrise,"
        "sunset,moon,radar,alert,place,city,location,celsius,fahrenheit,units",
        """
# Weather

Open **Weather** from the Start menu.

## Your places

Type a town under **Add a place** and pick the match. You can keep up to
eight, and each shows its own temperature in the list. Right-click one to move
it up or down or remove it. **Use my location** shows the weather where you
are and keeps it current as you travel.

## The pages

* **Overview** — now, the next 24 hours, the sun, and rain on the way.
* **Hourly** — the next 48 hours, as a curve and as a table.
* **10 days** — high and low, rain or snow, and wind. Click a day for more.
* **Details** — wind, pressure, humidity, UV, visibility, sun and moon.
* **Rain and radar** — rain in 15-minute steps, then the next 48 hours.

The radar picture and the weather alerts come from the National Weather
Service, so they cover the United States only. The forecast works everywhere.

## Without the internet

The last forecast for each place is saved. With no connection Weather shows
that copy and says how old it is.

## Keys

* **Ctrl** + **1** to **Ctrl** + **5** — the five pages
* **Ctrl** + **Tab** — the next place
* **Ctrl** + **F** — search for a place
* **Ctrl** + **U** — switch between °C and °F
* **F5** — get the forecast again

Settings ▸ **Weather** has the app's own settings.
""",
    ),

    Topic(
        "photos-app", "Photos", "Apps",
        "Your pictures and clips by date, with albums, an editor and slideshows.",
        "photos,photo,picture,pictures,image,viewer,gallery,album,favourite,"
        "video,clip,zoom,crop,rotate,edit,filter,slideshow,compare,import,"
        "duplicates,jpg,png,heic",
        """
# Photos

Open **Photos** from the Start menu, or open a picture from Files: it appears
with the rest of its folder beside it.

## The library

Pictures and clips are sorted by the day they were taken. Switch between
**Years**, **Months**, **Days** and **All Photos** at the top. The list on the
left has **Favourites**, **Videos**, **Screenshots**, **Places**, **Albums**,
**Folders**, **Duplicates** and **Recently Deleted**. **Import** (**Ctrl** +
**I**) copies pictures in from a folder, or drop files on the window.

## Looking at one

* **←** and **→** — the previous and next picture
* **+** and **−** or the mouse wheel — zoom; **0** fits the whole picture and
  **1** shows its real size
* **Space** — play a slideshow
* **I** — information about the picture
* **R** and **L** — turn it right or left
* **Esc** — back to the library

## Editing

Press **E**. You can crop, straighten, turn and mirror, change the light and
colour, or pick a filter. Hold the backslash key to see the original.
**Save a copy** writes a new picture and leaves the original alone.

## Comparing and deleting

**C** puts two pictures side by side. **Delete** moves a picture to **Recently
Deleted**, where you can put it back.

Press **?** in Photos for every key.
""",
    ),

    Topic(
        "archive-app", "Archive", "Apps",
        "Open, unpack, make and check zip, 7z, tar and other archives.",
        "archive,zip,unzip,7z,rar,tar,gz,iso,extract,unpack,compress,pack,"
        "password,encrypt,split,convert,test",
        """
# Archive

Open **Archive** from the Start menu, or open an archive from Files. It reads
**ZIP**, **7z**, **RAR**, **TAR** (and its gz, bz2, xz and zst kinds), **ISO**
and split sets.

## Looking inside

Browse the folders, or type in **Search the archive**. Press **Space** to
preview the chosen file without unpacking it.

## Unpacking

* **Extract here** (**Ctrl** + **E**) — one item lands as itself; several land
  in a new folder named after the archive.
* **Extract to…** (**Ctrl** + **Shift** + **E**) — choose the folder.
* Or drag files out of the window into Files or onto the desktop.

Nothing is overwritten without asking. If a file is already there you can keep
both, replace it or skip it.

## Making one

Press **New archive** (**Ctrl** + **N**), or drop files on the empty window.
Choose ZIP, 7z or TAR, how hard to compress, and whether to split it into
parts. ZIP and 7z can have a password; 7z can hide the file names too.

## Changing one

With a ZIP, 7z or TAR open you can drop files in, rename one with **F2** and
remove one with **Delete**. RAR and ISO files can only be read and unpacked.
**Convert to another format…** makes a new archive and keeps the original.

## Checking one

**Test archive** (**Ctrl** + **T**) reads every file back and says whether the
archive is intact.
""",
    ),

    Topic(
        "condition-app", "Condition", "Apps",
        "Whether the machine is well, and what needs you.",
        "condition,health,status,problem,problems,troubleshoot,diagnose,"
        "what is wrong,checks,crash,crashes,reliability,quarantine,ports,"
        "warning,needs you",
        """
# Condition

Press **Super** + **C**, or open **Condition** from the Start menu. It shows
how the machine is doing. It only watches; the switches are in Settings, and
Condition takes you to the right page there.

## Overview

The ring counts how many of the six boards are in good order. **NEEDS YOU**
lists what is waiting for a decision, and says so plainly when nothing is.
Choose a line to open the page about it.

## The pages

* **Updates** — what is waiting, whether a restart is needed, and what changed
  before.
* **Health** — every check, how to fix one that fails, and what happens if you
  wait.
* **Backup** — the last backup runs and the snapshots.
* **Protection** — the last malware scan, and any file being held. For each
  held file you choose **Keep**, **Restore** or **Delete**; nothing is deleted
  on its own.
* **Reliability** — the last 14 days of crashes, errors and updates. Choose a
  day to see what happened.
* **Security** — which protections are on, and which ports are open to the
  network.
* **Changes** — the settings you changed and the packages that were updated, with
  a way back where that is safe.

## Reading it again

The checks run when you open the window, not all the time. Press **F5** to run
them again. If a check could not be read, Condition says so instead of showing
a hopeful zero. **Ctrl** + **1** to **Ctrl** + **7** open the first seven
pages, and **Ctrl** + **Tab** goes to the next one.
""",
    ),

    Topic(
        "start-menu", "The Start menu", "Everyday",
        "Open apps, search, and the list of all apps.",
        "start,start menu,launcher,apps,all apps,search,super space,"
        "open app,find app,tab,tabs",
        """
# The Start menu

Press **Super** + **Space**, or click the NYXUS mark at the left end of the
bar.

## Searching

Just start typing. Apps, settings and files that match appear as you type.
Press **Enter** to open the first result, or click another.

## All apps

The apps under **Pinned** are the ones we picked out for you. Point at the
word **Pinned** and click **All apps** beside it to see every app installed
on this machine, A to Z, with everything you installed from the Store.

You can also just type a name. That finds every app, pinned or not.
""",
    ),

    # ══ Look and feel ══════════════════════════════════════════════════
    Topic(
        "widget-themes", "Desktop widgets", "Look and feel",
        "The clock, weather, calendar and notes on the wallpaper.",
        "widget,widgets,clock,calendar,weather,vitals,sticky,note,notes,"
        "now playing,desktop,hide,remove,add",
        """
# Desktop widgets

The small cards on the wallpaper are widgets: **Clock**, **Vitals**,
**Calendar**, **Weather**, **Sticky note** and **Now Playing**. They sit in one
column at the side of the screen, behind your windows.

## Choosing what shows

Settings ▸ **Desktop widgets** switches each one on or off, or all of them at
once. The same page sets the clock face (digital or analog), holidays in the
calendar and weather alerts.

## Notes on the desktop

A sticky note can be taken out of the column and placed anywhere on the
desktop. If you lose track of them, the same Settings page puts them all back.
""",
    ),

    Topic(
        "window-effects", "Window effects", "Look and feel",
        "The optional blur for windows you are not using.",
        "frost,frosted,glass,blur,effects,unfocused,privacy,"
        "compositor,slow,transparency,hyprland",
        """
# Window effects

## Blur unfocused windows

Settings ▸ **Multitasking** has **Blur unfocused windows**. When it is on,
every window you are not working in is blurred so you can see its shape but
not read it; the focused window is never blurred. It is **off** by default.
A strength slider sets how much. It uses the graphics chip, so turn it off if
the machine is running hot or on battery.
""",
    ),

    Topic(
        "lock-screen", "The lock screen", "Your machine",
        "Locking the screen, and signing back in.",
        "lock,locked,screen lock,unlock,password,away,idle,screensaver,"
        "super l,sign in,log in",
        """
# The lock screen

Press **Super** + **L** to lock the screen when you step away. Your apps and
windows stay exactly as they were.

To come back, type your password and press **Enter**. A PIN or a fingerprint
works too, once you have set it up in Settings ▸ **Security**. The lock screen is
part of Nyxus itself, in the same style as the rest of the desktop.

## Locking by itself

The machine can lock after a quiet spell. Settings ▸ **Keep awake** has
**Lock automatically** and **Lock after** (ten minutes of idle by default).
The screensaver is a separate thing: switch it on, time it and choose its
style on Settings ▸ **Wallpaper** (five minutes by default). Settings ▸
**Lock screen** chooses what is shown while locked and has a **Lock now**
button.

To stop all of this for a while, switch on **Keep Awake** in the flyout. It
holds off dimming, the screensaver, the lock, screen off and sleep until you
switch it off.

## If you forget your password

The lock screen cannot be skipped, and it has no "forgot password" button.
Another administrator can set you a new password: Settings ▸ **Your account**
▸ **Set password…**, or at a text console (**Ctrl** + **Alt** + **F2**) log in
as that administrator and run `sudo passwd your-username`. If yours is the
only account, start the machine from the install USB stick — its live session
is a full desktop — mount the installed disk and run `passwd` for your
username from there. Nothing on the lock screen itself can reset it.
""",
    ),

    # ══ Your machine ═══════════════════════════════════════════════════
    Topic(
        "settings-new", "Settings: new pages", "Your machine",
        "Formatting drives, changing shortcuts, and the Store's full search.",
        "settings,drives,format,disk,erase,exfat,ext4,usb,shortcuts,"
        "shortcut editor,keys,rebind,store search,search apps",
        """
# Settings: new pages

## Drives: formatting a disk

Settings ▸ **Drives** lists every disk and USB stick. To wipe one and set
it up fresh, choose it, pick a file system, and confirm. **Formatting erases
everything on that drive.** Because it cannot be undone, Settings makes you
type the drive's exact name before it will go ahead. Only removable drives
can be formatted: the disk the system runs from is refused. Check the name twice, and
never format the drive the system itself runs from.

If the stick will be used with other computers, **exFAT** works on almost
everything.

## Shortcuts: change the keys

Settings ▸ **Keyboard shortcuts** shows the keyboard shortcuts and lets you add
and change them. Press **Edit** on one (or **Add a shortcut**), press **Record**
and then the new keys, and **Save** — it takes effect straight away. If those
keys are already in use for something else, you are told which (**Conflict**),
so nothing is quietly broken. The page also says where the shortcuts are
stored. There is no reset button; to undo a change, edit the shortcut again.

## Store: search everything

Settings ▸ **Find & install apps** searches the whole catalogue: repositories, AUR
and Flatpak together, by name or by what the app does. The same full search is
in the Store app itself.
""",
    ),

    Topic(
        "backups", "Backups", "Your machine",
        "Copying your files to an external drive, every day or when you ask.",
        "backup,backups,nyxus-backup,nightly,external drive,copy,"
        "restore files,save,disk,schedule",
        """
# Backups

Nothing is backed up until you set it up. It takes two steps.

## Setting it up

1. Plug in a USB drive and open Settings ▸ **Backup & rollback**. Choose the
   drive or a folder under *Off-disk backup drives*.
2. Switch on **Back up every day**, or press **Back up now** when you want a
   copy. **Dry run** shows what would be copied and writes nothing.

## Once it is on

The machine copies your files to the drive once a day. If the drive is not
plugged in, that day is skipped and it tries again the next day. So keep the
drive plugged in, or plug it in now and then.

The same page shows how the last run went. If the last good backup was a long
time ago, the drive was probably not connected.

To get files back, press **Preview** first: it shows what would change and
writes nothing. Then **Restore** puts the files into a new folder, `~/Restored`
and the date, unless you choose the old places.

## Backups and restore points

They are different things. A **restore point** rewinds the *system* after a
bad change but leaves your documents alone; a **backup** is a copy of your
files on another disk. You want both. See *Updates and restore points*.
""",
    ),

    Topic(
        "auto-updates", "Automatic updates", "Your machine",
        "The machine checks for updates in the background and tells you; it installs nothing by itself.",
        "automatic,auto update,autoupdate,updates,notification,check,pacman,"
        "snapshot,reboot,restart,unattended",
        """
# Automatic updates

Nothing is installed without you. What runs by itself is a **check**.

## What the background check does

A small background job looks for waiting updates about twenty minutes after
you sign in and then every six hours. When something is waiting it sends one
desktop notification; the button opens the Store on its Updates page. It uses
a private copy of the package database, so it never leaves the system half
updated, and it installs nothing.

## What it never does

It never installs updates, never restarts the computer and never sends
anything to a phone. Installing is always your decision: Settings ▸
**Updates** ▸ **Install updates**, which takes a restore point first. See
*Updates and restore points*. If a new kernel arrived, restart when it suits
you; until then everything keeps working.

## Turning it off

Create an empty file named `update-check.disabled` in `~/.config/nyxus/` and
the check stops. Delete the file to turn it back on.
""",
    ),

    Topic(
        "clock-alarms", "Clock, alarms and reminders", "Apps",
        "Alarms and timers ring even with the Clock window closed; snooze or dismiss them.",
        "clock,alarm,alarms,timer,stopwatch,snooze,dismiss,reminder,reminders,"
        "ring,wake,world clock,time zone,repeat,days",
        """
# Clock, alarms and reminders

Open **Clock** from the Start menu. It has five pages: **World clock** (times in
other places), **Alarms**, **Timers**, **Stopwatch** and **Focus**.

## Alarms ring even when Clock is closed

Alarms, timers and reminders are kept by the desktop itself, not by the Clock
window. So you can close Clock, or never open it, and an alarm still goes
off at its time with a notification and its sound. Clock is only the place
where you look at them and change them.

If you had alarms in the older Clock, they were copied across once, the first
time the new one ran.

## Making an alarm

On **Alarms**, set the time, an optional label, and which days it repeats (Mon
to Sun; with none chosen it rings every day). Pick a **Sound** and press **Preview** to hear it
first, then **Add alarm**. Each alarm in the list shows its label, its days and
its sound.

## When something rings

A ringing alarm, timer or reminder is listed at the top of the Clock window
with three buttons:

* **Snooze 5** and **Snooze 10** — ring again in that many minutes. Snoozing
  a repeating alarm only delays *this* ring; tomorrow's alarm is not changed.
* **Dismiss** — stop it.

Anything that rang and was not answered stays in that list until you deal with
it, so a missed alarm is not lost.

## Reminders and the Calendar

Reminders are the same thing as alarms underneath: one store holds them all.
A one-off alarm or a reminder you make shows up on its day in the
**Calendar**. An alarm that repeats is a schedule rather than an event, so the
Calendar does not list it on every day. An event's **Remind me** alert is
kept in the same store and rings from the desktop. See *Calendar*.
""",
    ),

    Topic(
        "calendar-app", "Calendar", "Apps",
        "Month, week, day, agenda and year views; repeating events; alerts; several calendars; subscriptions and CalDAV accounts.",
        "calendar,event,events,appointment,schedule,repeat,recurring,daily,"
        "weekly,monthly,yearly,remind,reminder,alert,all day,ics,import,export,ical,google,"
        "outlook,edit,delete,subscribe,webcal,caldav,nextcloud,account,sync,time zone,search",
        """
# Calendar

Open **Calendar** from the Start menu. Pick a view at the top: **Day**,
**Week**, **Month**, **Year** or **Agenda** (keys **1**–**5**, or D, W, M, Y, A).
**Today** (key **T**) jumps back to now; the arrow keys move the chosen day.

## Adding an event

Press **＋ New** (or **Ctrl+N**), double-click a day, or drag across hours in
the week or day view. Or type a line such as *Lunch with Sam tomorrow 12:30
@Cafe #work* in the box beside the month (**Q**). An event can be all-day,
run over several days, sit in another time zone, have invitees and up to five
alerts.

## Changing and moving

Double-click an event (or choose it with **Tab** and press **Enter**) to open
it. Drag it to another day or time; drag its bottom edge to make it longer.
Right-click for Duplicate, Move to another calendar, Export and Delete.
**Delete** asks first, and **Ctrl+Z** undoes the last change.

## Repeating

Repeat daily, weekly (on chosen weekdays), monthly (by date or *2nd Tuesday*)
or yearly, every N, until a date or a number of times. Changing one day of a
repeating event asks whether you mean **this event**, **this and following**
or **all events**; a day changed on its own stays linked to its series.

## Alerts

Alerts ring from the desktop itself, so they work with Calendar closed and
after a restart; see *Clock, alarms and reminders*. A calendar can be muted.

## Several calendars

Make calendars in the left column, each with its own colour. Tick one to hide
or show it, or right-click it for *Show only this one*, rename, export or
delete. Categories filter what you see.

## Importing and exporting

**Ctrl+I** imports an **.ics** file (or drop one on the window); **Ctrl+E**
exports a calendar, the shown ones or one event. Repeats, skipped days, days
changed on their own, alerts, invitees and time zones come across both ways.

## Subscribing and accounts

*Subscribe…* follows a calendar address (**webcal://** or **https://**, such
as a school or sports calendar). It refreshes on its own and is read-only;
if a refresh fails the last copy stays and the calendar says why.

A **CalDAV** account (Nextcloud, Fastmail, iCloud with an app password …) is
added in **Settings › Online accounts** (or *Add a calendar account* in the
⋯ menu). Its calendars sync both ways: events you add or change here are
saved on the server. Only secure (https) servers are used, and the password is
kept in the system keyring, never in a file.
""",
    ),

    Topic(
        "calculator-app", "Calculator", "Apps",
        "A scientific calculator with memory and a tape of past results.",
        "calculator,calc,maths,math,sum,sqrt,sin,cos,tan,log,percent,"
        "degrees,radians,memory,tape",
        """
# Calculator

Open **Calculator** from the Start menu. The names along the top change what it
does: **Standard**, **Sci** (scientific), **Prog** (number bases for programmers),
**Convert** (units and currencies), **Date** and **Graph**.

## Typing or clicking

Click the keys, or just type. The keyboard works as you would expect: digits,
**.**, **+**, **-**, the star key (times), **/**, **%**, **(** and **)**. **Enter** gives the
answer. **Backspace** removes the last character; **Esc** or **Delete**
clears everything.

## Scientific keys

**Sci** adds keys such as **sqrt**, **^** (power), **pi**, **ln**,
**log**, **sin**, **cos** and **tan**. The corner of the window shows
**DEG** or **RAD**: whether the angle functions work in degrees or radians.

## Memory and the tape

**MC**, **MR**, **M+** and **M−** clear, recall, add to and subtract from the
memory. Answers you have worked out collect in the **Tape**; **Clear tape**
empties it.

## Settings

Settings ▸ **Apps** ▸ **Calculator** sets the angle unit, whether thousands
are grouped, how many significant digits to show, and whether the answer is
copied when you press **=**.
""",
    ),

    Topic(
        "notes-app", "Notes", "Apps",
        "Notebooks of plain notes, with find and replace and a lock.",
        "notes,notebook,note,write,text,find,replace,lock,trash,book",
        """
# Notes

Open **Notes** from the Start menu.

## Your notes

Each note is a file in `~/.config/nyxus/notes`, and its first line is its
title. The left side lists **All notes** and your **Books**; **+ Book** makes a
new one, and **New** starts a note. Type in **Search notes** to narrow the
list. The window tells you whether the note is **Saved** or **Unsaved**, and
how many words it has.

## Writing

**Write** is the plain text and **Read** shows the finished page. In a wide
window **Split** shows both side by side. **Find in note** opens a find
bar over the editor with **Replace**, **One** and **All**.

## Lock and Trash

**Lock** marks a note locked: it is hidden until you press **Unlock**. This is
a header, not encryption — the file itself is still readable by anything that
can read your home folder. **Trash** removes a note.

## Settings

Settings ▸ **Apps** ▸ **Notes** has the type size, the sidebar and autosave.
""",
    ),

    Topic(
        "reader-app", "Reader", "Apps",
        "Read PDF, EPUB, Markdown and text books, with a library, highlights and notes.",
        "reader,pdf,epub,ebook,book,document,read,print,find,page,contents,bookmarks,highlight,notes,library",
        """
# Reader

Open **Reader** from the Start menu. It reads **PDF**, **EPUB**, **Markdown**
and plain **text** files. **Open** (Ctrl+O) uses the Nyxus Open dialog.

## The library

Every book you open goes on the **library shelf**, with its cover, how far you
have read and when. **Continue reading** takes you back to the exact place.
Sort by recent, title, author or progress, or add a whole folder of books.

## Getting around

The side panel (F9) has the **Contents**, your **Bookmarks** and your
**Notes**. The arrow keys, Page Up / Page Down and Space turn pages; Home and
End go to the start and end. The bottom bar shows the chapter, how far through
the book you are and the reading time left.

## Highlights and notes

Select text to highlight it in a colour (Ctrl+H) or add a note to it (N).
Ctrl+B bookmarks the place you are reading. Notes can be copied or exported.

## Type and page

**Aa** sets the page colour (Paper, Sepia, Night), the typeface, size, line
spacing, width and margins, and scroll or page layout.

## Find and print

**Find** (Ctrl+F) searches the whole book and shows each match. **Print**
(Ctrl+P) sends it to a printer (see *Printers and scanners*).
""",
    ),

    Topic(
        "text-editor-app", "Text Editor", "Apps",
        "Edit text and code with tabs, colours, find and replace.",
        "text,editor,code,notepad,txt,tabs,find,replace,syntax,save,encoding",
        """
# Text Editor

Open **Text Editor** from the Start menu, or open any text or code file from
Files. **New** (Ctrl+N) starts a new tab; **Open** (Ctrl+O) and **Save as**
use the Nyxus dialogs.

## Never lose an edit

Unsaved text is kept safe as you type, even if the window or the computer
closes; it comes back the next time. Turn on **Save files automatically** in
the More menu to save as you go. If another program changes a file you have
open, the editor says so and lets you load theirs or keep yours.

## Code

Python, JavaScript, QML, JSON, shell, C, Rust, Go, CSS, HTML, Markdown, INI,
YAML, Lua, SQL and diff files are coloured. Line numbers, the current line and
matching brackets are shown. Ctrl+/ comments lines, Ctrl+D duplicates,
Alt+Up / Alt+Down move them, Tab / Shift+Tab indent.

## Find and replace

Ctrl+F finds (match case, whole word, regular expressions); Ctrl+H replaces;
Ctrl+G goes to a line. The status bar shows the line and column, the
language, the indentation, the encoding and the line endings; click any of
them to change it. Ctrl+? lists every shortcut.
""",
    ),

    Topic(
        "mail-app", "Mail", "Apps",
        "Read and send email from all your accounts in one place.",
        "mail,email,inbox,imap,smtp,gmail,outlook,icloud,yahoo,aol,fastmail,proton,app password,compose,reply,attachments,snooze,schedule,send later,undo send,undo delete,trash,archive,rules,filters,vip,signature,unsubscribe,mailto,eml,default mail app",
        """
# Mail

Open **Mail** and type your address. Mail knows the big providers (iCloud,
Gmail, Outlook and Hotmail, Yahoo, AOL, Fastmail, Proton through its Bridge)
and fills in their servers by itself. For any other address it asks only
that address's own domain where its mail lives, and says so while it looks.
Adding an account takes well under a minute.

## Passwords

* **iCloud** — make an *app-specific password* at account.apple.com
  (Sign-In and Security ▸ App-Specific Passwords) and use your full iCloud
  address as the user name. The sign-in sheet links straight to that page.
* **Gmail** — turn on 2-Step Verification, then make an *app password*.
  Archive in Gmail means *All Mail*, and your labels are listed under
  **Labels**.
* **Outlook / Hotmail** — Microsoft only allows its own sign-in page. Mail
  shows a short code and the page to type it on.

Passwords stay in the system keyring (or a private file only you can read);
they never appear in settings or logs. Connections are always checked
(TLS), and Mail warns before using a server without encryption.

## Many accounts

Every account gets its own colour. **All inboxes** shows them together, and
**VIP**, **Flagged**, **Snoozed**, **Follow-ups**, **Drafts** and
**Scheduled** gather mail across them all. Right-click an account to rename
it, change its colour, signature or extra *From* addresses, move it up or
down, or remove it.

## Reading

Choose the reading pane on the right, below or off, the list density and
how many preview lines show (More ▸ Preferences). Conversations are grouped,
or switch that off. Pictures from the internet are blocked until you choose
**Show pictures**. A link whose text names one site but goes to another is
flagged before it opens, and every link's real address shows at the bottom
of the window first. Risky attachments ask before they open. Mailing lists
get a one-click **Unsubscribe**.

## Writing

**New** (Ctrl+N), **Reply** (Ctrl+R), **Reply all** (Ctrl+Shift+R) and
**Forward** (Ctrl+Shift+F). Write in rich text (bold, lists, links,
pictures) or plain text; spelling is underlined as you type. Addresses
complete from people you have written to. Drop files in to attach them, and
drag attachments out to save them. Mail warns if the message says
"attached" but nothing is, or if the files are too big for your provider.
After **Send** you have a few seconds to **Undo**; **Send later** picks a
time, and **Follow up** reminds you if nobody answers. Templates hold the
replies you send often.

## Staying on top of it

* **Delete** (Del) moves a message to the Trash, **Archive** (E) files it
  away and **Move** (V) puts it in any folder. Each one shows an **Undo**
  button for ten seconds (or press Ctrl+Z), and the message goes back where
  it was.
* **Snooze** (B) hides a message until later; **Remind me** brings it back.
* **Flag** in seven colours, **star** (S), **mute** a noisy conversation (M).
* **VIP** senders get their own list and can be the only ones that notify.
* **Block** a sender, or make a **rule** from any message (More ▸ Rules)
  to file, flag, mark read or forward mail as it arrives.
* **Search** understands from:, to:, subject:, has:attachment, is:unread,
  before: and after:; save any search to the side list.

New mail arrives instantly (push), notifications have **Reply** and
**Archive** buttons, and the taskbar shows how many are unread. Mail keeps
working with its window closed, and reconnects by itself after a drop.

## Default mail app

Settings ▸ Apps & defaults ▸ Email makes Mail open *mailto:* links and saved
*.eml* messages; switching back to Thunderbird is the same place. Press **?**
in Mail for every keyboard shortcut.
""",
    ),

    Topic(
        "clipboard-app", "Clipboard", "Apps",
        "Everything you copied recently, searchable, with pins.",
        "clipboard,paste,copy,history,pin,cliphist,plain text",
        """
# Clipboard

The machine keeps a history of what you copy. The **side panel**
(**Super** + **A**) shows it as the clipboard section.

## The Clipboard app

The larger **Clipboard** window opens with the command `nyxus-clipboard app`
(run it from **Super** + **Shift** + **D**). It lists your history with
**Search clipboard**. On any entry you can **Copy** it again, **Pin** it so
it stays, or **Delete** it. **Clear history** wipes everything.

Secrets are not kept: anything the copying app marks as sensitive, such as a
password manager's entry, is left out before it is stored.

## Pasting as plain text

**Super** + **Ctrl** + **V** pastes the clipboard as plain text, without
fonts or formatting.
""",
    ),

    Topic(
        "hardware-app", "Hardware", "Apps",
        "What is in this machine, and the controls it actually has.",
        "hardware,cpu,gpu,memory,fans,thermal,power,profile,rgb,processes,"
        "battery,temperature",
        """
# Hardware

Open **Hardware** from the Start menu. It shows what is actually in this
machine — and only the tabs that exist on it, so a desktop with no fans does
not get a **Fans** tab.

## The tabs

**Overview**, **CPU**, **Graphics**, **Memory**, **Storage**, **Thermal**,
**Fans**, **Power**, **Network**, **System**, **Profiles**, **RGB** and
**Processes**. A tab that this machine cannot support is hidden, and the app
says why.

## Controls

Where the hardware allows it, the app can change things: the power mode,
fan mode, CPU boost, the energy preference and RGB lighting. A control the
firmware owns is shown read-only. **Profiles** saves a set of these as a named
profile. The **Processes** tab can send a process a stop signal.

Settings ▸ **Apps** ▸ **Hardware** has the app's own settings, and Settings ▸
**About** ▸ **This machine's hardware** is the same story as a report.
""",
    ),

    Topic(
        "monitor-app", "System Monitor", "Apps",
        "What the machine is doing over time: processor, memory, disk, network.",
        "monitor,system monitor,task manager,processes,cpu,memory,swap,"
        "network,gpu,thermal,kill",
        """
# System Monitor

Open **System Monitor** from the Start menu, or press **Ctrl** + **Shift** +
**Esc**.

## The tabs

**Overview**, **Processes**, **CPU**, **Memory**, **Storage**, **Network**,
**Thermal** and **GPU**. Overview shows the whole machine at a glance, with
any alerts. The numbers are real averages since the last refresh, not a
guess.

## Processes

The **Processes** tab is a table you can search (name, PID, user or command),
sort by CPU, memory or disk use, and select a process to act on it.

## When something says unavailable

If the machine does not provide a reading — a GPU with no sensor, say — the
monitor says **unavailable** and lists those sources at the bottom of Overview,
rather than showing a made-up number.

Settings ▸ **Apps** ▸ **System Monitor** has the app's own settings. For what the
machine *is*, rather than what it is doing, see *Hardware*.
""",
    ),

    Topic(
        "minimize", "Minimising a window (Super+M)", "Everyday",
        "Put a window out of the way without closing it, and bring it back.",
        "minimize,minimise,hide,super m,window,out of the way,restore,"
        "bring back,taskbar,bar,tray",
        """
# Minimising a window (Super+M)

Press **Super** + **M** to minimise the window you are using. It disappears but
keeps running, exactly as you left it. The NYXUS apps also have a **Minimise**
button in the title bar.

## Getting it back

A minimised window stays in the **bar**, in the row of open windows. Click its
icon there and it comes back.

## Super+M versus closing

**Super** + **Q** closes a window and anything unsaved in it is gone.
**Super** + **M** only hides it. Use Super+M when you want the space for a
moment and plan to return.
""",
    ),

    # ══ Help itself ════════════════════════════════════════════════════
    Topic(
        "using-help", "Using Help", "Reference",
        "Searching this book, the ? button, and the keys.",
        "help,search,find,topic,book,question mark,f1,esc,how to use help",
        """
# Using Help

## The ? button

Every NYXUS app window has a small **?** in its title bar, next to the close
button. Click it and Help opens on the page for that app (or on *The apps that
come with it* if the app has no page of its own). You can also press **F1**
inside an app. Terminal does not have the **?**.

## Searching

The box at the top of the contents searches the **whole book**: every
page, not only the titles. Type a word and the pages that mention it appear,
with the title matches first and a short piece of text showing where the
word is. Click one to read it.

## Keys

* **Esc** closes Help, as it does in the other apps. If the search box has
  something in it, the first **Esc** clears it.
* Help remembers how big you made its window.
""",
    ),

)


# ── indexes ─────────────────────────────────────────────────────────────
# Built once at import. Nothing here opens a file or reaches a network.

BY_SLUG: Dict[str, Topic] = {t.slug: t for t in TOPICS}


def topics_in(category: str) -> List[Topic]:
    """Every topic in `category`, in declaration order."""
    return [t for t in TOPICS if t.category == category]


def search(needle: str) -> List[Topic]:
    """Topics matching `needle`, in declaration order.

    Title matches sort first: someone typing "wallpaper" wants the
    wallpaper page, not the four other pages that mention one.
    """
    hits = [t for t in TOPICS if t.matches(needle)]
    n = needle.strip().lower()
    if not n:
        return hits
    hits.sort(key=lambda t: (n not in t.title.lower(), TOPICS.index(t)))
    return hits


def topic_for(slug: str) -> Optional[Topic]:
    """The topic with this slug, or None. Used by the deep-link route."""
    return BY_SLUG.get(slug)


#: The placeholder `nyxus_help.py` replaces with AppKit's own shortcut
#: table at render time. It is a substitution rather than a copy of the
#: four rows on purpose — nyxus_appkit.UNIVERSAL is where those keys are
#: declared and bound, and a second list here would be a second copy that
#: drifts the first time one of them changes. WIP-461's row says reuse,
#: not duplicate, and this is the one place the book needed to.
APPKIT_TOKEN = "@APPKIT_SHORTCUTS@"
