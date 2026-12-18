import { domain, site } from "./session.ts";
import { button, escape, mark } from "./ui.ts";

// Keep the card open while crossing the small gap from a row to its actions.
export function hoverCards(
  mac: HTMLElement,
  group: HTMLElement,
  template: (key: string) => HTMLTemplateElement | null,
  groupAction: (id: number, act: string) => void,
) {
  const card = document.createElement("div");
  card.className = "hover-card";
  card.hidden = true;
  mac.append(card);
  let timer = 0;
  let current: HTMLElement | undefined;
  function hide() {
    clearTimeout(timer);
    current = undefined;
    card.hidden = true;
    card.onclick = null;
    card.replaceChildren();
  }
  function leave() {
    clearTimeout(timer);
    timer = window.setTimeout(hide, 190);
  }
  function tabAt(node: EventTarget | null) {
    if (!(node instanceof Element)) return;
    const row = node.closest(".tab-row");
    return row
      ? row.querySelector<HTMLElement>('[data-act="select"]')
      : node.closest<HTMLElement>('[data-act="pin-open"],[data-act="folder"]');
  }
  function thumbnail(thumb: Element, key: string) {
    const story = template(key);
    if (story) thumb.append(story.content.cloneNode(true));
    else thumb.innerHTML = mark(key);
  }
  function showGroup(anchor: HTMLElement) {
    const section = anchor.parentElement!;
    const id = Number(section.dataset.group);
    const rows = [...section.querySelectorAll<HTMLElement>(".item")];
    const kept = !!section.closest(".kept");
    const kind = kept ? "pin" : "tab";
    const open = anchor.ariaExpanded === "true";
    const shots = rows
      .slice(0, 4)
      .map(
        (row, i) =>
          `<button data-shot="${i}" aria-label="${escape(row.textContent ?? "")}"><div class="thumb" inert></div></button>`,
      )
      .join("");
    card.innerHTML = `<div class="collage">${shots}</div>
      <div class="details"><span>${escape(anchor.textContent ?? "")}<small>${rows.length} ${kind}${rows.length === 1 ? "" : "s"}</small></span>
      ${button("copy-group", "Copy All Links", "copy", !rows.length)}
      ${kept ? "" : button("duplicate-group", "Duplicate Group", "duplicate", !rows.length)}
      ${button("toggle-group", open ? "Collapse" : "Expand", open ? "down" : "forward")}</div>`;
    card
      .querySelectorAll(".thumb")
      .forEach((thumb, i) => thumbnail(thumb, rows[i].dataset.key!));
    card.onclick = (e) => {
      e.stopPropagation();
      const hit = (e.target as Element).closest("button");
      const action = hit?.dataset.act;
      hide();
      if (action) groupAction(id, action);
      else {
        if (!open) groupAction(id, "toggle-group");
        rows[Number(hit?.dataset.shot ?? 0)]?.click();
      }
    };
  }
  function show(anchor: HTMLElement) {
    const key = anchor.dataset.key;
    if (
      (!key && anchor.dataset.act !== "folder") ||
      group.classList.contains("carrying") ||
      !anchor.isConnected ||
      !(anchor.closest(".tab-row") ?? anchor).matches(":hover") ||
      anchor.ariaPressed === "true" ||
      mac.classList.contains("modal")
    )
      return;
    current = anchor;
    card.onclick = null;
    delete card.dataset.id;
    if (!key) showGroup(anchor);
    else {
      const pin = anchor.dataset.act === "pin-open";
      const id = anchor.closest<HTMLElement>("[data-id]")?.dataset.id;
      if (id) card.dataset.id = id;
      else delete card.dataset.id;
      card.innerHTML = `<div class="thumb" inert></div>
    <div class="details">${mark(key)}<span>${escape(site(key).title)}<small>${escape(domain(key))}</small></span>
    ${pin ? button("unpin-key", "Unpin", "pin", false, `data-key="${escape(key)}"`) : button("pin", "Pin Tab", "pin") + button("duplicate", "Duplicate Tab", "duplicate")}</div>`;
      thumbnail(card.querySelector(".thumb")!, key);
    }
    card.hidden = false;
    const bounds = mac.getBoundingClientRect(),
      row = anchor.getBoundingClientRect();
    card.style.left = group.parentElement!.offsetWidth + "px";
    card.style.top =
      Math.max(
        6,
        Math.min(
          row.top - bounds.top - card.offsetHeight / 2,
          mac.clientHeight - card.offsetHeight - 6,
        ),
      ) + "px";
  }
  group.addEventListener("pointerover", (e) => {
    if (e.pointerType !== "mouse" || e.buttons) return;
    const anchor = tabAt(e.target);
    if (
      !anchor ||
      anchor.ariaPressed === "true" ||
      anchor === tabAt(e.relatedTarget)
    )
      return;
    clearTimeout(timer);
    if (anchor === current) return;
    timer = window.setTimeout(() => show(anchor), card.hidden ? 480 : 120);
  });
  group.addEventListener("pointerout", (e) => {
    const anchor = tabAt(e.target);
    if (anchor && anchor !== tabAt(e.relatedTarget)) leave();
  });
  card.onpointerenter = () => clearTimeout(timer);
  card.onpointerleave = leave;
  group.addEventListener("scroll", hide);
  mac.addEventListener("pointerdown", (e) => {
    if (!card.contains(e.target as Node)) hide();
  });
  return hide;
}
