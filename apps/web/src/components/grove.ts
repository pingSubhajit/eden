export function landscape(seed: number) {
  // A fixed seed keeps the tree line and the smoke the same on every build.
  function random() {
    seed = (seed * 16807) % 2147483647;
    return seed / 2147483647;
  }
  // Vary the lean and height along the slope, keeping the roots under the bank.
  function grove(
    count: number,
    start: number,
    end: number,
    ground: (x: number) => number,
    size: number,
  ) {
    return Array.from({ length: count }, (_, i) => {
      const x = start + ((end - start) * (i + random())) / count;
      const scale = (size * (0.36 + 0.7 * random())) / 100;
      const lean = random() * 32 - 16;
      return `translate(${x.toFixed(1)} ${(ground(x) + 6).toFixed(1)}) rotate(${lean.toFixed(1)}) scale(${scale.toFixed(2)})`;
    });
  }
  return { random, grove };
}
