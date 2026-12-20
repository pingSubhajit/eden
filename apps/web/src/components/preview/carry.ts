import {
  allItems,
  canMove,
  moveItems,
  type Item,
  type Place,
} from "./column.ts";
import { current, type Group, type Session, type Tab } from "./session.ts";
import { foldGroups } from "./sidebar.ts";

type Box = {
  node: HTMLElement;
  item: Item;
  x: number;
  y: number;
  width: number;
  height: number;
  heading: number;
};
type Destination = Place | "phone" | undefined;

export const movable = '[data-part^="pin:"],[data-part^="tab:"],[data-group]';

export function copyForDrag(ghost: HTMLElement, source: HTMLElement) {
  const box = source.getBoundingClientRect();
  ghost.className = "carried";
  ghost.inert = true;
  ghost.style.width = box.width + "px";
  ghost.style.height = box.height + "px";
  ghost.style.fontSize = getComputedStyle(source).fontSize;
  ghost.append(...Array.from(source.childNodes, (node) => node.cloneNode(true)));
  return box;
}

// Offsets exclude the live translations of neighbouring rows. Measuring
// their painted positions would move the target back under a still pointer.
function measure(column: HTMLElement, items: Map<string, Item>) {
  function box(node: HTMLElement) {
    let x = 0,
      y = 0;
    for (
      let el: HTMLElement | null = node;
      el && el !== column;
      el = el.offsetParent as HTMLElement | null
    ) {
      x += el.offsetLeft;
      y += el.offsetTop;
    }
    return { node, x, y, width: node.offsetWidth, height: node.offsetHeight };
  }
  const rows: Box[] = [];
  for (const el of column.querySelectorAll<HTMLElement>(movable)) {
    const item = items.get(el.dataset.part!);
    if (!item || el.closest("[inert]")) continue;
    const clip = el.closest<HTMLElement>(".fold-row");
    rows.push({
      ...box(clip ?? el),
      item,
      heading: "kept" in item ? el.firstElementChild!.clientHeight : 0,
    });
  }
  return {
    rows,
    remote: box(column.querySelector('[data-drop="phone"]')!),
    divider: box(column.querySelector(".keep-line")!),
    add: box(column.querySelector('[data-act="new"]')!),
  };
}
type Geometry = ReturnType<typeof measure>;
const isTile = (item: Item) => "key" in item && item.kind === "tile";
const nested = (item: Item) => !("kept" in item) && item.group;
function resolve(
  layout: Geometry,
  x: number,
  y: number,
  picked: Item[],
  holding?: Group,
): Destination {
  const { rows, remote, divider } = layout;
  const whole = "kept" in picked[0];
  const free = rows.filter((r) => !picked.includes(r.item));
  if (y < remote.y && !whole) {
    const slots = free.filter((r) => isTile(r.item));
    const before = slots.find(
      (r) => y < r.y || (y <= r.y + r.height && x < r.x + r.width / 2),
    )?.item;
    return { area: "tiles", before };
  }
  if (y < remote.y + remote.height && !whole) return "phone";
  const area = y < divider.y + divider.height / 2 ? "kept" : "tabs";
  if (!whole) {
    for (const r of free) {
      const g = r.item;
      if (!("kept" in g) || g.kept !== (area === "kept")) continue;
      const inside = holding === g;
      const margin = inside ? Math.min(8, r.heading * 0.22) : 0;
      if (
        y < r.y + (inside ? -margin : r.heading * 0.4) ||
        y > r.y + r.height + margin
      )
        continue;
      const before =
        g.open && y >= r.y + r.heading
          ? free.find(
              (child) =>
                nested(child.item) === g.id && y < child.y + child.height / 2,
            )?.item
          : undefined;
      return { area, group: g, before };
    }
  }
  const before = free.find(
    (r) =>
      !nested(r.item) &&
      !isTile(r.item) &&
      r.y < divider.y === (area === "kept") &&
      y < r.y + r.height / 2,
  )?.item;
  return { area, before };
}

