import { reducedMotion } from './motion';

const LINES = 400;
const FILES = ['model', 'router', 'redactor', 'retriever', 'packer', 'synapse', 'freshness', 'airlock'];

/** Fills the wall with one session: four failed tries, 400 lines of output and the fix. */
export function startNoise(): void {
  const wall = document.querySelector<HTMLElement>('.noise');
  const scene = document.querySelector<HTMLElement>('#hippocampus');
  if (!wall || !scene) return;

  const lines = Array.from({ length: LINES }, (_, index) => {
    const file = FILES[index % FILES.length] ?? 'model';
    if (index % 100 === 99) return `try ${Math.floor(index / 100) + 1}: G004 digest mismatch`;
    return index % 7 === 3 ? `warn  src/core/${file}.ferro:${(index * 37) % 400}` : `check src/core/${file}.ferro ok`;
  });
  const spans = lines.map(text => {
    const span = document.createElement('span');
    span.textContent = text;
    return span;
  });
  const fix = document.createElement('span');
  fix.className = 'fix';
  fix.textContent = 'fix: recompute SHA-256 digests';
  spans.splice(143, 0, fix);
  wall.append(...spans);

  // Lines leave in a mixed but fixed order.
  const noise = spans.filter(span => span !== fix).map((span, index) => ({ span, at: 0.06 + 0.66 * (((index * 149) % LINES) / LINES) }));
  const update = (): void => {
    const pin = reducedMotion.matches ? 1 : -scene.getBoundingClientRect().top / Math.max(1, scene.offsetHeight - innerHeight);
    for (const { span, at } of noise) span.classList.toggle('gone', pin > at);
  };
  let queued = false;
  addEventListener('scroll', () => {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => { queued = false; update(); });
  }, { passive: true });
  update();
}
