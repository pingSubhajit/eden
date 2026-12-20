// Internal navigation starts in the clearing. Replay is always explicit.
function gardenTour(stage: HTMLElement) {
  const control = stage.querySelector<HTMLButtonElement>(".garden-control");
  const preview = stage.querySelector<HTMLElement>(".demo");
  const slot = stage.querySelector<HTMLElement>(".garden-slot");
  const canvas = stage.querySelector<HTMLCanvasElement>(".forest");
  if (!control || !preview || !slot || !canvas) return;

  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  let visible = false;
  let tour: AbortController | undefined;
  let fullWidth = 0;
  let fullHeight = 0;
  let windowWidth = 0;
  let radius = 0;
  let slotWidth = 0;
  let slotHeight = 0;
  const fitCamera = () => {
    // Measure layout only at launch and on resize. The full-size scene
    // travels to the slot without resizing the two browsers inside it.
    const rect = slot.getBoundingClientRect();
    const style = slot.style;
    style.setProperty("--slot-width", `${rect.width}px`);
    style.setProperty("--slot-x", `${rect.left}px`);
    style.setProperty("--slot-y", `${rect.top + 1}px`);
    slotWidth = rect.width;
    slotHeight = rect.height;
    fullWidth = canvas.clientWidth;
    fullHeight = canvas.clientHeight;
    windowWidth = preview.offsetWidth;
    radius = parseFloat(
      getComputedStyle(canvas).getPropertyValue("--garden-radius"),
    );
    if (!fullWidth || !fullHeight) return;
    style.setProperty("--slot-right", `${fullWidth - rect.right}px`);
    style.setProperty("--scale-x", String(rect.width / fullWidth));
    style.setProperty("--scale-y", String(rect.height / fullHeight));
  };
  const screen = canvas.getContext("bitmaprenderer");
  const valley = stage
    .querySelector<HTMLCanvasElement>(".valley")
    ?.getContext("bitmaprenderer");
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
    // The lens follows the visible rectangle, including its transform.
    // After landing, a tab change or drag never needs a measurement here.
    if (opening() || refresh) {
      const bounds = canvas.getBoundingClientRect();
      width = bounds.width;
      height = bounds.height;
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
      windowWidth: opening() ? windowWidth : 0,
      // The corners round in step with the camera as the scene lands.
      radius: opening() ? radius * landed() : 0,
    });
    // Clear on dispatch, so a resize during this frame queues another one.
    refresh = false;
  };
  // How far the scene has shrunk towards the slot, measured along the axis
  // that travels furthest, so the corners keep to the eased transform.
  const landed = () => {
    const dx = fullWidth - slotWidth;
    const dy = fullHeight - slotHeight;
    const along =
      dx > dy ? (fullWidth - width) / dx : (fullHeight - height) / dy;
    return Math.min(1, Math.max(0, along)) || 0;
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
            // Project in the same frame as the leaves. Cancel the outer
            // scale on each axis so only the camera enlarges the devices.
            if (fromOpening) {
              const x = win.x * fullWidth;
              const y = win.y * fullHeight;
              const sx = (win.scale * fullWidth) / width;
              const sy = (win.scale * fullHeight) / height;
              preview.style.transform = `translate(${x}px,${y}px) scale(${sx},${sy})`;
            }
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
    stage.removeAttribute("data-rendered");
    fitCamera();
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
    cancelTour();
    control.setAttribute("aria-label", "Replay animation");
  };
  function takeOver() {
    if (stage.dataset.motion === "still") return;
    settle();
    stage.dataset.motion = "manual";
    cancelTour();
  }
  function cancelTour() {
    tour?.abort();
    tour = undefined;
  }
  function schedule() {
    if (stage.dataset.motion !== "tour") return;
    if (!visible || !awake()) {
      if (tour) takeOver();
      return;
    }
    if (tour) return;
    // Releasing the opening's scroll lock can bring back a wide scrollbar.
    // Only a change from the settled width invalidates a pointer target.
    slotWidth = slot.clientWidth;
    tour = new AbortController();
    stage.dispatchEvent(new CustomEvent("preview-tour", { detail: tour.signal }));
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
    else if (tour) takeOver();
  });
  window.addEventListener("pageshow", (event) => {
    if (event.persisted) update();
  });
  reduced.addEventListener("change", stop);
  stage.addEventListener("preview-finished", takeOver);
  document.addEventListener("visibilitychange", update);
  document.addEventListener("fullscreenchange", update);
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    update();
  }).observe(canvas);
  const fitOpening = () => {
    if (opening()) fitCamera();
    if (tour && slot.clientWidth !== slotWidth) takeOver();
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
  // Do not trap navigation behind the opening shot.
  document.addEventListener("keydown", (event) => {
    if (tour && event.key === "Escape") takeOver();
    if (
      stage.dataset.motion === "opening" &&
      ["Tab", "Escape"].includes(event.key)
    )
      stop();
  });
  document.addEventListener(
    "pointerdown",
    (event) => {
      if (tour && !stage.contains(event.target as Node)) takeOver();
    },
    true,
  );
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
