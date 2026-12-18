// Internal navigation starts in the clearing. Replay is always explicit.
function gardenTour(stage: HTMLElement) {
  const control = stage.querySelector<HTMLButtonElement>(".garden-control");
  const preview = stage.querySelector<HTMLElement>(".demo");
  const slot = stage.querySelector<HTMLElement>(".garden-slot");
  if (!control || !preview || !slot) return;

  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  let visible = false;
  let timer: number | undefined;
  const frame = () => {
    // Start at the viewport edges, then animate the insets back to the slot.
    const rect = slot.getBoundingClientRect();
    // Keep the window at its final layout width while the jungle shrinks.
    stage.style.setProperty("--slot-width", `${rect.width}px`);
    const right = rect.right - document.documentElement.clientWidth;
    // innerHeight stops above the iPhone toolbar. Use the full viewport
    // for the opening inset so the canvas can draw under the glass.
    const bottom = `calc(${rect.bottom - 1}px - 100vh)`;
    stage.style.setProperty(
      "--screen",
      `${-rect.top - 1}px ${Math.floor(right)}px ${bottom} ${Math.floor(-rect.left)}px`,
    );
  };
  const canvas = stage.querySelector<HTMLCanvasElement>(".forest");
  const screen = canvas?.getContext("bitmaprenderer");
  const valley = stage
    .querySelector<HTMLCanvasElement>(".valley")
    ?.getContext("bitmaprenderer");
  if (!canvas) return;
  let worker: Worker | undefined;
  let ready = false;
  let raf = 0;
  let timeline: Animation | undefined;
  let width = 0,
    height = 0;
  let settledAt = performance.now();
  let refresh = true;
  let startup: number | undefined;
  const opening = () => stage.dataset.motion === "opening";
  const awake = () =>
    !document.hidden &&
    !document.fullscreenElement &&
    (refresh || opening() || (visible && stage.dataset.motion !== "still"));
  const requestFrame = () => {
    if (!raf && worker && ready && awake()) raf = requestAnimationFrame(render);
  };
  // The tour and the live window use the same clock. Keep the last frame
  // when the garden leaves the viewport or the user pauses the water.
  const render = (now: number) => {
    raf = 0;
    if (!worker || !ready || !awake()) return;
    // Only a settled frame may reuse the foreground. A last tick can
    // already be at the CSS animation's end before animationend fires.
    const time = opening()
      ? Math.min(8999, Number(timeline?.currentTime ?? 0))
      : 9000 + Math.max(0, now - settledAt);
    // The animated inset only changes in flight. After landing, use the
    // last measurement so a tab change or drag never forces a layout here.
    if (refresh || opening()) {
      width = canvas.clientWidth;
      height = canvas.clientHeight;
    }
    if (!width || !height) return;
    // One frame in flight. A busy worker naturally skips a display tick
    // without queuing stale frames or capping a fast display.
    ready = false;
    if (!stage.hasAttribute("data-rendered"))
      startup = window.setTimeout(unavailable, 4000);
    worker.postMessage({
      time,
      refresh,
      width,
      height,
      dpr: devicePixelRatio,
      windowWidth: opening() ? preview.offsetWidth : 0,
    });
    // Clear on dispatch, so a resize during this frame queues another one.
    refresh = false;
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
    if (!screen || !valley || !window.Worker || !window.OffscreenCanvas) {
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
        // A ready worker may wait for the tab to become visible before drawing.
        if (startup !== undefined) {
          window.clearTimeout(startup);
          startup = undefined;
        }
        if (data !== "ready") {
          const { win, image, leaves, time } = data;
          const fromOpening = time < 9000;
          if (opening() !== fromOpening) {
            image.close();
            leaves?.close();
          } else {
            valley.transferFromImageBitmap(image);
            if (leaves) screen.transferFromImageBitmap(leaves);
            // Keep the per-frame transform local to the preview. An inherited
            // property would also invalidate the two browsers' contents.
            if (fromOpening)
              preview.style.transform = `translate(${win.x * 100}cqw,${win.y * 100}cqh) scale(${win.scale})`;
            if (!stage.hasAttribute("data-rendered"))
              stage.setAttribute("data-rendered", "");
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
    refresh = true;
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
      preview.style.removeProperty("transform");
      timeline = undefined;
      refresh = true;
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
    if (stage.dataset.motion !== "tour" || !visible || !awake()) return;
    timer = window.setTimeout(() => {
      stage.dispatchEvent(new Event("preview-next"));
      schedule();
    }, 3900);
  }
  function update() {
    requestFrame();
    schedule();
  }

  control.hidden = false;
  const intro = document.documentElement.dataset.intro;
  if (intro === "reload" && !reduced.matches)
    window.scrollTo({ top: 0, behavior: "instant" });
  if (!intro || reduced.matches || scrollY > 0) {
    stop();
    startCamera();
  } else open();
  // A cached document can otherwise resume an unfinished opening on Back.
  window.addEventListener("pagehide", () => {
    if (opening()) stop();
  });
  reduced.addEventListener("change", stop);
  document.addEventListener("visibilitychange", update);
  document.addEventListener("fullscreenchange", update);
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    update();
  }).observe(canvas);
  const fitOpening = () => {
    if (opening()) frame();
    refresh = true;
    requestFrame();
  };
  document.fonts.ready.then(fitOpening);
  window.addEventListener("resize", fitOpening);
  const resize = new ResizeObserver(fitOpening);
  resize.observe(slot);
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
  for (const type of ["pointerdown", "focusin", "keydown", "click", "wheel"]) {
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
    stage.dispatchEvent(new Event("preview-reset"));
    open();
  };
}
document.querySelectorAll<HTMLElement>(".showcase").forEach(gardenTour);
