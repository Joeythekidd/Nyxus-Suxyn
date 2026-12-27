pragma Singleton
// Nyxus Suxyn — the settings CATALOG.
//
// Owner 2026-08-19: ONE glass Settings. Hub is six tiles; every row in
// this list has a QML page. Keys stay the same ids the shell already
// deep-links (`datetime`, `dock`, `network`, `compositor`, …). GTK
// nyxus-settings is letter C and is not launched from this window.
//
// A non-empty `page` is a QML file in this directory, loaded by URL.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: catalog

    // m-5: developer-only pages (rows marked `dev: true`: the test benches and the Missing-page
    // fallback) are hidden from landings and search unless Settings > About > Developer options is
    // on. Default off. A deep link to the page key still opens it (find() is not filtered).
    readonly property bool developerMode: SettingsStore.boolValue("developer_mode", false)
    function shown(p) { return !p.dev || catalog.developerMode; }

    // ── F-D3-08 (T-0049; the owner, 2026-12-19: "leave it out of v1.0") ─────────────────────────────
    // Sticky, Slow and Bounce keys are done by the key filter nyxus-accesskeys, a system service that only
    // the owner-run scripts/install-a11y-input.sh sets up; no image carries it. Without it the three
    // switches turned on and read "On · starts at your next sign-in" for ever. A row must not promise what
    // cannot happen, so they are OFFERED only where the service is installed: the Accessibility page shows
    // its "Keyboard aids" card on this fact, and search (below) stops answering for those rows and words.
    // The code stays for v1.1, when the service ships.
    //
    // Installed = the root-owned program the service runs and its unit file are both there (the two files
    // the installer puts down; /usr/lib is where a package would put the unit), or the filter is running
    // in this session, the development mode the page's own probe already counts. Files are read, nothing
    // is asked of systemd. NYXUS_A11Y_ROOT is the installer's own staging root (its tests install under a
    // scratch folder), honoured here the same way.
    property bool accessKeysInstalled: false
    function probeAccessKeys() { if (!accessKeysProbe.running) accessKeysProbe.running = true; }
    Process {
        id: accessKeysProbe
        running: true
        command: ["sh", "-c",
            'R="${NYXUS_A11Y_ROOT:-}"; '
          + 'if [ -x "$R/usr/local/lib/nyxus/nyxus-accesskeys" ] && '
          + '   { [ -f "$R/etc/systemd/system/nyxus-accesskeys.service" ] || [ -f "$R/usr/lib/systemd/system/nyxus-accesskeys.service" ]; }; '
          + 'then echo 1; exit 0; fi; '
          + 'p=$(cat "${XDG_RUNTIME_DIR:-/nonexistent}/nyxus-accesskeys.pid" 2>/dev/null); '
          + 'if [ -n "$p" ] && [ -d "/proc/$p" ]; then echo 1; else echo 0; fi']
        stdout: StdioCollector {
            onStreamFinished: catalog.accessKeysInstalled = String(this.text).trim() === "1"
        }
    }
    // What search must not answer with while the service is absent: the five rows of that card (as
    // SettingsIndex names them) and the page's own words for them.
    readonly property var accessKeysRows: [
        qsTranslate("SetPageAccess", "Sticky keys"), qsTranslate("SetPageAccess", "Slow keys"),
        qsTranslate("SetPageAccess", "Slow keys delay"), qsTranslate("SetPageAccess", "Bounce keys"),
        qsTranslate("SetPageAccess", "Bounce keys delay")]
    readonly property var accessKeysWords: ["sticky keys", "slow keys", "bounce keys", "filter keys"]
    // Is this row of a page's index offered on this machine?
    function controlOffered(key, c) {
        if (key === "phone" && !PhoneHub.canImport && catalog.phoneImportRows.indexOf(String(c.label)) >= 0)
            return false;       // F-D3-14 (T-0050): no photo organizer here, so the two import rows are not shown
        if (Theme.mxBleed && (key === "appearance" || key === "layerlab") && catalog.olderLookRows.indexOf(String(c.label)) >= 0)
            return false;       // T-0209: rows that only show on a machine still wearing an older look
        return !(key === "access" && !catalog.accessKeysInstalled && catalog.accessKeysRows.indexOf(String(c.label)) >= 0);
    }
    // T-0209: what Appearance and Layer lab only show while an older look is on (`visible: !Theme.mxBleed`, and the swirl
    // colours it brings its own of). Search must not offer Rose or Glacier on a machine that has neither on screen.
    readonly property var olderLookRows: [
        qsTranslate("SetPageAppearance", "Rose material"), qsTranslate("SetPageAppearance", "Theme master"),
        qsTranslate("SetPageAppearance", "Light"), qsTranslate("SetPageAppearance", "Theme"),
        qsTranslate("SetPageAppearance", "GOLD"), qsTranslate("SetPageAppearance", "CREAM"),
        qsTranslate("SetPageAppearance", "Swirl colour"), qsTranslate("SetPageAppearance", "GLACIER"),
        qsTranslate("SetPageAppearance", "ROSE"), qsTranslate("SetPageAppearance", "EMBER"),
        qsTranslate("SetPageAppearance", "VIOLET"), qsTranslate("SetPageAppearance", "Return to the standard look"),
        qsTranslate("SetPageLayerLab", "On the bar now")]
    // F-D3-14 (T-0050): the two rows of Settings > Phone that need the photo organizer (PhoneHub.canImport).
    readonly property var phoneImportRows: [
        qsTranslate("SetPagePhone", "Import after each backup"), qsTranslate("SetPagePhone", "Imports go to")]
    // A page's search words, without the ones for rows that are not offered on this machine.
    function keywordsOf(p) {
        if (p.key !== "access" || catalog.accessKeysInstalled)
            return String(p.keywords);
        return String(p.keywords).split(",").filter(function (w) {
            return catalog.accessKeysWords.indexOf(w.trim().toLowerCase()) < 0;
        }).join(",");
    }

    // ══ TRK-4300 · THE OS-STYLE MAP (owner 2026-11-20, mockup approved) ══
    // the owner: "look more normal of a setup, like normal as in Windows or
    // Mac, but keep my design and look". The six hub tiles become the
    // left-sidebar categories of Windows 11 Settings / macOS System
    // Settings. Page KEYS did not move — every deep link, stored setting and
    // Condition jump still lands; only `cat` (which sidebar room a page sits
    // in) changed. `sections` is the order and grouping of each room's
    // landing page; a page missing from `sections` is appended at the end so
    // a new catalogue row can never vanish. A category with ONE page opens
    // that page directly instead of a one-row landing.
    readonly property var categories: [
        { id: "system",   title: qsTr("System"),
          blurb: qsTr("Display, sound, notifications, power and storage"),
          glyph: "\uf108",
          sections: [
              { title: "", keys: ["display", "sound", "notifications", "power", "idle", "storage", "drives"] },
              { title: qsTr("Windows & workspaces"), keys: ["compositor", "station", "sessions"] },
              { title: qsTr("Health"), keys: ["health"] } ] },
        { id: "devices",  title: qsTr("Bluetooth & devices"),
          blurb: qsTr("Bluetooth, phone, printers, USB, mouse and keyboard"),
          glyph: "\uf2ce",
          sections: [
              { title: "", keys: ["bluetooth", "phone", "printers", "usb"] },
              { title: qsTr("Input"), keys: ["mouse", "keyboard", "shortcuts"] } ] },
        { id: "network",  title: qsTr("Network & internet"),
          blurb: qsTr("Wi-Fi, wired, VPN and sharing on your network"),
          glyph: "\uf1eb",
          sections: [ { title: "", keys: ["network", "sharing"] } ] },
        { id: "personal", title: qsTr("Personalization"),
          blurb: qsTr("Look, background, lock screen, fonts and the desktop"),
          glyph: "\uf1fc",
          sections: [
              { title: "", keys: ["appearance", "wallpaper", "screenlock"] },
              { title: qsTr("Text & pointer"), keys: ["fonts", "cursor"] },
              { title: qsTr("Desktop"), keys: ["widgets", "dock"] } ] },
        { id: "apps",     title: qsTr("Apps"),
          blurb: qsTr("Installed apps, defaults, the Store and Nyxus apps"),
          glyph: "\uf00a",
          sections: [
              { title: "", keys: ["apps", "startup", "store-search", "app-store"] },
              { title: qsTr("Nyxus apps"), keys: ["app-terminal", "app-browser", "app-notes", "app-calculator", "app-media",
                                                  "app-weather", "app-control", "app-monitor"] } ] },
        { id: "accounts", title: qsTr("Accounts"),
          blurb: qsTr("Your account and who else uses this machine"),
          glyph: "\uf007",
          sections: [ { title: "", keys: ["account", "online"] } ] },
        { id: "time",     title: qsTr("Time & language"),
          blurb: qsTr("Date, time zone, language and region"),
          glyph: "\uf017",
          sections: [ { title: "", keys: ["datetime", "language"] } ] },
        { id: "access",   title: qsTr("Accessibility"),
          blurb: qsTr("Vision, motion, hearing and interaction"),
          glyph: "\uf193",
          sections: [ { title: "", keys: ["access"] } ] },
        { id: "privacy",  title: qsTr("Privacy & security"),
          blurb: qsTr("Sign-in, protection, firewall and permissions"),
          glyph: "\uf132",
          sections: [
              { title: "", keys: ["security", "privacy", "permissions", "firewall"] },
              { title: qsTr("Sharing"), keys: ["screen_share"] },
              { title: qsTr("Firmware"), keys: ["secboot"] } ] },
        { id: "updates",  title: qsTr("Updates & backup"),
          blurb: qsTr("System updates, backups, snapshots and recovery"),
          glyph: "\uf021",
          sections: [
              { title: "", keys: ["updates", "backup"] },
              { title: qsTr("Recovery"), keys: ["recovery", "reset"] } ] },
        { id: "about",    title: qsTr("About"),
          blurb: qsTr("This machine, its hardware and its system"),
          glyph: "\uf05a",
          sections: [ { title: "", keys: ["about", "hardware"] } ] }
    ]

    // Below the divider at the foot of the sidebar. Test benches and the
    // catalogue-gap fallback live here — moved, never removed.
    readonly property var developerCategories: [
        { id: "developer", title: qsTr("Developer"),
          blurb: qsTr("Test benches and system internals"),
          glyph: "\uf121",
          sections: [
              { title: "", keys: ["services", "logs"] },
              { title: qsTr("Test benches"), keys: ["layerlab", "pending"] } ] }
    ]

    // TRK-2300 -- THE CONSOLE, split out of the hub. Owner ruling 2026-08-22,
    // recorded in `design/mockups-0822/README.md`: split the *console*, keep
    // the *config*. The test is not "is it about security" but "does it change
    // WITHOUT me". Updates, Health and Backup change without you, so they are
    // Condition's boards now and they do not get a hub tile or a rail seat.
    //
    // They are NOT deleted. Condition deep-links straight into these pages
    // (`shell/Condition.qml` carries the keys `updates`, `backup`, `health`),
    // so `find()` must keep resolving them and `search()` must keep finding
    // them -- a search word that lands on a page which does not contain the
    // thing is the launcher-honesty defect (TRK-1608), and so is one that
    // lands on nothing at all. This category is therefore REACHABLE but not
    // BROWSABLE: `category()` resolves it so the breadcrumb has a title, and
    // `categories` omits it so the hub stays at six tiles.
    readonly property var consoleCategories: [
        { id: "condition", title: qsTr("Condition"),
          blurb: qsTr("What is happening to the machine, rather than what you set"),
          glyph: "" }
    ]

    readonly property var pages: [
        // TRK-3426: the living-desktop words moved to `wallpaper` with the
        // cards (TRK-1608 — a search word lands on the page that CONTAINS
        // the thing).
        { key: "display", title: qsTr("Display"),
          blurb: qsTr("Resolution, refresh, brightness, and the paint behind your windows."),
          glyph: "", cat: "system", module: 1, page: "SetPageDisplay.qml",
          keywords: "scaling,display scaling,ui scale,screen scale,hidpi,external monitor,second monitor,second screen,multiple displays,extend display,duplicate display,projector,screen resolution,monitor settings,screen brightness,display,monitor,screen,resolution,refresh,hz,scale,dpi,"
                  + "arrange,drag,position,night light,schedule,warmth,icc,"
                  + "color profile,brightness,rotation,orientation,vrr,gsync,"
                  + "adaptive sync" },
        { key: "sound", title: qsTr("Sound"),
          blurb: qsTr("Output and input devices, volume, per-app volume, sound effects"),
          glyph: "", cat: "system", module: 5, page: "SetPageSound.qml",
          keywords: "speakers,sound output,sound input,output device,input device,default speaker,mic,volume,audio device,mute,bluetooth speaker,sound,audio,volume,speaker,headphones,microphone,mic,"
                  + "input,output,pipewire,pulse,wireplumber,mixer,balance,"
                  + "per app volume,streams,routing,sample rate,"
                  + "default output,no terminal" },
        { key: "notifications", title: qsTr("Notifications"),
          blurb: qsTr("What may interrupt you, Do Not Disturb, toast placement"),
          glyph: "", cat: "system", module: 3, page: "SetPageNotifications.qml",
          keywords: "notifications,do not disturb,dnd,focus mode,quiet hours,notification sounds,silence notifications,popups,notification,notifications,toast,alert,banner,dnd,"
                  + "do not disturb,Do Not Disturb,quiet hours,focus,popup,usb alert,"
                  + "how many,stack,corner,top left,top right,bottom left,"
                  + "bottom right,actions,buttons,reply,snooze,time left,progress" },
        { key: "apps", title: qsTr("Apps & defaults"),
          blurb: qsTr("Browser, photos, mail, files — which app opens what"),
          glyph: "", cat: "apps", module: 6, page: "SetPageApps.qml",
          keywords: "default browser,default apps,default email,default music player,default video player,file associations,open with,web browser,change default,default program,apps,applications,programs,default,handler,mime,"
                  + "browser,mail,photos,pictures,startup,autostart" },
        { key: "app-terminal", title: qsTr("Terminal"),
          blurb: qsTr("Font, size, opacity, tabs, profiles"),
          glyph: "", cat: "apps", module: 6, page: "SetPageTerminal.qml",
          group: "Nyxus apps",
          keywords: "terminal,ghostty,console,shell,font,size,opacity,transparent,cursor,tabs,profiles,scrollback,prompt" },
        { key: "app-browser", title: qsTr("Browser"),
          blurb: qsTr("Theme, start-up, passwords, safety"),
          glyph: "", cat: "apps", module: 6, page: "SetPageBrowser.qml",
          group: "Nyxus apps",
          keywords: "browser,chromium,web,theme,dark,passwords,password manager,https,startup,wayland" },
        { key: "app-notes", title: qsTr("Notes"),
          blurb: qsTr("Notebook type size, sidebar, autosave"),
          glyph: "", cat: "apps", module: 6, page: "SetPageNotes.qml",
          group: "Nyxus apps",
          keywords: "notes,notepad,markdown,autosave,sidebar,notebook" },
        { key: "app-calculator", title: qsTr("Calculator"),
          blurb: qsTr("Degrees, grouping, precision, history, which window opens"),
          glyph: "", cat: "apps", module: 6, page: "SetPageCalculator.qml",
          group: "Nyxus apps",
          keywords: "calculator,degrees,radians,precision,tape,history,memory,scientific,convert,units" },
        { key: "app-store", title: qsTr("Store"),
          blurb: qsTr("AUR, Flatpak, uninstall, transaction progress"),
          glyph: "", cat: "apps", module: 6, page: "SetPageStore.qml",
          group: "Nyxus apps",
          keywords: "store,aur,flatpak,pacman,install,uninstall,remove,"
                  + "transaction,progress" },
        // to-do S2 — one search over the Store catalog, pacman -Ss and
        // flatpak search; installs through the Store's own transaction path.
        { key: "store-search", title: qsTr("Find & install apps"),
          blurb: qsTr("Search every app the Store can install, and install it"),
          glyph: "\uf002", cat: "apps", module: 6, page: "SetPageStoreSearch.qml",
          keywords: "search,find app,install,install app,get app,download app,store,"
                  + "package,packages,pacman,flatpak,flathub,aur,software,program,"
                  + "application,installed,app store" },
        { key: "app-media", title: qsTr("Media"),
          blurb: qsTr("Waveform, resume and repeat in the Media app"),
          glyph: "", cat: "apps", module: 6, page: "SetPageMedia.qml",
          group: "Nyxus apps",
          keywords: "media,music,waveform,repeat,resume,library" },
        { key: "app-weather", title: qsTr("Weather"),
          blurb: qsTr("Units, location and the live sky"),
          glyph: "", cat: "apps", module: 6, page: "SetPageWeather.qml",
          group: "Nyxus apps",
          keywords: "weather,fahrenheit,celsius,units,forecast,open-meteo,location,my location,gps,where am i,city,travel" },
        // batch 5: "Hardware" alone was also About's "This machine's hardware" (key `hardware`);
        // this page sets up the Hardware APP, and its name says so
        { key: "app-control", title: qsTr("Hardware app"),
          blurb: qsTr("Poll, temperature unit, warn point, landing tab"),
          glyph: "", cat: "apps", module: 6, page: "SetPageControl.qml",
          group: "Nyxus apps",
          keywords: "hardware app,control,fan,thermal,rgb,profiles,poll" },
        { key: "app-monitor", title: qsTr("System Monitor"),
          blurb: qsTr("Refresh, graph span, per-core, network units"),
          glyph: "", cat: "apps", module: 6, page: "SetPageMonitor.qml",
          group: "Nyxus apps",
          keywords: "system monitor,sysmon,cpu,memory,processes,graph" },
        { key: "power", title: qsTr("Power"),
          blurb: qsTr("Saver, Balanced, Performance, and the battery"),
          glyph: "", cat: "system", module: 6, page: "SetPagePower.qml",
          keywords: "power mode,power plan,battery saver,battery saver mode,battery,battery life,battery health,power saver mode,performance mode,power button,close lid,laptop lid,power,battery,sleep,suspend,hibernate,lid,timeout,"
                  + "performance,balanced,power saver,ppd,charge,thermal" },
        { key: "storage", title: qsTr("Storage"),
          blurb: qsTr("Disks, free space, and what is mounted"),
          glyph: "", cat: "system", module: 3, page: "SetPageStorage.qml",
          keywords: "storage,disk space,free up space,storage space,clean up,empty trash,low disk space,how much space,storage,disk,drive,ssd,hdd,space,free space,mount,"
                  + "unmount,eject,usb stick,udisks,filesystem,partition,luks,"
                  + "trash,empty trash,recycle,put back" },
        // to-do S2 — every disk and partition, mount/unmount/eject, and
        // format for REMOVABLE drives only (typed confirmation; the system
        // disk, built-in disks and swap are refused by settings-io.py itself).
        { key: "drives", title: qsTr("Drives"),
          blurb: qsTr("Disks and partitions, mount and eject, format a USB stick"),
          glyph: "\uf0a0", cat: "system", module: 3, page: "SetPageDrives.qml",
          keywords: "drives,drive,disk,disks,partition,partitions,format,erase,wipe,"
                  + "usb stick,thumb drive,sd card,memory card,fat32,exfat,ext4,"
                  + "mount,unmount,eject,safely remove,label,rename drive,lsblk,"
                  + "udisks,external drive,flash drive" },
        { key: "updates", title: qsTr("Updates"),
          blurb: qsTr("Install updates, see history, undo the last update"),
          glyph: "", cat: "updates", module: 6, page: "SetPageUpdates.qml",
          keywords: "updates,check for updates,software update,system update,install updates,upgrade,update history,update,updates,upgrade,pacman,packages,firmware,fwupd,"
                  // TRK-1608: `self check`, `verdict`, `roll back this update`
                  // and `boot critical` are deliberately NOT here. They are
                  // Condition's words now (the owner's split-the-console
                  // ruling), and a search word that lands on a page which
                  // does not contain the thing is the launcher-honesty defect.
                  + "snapshot,snapper,reload,restart shell,version" },
        { key: "health", title: qsTr("Health"),
          blurb: qsTr("System checks, failed services and a report you can share"),
          glyph: "", cat: "system", module: 0, page: "SetPageHealth.qml",
          keywords: "health,doctor,status,diagnose,diagnostics,check,checks,"
                  + "daemon,daemons,service,services,unit,units,timer,watcher,"
                  + "portal,portals,keyring,polkit,cliphist,pipewire,wireplumber,"
                  + "networkmanager,greetd,snapper,ntp,time sync,disk space,"
                  + "report,bug report,log,logs,journal,crash,restart,cpu,memory" },
        { key: "about", title: qsTr("About this system"),
          blurb: qsTr("Edition, device name, kernel and hardware"),
          glyph: "", cat: "about", module: 0, page: "SetPageAbout.qml",
          keywords: "about,about this computer,computer name,device name,system info,specs,os version,version,model,serial number,processor,memory,about,system,version,edition,kernel,cpu,memory,ram,"
                  + "hostname,uptime,hardware,gpu,session,compositor,"
                  + "quickshell,specs,info,device" },
        { key: "compositor", title: qsTr("Multitasking"),
          blurb: qsTr("Window behaviour, gaps, snapping and effects"),
          glyph: "", cat: "system", module: 2, page: "SetPageCompositor.qml",
          // "blur" and "unfocused" earn their place: the owner has asked for
          // this effect by description rather than by name more than once, so
          // the words he used are the ones that have to find the page.
          keywords: "compositor,windowing,multitasking,snap,hyprland,tiling,floating,workspace,window,"
                  + "reload,hyprctl,blur,frost,unfocused,inactive,"
                  + "alt tab,alt+tab,switcher,switch windows,snap layouts,edge,half,quarter,maximise,"
                  + "remember position,window position,reopen,"
                  + "title bar,titlebar,close button,window buttons,minimise button,window decoration,decorations,window menu,"
                  + "background windows,readable,privacy" },
        // Recovery — restore points (restore / create), reset Nyxus settings with an undo, the one-time
        // recovery boot, and the local crash reports. Everything privileged is a pkexec'd shipped helper.
        { key: "recovery", title: qsTr("Recovery"),
          blurb: qsTr("Restore points, reset Nyxus settings, recovery boot and crash reports"),
          glyph: "", cat: "updates", module: 0, page: "SetPageRecovery.qml",
          keywords: "recovery,restore,restore point,restore points,snapshot,snapshots,time machine,go back,undo,roll back,rollback,"
                  + "system restore,previous version,yesterday,safe mode,recovery mode,recovery boot,boot menu,grub,"
                  + "reset nyxus settings,reset settings,crash,crash report,crash reports,crashed,bug report,problem report,"
                  + "reopen windows,restart after problem" },
        // TRK-1261 — resets settings.json only (one page's keys, or all of
        // it after a backup). Not a  not snapper, not packages;
        // the keywords do not say otherwise.
        { key: "reset", title: qsTr("Reset"),
          blurb: qsTr("Shipped defaults — one page's settings, or every setting, after a backup"),
          glyph: "", cat: "updates", module: 0, page: "SetPageReset.qml",
          keywords: "reset,factory reset,reset settings,restore defaults,start over,default settings,reset,defaults,default settings,restore defaults,reset all,"
                  + "start over,settings file,settings.json,schema,schema version,"
                  + "migration,backup,dry run" },

        // TRK-1703 — THE ROOMS. Keys are read from the Hyprland shard and
        // shown, never rebound here (gate 16dup); the keywords say so.
        { key: "station", title: qsTr("Rooms"),
          blurb: qsTr("Workspaces as a grid of rooms, and what each room holds"),
          glyph: "", cat: "system", module: 2, page: "SetPageStation.qml",
          keywords: "rooms,room,workspaces,grid,walk,carry,shelf,shelves,"
                  + "map,wallpaper per room,wrap,arrival,nameplate,"
                  + "ctrl alt arrows,super g,house,home" },
        { key: "sessions", title: qsTr("Session Layouts"),
          blurb: qsTr("Save and restore Work or Gaming window layouts"),
          glyph: "", cat: "system", module: 2, page: "SetPageSessions.qml",
          keywords: "session,sessions,layout,layouts,restore,save,work,gaming,"
                  + "hyprland,windows,workspaces,geometry,station,rooms" },
        { key: "network", title: qsTr("Wi-Fi"),
          blurb: qsTr("Wireless networks — scan, join, forget"),
          glyph: "", cat: "network", module: 3, page: "SetPageNetwork.qml",
          group: "Connect",
          keywords: "wifi password,wi-fi password,network password,forget network,join network,connect to wifi,wireless network,internet,no internet,airplane mode,hotspot,vpn,proxy,dns,wifi,wi-fi,wireless,network,ethernet,wired,connect,"
                  + "forget,known networks,hotspot,tether,proxy,"
                  + "networkmanager,nmcli,airplane mode,dns,ip address,ssid,"
                  + "captive portal,hotel wifi,"
                  + "sign in to this network,airport wifi,hotel sign in,login page,wireguard,openvpn,tailscale,"
                  + "qr code,share wifi,mobile data,flight mode,hotspot band,5ghz,2.4ghz,connected devices" },
        { key: "bluetooth", title: qsTr("Bluetooth"),
          blurb: qsTr("Pair, connect, forget devices and see battery where reported"),
          glyph: "", cat: "devices", module: 3, page: "SetPageBluetooth.qml",
          group: "Connect",
          keywords: "bluetooth headphones,bluetooth headset,wireless headphones,airpods,bluetooth speaker,pair headphones,bluetooth mouse,add bluetooth device,bluetooth on,bluetooth,bt,pair,pairing,connect,headset,earbuds,"
                  + "speaker,mouse,keyboard,bluez,discoverable,trust,"
                  + "" },
        { key: "phone", title: qsTr("Phone"),
          blurb: qsTr("KDE Connect devices, pairing, file send and find-my-phone"),
          glyph: "", cat: "devices", module: 3, page: "SetPagePhone.qml",
          group: "Connect",
          keywords: "phone,kde connect,kdeconnect,android,device,pair,pairing,"
                  + "clipboard,shared clipboard,send file,file transfer,"
                  + "find my phone,ring phone,browse phone,sftp,notifications,"
                  + "remote media,media control" },
        { key: "sharing", title: qsTr("File sharing"),
          blurb: qsTr("Nearby Share to phones and computers, network shares and guarded folder sharing"),
          glyph: "", cat: "network", module: 3, page: "SetPageSharing.qml",
          group: "Connect",
          keywords: "sharing,file sharing,share files,nearby share,localsend,airdrop,quick share,send to phone,send file to iphone,send link,network share,smb,samba,"
                  + "windows share,gvfs,sftp,nfs,nas,server,serve folder,"
                  + "copy files,another computer,msi,open network" },
        { key: "usb", title: qsTr("USB & removable devices"),
          blurb: qsTr("What is plugged in, mount and eject, plug-in notifications"),
          glyph: "", cat: "devices", module: 3, page: "SetPageUsb.qml",
          group: "Plug in",
          keywords: "usb,removable,stick,thumb drive,flash,sd card,mount,"
                  + "unmount,eject,safely remove,udev,udisks,udiskie,"
                  + "notification,toast,autoplay,autorun,external drive" },
        { key: "printers", title: qsTr("Printers & scanners"),
          blurb: qsTr("Discover printers, watch the queue, check ink and paper"),
          glyph: "", cat: "devices", module: 4, page: "SetPagePrinters.qml",
          group: "Plug in",
          keywords: "printer,add printer,scanner,print,print settings,default printer,printer queue,cancel print,printer,printers,print,printing,queue,job,jobs,cups,"
                  + "ipp,driverless,scanner,scan,sane,ink,toner,paper,"
                  + "cancel job,clear queue,default printer,duplex,"
                  + "" },
        { key: "mouse", title: qsTr("Mouse & touchpad"),
          blurb: qsTr("Pointer speed, acceleration profile, scrolling, polling rate"),
          glyph: "", cat: "devices", module: 3, page: "SetPageMouse.qml",
          group: "Input",
          keywords: "mouse speed,pointer speed,scroll direction,reverse scrolling,natural scroll,left handed,primary button,touchpad speed,disable touchpad while typing,mouse,pointer,cursor speed,acceleration,accel,flat,"
                  + "adaptive,sensitivity,dpi,polling rate,touchpad,trackpad,"
                  + "tap to click,natural scrolling,precision,left handed" },
        { key: "keyboard", title: qsTr("Keyboard"),
          blurb: qsTr("Layout, repeat rate and delay, num lock at sign-in"),
          glyph: "", cat: "devices", module: 3, page: "SetPageKeyboard.qml",
          group: "Input",
          keywords: "keyboard,keyboard layout,key repeat,repeat rate,caps lock,num lock,typing speed,input language,keyboard settings,keyboard,layout,repeat,delay,rate,shortcut,keybind,"
                  + "numlock,capslock,compose,polling,xkb,variant" },

        { key: "shortcuts", title: qsTr("Keyboard shortcuts"),
          blurb: qsTr("Every shortcut Hyprland has, and your own to add or change"),
          glyph: "", cat: "devices", module: 3, page: "SetPageShortcuts.qml",
          group: "Input",
          keywords: "shortcut,hotkey,keybind,super,print,lock,start,screenshot,"
                  + "task view,rooms,keyboard shortcuts,what does super do,"
                  + "add shortcut,new shortcut,custom shortcut,edit shortcut,bind,binds,"
                  + "hyprctl,conflict,disable shortcut,run command,launch app" },

        // TRK-3693 — THE HARDWARE PAGE. Owner's question, 2026-09-01:
        // "how would we know what a machine will have to whoever downloads
        // it theres alot of machines out there". The page answers it by
        // reading /sys at runtime rather than by shipping a model table,
        // so the keywords have to cover the words people use for hardware
        // that MIGHT NOT BE THERE — somebody searching "fan control" on a
        // machine with no writable pwm must still land on the page that
        // tells them so. A search word that lands on nothing is the
        // launcher-honesty defect (TRK-1608) in its worst form here,
        // because "no result" reads as "this desktop cannot do it".
        { key: "hardware", title: qsTr("This machine's hardware"),
          blurb: qsTr("Fans, temperatures, performance mode and battery charge limit"),
          glyph: "", cat: "about", module: 3, page: "SetPageHardware.qml",
          group: "This machine",
          keywords: "charge limit,battery charge limit,fan speed,cooling,keyboard backlight,rgb,temperature,hardware,fan,fans,fan control,fan speed,rpm,cooling,"
                  + "temperature,temp,heat,thermal,sensors,hwmon,pwm,"
                  + "rgb,keyboard light,keyboard backlight,led,leds,"
                  + "performance mode,platform profile,epp,governor,cpufreq,"
                  + "energy preference,turbo,battery limit,charge limit,"
                  + "charge threshold,stop charging at 80,battery health,"
                  + "brightness,backlight,vendor keys,hotkeys,msi,dell,asus,"
                  + "thinkpad,hp,lenovo,acer,laptop,capabilities,what can this "
                  + "machine do" },
        // 2026-11-30: the real wallpaper page (replaces the retired Wallpaper Studio app).
        { key: "wallpaper", title: qsTr("Wallpaper"),
          blurb: qsTr("Pick, preview and set the desktop picture; slideshow and per-workspace pictures"),
          glyph: "", cat: "personal", module: 1, page: "SetPageWallpaper.qml",
          keywords: "wallpaper,background,desktop background,change wallpaper,set picture,desktop picture,image,photo,"
                  + "slideshow,rotate,rotation,cycle,live wallpaper,starlight,per workspace,workspace wallpaper,"
                  + "add wallpaper,my own picture,preview,thumbnail,gallery,fit,fill,lock screen wallpaper,"
                  + "screensaver,screen saver,screensaver style" },
        { key: "fonts", title: qsTr("Fonts & text size"),
          blurb: qsTr("System font family, interface text size, weight and rendering"),
          glyph: "", cat: "personal", module: 2, page: "SetPageFonts.qml",
          keywords: "text size,font size,bigger text,larger text,smaller text,change font,system font,font,fonts,typeface,family,text size,font scale,bigger text,"
                  + "smaller,dpi,hinting,antialiasing,subpixel,rgba,"
                  + "inter,jetbrains,monospace,readability" },
        { key: "cursor", title: qsTr("Mouse pointer"),
          blurb: qsTr("Cursor theme, cursor size, and visibility aids"),
          glyph: "", cat: "personal", module: 2, page: "SetPageCursor.qml",
          keywords: "cursor size,pointer size,mouse pointer size,bigger cursor,cursor color,cursor theme,cursor,pointer,mouse pointer,theme,size,big cursor,"
                  + "xcursor,hyprcursor,visibility,arrow,shape" },
        // TRK-3424/3425: blurb and keywords trimmed with the pickers — the
        // sky is picked on Background and the Start style on Taskbar now
        // (this page links to both), and a search word must land on the page
        // that CONTAINS the thing (TRK-1608).
        { key: "appearance", title: qsTr("Appearance"),
          blurb: qsTr("Look, panel corners, living paint, music visualiser and lyrics"),
          glyph: "", cat: "personal", module: 2, page: "SetPageAppearance.qml",
          keywords: "dark mode,light mode,theme,accent color,colour,color scheme,transparency effects,reduce transparency,appearance,theme,look,glass,accent,colour,color,paint,"
                  + "swirl,swirls,animation,motion,transparency,dark,"
                  + "density,shadow,black shadow,"
                  + "swirl mode,media bar,now playing,"
                  + "bar,hover,on hover,lyrics,visualizer,visualiser,"
                  + "music visualizer,music visualiser,bar swirls" },
        { key: "layerlab", title: qsTr("Layer lab"),
          blurb: qsTr("The shades of the living paint on the swirls, a widget and a stone"),
          glyph: "", cat: "developer", module: 2, page: "SetPageLayerLab.qml", dev: true,
          keywords: "layer,layers,lab,preview,palette,ramp,"
                  + "wine,black,dye,swirl preview" },
        { key: "dock", title: qsTr("Taskbar"),
          blurb: qsTr("Start button style and pinned apps"),
          glyph: "", cat: "personal", module: 2, page: "SetPageDock.qml",
          keywords: "taskbar,dock,shelf,bar,pinned,pin,icon size,tray,"
                  // TRK-3424: this page owns `launcher_style` now, so the
                  // Start-menu words land here.
                  + "system tray,clock,autohide,position,line,start,"
                  + "start menu,start button" },
        { key: "widgets", title: qsTr("Desktop widgets"),
          blurb: qsTr("Clock, weather, calendar and other widgets on the desktop"),
          glyph: "", cat: "personal", module: 2, page: "SetPageWidgets.qml",
          keywords: "widget,widgets,desktop,chip,clock widget,vitals,"
                  + "sticky,note,sticky notes,notes on the desktop,desktop note,put back,calendar peek,weather chip,now playing,"
                  + "nowplaying,photos,picture of the day,classic,open,board" },

        { key: "account", title: qsTr("Your account"),
          blurb: qsTr("Who is signed in, your password and picture, and the other people who use this computer."),
          glyph: "", cat: "accounts", module: 6, page: "SetPageAccount.qml",
          keywords: "user password,change password,account password,sign in password,login password,add user,new user,guest account,account picture,profile picture,computer password,password,change password,users,add user,remove user,other users,account picture,avatar,photo,administrator,admin,account,user,profile,name,avatar,picture,password,"
                  + "change password,fingerprint,biometric,face,login" },
        { key: "online", title: qsTr("Online accounts"),
          blurb: qsTr("Sign in to a calendar server so its calendars show up in Calendar"),
          glyph: "", cat: "accounts", module: 6, page: "SetPageOnline.qml",
          keywords: "online accounts,account,accounts,caldav,nextcloud,calendar sync,sync calendar,"
                  + "calendar account,owncloud,radicale,baikal,fastmail,icloud,server,sign in,subscribe,"
                  + "webdav,dav,password" },
        { key: "backup", title: qsTr("Backup & rollback"),
          blurb: qsTr("Snapshots on this disk, and the backup that lives off it"),
          glyph: "", cat: "updates", module: 6, page: "SetPageBackup.qml",
          keywords: "backup,back up,restore,restore point,snapshot,undo changes,system restore,recovery,roll back,backup,snapshot,snapper,btrfs,restore,rollback,"
                  + "recover,timeshift,history,undo update,"
                  // TRK-1601: the off-disk half. These are the words a person
                  // uses for it, and none of them found this page before.
                  + "usb,usb stick,external drive,off disk,destination,"
                  + "target,copy my files,daily backup,schedule,rsync,"
                  + "bring files back,nyxus-backup" },

        { key: "datetime", title: qsTr("Date & time"),
          blurb: qsTr("Time zone, automatic time, and how the clock on the Line writes the time."),
          glyph: "", cat: "time", module: 2, page: "SetPageDatetime.qml",
          keywords: "time zone,timezone,change time,set time,change date,clock format,24 hour clock,12 hour clock,automatic time,date and time,what time is it,date,time,clock,timezone,time zone,24 hour,12 hour,"
                  + "am pm,seconds,ntp,network time,calendar,week start,"
                  + "automatic time zone,location,autotz" },

        { key: "access", title: qsTr("Accessibility"),
          blurb: qsTr("Reduce motion, text size, contrast, screen reader, on-screen keyboard, magnifier"),
          glyph: "", cat: "access", module: 6, page: "SetPageAccess.qml",
          keywords: "sticky keys,slow keys,bounce keys,filter keys,mono audio,mono sound,color filter,colour filter,color blind,colorblind,grayscale,bigger cursor,larger pointer,screen magnifier,narrator,text to speech,easy access,accessibility,ease of access,a11y,reduce motion,reduced motion,"
                  + "animations,still,large text,text size,font scale,bigger text,"
                  + "contrast,screen reader,orca,speech,read aloud,on-screen keyboard,"
                  + "squeekboard,touch keyboard,magnifier,zoom,lens,keyboard only,"
                  + "assistive,feel" },

        { key: "idle", title: qsTr("Keep awake"),
          blurb: qsTr("When the screensaver and the lock take over"),
          glyph: "", cat: "system", module: 6, page: "SetPageIdle.qml",   // an eye: "Keep awake" wore the sleep moon
          keywords: "screen timeout,display timeout,turn off screen,screen off,screen turns off,screen dim,stay awake,idle,away,dim,blank,screen off,inhibit,keep awake,"
                  + "caffeine,presentation mode,timeout,screensaver" },

        { key: "security", title: qsTr("Security"),
          blurb: qsTr("Lock now, sign-in facts, encryption, and what may reach the machine"),
          glyph: "", cat: "privacy", module: 6, page: "SetPageSecurity.qml",
          group: "Sign-in",
          keywords: "security,fingerprint,sign in options,secure,disk encryption,virus,antivirus,scan for viruses,security,hemera,firewall,apparmor,scan,clamav,quarantine,"
                  + "lock,lock now,sudo,polkit,encryption,luks,hardening,virus,"
                  + "fingerprint,face,howdy,sign in,password,tpm,secure boot" },
        { key: "screen_share", title: qsTr("Screen sharing"),
          blurb: qsTr("What happens when an app asks to share your screen"),
          glyph: "", cat: "privacy", module: 4, page: "SetPageScreenshare.qml",
          keywords: "screen share,screenshare,sharing,share,portal,xdg desktop portal,"
                  + "hyprland share picker,screencast,window picker,screen picker" },
        { key: "screenlock", title: qsTr("Lock screen"),
          blurb: qsTr("What shows while locked, and whether media keys work"),
          glyph: "", cat: "personal", module: 2, page: "SetPageScreenlock.qml",
          group: "Sign-in",
          keywords: "lock screen,lock now,lock the computer,lock when away,screen lock,lock screen picture,lock screen notifications,lock,lock screen,hyprlock,screensaver,idle,timeout,"
                  + "blank,lock password,clock on lock,media on lock,earth,moon" },
        { key: "privacy", title: qsTr("Privacy"),
          blurb: qsTr("Clipboard history and what shows while locked"),
          glyph: "", cat: "privacy", module: 6, page: "SetPagePrivacy.qml",
          group: "What leaves",
          keywords: "privacy,camera,microphone access,app permissions,clipboard,clipboard history,recent files,location access,clear history,tracking,privacy,history,recent files,telemetry,tracking,"
                  + "clear,clipboard history,search history,location,cliphist,"
                  + "automatic time zone,weather location,weather finds my place,use my location,geolocation,gps,"
                  + "crash reports,crash report,kde connect,phone link,kdeconnect" },
        { key: "permissions", title: qsTr("App permissions"),
          blurb: qsTr("Which apps may use the microphone, the camera and the screen"),
          glyph: "", cat: "privacy", module: 6, page: "SetPagePermissions.qml",
          group: "What leaves",
          keywords: "app permissions,microphone,mic,camera,webcam,screen recording,screen sharing,deny,allow,block app,"
                  + "privacy,silence,permission,location,files,flatpak,per-app,access" },
        { key: "firewall", title: qsTr("Firewall"),
          blurb: qsTr("Block incoming connections and choose what is allowed in"),
          glyph: "", cat: "privacy", module: 6, page: "SetPageFirewall.qml",
          group: "What reaches",
          keywords: "firewall,block connections,open ports,allow app through firewall,network security,firewall,ufw,iptables,nftables,incoming,outgoing,"
                  + "port,allow,deny,rule,open ports,block,firewalld" },
        { key: "secboot", title: qsTr("Secure Boot"),
          blurb: qsTr("Whether Secure Boot is on, from the firmware"),
          glyph: "", cat: "privacy", module: 6, page: "SetPageSecboot.qml",
          group: "Firmware",
          keywords: "secure boot,secureboot,uefi,firmware,keys,mok,"
                  + "shim,tpm,measured boot,bios,report" },

        // TRK-4300 — "no terminal ever" (owner 2026-11-20): language, formats
        // and keyboard layouts had no page; `localectl` was the only way.
        { key: "language", title: qsTr("Language & region"),
          blurb: qsTr("The language and formats the system uses, and your keyboard layouts."),
          glyph: "\uf1ab", cat: "time", module: 2, page: "SetPageLanguage.qml",
          keywords: "language,region,regional formats,regional settings,date format,number format,currency,measurement units,metric,keyboard language,display language,change language,language,locale,region,formats,date format,number format,currency,units,"
                  + "metric,keyboard layout,layouts,switch layout,input method,fcitx,locale-gen" },

        // TRK-4300 — startup apps had no page; ~/.config/autostart by hand
        // was the only way.
        { key: "startup", title: qsTr("Startup apps"),
          blurb: qsTr("What opens by itself when you sign in."),
          glyph: "\uf135", cat: "apps", module: 6, page: "SetPageStartup.qml",
          keywords: "startup apps,startup programs,run at login,run at startup,apps that start,autostart,login items,start with computer,autostart,login items,startup,start at login,exec-once,sign in,launch at startup" },

        // TRK-4300 — services and logs, so `systemctl` and `journalctl` are
        // never the only way to see why something stopped.
        { key: "services", title: qsTr("Services"),
          blurb: qsTr("Background services — what is running, what failed, and what starts with the computer."),
          glyph: "\uf1e6", cat: "developer", module: 6, page: "SetPageServices.qml",
          keywords: "services,systemd,systemctl,units,daemon,start,stop,restart,enable,disable,failed,startup" },
        { key: "logs", title: qsTr("Logs"),
          blurb: qsTr("What the system has been saying — errors, warnings and messages from every service."),
          glyph: "\uf15c", cat: "developer", module: 6, page: "SetPageLogs.qml",
          keywords: "logs,journal,journalctl,errors,warnings,boot,crash,syslog" },

        // TRK-4300 — the catalogue-gap fallback, given a seat under
        // Developer so it can be inspected instead of only ever appearing by
        // accident. It still is what `Settings.qml` loads for a row whose
        // `page` is empty.
        { key: "pending", title: qsTr("Missing page"),
          blurb: qsTr("What Settings shows for a page that has not been built yet."),
          glyph: "\uf071", cat: "developer", module: 0, page: "SetPagePending.qml", dev: true,
          keywords: "pending,fallback,developer,debug" }
    ]

    function find(key) {
        for (var i = 0; i < catalog.pages.length; ++i)
            if (catalog.pages[i].key === key)
                return catalog.pages[i];
        return null;
    }

    function category(id) {
        for (var i = 0; i < catalog.categories.length; ++i)
            if (catalog.categories[i].id === id)
                return catalog.categories[i];
        // Console categories resolve too -- see consoleCategories. A deep
        // link from Condition sets currentCategory to one of these, and a
        // null here is a breadcrumb dereferencing null on the way in.
        for (var k = 0; k < catalog.consoleCategories.length; ++k)
            if (catalog.consoleCategories[k].id === id)
                return catalog.consoleCategories[k];
        for (var d = 0; d < catalog.developerCategories.length; ++d)
            if (catalog.developerCategories[d].id === id)
                return catalog.developerCategories[d];
        return null;
    }

    // Is this category one of the six the hub draws? Derived from the array,
    // never a list of names -- adding a seventh hub tile must not need an
    // edit here as well.
    function isHubCategory(id) {
        for (var i = 0; i < catalog.categories.length; ++i)
            if (catalog.categories[i].id === id)
                return true;
        return false;
    }

    // TRK-4300: in the category's `sections` order, then any page the
    // sections forgot, in catalogue order. Never drops a row.
    function inCategory(id) {
        var out = [];
        var secs = catalog.sectionsOf(id);
        var seen = {};
        for (var s = 0; s < secs.length; ++s)
            for (var k = 0; k < secs[s].pages.length; ++k) {
                out.push(secs[s].pages[k]);
                seen[secs[s].pages[k].key] = true;
            }
        return out;
    }

    // [{ title, pages: [catalogue rows] }] for a category's landing page.
    // Keys a section names that the catalogue lacks are skipped; pages in the
    // category that no section names land in a trailing "More" section.
    function sectionsOf(id) {
        var c = catalog.category(id);
        var out = [];
        var seen = {};
        var secs = (c && c.sections) ? c.sections : [];
        for (var s = 0; s < secs.length; ++s) {
            var rows = [];
            for (var k = 0; k < secs[s].keys.length; ++k) {
                var p = catalog.find(secs[s].keys[k]);
                if (p && p.cat === id && !seen[p.key] && catalog.shown(p)) {
                    rows.push(p);
                    seen[p.key] = true;
                }
            }
            if (rows.length > 0)
                out.push({ title: secs[s].title, pages: rows });
        }
        var rest = [];
        for (var i = 0; i < catalog.pages.length; ++i)
            if (catalog.pages[i].cat === id && !seen[catalog.pages[i].key] && catalog.shown(catalog.pages[i]))
                rest.push(catalog.pages[i]);
        if (rest.length > 0)
            out.push({ title: out.length > 0 ? qsTr("More") : "", pages: rest });
        return out;
    }

    // Sidebar only. Hub tiles stay a flat page list. A `group` change
    // inserts a non-clickable heading so Privacy is Sign-in / What leaves
    // rather than a filename dump.
    function railInCategory(id) {
        var pages = catalog.inCategory(id);
        var out = [];
        var last = "";
        for (var i = 0; i < pages.length; ++i) {
            var g = pages[i].group || "";
            if (g !== "" && g !== last) {
                out.push({ _sep: true, title: g, key: "", page: "", glyph: "" });
                last = g;
            }
            out.push(pages[i]);
        }
        return out;
    }

    function countIn(id) { return catalog.inCategory(id).length; }

    // TRK-3567 -- the best CONTROL on one page for one term, or null.
    // `SettingsIndex` is generated from the pages themselves
    // (scripts/gen-settings-index.py), so this reaches the real rows and
    // never a hand-typed copy of them.
    //
    // A control's own name outranks its caption by a lot: "MOUSE POINTER"
    // as the name of a stone is the thing you were looking for; the same
    // words buried in a sentence under some other stone are a coincidence.
    // Both stay below a page-title hit (60) and above a page-blurb hit (10),
    // which is the honest ordering -- the page called Sound is still the
    // best answer for "sound", but a page with a row called FOLLOW MUSIC
    // beats a page that merely says "music" in its description.
    function _controlHit(key, term) {
        var controls = SettingsIndex.forKey(key);
        var best = null;
        var bestScore = 0;
        for (var i = 0; i < controls.length; ++i) {
            var c = controls[i];
            if (!catalog.controlOffered(key, c))
                continue;       // F-D3-08: a row this machine does not offer is not an answer
            var label = String(c.label).toLowerCase();
            var sub = String(c.sub || "").toLowerCase();
            var v = 0;
            // TRK-4300: a term must start a WORD to score as a real hit —
            // "lid" is the lid row, not the middle of "slider".
            if (label.indexOf(term) === 0)              v = 55;
            else if (catalog._wordStart(label, term))   v = 45;
            else if (label.indexOf(term) >= 0)          v = 12;
            else if (catalog._wordStart(sub, term))     v = 15;
            else if (sub.indexOf(term) >= 0)            v = 4;
            if (v > bestScore) { bestScore = v; best = c; }
        }
        return bestScore > 0 ? { s: bestScore, c: best } : null;
    }

    // Does `term` begin a word in `text`? (start, or after a non-letter)
    function _wordStart(text, term) {
        var at = text.indexOf(term);
        while (at > 0) {
            if (!/[a-z0-9]/.test(text.charAt(at - 1)))
                return true;
            at = text.indexOf(term, at + 1);
        }
        return at === 0;
    }

    // Returns catalogue rows, each COPIED and carrying an extra `hit`: the
    // control that earned the match, or null when the page metadata alone
    // matched. The copy matters -- `pages` is readonly and shared, and a
    // search must not leave a `hit` stuck on it for the next one.
    function search(q) {
        var terms = String(q).toLowerCase().split(/\s+/).filter(function (t) {
            return t.length > 0;
        });
        if (terms.length === 0)
            return [];

        var scored = [];
        for (var i = 0; i < catalog.pages.length; ++i) {
            var p = catalog.pages[i];
            if (!catalog.shown(p))
                continue;
            var title = p.title.toLowerCase();
            // "wifi" must find "Wi-Fi": compare a hyphen/space-free title too.
            var titleN = title.replace(/[-\s]/g, "");
            var blurb = p.blurb.toLowerCase();
            var words = (catalog.keywordsOf(p) + "," + p.key).toLowerCase();
            var tokens = words.split(",").map(function (w) { return w.trim(); });
            // 2026-11-27: the developer fallback page answers only its own words
            // ("pending", "fallback", "debug"), never an everyday search like "set".
            if (p.key === "pending" && !terms.some(function (t) { return tokens.indexOf(t) >= 0; }))
                continue;
            var score = 0;
            var missed = false;
            var hit = null;
            var hitScore = 0;

            for (var t = 0; t < terms.length; ++t) {
                var term = terms[t];
                if (title.indexOf(term) === 0 || titleN.indexOf(term) === 0) score += 100;
                else if (catalog._wordStart(title, term))  score += 60;
                // TRK-4300: a whole keyword ("volume", "snapshot") is the
                // page's own word for the thing and outranks a control
                // label elsewhere that merely starts the same way.
                else if (tokens.indexOf(term) >= 0)        score += 70;
                else if (catalog._wordStart(words, term))  score += 25;
                else {
                    // The page said nothing. Ask the rows ON the page --
                    // this is the whole of TRK-3567: "music" and "beat"
                    // are not in any keyword string and never will be,
                    // but FOLLOW MUSIC is a stone on Appearance.
                    var ch = catalog._controlHit(p.key, term);
                    if (ch !== null) {
                        score += ch.s;
                        if (ch.s > hitScore) { hitScore = ch.s; hit = ch.c; }
                    }
                    else if (blurb.indexOf(term) >= 0) score += 10;
                    else { missed = true; break; }
                }
            }
            if (missed)
                continue;
            if (p.page !== "")
                score += 5;
            // A multi-word query found WHOLE ("night light", "time zone")
            // beats the same words found apart.
            var phrase = terms.join(" ");
            if (terms.length > 1 && (title.indexOf(phrase) >= 0 || tokens.indexOf(phrase) >= 0))
                score += 120;
            scored.push({ p: p, s: score, hit: hit });
        }

        scored.sort(function (a, b) { return b.s - a.s; });
        var out = [];
        for (var j = 0; j < scored.length; ++j) {
            var row = Object.assign({}, scored[j].p);
            row.hit = scored[j].hit;
            row.score = scored[j].s;
            out.push(row);
        }
        return out;
    }

    readonly property int builtCount: {
        var n = 0;
        for (var i = 0; i < catalog.pages.length; ++i)
            if (catalog.pages[i].page !== "")
                ++n;
        return n;
    }
    readonly property int totalCount: catalog.pages.length

    // TRK-2300 -- what the hub actually holds, as against every page that
    // exists. `totalCount` still counts the console pages because search
    // still reaches them and the "searched N pages" line must not lie.
    readonly property int hubPageCount: {
        var n = 0;
        for (var i = 0; i < catalog.pages.length; ++i)
            if (catalog.isHubCategory(catalog.pages[i].cat))
                ++n;
        return n;
    }
    readonly property int hubCategoryCount: catalog.categories.length
}
