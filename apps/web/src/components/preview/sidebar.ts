import { sidebar, type Piece } from "./views.ts";
import { type Session } from "./session.ts";

// Only insert, move or retire the rows that changed. In particular, never
// detach a focused heading or ask the browser to reload the tile images.
const source = new WeakMap<Element, string>();
function reconcile(parent: HTMLElement, pieces: Piece[]) {
  const old = new Map(
    Array.from(parent.children, (child) => [
      (child as HTMLElement).dataset.part,
      child as HTMLElement,
    ]),
  );
  if (old.size) {
    const keep = new Set(pieces.map((piece) => piece.key));
    // Inline editors and the drag gap own their own lifetime. Removing
    // the editor here would trigger another render from its blur handler.
    for (const [key, child] of old) if (key && !keep.has(key)) child.remove();
  }
  let next = parent.firstElementChild;
  for (const piece of pieces) {
    let node = old.get(piece.key);
    if (!node || source.get(node) !== piece.html) {
      const template = document.createElement("template");
      template.innerHTML = piece.html;
      const fresh = template.content.firstElementChild as HTMLElement;
      fresh.dataset.part = piece.key;
      source.set(fresh, piece.html);
      if (node) {
        if (node === next) next = fresh;
        node.replaceWith(fresh);
      }
      node = fresh;
    }
    if (node !== next) parent.insertBefore(node, next);
    next = node.nextElementSibling;
    if (piece.children)
      reconcile(
        node.classList.contains("fold-row")
          ? (node.firstElementChild as HTMLElement)
          : node,
        piece.children,
      );
  }
}

export function foldGroups(column: HTMLElement, s: Session) {
  for (const el of column.querySelectorAll<HTMLElement>(".group")) {
    const group = s.groups.find((g) => g.id === Number(el.dataset.group));
    const open = group?.open ?? s.remoteOpen;
    const button = el.firstElementChild as HTMLElement;
    if (button.ariaExpanded !== String(open))
      button.ariaExpanded = String(open);
    const colour = group?.colour ?? "stone";
    if (el.dataset.colour !== colour) el.dataset.colour = colour;
    let shown = false;
    for (const clip of el.querySelectorAll<HTMLElement>(".fold-row")) {
      const visible = open || !!clip.querySelector("[aria-pressed=true]");
      if (clip.inert === visible) clip.inert = !visible;
      shown ||= visible;
    }
    el.classList.toggle("expanded", shown || open);
  }
}

export function renderSidebar(column: HTMLElement, s: Session, width: number) {
  reconcile(column, sidebar(s, width));
  const active = s.active("mac");
  for (const el of column.querySelectorAll<HTMLElement>(
    '[data-act="pin-open"], [data-act="select"]',
  )) {
    const selected =
      el.dataset.act === "pin-open"
        ? el.dataset.key === active.pin
        : Number(el.parentElement?.dataset.id) === active.id;
    if (el.ariaPressed !== String(selected)) el.ariaPressed = String(selected);
  }
  foldGroups(column, s);
}
