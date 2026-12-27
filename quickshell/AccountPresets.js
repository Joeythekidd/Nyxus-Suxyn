.pragma library
// AccountPresets.js — quick-fill server addresses for the Online accounts page (Q-038 / aud-N1). Pure data.
// Only services that take a plain user name + app password over CalDAV. Google and Microsoft calendars need a
// browser sign-in (OAuth) that Nyxus has no registered app for yet, so they are named, not listed.
function presets() {
    return [
        { id: "icloud",   name: "iCloud",   server: "caldav.icloud.com",   hint: "Use an app-specific password from your Apple ID page, not your Apple ID password." },
        { id: "fastmail", name: "Fastmail", server: "caldav.fastmail.com", hint: "Use an app password made in Fastmail's settings." },
        { id: "yahoo",    name: "Yahoo",    server: "caldav.calendar.yahoo.com", hint: "Use an app password made in Yahoo's account security page." }
    ];
}
function find(id) {
    var p = presets();
    for (var i = 0; i < p.length; i++) if (p[i].id === id) return p[i];
    return null;
}
// Services that cannot be offered, with the plain reason.
function unavailable(server) {
    var s = String(server || "").toLowerCase();
    if (/^\s*http:\/\//.test(s))
        return "Only secure servers can be used (an address that starts with https://), so your password is never sent in the clear.";
    if (/(^|\.|\/\/)(google|googleapis|googleusercontent|gmail)\.com/.test(s))
        return "Google calendars need a Google sign-in, which Nyxus does not have yet. To see your calendar here, copy its “Secret address in iCal format” from Google Calendar's settings and add it in the Calendar app with “Subscribe to a calendar…” (you can read it, not change it). Gmail works in the Mail app with an app password.";
    if (/(^|\.|\/\/)(outlook|office365|live|microsoft|hotmail)\.com/.test(s))
        return "Microsoft calendars need a Microsoft sign-in, which Nyxus does not have yet. To see your calendar here, publish it in Outlook's calendar settings and add its ICS address in the Calendar app with “Subscribe to a calendar…” (you can read it, not change it). Outlook.com mail works in the Mail app, once you have made a free Microsoft app ID for it.";
    return "";
}
