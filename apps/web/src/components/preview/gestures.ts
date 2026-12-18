import type { Device } from "./session.ts";

export function gestures(
  splitter: HTMLElement,
  phone: HTMLElement,
  width: () => number,
  resize: (value: number) => void,
  next: () => void,
  previous: () => void,
  handle: (d: Device, act: string, target?: HTMLElement) => void,
  mode: () => string,
) {
  let start = 0,
    initial = 0,
    scale = 1;
  splitter.onpointerdown = (e) => {
    if (e.button !== 0) return;
    e.preventDefault();
    splitter.focus({ preventScroll: true });
    start = e.clientX;
    initial = width();
    // The scale belongs to the window. Reading it during a drag would
    // force layout after every change to the column.
    scale = splitter.parentElement!.getBoundingClientRect().width / initial;
    splitter.setPointerCapture(e.pointerId);
  };
  splitter.onpointermove = (e) => {
    if (!splitter.hasPointerCapture(e.pointerId)) return;
    resize(initial + (e.clientX - start) / scale);
  };
  splitter.ondblclick = () => resize(242);
  splitter.onkeydown = (e) => {
    if (!["ArrowLeft", "ArrowRight", "Home", "End"].includes(e.key)) return;
    e.preventDefault();
    resize(
      e.key === "Home"
        ? 176
        : e.key === "End"
          ? 440
          : width() + (e.key === "ArrowLeft" ? -8 : 8),
    );
  };
  let pressed: HTMLElement | undefined;
  let x = 0,
    y = 0,
    hold = 0,
    suppress = false;
  function release() {
    clearTimeout(hold);
    if (pressed?.style.translate) {
      const translate = pressed.style.translate;
      pressed.style.translate = "";
      if (
        pressed.isConnected &&
        !matchMedia("(prefers-reduced-motion: reduce)").matches
      )
        pressed.animate([{ translate }, { translate: "none" }], {
          duration: 150,
          easing: "ease-out",
        });
    }
    pressed = undefined;
  }
  phone.addEventListener("pointerdown", (e) => {
    if (e.button !== 0) return;
    suppress = false;
    const target = e.target as HTMLElement;
    pressed = target.closest<HTMLElement>(".phone-bar,.deck-card") ?? undefined;
    if (!pressed) return;
    x = e.clientX;
    y = e.clientY;
    if (pressed.matches(".phone-bar") || mode() === "tabs") {
      hold = window.setTimeout(() => {
        suppress = true;
        handle(
          "phone",
          target.closest('[data-act="deck"]') ? "new" : "menu",
          pressed,
        );
        release();
      }, 520);
    }
  });
  phone.addEventListener("pointermove", (e) => {
    if (!pressed) return;
    const dy = e.clientY - y;
    if (Math.hypot(e.clientX - x, dy) > 6) clearTimeout(hold);
    if (pressed.matches(".deck-card")) {
      pressed.style.translate =
        dy < -5 && -dy > Math.abs(e.clientX - x) ? `0 ${dy}px` : "";
    }
  });
  phone.addEventListener("pointerup", (e) => {
    if (!pressed) return;
    const dx = e.clientX - x,
      dy = e.clientY - y;
    if (dy < -36 && Math.abs(dx) < -dy) {
      suppress = true;
      if (pressed.matches(".deck-card"))
        handle(
          "phone",
          mode() === "remote" ? "remote-close" : "close",
          pressed,
        );
      else handle("phone", "deck");
    } else if (pressed.matches(".phone-bar") && Math.abs(dx) > 32) {
      suppress = true;
      if (dx < 0) next();
      else previous();
    }
    release();
  });
  phone.addEventListener("pointercancel", release);
  phone.addEventListener("pointerleave", (e) => {
    if (e.pointerType === "mouse") release();
  });
  phone.addEventListener(
    "click",
    (e) => {
      if (suppress && e.detail) {
        e.preventDefault();
        e.stopPropagation();
        suppress = false;
      }
    },
    true,
  );
}
