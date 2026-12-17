// Only the first visit and an explicit replay get to drive the preview.
function gardenTour(stage: HTMLElement) {
  const control = stage.querySelector<HTMLButtonElement>(".garden-control");
  const preview = stage.querySelector<HTMLElement>(".demo");
  const slot = stage.querySelector<HTMLElement>(".garden-slot");
  const tabs = [...stage.querySelectorAll<HTMLButtonElement>(".demo .place")];
  if (!control || !preview || !slot || !tabs.length) return;

  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  let visible = false;
  let timer: number | undefined;
  let current = 0;
  const frame = () => {
    // Start at the viewport edges, then animate the insets back to the slot.
    const rect = slot.getBoundingClientRect();
    // Keep the window at its final layout width while the jungle shrinks.
    stage.style.setProperty("--slot-width", `${rect.width}px`);
    const right = rect.right - document.documentElement.clientWidth;
    stage.style.setProperty(
      "--screen",
      `${-rect.top - 1}px ${Math.floor(right)}px ${rect.bottom - innerHeight - 1}px ${Math.floor(-rect.left)}px`,
    );
  };
  const canvas = stage.querySelector<HTMLCanvasElement>(".forest");
  const screen = canvas?.getContext("bitmaprenderer");
  const scene = preview.querySelector<HTMLElement>(".scene");
  if (!canvas || !scene) return;
  let worker: Worker | undefined;
  let ready = false;
  let raf = 0;
  let timeline: Animation | undefined;
  let lastFrame = 0;
  let settledAt = 0;
  let finalFrame = false;
  let startup: number | undefined;
  const opening = () => stage.dataset.motion === "opening";
  const awake = () =>
    visible && !document.hidden && stage.dataset.motion !== "still";
  const requestFrame = () => {
    if (!raf && worker) raf = requestAnimationFrame(render);
  };
  // The tour and the live window use the same clock. Keep the last frame
  // when the garden leaves the viewport or the user pauses the water.
  const render = (now: number) => {
    raf = 0;
    if (!worker || !ready) return;
    if (!opening() && finalFrame && !awake()) return;
    if (!opening() && finalFrame && now - lastFrame < 55) {
      requestFrame();
      return;
    }
    const time = opening()
      ? Number(timeline?.currentTime ?? 0)
      : 9000 + now - settledAt;
    if (!canvas.clientWidth || !canvas.clientHeight) return;
    lastFrame = now;
    ready = false;
    worker.postMessage({
      time,
      width: canvas.clientWidth,
      height: canvas.clientHeight,
      dpr: devicePixelRatio,
      windowWidth: preview.offsetWidth,
      windowHeight: preview.offsetHeight,
      corner: parseFloat(getComputedStyle(scene).borderTopLeftRadius),
    });
  };
  const unavailable = () => {
    window.clearTimeout(startup);
    worker?.terminate();
    worker = undefined;
    stage.removeAttribute("data-rendered");
    control.hidden = true;
    stop();
  };
  const startCamera = () => {
    if (!screen || !window.Worker || !window.OffscreenCanvas) {
      unavailable();
      return;
    }
    if (worker) {
      requestFrame();
      return;
    }
    try {
      worker = new Worker(new URL("./forest.ts", import.meta.url), {
        type: "module",
      });
      startup = window.setTimeout(unavailable, 4000);
      worker.onerror = unavailable;
      worker.onmessage = ({ data }) => {
        if (data === "unavailable") {
          unavailable();
          return;
        }
        ready = true;
        if (data !== "ready") {
          const { win, image, time } = data;
          const fromOpening = time < 9000;
          if (opening() !== fromOpening) image.close();
          else {
            window.clearTimeout(startup);
            screen.transferFromImageBitmap(image);
            preview.style.setProperty(
              "--camera",
              `translate(${win.x * 100}cqw,${win.y * 100}cqh) scale(${win.scale})`,
            );
            if (!stage.hasAttribute("data-rendered"))
              stage.setAttribute("data-rendered", "");
            finalFrame = !opening();
          }
        }
        requestFrame();
      };
    } catch {
      unavailable();
    }
  };
  const open = () => {
    stage.dataset.motion = "opening";
    frame();
    stage.removeAttribute("data-rendered");
    finalFrame = false;
    control.setAttribute("aria-label", "Stop animation");
    timeline = preview.parentElement
      ?.getAnimations()
      .find(
        (a) => a instanceof CSSAnimation && a.animationName === "frame-garden",
      );
    if (!timeline) {
      stop();
      return;
    }
    startCamera();
  };
  const settle = () => {
    if (opening()) {
      timeline = undefined;
      finalFrame = false;
      settledAt = performance.now();
      requestFrame();
    }
  };
  const stop = () => {
    settle();
    stage.dataset.motion = "still";
    window.clearTimeout(timer);
    control.setAttribute("aria-label", "Replay animation");
  };
  function takeOver() {
    if (stage.dataset.motion === "still") return;
    settle();
    stage.dataset.motion = "manual";
    window.clearTimeout(timer);
  }
  function schedule() {
    window.clearTimeout(timer);
    if (stage.dataset.motion !== "tour" || !visible || document.hidden) return;
    timer = window.setTimeout(() => {
      current = (current + 1) % tabs.length;
      tabs[current].click();
      schedule();
    }, 3900);
  }
  function update() {
    requestFrame();
    stage.toggleAttribute("data-offscreen", !visible || document.hidden);
    schedule();
  }

  control.hidden = false;
  const navigation = performance.getEntriesByType("navigation")[0] as
    PerformanceNavigationTiming | undefined;
  const reload =
    navigation?.type === "reload" && !location.hash && !reduced.matches;
  if (reload) window.scrollTo({ top: 0, behavior: "instant" });
  if (reduced.matches || location.hash || (!reload && scrollY > 0)) {
    stop();
    startCamera();
  } else open();
  reduced.addEventListener("change", stop);
  document.addEventListener("visibilitychange", update);
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    update();
  }).observe(stage);
  const fitOpening = () => {
    if (opening()) frame();
    finalFrame = false;
    requestFrame();
  };
  document.fonts.ready.then(fitOpening);
  window.addEventListener("resize", fitOpening);
  new ResizeObserver(fitOpening).observe(document.body);
  stage.addEventListener("animationend", (event) => {
    if (
      event.target !== preview.parentElement ||
      stage.dataset.motion !== "opening"
    )
      return;
    settle();
    stage.dataset.motion = "tour";
    schedule();
  });
  window.addEventListener(
    "scroll",
    () => {
      if (stage.dataset.motion === "tour") takeOver();
    },
    { passive: true },
  );
  // Do not trap navigation behind the opening shot.
  document.addEventListener("keydown", (event) => {
    if (
      stage.dataset.motion === "opening" &&
      ["Tab", "Escape"].includes(event.key)
    )
      stop();
  });
  for (const type of ["pointerdown", "focusin", "keydown", "click"]) {
    stage.addEventListener(
      type,
      (event) => {
        if (
          opening() ||
          !event.isTrusted ||
          control.contains(event.target as Node)
        )
          return;
        takeOver();
      },
      true,
    );
  }
  preview.addEventListener("pointermove", (event) => {
    if (
      stage.dataset.motion === "tour" &&
      event.pointerType === "mouse" &&
      (event.movementX || event.movementY)
    )
      takeOver();
  });
  control.onclick = () => {
    if (stage.dataset.motion !== "still") {
      stop();
      return;
    }
    if (preview.classList.contains("reading"))
      stage.querySelector<HTMLButtonElement>("[data-side]")?.click();
    if (stage.querySelector(".overlay:not([hidden])"))
      stage.querySelector<HTMLButtonElement>("[data-banner]")?.click();
    current = 0;
    tabs[current].click();
    open();
  };
}
document.querySelectorAll<HTMLElement>(".showcase").forEach(gardenTour);
