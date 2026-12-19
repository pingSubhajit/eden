// Load a drawing only when it comes into view in a live article.
const drawings = import.meta.glob<string>("./instruments/*.svg", {
  query: "?raw",
  import: "default",
});

class Instrument extends HTMLElement {
  private dispose?: () => void;

  connectedCallback() {
    const story = this.closest(".story");
    if (!story) return;

    const listeners = new AbortController();
    const { signal } = listeners;
    let onScreen = false;
    let started = false;

    // Both devices stay in the layout even when one is hidden.
    const refresh = async () => {
      const visible = onScreen && !document.hidden && !this.closest("[inert]");
      this.toggleAttribute("data-playing", visible);
      if (!visible || started) return;
      started = true;
      try {
        const svg = await drawings[`./instruments/${this.dataset.machine}.svg`]();
        if (signal.aborted) return;
        this.innerHTML = svg;
        for (const part of this.querySelectorAll<SVGGElement>("[data-travel]")) {
          const [x, y] = part.dataset.travel!.split(" ");
          part.style.setProperty("--travel", `translate(${x}px, ${y}px)`);
        }
      } catch {
        // Keep the caption if the drawing couldn't load.
        if (!signal.aborted) this.hidden = true;
      }
    };

    const observer = new IntersectionObserver((entries) => {
      onScreen = entries[entries.length - 1].isIntersecting;
      refresh();
    });
    observer.observe(this);
    const windows = new MutationObserver(refresh);
    const device = story.closest("[data-device]");
    windows.observe(story, { attributeFilter: ["inert"] });
    if (device) windows.observe(device, { attributeFilter: ["inert"] });
    document.addEventListener("visibilitychange", refresh, { signal });
    this.dispose = () => {
      listeners.abort();
      observer.disconnect();
      windows.disconnect();
    };
  }

  disconnectedCallback() {
    this.dispose?.();
  }
}

customElements.define("eden-instrument", Instrument);
