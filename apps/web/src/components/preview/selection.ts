import { allItems, itemKey, type Member, type Item } from "./column.ts";
import { movable } from "./carry.ts";
import { site, current, type Session } from "./session.ts";

export function selection(
  column: HTMLElement,
  session: () => Session,
  draw: () => void,
) {
  let anchor: Member | undefined;
  const picked = new Set<Member>();

  function visible() {
    const map = allItems(session());
    const rows: Member[] = [];
    for (const el of column.querySelectorAll<HTMLElement>(movable)) {
      const item = map.get(el.dataset.part!);
      if (item && !("kept" in item) && !el.closest("[inert]")) rows.push(item);
    }
    return rows;
  }
  function clear() {
    picked.clear();
    anchor = undefined;
    for (const el of column.querySelectorAll(".picked"))
      el.classList.remove("picked");
  }
  function block(item: Member) {
    return picked.has(item)
      ? visible().filter((row) => picked.has(row))
      : [item];
  }
  function press(item: Item, e: PointerEvent): Item[] {
    if ("kept" in item) return [item];
    const s = session();
    if (e.metaKey || e.ctrlKey || e.shiftKey) {
      const list = visible();
      const tab = s.active("mac");
      const active = s.pins.find((pin) => pin.key === tab.pin) ?? tab;
      const start = anchor && list.includes(anchor) ? anchor : active;
      if (e.shiftKey) {
        const i = list.indexOf(start),
          j = list.indexOf(item);
        picked.clear();
        for (const row of list.slice(Math.min(i, j), Math.max(i, j) + 1))
          picked.add(row);
      } else {
        if (!picked.size) picked.add(active);
        if (picked.has(item)) picked.delete(item);
        else picked.add(item);
        anchor = item;
      }
      const keys = new Set(Array.from(picked, itemKey));
      for (const el of column.querySelectorAll<HTMLElement>(movable))
        el.classList.toggle("picked", keys.has(el.dataset.part!));
      return [];
    }
    if (picked.has(item)) return block(item);
    clear();
    if (
      "stack" in item &&
      e.pointerType === "mouse" &&
      item !== s.active("mac")
    ) {
      s.select("mac", item.id);
      draw();
    }
    return [item];
  }
  column.addEventListener("click", clear);
  column.addEventListener("keydown", (e) => {
    if (e.key === "Escape") clear();
  });
  return { press, clear, block };
}

export function rename(column: HTMLElement, item: Item, redraw: () => void) {
  const node = Array.from(column.querySelectorAll<HTMLElement>(movable)).find(
    (el) => el.dataset.part === itemKey(item),
  );
  if (!node) return;
  const input = document.createElement("input");
  input.className = "rename";
  input.ariaLabel = "Rename";
  input.value =
    item.name ||
    ("kept" in item
      ? ""
      : site("key" in item ? item.key : current(item).key).title);
  input.maxLength = 80;
  const host =
    node.querySelector<HTMLElement>(".group-label") ??
    node.closest<HTMLElement>(".tiles") ??
    node;
  const bounds = column.getBoundingClientRect();
  const initial = host.getBoundingClientRect();
  column.scrollTop +=
    Math.max(0, initial.bottom - bounds.bottom) +
    Math.min(0, initial.top - bounds.top);
  const box = host.getBoundingClientRect();
  input.style.top = box.top - bounds.top + column.scrollTop + "px";
  input.style.height = box.height + "px";
  column.append(input);
  input.focus({ preventScroll: true });
  input.select();
  let keep = true;
  input.onkeydown = (e) => {
    e.stopPropagation();
    if (e.key === "Enter" || e.key === "Escape") {
      e.preventDefault();
      keep = e.key !== "Escape";
      input.blur();
    }
  };
  input.onblur = () => {
    input.remove();
    const name = input.value.trim();
    if (keep && name) {
      item.name = name;
      redraw();
    }
  };
}
