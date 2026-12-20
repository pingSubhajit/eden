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

  let frame = 0;
  const stopGlide = () => cancelAnimationFrame(frame);
  section.addEventListener("pointerdown", stopGlide);
  section.addEventListener("wheel", stopGlide, { passive: true });
  section.addEventListener("focusin", stopGlide);
  reduced.addEventListener("change", stopGlide);

  const glide = (speed: number) => {
    // Slow placement should stop exactly where the mouse lets go.
    const threshold = 0.4; // pixels per millisecond
    const velocity = Math.min(Math.abs(speed), 2.4);
    if (reduced.matches || velocity <= threshold) return;
    const left = strip.scrollLeft;
    const room = speed > 0 ? strip.scrollWidth - strip.clientWidth - left : left;
    // A cubic ease-out starts at three times its average speed. Match the
    // release speed and shorten the glide near either end of the row.
    const duration = Math.min(280, (velocity - threshold) * 200, 3 * room / velocity);
    if (duration < 16) return;
    const distance = Math.sign(speed) * velocity * duration / 3;
    const start = performance.now();
    const advance = (now: number) => {
      const t = Math.max(0, Math.min(1, (now - start) / duration));
      strip.scrollLeft = left + distance * (1 - (1 - t) ** 3);
      if (t < 1) frame = requestAnimationFrame(advance);
    };
    frame = requestAnimationFrame(advance);
  };

  const update = () => {
    const end = strip.scrollWidth - strip.clientWidth;
    controls.hidden = end <= 1;
    back.disabled = strip.scrollLeft <= 1;
    next.disabled = strip.scrollLeft >= end - 1;
  };
  const go = (left: number) => {
    stopGlide();
    strip.scrollTo({ left, behavior: reduced.matches ? "instant" : "smooth" });
  };
  // Only explicit navigation aligns cards. Measure their actual positions
  // because widths are fractional and the last step can be partial.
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

  // Touch and trackpad scrolling already have their own momentum.
  type Drag = {
    id: number;
    x: number;
    left: number;
    end: number;
    time: number;
    speed: number;
    moving: boolean;
  };
  let drag: Drag | undefined;
  let mousePress = false;
  strip.addEventListener("pointerdown", (event) => {
    mousePress = event.pointerType === "mouse";
    if (!mousePress || event.button !== 0) return;
    // A grab also interrupts smooth scrolling from the arrow buttons.
    const left = strip.scrollLeft;
    strip.scrollTo({ left, behavior: "instant" });
    drag = {
      id: event.pointerId,
      x: event.clientX,
      left,
      end: strip.scrollWidth - strip.clientWidth,
      time: event.timeStamp,
      speed: 0,
      moving: false,
    };
  });
  strip.addEventListener("pointermove", (event) => {
    if (drag?.id !== event.pointerId || !(event.buttons & 1)) return;
    const diff = drag.x - event.clientX;
    if (!drag.moving && Math.abs(diff) < 5) return;
    if (!drag.moving) {
      endHover();
      strip.setPointerCapture(event.pointerId);
      strip.style.cursor = "grabbing";
      drag.moving = true;
    }
    // Reading scrollLeft back on every move accumulates rounding errors.
    // Clamp here so a reversal at the edge takes effect immediately.
    drag.left = Math.max(0, Math.min(drag.end, drag.left + diff));
    strip.scrollLeft = drag.left;
    // Average out uneven mouse samples, but discard the old direction
    // immediately when the user reverses or pauses.
    const dt = Math.max(1, event.timeStamp - drag.time);
    if (diff * drag.speed < 0 || dt > 80) drag.speed = 0;
    drag.speed += (diff / dt - drag.speed) * (1 - Math.exp(-dt / 32));
    drag.time = event.timeStamp;
    drag.x = event.clientX;
  });
  const release = (event: PointerEvent) => {
    if (drag?.id !== event.pointerId) return;
    if (event.type === "pointerup" && drag.moving) {
      const idle = event.timeStamp - drag.time;
      if (idle < 80) glide(drag.speed * Math.min(1, (80 - idle) / 60));
    }
    drag = undefined;
    strip.style.removeProperty("cursor");
  };
  strip.addEventListener("lostpointercapture", release);
  strip.addEventListener("pointerup", release);
  strip.addEventListener("pointercancel", release);
  strip.addEventListener("pointerleave", (event) => { if (!drag?.moving) release(event); });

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
