import { sceneState } from './state';

/** Lights the ring that the reader points at. */
export function startRings(): void {
  document.querySelectorAll<HTMLElement>('[data-ring]').forEach(item => {
    const ring = Number(item.dataset['ring']);
    const enter = (): void => { sceneState.ring = ring; };
    const leave = (): void => { if (sceneState.ring === ring) sceneState.ring = null; };
    item.addEventListener('pointerenter', enter);
    item.addEventListener('pointerleave', leave);
    item.addEventListener('focusin', enter);
    item.addEventListener('focusout', leave);
  });
}