// Leave the real rows in place until release. A cancelled carry only needs
// to remove these transforms, never to undo changes to the two windows.
function preview(
  layout: Geometry,
  picked: Item[],
  to: Destination,
  gap: HTMLElement,
) {
  const { rows, add, divider } = layout;
  const positions = new Map<HTMLElement, string>();
  const sources = rows.filter((r) => picked.includes(r.item));
  gap.hidden = true;
  if (to && to !== "phone") {
    const before = rows.find((r) => r.item === to.before);
    if (to.area === "tiles") {
      const tiles = rows.filter((r) => isTile(r.item));
      const rest = tiles.filter((r) => !picked.includes(r.item));
      const index = before ? rest.indexOf(before) : rest.length;
      if (sources.every((r) => isTile(r.item))) {
        rest.splice(index, 0, ...sources);
        rest.forEach((r, i) =>
          positions.set(r.node, `${tiles[i].x - r.x}px ${tiles[i].y - r.y}px`),
        );
      }
      const slot = tiles[index] ?? tiles.at(-1);
      gap.hidden = false;
      Object.assign(gap.style, {
        left: (slot?.x ?? 0) + "px",
        top: (slot?.y ?? 0) + "px",
        width: (slot?.width ?? add.width) + "px",
        height: (slot?.height ?? add.height) + "px",
      });
    } else {
      const holder = rows.find((r) => r.item === to.group);
      const rowHeight = add.height + Math.round(add.height / 18);
      const size =
        sources.length === 1 && "kept" in sources[0].item
          ? sources[0].height + 2
          : picked.length * rowHeight;
      const end =
        to.area === "kept"
          ? divider.y
          : Math.max(add.y + rowHeight, ...rows.map((r) => r.y + r.height + 2));
      const y = before?.y ?? (holder ? holder.y + holder.height : end);
      const delta = (top: number) =>
        sources.reduce(
          (dy, r) =>
            dy -
            (r.y < top && !isTile(r.item)
              ? "kept" in r.item
                ? r.height + 2
                : rowHeight
              : 0),
          0,
        );
      const shift = (top: number) => delta(top) + (top >= y - 1 ? size : 0);
      const indent = holder ? 4 : 0;
      gap.hidden = false;
      Object.assign(gap.style, {
        top: y + delta(y) + "px",
        left: indent + "px",
        width: add.width - indent * 2 + "px",
        height: size - 2 + "px",
      });
      for (const r of rows) {
        let distance = shift(r.y);
        const group = nested(r.item);
        if (group) {
          const parent = rows.find(
            (h) => "kept" in h.item && h.item.id === group,
          );
          if (parent) distance -= shift(parent.y);
        }
        if (distance) positions.set(r.node, `0 ${distance}px`);
      }
      for (const r of [divider, add])
        positions.set(r.node, `0 ${shift(r.y)}px`);
    }
  }
  for (const r of [...rows, divider, add]) {
    r.node.style.translate = positions.get(r.node) ?? "";
    r.node.classList.toggle(
      "in-hand",
      !!to &&
        to !== "phone" &&
        sources.some((source) => source.node === r.node),
    );
  }
}

