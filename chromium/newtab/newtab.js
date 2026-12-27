"use strict";
const $ = (id) => document.getElementById(id);
function tick() {
  const n = new Date();
  $("time").textContent = n.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
  $("date").textContent = n.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long" });
}
tick(); setInterval(tick, 10000);

$("search").addEventListener("submit", (e) => {
  e.preventDefault();
  const t = $("q").value.trim();
  if (!t) return;
  if (/^[a-z][a-z0-9+.-]*:\/\//i.test(t) || /^[^\s]+\.[a-z]{2,}(\/\S*)?$/i.test(t)) {
    location.href = /^[a-z][a-z0-9+.-]*:\/\//i.test(t) ? t : "https://" + t;
  } else {
    chrome.search.query({ text: t, disposition: "CURRENT_TAB" });
  }
});

const MAX = 12;
function host(u) { try { return new URL(u).hostname.replace(/^www\./, ""); } catch (e) { return u; } }
function tile(site, pinned, onPin) {
  const a = document.createElement("a");
  a.className = "tile"; a.href = site.url; a.title = site.url;
  const img = document.createElement("img");
  img.alt = ""; img.src = "/_favicon/?pageUrl=" + encodeURIComponent(site.url) + "&size=32";
  const s = document.createElement("span");
  s.textContent = site.title && site.title.length < 40 ? site.title : host(site.url);
  const b = document.createElement("button");
  b.className = "pin" + (pinned ? " on" : ""); b.type = "button";
  b.textContent = pinned ? "★" : "☆";
  b.title = pinned ? "Unpin" : "Pin"; b.setAttribute("aria-label", b.title);
  b.addEventListener("click", (e) => { e.preventDefault(); e.stopPropagation(); onPin(); });
  a.append(img, s, b);
  return a;
}
async function render() {
  const store = await chrome.storage.local.get({ pinned: [] });
  const pinned = store.pinned;
  let top = [];
  try { top = await chrome.topSites.get(); } catch (e) { top = []; }
  const seen = new Set(pinned.map((p) => p.url));
  const rest = top.filter((t) => !seen.has(t.url));
  const box = $("tiles"); box.replaceChildren();
  const save = async (list) => { await chrome.storage.local.set({ pinned: list }); render(); };
  pinned.forEach((p) => box.append(tile(p, true, () => save(pinned.filter((x) => x.url !== p.url)))));
  rest.slice(0, Math.max(0, MAX - pinned.length)).forEach((t) =>
    box.append(tile(t, false, () => save(pinned.concat([{ url: t.url, title: t.title }])))));
  $("empty").hidden = box.children.length > 0;
  $("sitesTitle").textContent = pinned.length ? "Pinned and most visited" : "Most visited";
}
render();
