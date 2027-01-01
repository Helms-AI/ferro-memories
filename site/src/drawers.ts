import { reducedMotion } from './motion';

/** Opens one drawer at a time and lifts its card out. Without this, each note stands below its drawer. */
export function startDrawers(): void {
  const cabinet = document.querySelector<HTMLElement>('.cabinet');
  const card = cabinet?.querySelector<HTMLElement>('.card');
  const kind = card?.querySelector('.kind'), title = card?.querySelector('strong'), text = card?.querySelector('.text');
  if (!cabinet || !card || !kind || !title || !text) return;
  const drawers = [...cabinet.querySelectorAll<HTMLButtonElement>('.drawer')];

  const open = (drawer: HTMLButtonElement, fly: boolean): void => {
    for (const other of drawers) other.setAttribute('aria-pressed', String(other === drawer));
    const note = drawer.nextElementSibling;
    kind.textContent = drawer.textContent?.trim() ?? '';
    title.textContent = note?.querySelector('strong')?.textContent ?? '';
    text.textContent = note?.querySelector('p')?.textContent ?? '';
    if (!fly || reducedMotion.matches) return;
    const from = drawer.getBoundingClientRect(), to = card.getBoundingClientRect();
    const x = from.left + from.width / 2 - to.left - to.width / 2, y = from.top - to.top - to.height / 2;
    card.getAnimations().forEach(animation => animation.cancel());
    card.animate([
      { transform: `translate(${x}px, ${y}px) scale(.3) rotate(-6deg)`, opacity: 0.2 },
      { transform: 'none', opacity: 1 }
    ], { duration: 620, easing: 'cubic-bezier(.2, .8, .2, 1)' });
  };

  card.hidden = false;
  cabinet.dataset['ready'] = '';
  for (const drawer of drawers) drawer.addEventListener('click', () => open(drawer, true));
  if (drawers[0]) open(drawers[0], false);
}
