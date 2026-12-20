import { linkArrow } from "../linkArrow.ts";
import {
  blendArtwork,
  resizeOffers,
  switchWindows,
  slideCards,
} from "./motion.ts";
import {
  Session,
  address,
  current,
  domain,
  essays,
  names,
  other,
  site,
  type Device,
  type Entry,
  type Tab,
} from "./session.ts";
import {
  button,
  escape,
  icon,
  mark,
  nav,
  option,
  phoneBar,
  row,
  tabMenu,
  groupMenu,
} from "./ui.ts";
import { collection, deck, start, suggestions, tileCapacity } from "./views.ts";
import { renderSidebar, foldGroups } from "./sidebar.ts";
import {
  columnItems,
  groupLinks,
  allItems,
  createGroup,
  moveItems,
  members,
  separate,
  type Member,
} from "./column.ts";
import { carry, movable } from "./carry.ts";
import { rename, selection } from "./selection.ts";
import { hoverCards } from "./hover.ts";
import { gestures } from "./gestures.ts";
import { runTour } from "./tour.ts";

export function mount(root: HTMLElement) {
  const host = root.closest<HTMLElement>(".showcase,figure")!;
  const mac = root.querySelector<HTMLElement>(".scene")!;
  const phone = root.querySelector<HTMLElement>(".handset")!;
  const devices = { mac, phone };
  const find = (d: Device, sel: string) =>
    devices[d].querySelector<HTMLElement>(sel)!;
  const layer = (d: Device) => find(d, ".layer");
  const paper = (d: Device) => find(d, ".story");
  const split = find("mac", ".splitter");
  const column = find("mac", ".sidebar");
  const group = find("mac", ".column-scroll");
  const helm = find("mac", ".helm");
  const field = find("mac", ".field");
  const bar = find("phone", ".phone-bar");
  find("mac", ".foot").innerHTML = button("library", "Personal", "home");
  split.setAttribute("aria-valuemin", "176");
  split.setAttribute("aria-valuemax", "440");
  const small = matchMedia("(max-width: 820px)");
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  let s = new Session();
  let width = 242;
  let mode: "tabs" | "remote" | "pins" = "tabs";
  const painted = new Map<Device, Entry>();
  // A site rule also applies to articles without a diagram. Count each
  // kind of element separately so a missing figure never hides the text.
  const parts = [
    ".masthead",
    ".illustration",
    ".essay>[role=paragraph]",
    ".essay>h3",
    ".essay>h4",
    ".instrument",
    ".location",
    ".page-turn",
  ];
  type HiddenPart = { selector: string; index: number };
  const hidden = {
    mac: new Map<string, HiddenPart[]>(),
    phone: new Map<string, HiddenPart[]>(),
  };
  const timers = { mac: 0, phone: 0 };
  const focused = (d: Device) => current(s.active(d));
  const compact = () => root.dataset.view !== "both";
  const deviceOf = (node: Element): Device =>
    node.closest(".handset") ? "phone" : "mac";
  const numberOf = (node: Element) =>
    Number(node.closest<HTMLElement>("[data-id]")?.dataset.id);
  const template = (key: string) =>
    essays.includes(key)
      ? root.querySelector<HTMLTemplateElement>(`template[data-story="${key}"]`)
      : null;

  const clearHover = hoverCards(mac, group, template, groupAction);
  const picked = selection(group, () => s, draw);
  const cancelCarry = carry(
    root,
    group,
    phone,
    () => s,
    picked.press,
    () => {
      picked.clear();
      draw();
    },
    (tabs) => {
      picked.clear();
      for (const tab of tabs) transfer("mac", tab.id, false);
    },
    clearHover,
  );
  function save(d: Device) {
    const entry = painted.get(d),
      el = paper(d);
    const room = el.scrollHeight - el.clientHeight;
    if (entry && room > 0)
      entry.scroll = Math.min(1, Math.max(0, el.scrollTop / room));
  }
  function restore(d: Device) {
    const el = paper(d);
    el.scrollTop =
      focused(d).scroll * Math.max(0, el.scrollHeight - el.clientHeight);
  }
  function updateTools() {
    const view = root.dataset.view;
    for (const send of host.querySelectorAll<HTMLButtonElement>(
      "[data-source]",
    )) {
      const d = send.dataset.source as Device;
      send.disabled = view === other(d) || !focused(d).key;
    }
  }
  function show(view: string) {
    if (small.matches && view === "both") view = "mac";
    root.dataset.view = view;
    for (const b of host.querySelectorAll<HTMLButtonElement>(
      "button[data-view]",
    ))
      b.setAttribute("aria-pressed", String(view === b.dataset.view));
    host.dataset.deviceView = view;
    updateTools();
    for (const d of ["mac", "phone"] as const) {
      const device = devices[d];
      for (const motion of device.getAnimations()) motion.cancel();
      device.inert = view === other(d);
      if (device.inert && layer(d).dataset.kind !== "deck") dismiss(d);
      restore(d);
    }
  }
  function switchView(view: string) {
    if (view === root.dataset.view) return;
    if (reduced.matches) {
      show(view);
      return;
    }
    switchWindows([mac, phone], () => show(view));
  }
  function hide(hidden: boolean) {
    mac.classList.toggle("reading", hidden);
    column.inert = hidden;
    restore("mac");
  }
  // Updating one device should not replace focused controls on the other.
  const markup = new WeakMap<HTMLElement, string>();
  function update(el: HTMLElement, html: string) {
    if (markup.get(el) === html) return;
    markup.set(el, html);
    el.innerHTML = html;
  }
  function columnWidth() {
    // The handle changes one box. Inheriting a width variable from the Mac
    // would also restyle the article and every tab on each pointer move.
    column.style.width = `calc(${width} * var(--u))`;
    split.setAttribute("aria-valuenow", String(width));
  }
  function columns() {
    renderSidebar(group, s, width);
  }
  function resize(value: number) {
    const next = Math.min(440, Math.max(176, Math.round(value)));
    if (next === width) return;
    const reflow = tileCapacity(next) !== tileCapacity(width);
    width = next;
    columnWidth();
    if (reflow) columns();
  }
  function paint(d: Device, force = false) {
    const page = focused(d),
      el = paper(d);
    const key = page.key;
    if (!force && painted.get(d) === page && key) return;
    const artwork =
      !force &&
      !reduced.matches &&
      !devices[d].inert &&
      layer(d).hidden &&
      !page.reader &&
      !el.classList.contains("reader") &&
      !el.scrollTop &&
      !page.scroll &&
      painted.get(d)?.key !== key
        ? el.querySelector(".illustration:not([hidden])")
        : null;
    painted.set(d, page);
    el.replaceChildren();
    el.setAttribute("aria-label", site(key).title);
    el.classList.toggle("reader", page.reader);
    devices[d].classList.remove("folded");
    const article = template(key);
    if (article) {
      el.append(article.content.cloneNode(true));
      for (const { selector, index } of hidden[d].get(domain(key)) ?? []) {
        el.querySelectorAll(selector)[index]?.setAttribute("hidden", "");
      }
    } else if (!key) el.innerHTML = start(s, d);
    else if (key.startsWith("https://")) {
      // Keep links outside our origin isolated. The host can forbid embedding.
      const link = document.createElement("a");
      link.textContent = "Open " + domain(key) + " in a new window";
      link.insertAdjacentHTML("beforeend", linkArrow);
      link.href = key;
      link.target = "_blank";
      link.rel = "noopener noreferrer";
      const frame = document.createElement("iframe");
      frame.title = domain(key);
      frame.sandbox.add("allow-scripts");
      frame.referrerPolicy = "no-referrer";
      frame.src = key;
      el.append(link, frame);
    } else el.innerHTML = collection(key);
    if (artwork) blendArtwork(artwork, el);
    restore(d);
  }
  function draw() {
    const t = s.active("mac"),
      key = current(t).key;
    update(helm, nav(t));
    update(
      field,
      `<button data-act="edit" aria-label="Edit address"><span>${escape(domain(key)) || "Enter a web address"}</span></button>
   <div class="field-actions">${key ? button("copy", "Copy Address", "copy") : ""}${button("menu", "Site Controls", "controls")}</div>`,
    );
    columns();
    update(bar, phoneBar(s.active("phone")));
    paint("mac");
    paint("phone");
    updateTools();
    if (layer("phone").dataset.kind === "deck") cards();
  }
  function dismiss(d: Device) {
    clearHover();
    if (layer(d).dataset.kind === "find") clearHighlights(paper(d));
    const l = layer(d);
    l.replaceChildren();
    l.hidden = true;
    delete l.dataset.kind;
    delete l.dataset.id;
    devices[d].classList.remove("modal");
    paper(d).inert = false;
  }
  function panel(d: Device, kind: string, html: string, tab?: Tab) {
    const l = layer(d);
    const entering = l.hidden;
    dismiss(d);
    l.classList.toggle("entering", entering);
    l.hidden = false;
    l.dataset.kind = kind;
    l.dataset.id = String(tab?.id ?? s.active(d).id);
    l.innerHTML = html;
    devices[d].classList.add("modal");
    devices[d].classList.remove("folded");
    paper(d).inert = true;
    find(d, ".receipt").hidden = true;
    return l;
  }
  function receipt(d: Device, text: string, target?: Tab) {
    const note = find(d, ".receipt");
    note.hidden = false;
    note.innerHTML = `<span>${escape(text)}</span>${target ? `<button data-act="select" data-id="${target.id}">Open</button>` : ""}${button("clear", "Dismiss", "close")}`;
    clearTimeout(timers[d]);
    timers[d] = window.setTimeout(() => (note.hidden = true), 5500);
  }
  function editor(d: Device, isNew: boolean, focus = true) {
    const centered = d === "mac" && isNew;
    const l = panel(
      d,
      centered ? "new" : "edit",
      `<form class="editor">
   <div class="search-line">${icon("search")}<input type="text" aria-label="Search or enter address" autocomplete="off" autocorrect="off" autocapitalize="none" spellcheck="false" enterkeyhint="go" placeholder="${centered ? "New tab: enter a web address" : "Search or enter address"}"/>
   <button type="button" data-act="dismiss" aria-label="Cancel">${icon("close")}</button></div>
   <div class="offers"></div></form>`,
    );
    const input = l.querySelector("input")!,
      offers = l.querySelector<HTMLElement>(".offers")!;
    const original = isNew ? "" : site(focused(d).key).url;
    input.value = original;
    let index = -1;
    function update() {
      index = -1;
      const q = input.value.trim();
      const url = address(q);
      if (d === "phone" && !q) {
        offers.innerHTML = start(s, d);
        for (const b of offers.querySelectorAll("button")) b.type = "button";
        offers.scrollTop = 0;
        return;
      }
      offers.innerHTML =
        (url
          ? `<button type="button" class="item" data-act="go" data-key="${escape(url)}">${icon("globe")}<span>Go to ${escape(site(url).url)}</span></button>`
          : "") +
        suggestions(s, d, q === original ? "" : q, isNew) +
        (q && !url
          ? `<a class="item" href="https://www.google.com/search?q=${encodeURIComponent(q)}" target="_blank" rel="noopener noreferrer">${icon("search")}<span>Search the web${linkArrow}</span></a>`
          : "");
      for (const b of offers.querySelectorAll("button")) b.type = "button";
      offers.scrollTop = 0;
    }
    update();
    if (focus) {
      input.focus({ preventScroll: true });
      input.select();
    }
    input.oninput = () => {
      if (reduced.matches) update();
      else resizeOffers(offers, update);
    };
    input.onkeydown = (e) => {
      if (!["ArrowUp", "ArrowDown"].includes(e.key)) return;
      e.preventDefault();
      const items = offers.querySelectorAll<HTMLElement>(".item");
      if (!items.length) return;
      index =
        (index + (e.key === "ArrowUp" ? -1 : 1) + items.length) % items.length;
      items.forEach((item, i) => item.classList.toggle("picked", i === index));
      // Arrow keys should only move the list, never the enclosing page.
      const item = items[index].getBoundingClientRect();
      const box = offers.getBoundingClientRect();
      offers.scrollTop +=
        Math.min(0, item.top - box.top) + Math.max(0, item.bottom - box.bottom);
    };
    l.querySelector("form")!.onsubmit = (e) => {
      e.preventDefault();
      if (!input.value.trim() && index < 0) {
        if (!focused(d).key) dismiss(d);
        return;
      }
      if (index < 0 && input.value === original) {
        dismiss(d);
        return;
      }
      offers
        .querySelectorAll<HTMLElement>(".item")
        [Math.max(0, index)]?.click();
    };
  }
  function menu(d: Device, t: Tab, anchor?: HTMLElement) {
    const l = panel(
      d,
      "menu",
      `<div class="popup">${tabMenu(d, t, s, hidden[d].has(domain(current(t).key)))}</div>`,
      t,
    );
    if (d === "mac" && anchor) positionMenu(l, anchor);
  }
  function positionMenu(l: HTMLElement, anchor: HTMLElement) {
    const pop = l.firstElementChild as HTMLElement;
    const r = anchor.getBoundingClientRect(),
      bounds = mac.getBoundingClientRect();
    pop.style.top =
      Math.max(
        4,
        Math.min(
          r.bottom - bounds.top,
          mac.clientHeight - pop.offsetHeight - 6,
        ),
      ) + "px";
  }
  function chooseElement(d: Device) {
    panel(
      d,
      "hiding",
      `<div class="action-line">Choose an element to hide ${button("dismiss", "Cancel", "close")}</div>`,
    );
    paper(d).inert = false;
  }
  function clearHighlights(el: HTMLElement) {
    for (const m of el.querySelectorAll("mark")) {
      const parent = m.parentElement!;
      m.replaceWith(m.textContent ?? "");
      parent.normalize();
    }
  }
  function findText(d: Device) {
    if (!template(focused(d).key)) return;
    const l = panel(
      d,
      "find",
      `<form class="action-line"><input aria-label="Find on Page" placeholder="Find on Page"/><output></output><button type="button" aria-label="Previous match">${icon("back")}</button><button aria-label="Next match">${icon("forward")}</button>${button("dismiss", "Done", "close")}</form>`,
    );
    const input = l.querySelector("input")!,
      el = paper(d);
    let index = -1;
    function step(delta: number) {
      const found = el.querySelectorAll("mark");
      if (found.length) {
        found[index]?.classList.remove("hit");
        index = (index + delta + found.length) % found.length;
        const hit = found[index];
        hit.classList.add("hit");
        el.scrollTop =
          hit.getBoundingClientRect().top -
          el.getBoundingClientRect().top +
          el.scrollTop -
          el.clientHeight / 2;
      }
      l.querySelector("output")!.textContent = found.length
        ? index + 1 + " / " + found.length
        : "0";
    }
    input.oninput = () => {
      clearHighlights(el);
      index = -1;
      const q = input.value.toLowerCase();
      if (q)
        for (const line of el.querySelectorAll<HTMLElement>(
          ".essay [role=paragraph],h3,.essay h4,.location,.instrument figcaption",
        )) {
          if (!line.getClientRects().length) continue;
          const text = line.textContent ?? "";
          let i = 0,
            pos = 0;
          line.replaceChildren();
          while ((i = text.toLowerCase().indexOf(q, pos)) !== -1) {
            const match = document.createElement("mark");
            match.textContent = text.slice(i, i + q.length);
            line.append(text.slice(pos, i), match);
            pos = i + q.length;
          }
          line.append(text.slice(pos));
        }
      step(1);
    };
    l.querySelector("form")!.onsubmit = (e) => {
      e.preventDefault();
      step(1);
    };
    l.querySelector("button")!.onclick = () => step(-1);
    input.focus({ preventScroll: true });
  }
  function history(d: Device) {
    panel(
      d,
      "history",
      `<div class="popup"><div class="menu-head">History${button("dismiss", "Dismiss", "close")}</div>
    ${s.windows[d].closed.length ? option("undo", "Reopen Closed Tab", "history") : ""}
    ${s.history.map((k) => row(k, "visit", "", domain(k))).join("")}</div>`,
    );
  }
  function cards(center = false) {
    const l = layer("phone"),
      rail = l.querySelector<HTMLElement>(".rail")!;
    // The overview can outlive the tab it was opened from.
    l.dataset.id = String(s.active("phone").id);
    const q = l.querySelector("input")!.value;
    const content = deck(s, mode, q);
    if (markup.get(rail) === content && !center) return;
    const left = rail.scrollLeft;
    const oldCards = new Map<number, number>();
    if (!center && !reduced.matches)
      for (const card of rail.querySelectorAll<HTMLElement>(".deck-card"))
        oldCards.set(numberOf(card), card.getBoundingClientRect().left);
    rail.classList.toggle("show-pins", mode === "pins");
    update(rail, content);
    for (const thumb of rail.querySelectorAll<HTMLElement>(
      "[data-thumb]:empty",
    )) {
      const key = thumb.dataset.thumb!,
        article = template(key);
      if (article) thumb.append(article.content.cloneNode(true));
      else
        thumb.innerHTML = `<span class="card-logo">${mark(key)}${escape(site(key).title)}</span>`;
      thumb.inert = true;
    }
    // Only opening the deck follows selection. Syncing from the Mac must
    // leave a scrolled or filtered deck at the card the user is reading.
    if (!center) {
      rail.scrollLeft = left;
      if (oldCards.size) slideCards(rail, oldCards);
      return;
    }
    const selected =
      mode === "tabs" &&
      rail.querySelector<HTMLElement>(`[data-id="${s.active("phone").id}"]`);
    rail.scrollLeft = selected
      ? selected.offsetLeft - (rail.clientWidth - selected.clientWidth) / 2
      : 0;
  }
  function overview(next: typeof mode = "tabs") {
    mode = next;
    const l =
      layer("phone").dataset.kind === "deck"
        ? layer("phone")
        : panel(
            "phone",
            "deck",
            `<div class="deck-top">${option("deck", "Personal", "home")}${button("pins", "Pins", "grid")}${button("mac-tabs", "Mac tabs", "mac")}${button("library", "More", "more")}</div>
    <div class="rail"></div>
    <div class="deck-bottom">${button("new", "New tab", "plus")}<label>${icon("search")}<input placeholder="Search tabs" aria-label="Search tabs"/></label><button data-act="dismiss">Done</button></div>`,
          );
    const input = l.querySelector("input")!;
    input.value = "";
    input.oninput = () => cards(true);
    l.querySelector(".deck-top [aria-pressed]")?.removeAttribute(
      "aria-pressed",
    );
    l.querySelector(
      `[data-act="${mode === "remote" ? "mac-tabs" : mode === "pins" ? "pins" : "deck"}"]`,
    )?.setAttribute("aria-pressed", "true");
    cards(true);
  }
  function library(d: Device) {
    panel(
      d,
      "library",
      `<div class="popup">
   <div class="menu-head">${icon("home")}Personal${button("dismiss", "Dismiss", "close")}</div>
   ${option("new", "New tab", "plus")}${option("history", "History", "history")}
   ${option("send", "Send to " + names[other(d)], other(d), focused(d).key ? "" : "disabled")}
   ${d === "mac" ? option("empty-group", "New Group", "folder") + option("new-folder", "New Folder", "folder") + option("fold-all", "Fold All Groups", "forward") + option("unfold-all", "Unfold All Groups", "down") : ""}
   ${d === "mac" ? option("hide", "Hide sidebar", "sidebar") : option("pins", "Pins", "grid")}
   ${s.windows[d].closed.length ? option("undo", "Reopen Closed Tab", "history") : ""}
   </div>`,
    );
  }
  function transfer(from: Device, id: number, foreground: boolean) {
    const dest = other(from);
    save(from);
    const t = s.transfer(from, id, foreground);
    if (!t) return;
    dismiss(foreground ? dest : from);
    if (foreground) find(dest, ".receipt").hidden = true;
    else {
      if (document.fullscreenElement === mac) {
        void document.exitFullscreen();
      }
      if (compact()) switchView(dest);
      receipt(
        dest,
        "From " + names[from] + " · " + site(current(t).key).title,
        t,
      );
    }
    draw();
  }
  function close(d: Device, id: number) {
    const wasDeck = layer(d).dataset.kind === "deck";
    if (!wasDeck) dismiss(d);
    find(d, ".receipt").hidden = true;
    s.close(d, id);
    draw();
  }
  function openNew(d: Device) {
    if (d === "phone") {
      if (focused(d).key) s.create(d);
      draw();
    }
    editor(d, true);
  }
  function handle(d: Device, act: string, target?: HTMLElement) {
    const l = layer(d);
    const t = s.tab(
      d,
      target ? numberOf(target) || s.active(d).id : s.active(d).id,
    );
    const key = target?.dataset.key ?? "";
    const id = target ? numberOf(target) : 0;
    if (act === "pickup") {
      transfer(other(d), id, true);
      return;
    }
    if (act === "remote-close") {
      const source = s.tab(other(d), id);
      if (!source) return;
      panel(
        d,
        "confirm",
        `<div class="popup">${escape(site(current(source).key).title)}${option("confirm-close", "Close Tab on " + names[other(d)], "close", `data-remote="${id}"`)}${option("dismiss", "Cancel", "back")}</div>`,
      );
      return;
    }
    if (act === "confirm-close") {
      close(other(d), Number(target?.dataset.remote));
      dismiss(d);
      return;
    }
    if (!t) {
      dismiss(d);
      find(d, ".receipt").hidden = true;
      return;
    }
    const page = current(t);
    const pin = t.pin ?? page.key;
    const wasNew = l.dataset.kind === "new";
    switch (act) {
      case "dismiss":
        dismiss(d);
        return;
      case "find":
        findText(d);
        return;
      case "hide-page":
        chooseElement(d);
        return;
      case "restore-page":
        hidden[d].delete(domain(page.key));
        paint(d, true);
        break;
      case "clear-tabs":
        picked.clear();
        s.clearTabs();
        break;
      case "clear":
        find(d, ".receipt").hidden = true;
        return;
      case "new":
        openNew(d);
        return;
      case "edit":
        editor(d, false);
        return;
      case "deck":
        overview();
        return;
      case "mac-tabs":
        overview("remote");
        return;
      case "pins":
        overview("pins");
        return;
      case "library":
        library(d);
        return;
      case "read":
        s.read(d, key);
        dismiss(d);
        draw();
        paper(d).focus({ preventScroll: true });
        return;
      case "history":
        history(d);
        return;
      case "menu":
        menu(d, t, target);
        return;
      case "remote":
        s.remoteOpen = !s.remoteOpen;
        foldGroups(group, s);
        return;
      case "folder": {
        const section = s.groups.find(
          (g) =>
            g.id ===
            Number(target?.closest<HTMLElement>("[data-group]")?.dataset.group),
        );
        if (section) section.open = !section.open;
        foldGroups(group, s);
        return;
      }
      case "send":
        transfer(d, t.id, false);
        return;
      case "close":
        close(d, t.id);
        return;
      case "hide":
        hide(!mac.classList.contains("reading"));
        break;
      case "maximize":
        if (document.fullscreenElement === mac) void document.exitFullscreen();
        else if (document.fullscreenEnabled)
          void mac.requestFullscreen().catch(() => show("mac"));
        else show(compact() ? "both" : "mac");
        break;
      case "pin-open":
        s.openPin(d, key);
        break;
      case "pin":
      case "row-pin": {
        const item = s.pins.find((p) => p.key === t.pin) ?? t;
        if (d === "mac") {
          const area = act === "pin" ? "tiles" : "kept";
          moveItems(s, picked.block(item), { area });
          picked.clear();
        } else s.pin(d, t.id, act === "pin" ? "tile" : "row");
        break;
      }
      case "as-square":
      case "as-row":
      case "move-pin":
      case "folder-from-pin":
      case "rename-pin": {
        const p = s.pins.find((p) => p.key === key);
        if (!p) return;
        dismiss("mac");
        if (act === "rename-pin") {
          rename(group, p, draw);
          return;
        }
        const rows = picked.block(p);
        picked.clear();
        if (act === "folder-from-pin") {
          const g = createGroup(s, true, rows);
          draw();
          rename(group, g, draw);
          return;
        }
        const folder = s.groups.find(
          (g) => g.id === Number(target?.dataset.folder),
        );
        if (
          moveItems(s, rows, {
            area: act === "as-square" ? "tiles" : "kept",
            group: folder,
          }) &&
          folder
        )
          folder.open = true;
        draw();
        return;
      }
      case "show":
        hide(false);
        break;
      case "make-group":
      case "empty-group":
      case "new-folder": {
        const rows =
          act === "make-group"
            ? picked.block(t)
            : act === "empty-group"
              ? [s.create("mac")]
              : [];
        const g = createGroup(s, act === "new-folder", rows);
        picked.clear();
        dismiss(d);
        draw();
        rename(group, g, draw);
        return;
      }
      case "rename-tab":
        dismiss(d);
        rename(group, t, draw);
        return;
      case "loose":
        moveItems(s, picked.block(t), { area: "tabs" });
        picked.clear();
        break;
      case "fold-all":
      case "unfold-all":
        for (const g of s.groups) g.open = act === "unfold-all";
        break;
      case "file": {
        const folder = s.groups.find(
          (g) => g.id === Number(target?.dataset.folder),
        );
        const item = t.pin ? (s.pins.find((p) => p.key === pin) ?? t) : t;
        if (
          folder &&
          moveItems(s, picked.block(item), {
            area: folder.kept ? "kept" : "tabs",
            group: folder,
          })
        )
          folder.open = true;
        picked.clear();
        break;
      }
      case "unpin":
        s.unpin(pin);
        break;
      case "unpin-key":
        s.unpin(key);
        break;
      case "copy": {
        const url = site(page.key).url;
        if (!navigator.clipboard) {
          editor(d, false);
          return;
        }
        navigator.clipboard.writeText(url).then(
          () => receipt(d, "Address copied"),
          () => editor(d, false),
        );
        break;
      }
      case "undo":
        s.reopen(d);
        break;
      case "select":
        s.select(d, t.id);
        break;
      case "duplicate":
        s.create(d, page.key);
        break;
      case "back":
        s.move(d, -1);
        break;
      case "forward":
        s.move(d, 1);
        break;
      case "reload":
        paint(d, true);
        break;
      case "reader":
        page.reader = !page.reader;
        s.select(d, t.id);
        paint(d, true);
        break;
      case "go":
      case "visit":
        if (wasNew && focused(d).key) s.create(d, key);
        else s.visit(d, key);
        break;
      default:
        return;
    }
    find(d, ".receipt").hidden = true;
    dismiss(d);
    draw();
  }

  function reset() {
    cancelCarry();
    picked.clear();
    s = new Session();
    painted.clear();
    hidden.mac.clear();
    hidden.phone.clear();
    width = 242;
    columnWidth();
    for (const d of ["mac", "phone"] as const) {
      dismiss(d);
      find(d, ".receipt").hidden = true;
    }
    group.scrollTop = 0;
    hide(false);
    draw();
    show(small.matches ? "phone" : "both");
  }
  function focusTab(d: Device, offset: number) {
    const w = s.windows[d],
      i = w.tabs.indexOf(s.active(d));
    const target = w.tabs[i + offset];
    if (target) {
      s.select(d, target.id);
      dismiss(d);
      draw();
    } else if (offset > 0) openNew(d);
  }
  root.addEventListener("click", (event) => {
    const el = event.target as HTMLElement;
    const d = deviceOf(el);
    if (el === layer(d)) {
      dismiss(d);
      return;
    }
    if (el.closest(".folded .phone-bar")) {
      phone.classList.remove("folded");
      return;
    }
    if (layer(d).dataset.kind === "hiding" && el.closest(".story")) {
      for (const selector of parts) {
        const item = el.closest(selector);
        if (!item) continue;
        const host = domain(focused(d).key);
        const list = hidden[d].get(host) ?? [];
        const index = [...paper(d).querySelectorAll(selector)].indexOf(item);
        list.push({ selector, index });
        hidden[d].set(host, list);
        item.setAttribute("hidden", "");
        dismiss(d);
        break;
      }
      return;
    }
    const b = el.closest<HTMLElement>("[data-act]");
    if (b) handle(d, b.dataset.act!, b);
  });
  group.addEventListener("dblclick", (event) => {
    const el = (event.target as HTMLElement).closest<HTMLElement>(
      ".item, [data-act=pin-open]",
    );
    if (!el) return;
    const key = el.closest<HTMLElement>(movable)?.dataset.part;
    const item = key && allItems(s).get(key);
    if (item) rename(group, item, draw);
  });
  group.addEventListener("auxclick", (event) => {
    if (event.button !== 1) return;
    const el = (event.target as HTMLElement).closest<HTMLElement>(
      ".tab-row, [data-act=pin-open]",
    );
    if (!el) return;
    event.preventDefault();
    const tab = el.dataset.key
      ? s.windows.mac.tabs.find((t) => t.pin === el.dataset.key)
      : s.tab("mac", numberOf(el));
    if (tab) close("mac", tab.id);
  });
  function showGroupMenu(label: HTMLElement) {
    const g = s.groups.find(
      (g) =>
        g.id ===
        Number(label.closest<HTMLElement>("[data-group]")?.dataset.group),
    );
    if (!g) return;
    const l = panel("mac", "group", groupMenu(g));
    positionMenu(l, label);
    const popup = l.firstElementChild as HTMLElement;
    popup.onclick = (event) => {
      const btn = (event.target as Element).closest("button");
      if (!btn) return;
      event.stopPropagation();
      const act = btn.dataset.act;
      if (act === "colour") {
        g.colour = btn.dataset.colour!;
        for (const swatch of popup.querySelectorAll<HTMLButtonElement>(
          ".swatches button",
        ))
          swatch.ariaPressed = String(swatch === btn);
        foldGroups(group, s);
        return;
      }
      dismiss("mac");
      if (act) groupAction(g.id, act);
    };
  }
  function groupAction(id: number, act: string) {
    const g = s.groups.find((g) => g.id === id);
    if (!g) return;
    const rows = members(s, g);
    const url = (item: Member) =>
      "key" in item ? item.key : current(item).key;
    switch (act) {
      case "rename-group":
        rename(group, g, draw);
        return;
      case "toggle-group":
        g.open = !g.open;
        foldGroups(group, s);
        return;
      case "separate":
        separate(s, g);
        break;
      case "close-group":
        separate(s, g);
        for (const row of rows) if ("stack" in row) s.close("mac", row.id);
        break;
      case "group-tab": {
        g.open = true;
        const tab = s.create("mac");
        moveItems(s, [tab], { area: "tabs", group: g });
        draw();
        editor("mac", true);
        return;
      }
      case "duplicate-group": {
        const lane = columnItems(s).tabs;
        const before = lane[lane.indexOf(g) + 1];
        const copies = rows
          .filter((row) => url(row))
          .map((row) => {
            const t = s.create("mac", url(row), false);
            t.name = row.name;
            return t;
          });
        if (!copies.length) return;
        const copy = createGroup(s, false, copies);
        copy.name = g.name;
        copy.colour = g.colour;
        copy.open = g.open;
        if (before) moveItems(s, [copy], { area: "tabs", before });
        break;
      }
      case "copy-group": {
        const links = groupLinks(rows);
        if (links && navigator.clipboard)
          navigator.clipboard
            .writeText(links)
            .catch(() => receipt("mac", "Could not copy links"));
        else if (links) receipt("mac", "Clipboard unavailable");
        return;
      }
      case "new-folder":
      case "empty-group":
        handle("mac", act);
        return;
      default:
        return;
    }
    picked.clear();
    draw();
  }
  root.addEventListener("contextmenu", (event) => {
    const el = event.target as HTMLElement,
      d = deviceOf(el);
    const label = el.closest<HTMLElement>('[data-act="folder"]');
    if (label) {
      event.preventDefault();
      showGroupMenu(label);
      return;
    }
    const anchor = el.closest<HTMLElement>(
      ".tab-row,.field,.phone-bar,.deck-card,[data-act='pin-open']",
    );
    if (
      !anchor ||
      anchor.closest('[data-drop="phone"]') ||
      (anchor.closest(".deck-card") && mode === "remote")
    )
      return;
    event.preventDefault();
    if (anchor.dataset.act === "pin-open") {
      const pin = s.pins.find((p) => p.key === anchor.dataset.key);
      if (!pin) return;
      const attr = `data-key="${escape(pin.key)}"`;
      const square = pin.kind === "tile";
      const actions =
        d === "mac" && group.contains(anchor)
          ? option("rename-pin", "Rename Pin", "editName", attr) +
            (square
              ? option("as-row", "Show as Row", "sidebar", attr)
              : option("as-square", "Show as Square", "grid", attr)) +
            option("folder-from-pin", "New Folder", "folder", attr) +
            s.groups
              .filter((g) => g.kept && g.id !== pin.group)
              .map((g) =>
                option(
                  "move-pin",
                  "Move to " + g.name,
                  "folder",
                  attr + ` data-folder="${g.id}"`,
                ),
              )
              .join("") +
            (pin.group
              ? option("as-row", "Remove from Folder", "tabs", attr)
              : "")
          : "";
      const l = panel(
        d,
        "pin",
        `<div class="popup">${row(pin.key, "pin-open", "", "", pin.name)}${actions}${option("unpin-key", "Unpin", "pin", attr)}</div>`,
      );
      if (d === "mac") positionMenu(l, anchor);
      return;
    }
    const tab = s.tab(d, numberOf(anchor)) ?? s.active(d);
    menu(d, tab, anchor);
  });
  root.addEventListener("keydown", (event) => {
    const el = event.target as HTMLElement,
      d = deviceOf(el);
    if (event.key === "Escape") {
      dismiss(d);
      return;
    }
    if (!event.metaKey && !event.ctrlKey) return;
    if (el.matches("input")) return;
    if (
      d === "mac" &&
      event.altKey &&
      (event.code === "BracketLeft" || event.code === "BracketRight")
    ) {
      event.preventDefault();
      handle("mac", event.code === "BracketLeft" ? "fold-all" : "unfold-all");
      return;
    }
    if (d === "mac" && event.altKey && event.code === "KeyT") {
      event.preventDefault();
      const id = s.active("mac").group;
      if (id) groupAction(id, "group-tab");
      else openNew("mac");
      return;
    }
    if (
      d === "mac" &&
      event.ctrlKey &&
      event.metaKey &&
      event.code === "KeyN"
    ) {
      event.preventDefault();
      handle("mac", "empty-group");
      return;
    }
    const shortcut = (
      {
        s: "hide",
        d: "row-pin",
        l: "edit",
        t: event.shiftKey ? "undo" : "new",
        w: "close",
        r: "reload",
        f: "find",
      } as Record<string, string>
    )[event.key.toLowerCase()];
    if (shortcut) {
      event.preventDefault();
      handle(d, shortcut);
    }
  });
  document.addEventListener("pointerdown", (event) => {
    for (const d of ["mac", "phone"] as const) {
      if (
        !layer(d).hidden &&
        layer(d).dataset.kind !== "deck" &&
        !devices[d].contains(event.target as Node)
      )
        dismiss(d);
    }
  });
  gestures(
    split,
    phone,
    () => width,
    resize,
    () => focusTab("phone", 1),
    () => focusTab("phone", -1),
    handle,
    () => mode,
  );
  for (const d of ["mac", "phone"] as const) {
    const el = paper(d);
    let last = 0;
    el.onscroll = () => {
      save(d);
      if (d === "phone") {
        // Ignore tiny reversals from trackpad momentum and rubber-banding.
        const top = Math.max(
          0,
          Math.min(el.scrollTop, el.scrollHeight - el.clientHeight),
        );
        if (top >= 12 && Math.abs(top - last) < 8) return;
        if (top < 12 || top < last) phone.classList.remove("folded");
        else if (top > 45 && layer(d).hidden && focused(d).key)
          phone.classList.add("folded");
        last = top;
      }
    };
    // Restore only after layout, including while dragging the divider.
    new ResizeObserver(() => restore(d)).observe(el);
  }
  host.querySelector(".preview-tools")?.addEventListener("click", (e) => {
    const b = (e.target as Element).closest("button");
    if (!b) return;
    if (b.dataset.view) switchView(b.dataset.view);
    if (b.dataset.command === "reset") reset();
    if (b.dataset.command === "send") {
      const d = b.dataset.source as Device;
      transfer(d, s.active(d).id, false);
    }
  });
  document.addEventListener("fullscreenchange", () => {
    const expanded = document.fullscreenElement === mac;
    find("mac", '[data-act="maximize"]').setAttribute(
      "aria-label",
      expanded ? "Exit full screen" : "Expand Mac",
    );
  });
  small.addEventListener("change", () =>
    show(small.matches ? "phone" : "both"),
  );
  const pointer = host.querySelector<SVGSVGElement>(".tour-pointer");
  host.addEventListener("preview-reset", () => {
    pointer?.style.removeProperty("left");
    pointer?.style.removeProperty("top");
    reset();
  });
  host.addEventListener("preview-tour", async (event) => {
    if (!pointer) return;
    const signal = (event as CustomEvent<AbortSignal>).detail;
    try {
      await runTour(root, pointer, signal, {
        search: () => editor("mac", true, false),
        activate: (button) => handle(deviceOf(button), button.dataset.act!, button),
        send: () => transfer("mac", s.active("mac").id, false),
        phoneMenu: () => menu("phone", s.active("phone")),
      });
    } catch (error) {
      if (!signal.aborted) throw error;
    } finally {
      if (!signal.aborted) host.dispatchEvent(new Event("preview-finished"));
    }
  });
  reset();
}