export function carry(
  root: HTMLElement,
  column: HTMLElement,
  phone: HTMLElement,
  session: () => Session,
  pick: (item: Item, e: PointerEvent) => Item[],
  draw: () => void,
  send: (tabs: Tab[]) => void,
  clearHover: () => void,
) {
  let cancel: (() => void) | undefined;
  let suppress = false;
  column.addEventListener(
    "click",
    (e) => {
      if (suppress && e.detail) {
        e.preventDefault();
        e.stopImmediatePropagation();
        suppress = false;
      }
    },
    true,
  );
  column.addEventListener("pointerdown", (down) => {
    if (down.button !== 0 || !down.isPrimary || cancel) return;
    suppress = false;
    const hit = (down.target as Element).closest<HTMLElement>("button,input");
    if (
      !hit?.matches(
        '[data-act="folder"],[data-act="select"],[data-act="pin-open"]',
      )
    )
      return;
    const source = hit.closest<HTMLElement>(movable)!;
    const s = session(),
      items = allItems(s),
      origin = items.get(source.dataset.part!);
    if (!origin) return;
    const touch = down.pointerType === "touch";
    const picked = pick(origin, down);
    suppress = down.shiftKey || down.metaKey || down.ctrlKey;
    if (!picked.length) return;
    // Only a live page can be sent. A resting tile is already shared.
    const sendable: Tab[] = [];
    for (const item of picked) {
      if ("kept" in item) continue;
      const tab =
        "key" in item
          ? s.windows.mac.tabs.find((t) => t.pin === item.key)
          : item;
      if (tab && current(tab).key && current(tab).key !== tab.pin)
        sendable.push(tab);
    }
    const abort = new AbortController();
    const options = { signal: abort.signal, capture: true };
    let layout: Geometry, to: Destination, opened: Group | undefined;
    let frame = 0,
      spring = 0,
      hold = 0;
    let dirty = true;
    const resize = new ResizeObserver(() => {
      dirty = true;
      schedule();
    });
    let moving = false,
      x = down.clientX,
      y = down.clientY;
    let dx = 0,
      dy = 0;
    const ghost = document.createElement("div"),
      gap = document.createElement("div");
    const target = () => (to && to !== "phone" ? to.group : undefined);
    const unit = () =>
      document.fullscreenElement === root.querySelector(".scene")
        ? document.fullscreenElement!
        : root;
    function unfold(g: Group, open: boolean) {
      g.open = open;
      foldGroups(column, s);
      dirty = true;
      opened = open ? g : undefined;
    }
    function highlight(next: Destination) {
      if (to === "phone" || next === "phone") {
        phone.classList.toggle("drag-target", next === "phone");
        layout.remote.node.classList.toggle("drag-target", next === "phone");
      }
      const old = target();
      to = next;
      const g = target();
      if (old !== g) {
        clearTimeout(spring);
        if (opened) {
          preview(layout, picked, undefined, gap);
          unfold(opened, false);
        }
        for (const row of layout.rows)
          if ("kept" in row.item)
            row.node.classList.toggle("receiving", row.item === g);
        if (g && !g.open)
          spring = window.setTimeout(() => {
            unfold(g, true);
            schedule();
          }, 500);
      }
      preview(layout, picked, to, gap);
    }
    function update() {
      frame = 0;
      if (!moving) return;
      const surface = unit().getBoundingClientRect(),
        bounds = column.getBoundingClientRect();
      const overPhone = phone.contains(document.elementFromPoint(x, y));
      const inside =
        x >= bounds.left - 6 &&
        x < bounds.right + 6 &&
        y >= bounds.top &&
        y <= bounds.bottom;
      if (inside) {
        const edge = Math.min(28, bounds.height * 0.12);
        const distance =
          y - bounds.top < edge
            ? y - bounds.top - edge
            : Math.max(0, y - bounds.bottom + edge);
        if (
          distance &&
          (distance < 0
            ? column.scrollTop > 0
            : column.scrollTop + column.clientHeight < column.scrollHeight - 1)
        ) {
          column.scrollTop += distance * 0.38;
          frame = requestAnimationFrame(update);
        }
      }
      const changed = dirty;
      if (dirty) layout = measure(column, items);
      dirty = false;
      let next: Destination = overPhone
        ? "phone"
        : inside
          ? resolve(
              layout,
              x - bounds.left,
              y - bounds.top + column.scrollTop,
              picked,
              target(),
            )
          : undefined;
      if (
        next === "phone"
          ? sendable.length !== picked.length
          : next && !canMove(s, picked, next)
      )
        next = undefined;
      ghost.style.transform = `translate3d(${x - surface.left - dx}px,${y - surface.top - dy}px,0)`;
      if (
        !changed &&
        (to === next ||
          (to &&
            next &&
            to !== "phone" &&
            next !== "phone" &&
            to.group === next.group &&
            to.area === next.area &&
            to.before === next.before))
      )
        return;
      highlight(next);
    }
    function schedule() {
      if (moving && !frame) frame = requestAnimationFrame(update);
    }
    function lift() {
      moving = true;
      suppress = true;
      clearHover();
      column.setPointerCapture(down.pointerId);
      const r = copyForDrag(ghost, hit!);
      dx = down.clientX - r.x;
      dy = down.clientY - r.y;
      ghost.classList.toggle("square", isTile(origin!));
      if (picked.length > 1) ghost.dataset.count = String(picked.length);
      gap.className = "carry-gap";
      gap.hidden = true;
      unit().append(ghost);
      column.append(gap);
      for (const el of column.querySelectorAll(".group")) resize.observe(el);
      column.classList.add("carrying");
      update();
    }
    function finish(commit = false) {
      abort.abort();
      resize.disconnect();
      clearTimeout(spring);
      clearTimeout(hold);
      cancelAnimationFrame(frame);
      cancel = undefined;
      if (!moving) return;
      moving = false;
      if (column.hasPointerCapture(down.pointerId))
        column.releasePointerCapture(down.pointerId);
      const destination = commit ? to : undefined;
      if (opened === target() && commit) opened = undefined;
      highlight(undefined);
      column.classList.remove("carrying");
      gap.remove();
      ghost.remove();
      if (destination === "phone") send(sendable);
      else if (destination && moveItems(s, picked, destination)) draw();
    }
    cancel = () => finish();
    if (touch) hold = window.setTimeout(lift, 320);
    window.addEventListener(
      "pointermove",
      (e) => {
        if (e.pointerId !== down.pointerId) return;
        x = e.clientX;
        y = e.clientY;
        if (moving) schedule();
        else if (Math.hypot(x - down.clientX, y - down.clientY) > 5) {
          if (touch) finish();
          else lift();
        }
      },
      options,
    );
    window.addEventListener(
      "pointerup",
      (e) => {
        if (e.pointerId !== down.pointerId) return;
        if (moving) {
          x = e.clientX;
          y = e.clientY;
          cancelAnimationFrame(frame);
          update();
        }
        finish(true);
      },
      options,
    );
    window.addEventListener(
      "pointercancel",
      (e) => {
        if (e.pointerId === down.pointerId) finish();
      },
      options,
    );
    column.addEventListener(
      "lostpointercapture",
      (e) => {
        if (moving && e.target === column && e.pointerId === down.pointerId)
          finish();
      },
      options,
    );
    column.addEventListener("scroll", schedule, options);
    column.addEventListener(
      "touchmove",
      (e) => {
        if (moving && e.cancelable) e.preventDefault();
      },
      { ...options, passive: false },
    );
    column.addEventListener(
      "contextmenu",
      (e) => {
        if (moving) {
          e.preventDefault();
          e.stopPropagation();
        }
      },
      options,
    );
    window.addEventListener("blur", cancel, { signal: abort.signal });
    window.addEventListener("resize", cancel, options);
    window.addEventListener(
      "keydown",
      (e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          e.stopPropagation();
          finish();
        }
      },
      options,
    );
  });
  return () => cancel?.();
}
