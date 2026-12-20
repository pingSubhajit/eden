import { copyForDrag } from "./carry.ts";
import { lift, pointAt, reveal, slide, touch, wait } from "./tourMotion.ts";

type Actions = {
  search: () => void;
  activate: (button: HTMLElement) => void;
  send: () => void;
  phoneMenu: () => void;
};

function get(parent: Element, selector: string) {
  const element = parent.querySelector<HTMLElement>(selector);
  if (!element) throw new Error("Missing preview control: " + selector);
  return element;
}

// Align the same section below the toolbar on both devices. A percentage
// alone can land on a different paragraph when the lines wrap on iPhone.
function sectionOffset(story: HTMLElement) {
  const title = get(story, ".essay h4");
  const inset = parseFloat(getComputedStyle(story).paddingTop) + 16;
  return title.getBoundingClientRect().top - story.getBoundingClientRect().top - inset;
}

export async function runTour(
  root: HTMLElement,
  pointer: SVGSVGElement,
  signal: AbortSignal,
  actions: Actions,
) {
  const mac = get(root, ".scene");
  const column = get(mac, ".column-scroll");
  const screen = get(root, ".screen");
  const phoneStory = get(screen, ".story");
  const paired = root.dataset.view === "both";
  const pause = (ms: number) => wait(signal, ms);
  const move = (target: Element, x?: number, y?: number) =>
    pointAt(signal, pointer, target, x, y);

  async function click(button: HTMLElement, action = () => actions.activate(button)) {
    const icon = button.querySelector(":scope > [aria-hidden=true]:last-child");
    await move(icon ?? button, icon ? 0.5 : 0.72);
    button.classList.add("tour-hover");
    try {
      await pause(155);
      pointer.animate(
        [{ scale: 1 }, { scale: 0.82, offset: 0.4 }, { scale: 1 }],
        { duration: 210, easing: "ease-in-out" },
      );
      await pause(85);
      action();
    } finally {
      button.classList.remove("tour-hover");
    }
  }

  async function tap(button: HTMLElement, action = () => actions.activate(button), hold = 215) {
    const mark = touch(screen, button);
    await pause(hold);
    lift(mark, true);
    action();
    await pause(370);
  }

  async function readOnMac() {
    const add = get(column, '[data-act="new"]');
    await reveal(signal, column, add);
    await click(add, actions.search);
    const input = mac.querySelector<HTMLInputElement>(".editor input")!;
    await pause(310);
    for (const letter of "kingfisher") {
      input.value += letter;
      input.dispatchEvent(new Event("input"));
      await pause(105);
    }
    await pause(340);
    await click(get(mac, '.offers [data-act="select"][data-key="field"]'));
    await pause(1380);

    const field = get(mac, ".field");
    field.classList.add("tour-controls");
    try {
      await click(get(field, '[data-act="menu"]'));
    } finally {
      field.classList.remove("tour-controls");
    }
    const popup = get(mac, ".popup");
    const reader = get(popup, '[data-act="reader"]');
    await pause(320);
    await reveal(signal, popup, reader);
    await click(reader);
    const story = get(mac, ".story");
    await move(story, 0.10, 0.32);
    await slide(signal, story, sectionOffset(story), 1100);
    await pause(1450);
  }

  async function sendSaturday() {
    const tab = get(column, '.tab-row [data-key="groups"]');
    const label = get(tab.closest(".group")!, ".group-label");
    await reveal(signal, column, label);
    if (label.ariaExpanded === "false") {
      await click(label);
      await pause(390);
    }
    // Keep the lifted row clear of the leaves in the lower left corner.
    await reveal(signal, column, tab, column.clientHeight * 0.22);
    await click(tab);
    await pause(1250);

    // Lift a copy, leaving the original in its chapter, just like a real
    // drag to the phone. Only dropping it sends anything to the other tab.
    const ghost = document.createElement("div");
    const bounds = root.getBoundingClientRect();
    const box = copyForDrag(ghost, tab);
    ghost.style.left = box.left - bounds.left + "px";
    ghost.style.top = box.top - bounds.top + "px";
    root.append(ghost);
    const phone = get(root, ".handset");
    try {
      await pointAt(signal, pointer, screen, 0.57, 0.38, ghost);
      phone.classList.add("drag-target");
      await pause(270);
      actions.send();
    } finally {
      phone.classList.remove("drag-target");
      ghost.remove();
    }
    pointer.classList.remove("show");
    await pause(1020);
    await tap(get(screen, '.receipt [data-act="select"]'));
    await pause(1390);
  }

  async function pickUpReading() {
    await tap(get(screen, '.phone-bar [data-act="deck"]'));
    await pause(530);
    await tap(get(screen, '[data-act="mac-tabs"]'));
    const rail = get(screen, ".rail");
    const page = get(rail, '[data-thumb="field"]').closest<HTMLElement>(".card-face")!;
    await pause(680);
    rail.classList.add("tour-swiping");
    try {
      for (const card of rail.querySelectorAll<HTMLElement>(".card-face")) {
        const box = card.getBoundingClientRect();
        const view = rail.getBoundingClientRect();
        const dx = box.left - view.left + (box.width - view.width) / 2;
        if (dx > 3) {
          const mark = touch(screen, rail, 0.78, 0.58);
          await pause(130);
          await slide(signal, rail, dx, 615, "scrollLeft", mark);
          lift(mark);
          await pause(530);
        }
        if (card === page) break;
      }
    } finally {
      rail.classList.remove("tour-swiping");
    }
    await tap(page, () => {
      actions.activate(page);
      if (paired) phoneStory.scrollTop += sectionOffset(phoneStory);
    });
  }

  async function readOnPhone() {
    await pause(1280);
    await tap(get(screen, ".pill"), actions.phoneMenu, 560);
    const popup = get(screen, ".popup");
    const reader = get(popup, '[data-act="reader"]');
    await reveal(signal, popup, reader);
    await pause(410);
    await tap(reader);
  }

  try {
    if (paired) {
      pointer.classList.add("show");
      await readOnMac();
      await sendSaturday();
    }
    await pickUpReading();
    if (!paired) await readOnPhone();
    await pause(1740);
    const finger = touch(screen, phoneStory, 0.7, 0.68);
    await pause(140);
    await slide(signal, phoneStory, phoneStory.clientHeight * 0.54, 860, "scrollTop", finger);
    lift(finger);
    await pause(360);
  } finally {
    pointer.classList.remove("show");
    for (const mark of screen.querySelectorAll(".tour-touch")) lift(mark);
  }
}
