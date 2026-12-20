// All waits and animations belong to one showing of the demo. A real
// gesture can interrupt even the short gap between pressing and releasing.
export function wait(signal: AbortSignal, ms: number) {
  signal.throwIfAborted();
  return new Promise<void>((resolve, reject) => {
    const stop = () => {
      clearTimeout(timer);
      reject(signal.reason);
    };
    const timer = window.setTimeout(() => {
      signal.removeEventListener("abort", stop);
      resolve();
    }, ms);
    signal.addEventListener("abort", stop, { once: true });
  });
}

// Scroll only the nested view. scrollIntoView would move the homepage too.
export function slide(
  signal: AbortSignal,
  el: HTMLElement,
  distance: number,
  ms: number,
  axis: "scrollTop" | "scrollLeft" = "scrollTop",
  finger?: HTMLElement,
) {
  signal.throwIfAborted();
  const start = performance.now();
  const from = el[axis];
  return new Promise<void>((resolve, reject) => {
    let next = requestAnimationFrame(frame);
    function stop() {
      cancelAnimationFrame(next);
      reject(signal.reason);
    }
    signal.addEventListener("abort", stop, { once: true });
    function frame(now: number) {
      const t = Math.max(0, Math.min(1, (now - start) / ms));
      const offset = distance * t * t * (3 - 2 * t);
      el[axis] = from + offset;
      if (finger) {
        const shift = -offset * 0.75;
        finger.style.transform = axis === "scrollLeft"
          ? `translateX(${shift}px)`
          : `translateY(${shift}px)`;
        if (t > 0.63) finger.classList.add("lift");
      }
      if (t < 1) next = requestAnimationFrame(frame);
      else {
        signal.removeEventListener("abort", stop);
        resolve();
      }
    }
  });
}

export async function reveal(
  signal: AbortSignal,
  view: HTMLElement,
  target: HTMLElement,
  bottomInset = 8,
) {
  const box = target.getBoundingClientRect();
  const bounds = view.getBoundingClientRect();
  if (box.top >= bounds.top + 8 && box.bottom <= bounds.bottom - bottomInset) return;
  const centre =
    view.scrollTop + box.top - bounds.top + (box.height - bounds.height) / 2;
  const end = view.scrollHeight - view.clientHeight;
  const delta = Math.max(0, Math.min(end, centre)) - view.scrollTop;
  if (Math.abs(delta) > 1) await slide(signal, view, delta, 360);
}

// The tip of the arrow is the origin of the SVG. Keep the dragged tab
// on the same curve as the tip, even across the two browser windows.
export async function pointAt(
  signal: AbortSignal,
  pointer: SVGSVGElement,
  target: Element,
  x = 0.5,
  y = 0.5,
  carried?: HTMLElement,
) {
  signal.throwIfAborted();
  const from = pointer.getBoundingClientRect();
  const box = target.getBoundingClientRect();
  const left = box.left + box.width * x;
  const top = box.top + box.height * y;
  const dx = from.left - left;
  const dy = from.top - top;
  const distance = Math.hypot(dx, dy);
  if (distance < 1) return;
  const bend = Math.min(0.1, 52 / distance);
  const path = Array.from({ length: 13 }, (_, i) => {
    const t = i / 12;
    const curve = 4 * t * (1 - t) * bend;
    return {
      transform: `translate(${-dx * t + dy * curve}px, ${-dy * t - dx * curve}px)`,
    };
  });
  const options = {
    duration: carried ? 1200 : Math.min(850, 240 + 24 * Math.sqrt(distance)),
    easing: "cubic-bezier(.36, 0, .2, 1)",
    fill: "forwards" as const,
  };
  const motion = pointer.animate(path, options);
  carried?.animate(path, options);
  function park() {
    const here = pointer.getBoundingClientRect();
    const area = pointer.parentElement!.getBoundingClientRect();
    pointer.style.left = ((here.left - area.left) / area.width) * 100 + "%";
    pointer.style.top = ((here.top - area.top) / area.height) * 100 + "%";
    motion.cancel();
  }
  signal.addEventListener("abort", park, { once: true });
  try {
    await motion.finished;
    park();
  } finally {
    signal.removeEventListener("abort", park);
  }
}

export function touch(screen: HTMLElement, target: Element, x = 0.5, y = 0.5) {
  const bounds = screen.getBoundingClientRect();
  const box = target.getBoundingClientRect();
  const mark = document.createElement("span");
  mark.className = "tour-touch";
  mark.setAttribute("aria-hidden", "true");
  mark.style.left = box.left + box.width * x - bounds.left + "px";
  mark.style.top = box.top + box.height * y - bounds.top + "px";
  screen.append(mark);
  return mark;
}

export function lift(mark: Element, tap = false) {
  mark.classList.add("lift");
  if (tap) mark.classList.add("ripple");
  setTimeout(() => mark.remove(), 300);
}
