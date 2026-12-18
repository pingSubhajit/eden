export function switchWindows(windows: HTMLElement[], apply: () => void) {
  // Start from the current frame even if a previous switch is in flight.
  // The outgoing window stays painted until the incoming one is visible.
  const frames = windows.map((el) => ({
    el,
    before: el.getBoundingClientRect(),
    opacity: Number(getComputedStyle(el).opacity),
  }));
  apply();
  for (const { el, before, opacity } of frames) {
    const after = el.getBoundingClientRect();
    if (!after.width || !after.height || (!opacity && el.inert)) continue;
    const x = before.left - after.left + (before.width - after.width) / 2;
    const y = before.top - after.top + (before.height - after.height) / 2;
    const from = opacity
      ? `translate(${x}px, ${y}px) scale(${before.width / after.width}, ${before.height / after.height})`
      : "scale(.99)";
    el.animate(
      [
        { transform: from, opacity, visibility: "visible" },
        {
          transform: el.inert ? from : "none",
          opacity: el.inert ? 0 : 1,
          visibility: "visible",
        },
      ],
      {
        duration: el.inert ? 150 : 230,
        easing: el.inert ? "ease-in" : "cubic-bezier(.2,.75,.3,1)",
      },
    );
  }
}

// The first image is the page itself. Carry any unfinished fades above
// it, so a rapid tab change starts from the picture currently on screen.
export function blendArtwork(previous: Element, paper: HTMLElement) {
  const next = paper.querySelector(".illustration:not([hidden])");
  const image = previous.firstElementChild;
  if (!next || !image) return;
  next.append(...previous.children);
  const motion = image.animate([{ opacity: 1 }, { opacity: 0 }], {
    duration: 140,
    easing: "ease-out",
    fill: "forwards",
  });
  motion.onfinish = motion.oncancel = () => image.remove();
}

export function slideCards(rail: HTMLElement, before: Map<number, number>) {
  for (const card of rail.querySelectorAll<HTMLElement>(".deck-card")) {
    const old = before.get(Number(card.dataset.id));
    if (old === undefined) continue;
    const dx = old - card.getBoundingClientRect().left;
    if (Math.abs(dx) < 1) continue;
    card.animate(
      [{ transform: `translateX(${dx}px)` }, { transform: "none" }],
      {
        duration: 165,
        easing: "cubic-bezier(.2,.75,.3,1)",
      },
    );
  }
}

export function resizeOffers(offers: HTMLElement, update: () => void) {
  const before = offers.offsetHeight;
  for (const animation of offers.getAnimations()) animation.cancel();
  update();
  const after = offers.offsetHeight;
  if (before !== after) {
    offers.animate([{ height: before + "px" }, { height: after + "px" }], {
      duration: 145,
      easing: "cubic-bezier(.2,.75,.3,1)",
    });
  }
}
