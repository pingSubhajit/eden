// Play each example once, in reading order. A card that passes by during
// a swipe is still eligible when the reader comes back to it.
function autoplay(cards: HTMLButtonElement[], reduced: MediaQueryList) {
  const unseen = new Set(cards);
  const timers = new Map<HTMLButtonElement, number>();
  const threshold = 0.6;

  function cancel(card: HTMLButtonElement) {
    clearTimeout(timers.get(card));
    timers.delete(card);
  }

  const observer = new IntersectionObserver((entries) => {
    if (document.hidden || reduced.matches) return;
    for (const entry of entries) {
      const card = entry.target as HTMLButtonElement;
      if (!unseen.has(card)) continue;
      cancel(card);
      if (entry.intersectionRatio < threshold) continue;

      const delay = 1200 + timers.size * 760;
      timers.set(card, window.setTimeout(() => {
        unseen.delete(card);
        observer.unobserve(card);
        card.setAttribute("aria-pressed", "true");
        timers.set(card, window.setTimeout(() => {
          card.setAttribute("aria-pressed", "false");
          timers.delete(card);
        }, 2100));
      }, delay));
    }
  }, { threshold });

  function update() {
    observer.disconnect();
    for (const card of timers.keys()) {
      cancel(card);
      card.setAttribute("aria-pressed", "false");
    }
    if (!document.hidden && !reduced.matches) {
      for (const card of unseen) observer.observe(card);
    }
  }
  reduced.addEventListener("change", update);
  document.addEventListener("visibilitychange", update);
  update();

  // Leave the current frame alone when the reader takes control.
  return function takeOver(card: HTMLButtonElement) {
    observer.unobserve(card);
    unseen.delete(card);
    cancel(card);
  };
}

export function setupFeatures(section: HTMLElement) {
  const strip = section.querySelector("ul");
  const controls = section.querySelector<HTMLElement>(".arrows");
  if (!strip || !controls) return;
  const cards = [...strip.querySelectorAll("button")];
  const [back, next] = controls.querySelectorAll("button");
  if (cards.length < 2 || !back || !next) return;
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  const takeOver = autoplay(cards, reduced);

  const update = () => {
    const end = strip.scrollWidth - strip.clientWidth;
    controls.hidden = end <= 1;
    back.disabled = strip.scrollLeft <= 1;
    next.disabled = strip.scrollLeft >= end - 1;
  };
  const go = (left: number) => {
    strip.scrollTo({ left, behavior: reduced.matches ? "instant" : "smooth" });
  };
  // Card widths are fractional and the last stop is often a partial
  // step. Measure each snap point instead of adding up rounded widths.
  const position = (card: HTMLButtonElement) =>
    card.getBoundingClientRect().left - cards[0].getBoundingClientRect().left;
  const step = (direction: number) => {
    const order = direction > 0 ? cards : [...cards].reverse();
    const target = order.find(card => direction * (position(card) - strip.scrollLeft) > 1);
    go(target ? position(target) : direction > 0 ? strip.scrollWidth : 0);
  };
  back.onclick = () => step(-1);
  next.onclick = () => step(1);
  strip.addEventListener("scroll", update, { passive: true });
  const resize = new ResizeObserver(update);
  resize.observe(strip);
  resize.observe(cards[0]);
  update();

  strip.addEventListener("keydown", (event) => {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    const current = cards.indexOf(event.target as HTMLButtonElement);
    const last = cards.length - 1;
    const target = { ArrowLeft: current - 1, ArrowRight: current + 1, Home: 0, End: last };
    if (!Object.hasOwn(target, event.key)) return;
    event.preventDefault();
    const i = Math.min(last, Math.max(0, target[event.key as keyof typeof target]));
    cards[i].focus({ preventScroll: true });
    go(position(cards[i]));
  });

  // Keep touch and trackpad gestures native. A mouse drag should end at
  // a card boundary without also pressing the demo under the pointer.
  let drag: { x: number; left: number; moving: boolean } | undefined;
  let mousePress = false;
  strip.addEventListener("pointerdown", (event) => {
    mousePress = event.pointerType === "mouse";
    if (mousePress && event.button === 0)
      drag = { x: event.clientX, left: strip.scrollLeft, moving: false };
  });
  strip.addEventListener("pointermove", (event) => {
    if (!drag || !event.buttons) return;
    const diff = drag.x - event.clientX;
    if (!drag.moving && Math.abs(diff) < 5) return;
    if (!drag.moving) {
      endHover();
      strip.setPointerCapture(event.pointerId);
      strip.style.scrollSnapType = "none";
      strip.style.cursor = "grabbing";
      drag.moving = true;
    }
    strip.scrollLeft = drag.left + diff;
  });
  const release = () => {
    drag = undefined;
    strip.style.removeProperty("cursor");
    strip.style.removeProperty("scroll-snap-type");
  };
  strip.addEventListener("lostpointercapture", release);
  strip.addEventListener("pointerup", release);
  strip.addEventListener("pointercancel", release);
  strip.addEventListener("pointerleave", () => { if (!drag?.moving) release(); });

  // A short pause keeps the cards in between still when the pointer
  // crosses the row. A swipe or a mouse drag should only move the row.
  let hovered: HTMLButtonElement | undefined;
  let pending: number | undefined;
  function endHover() {
    if (pending !== undefined) clearTimeout(pending);
    else hovered?.setAttribute("aria-pressed", "false");
    pending = undefined;
    hovered = undefined;
  }

  for (const card of cards) {
    // Releasing pointer capture after a drag also fires pointerenter.
    // Wait for the mouse itself to move before starting another demo.
    card.onpointermove = (event) => {
      if (event.pointerType !== "mouse" || event.buttons || hovered === card) return;
      hovered = card;
      pending = window.setTimeout(() => {
        pending = undefined;
        takeOver(card);
        card.setAttribute("aria-pressed", "true");
      }, 75);
    };
    card.onpointerleave = (event) => {
      if (event.pointerType === "mouse" && hovered === card) endHover();
    };

    // Keep tap, keyboard and assistive activation on the native button.
    card.onfocus = () => {
      if (card.matches(":focus-visible")) takeOver(card);
    };
    card.onclick = (event) => {
      if (event.detail && mousePress) return;
      takeOver(card);
      const bounds = card.getBoundingClientRect();
      const viewport = strip.getBoundingClientRect();
      if (bounds.left < viewport.left || bounds.right > viewport.right) go(position(card));
      card.setAttribute("aria-pressed", String(card.getAttribute("aria-pressed") !== "true"));
    };
  }
}
