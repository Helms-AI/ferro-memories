import { sceneState } from './state';

/** The product's own rules: docs/ARCHITECTURE.md, "Synaptic Plasticity & Freshness Model". */
const strengthen = (weight: number): number => Math.min(1, weight + 0.12 * (1 - weight));
const HALF_LIFE_DAYS = 90;
const fade = (weight: number, days: number): number => weight * 0.5 ** (days / HALF_LIFE_DAYS);

export function startMemory(): void {
  const strength = document.querySelector<HTMLOutputElement>('#strength');
  const verdict = document.querySelector<HTMLElement>('#verdict');
  if (!strength || !verdict) return;
  let changes = 0;

  const show = (text: string): void => {
    strength.textContent = sceneState.weight.toFixed(2);
    verdict.textContent = text;
  };
  const actions: Record<string, () => void> = {
    help: () => {
      sceneState.weight = strengthen(sceneState.weight);
      show(changes ? 'Stronger, but its file has changed.' : 'Stronger. It comes up sooner next time.');
    },
    wait: () => {
      sceneState.weight = fade(sceneState.weight, HALF_LIFE_DAYS);
      show('Half as strong. Nobody needed it.');
    },
    edit: () => {
      changes += 1;
      show(`Drifted. Its file changed ${changes === 1 ? 'once' : `${changes} times`} since.`);
    }
  };
  document.querySelectorAll<HTMLButtonElement>('[data-do]').forEach(button => {
    button.addEventListener('click', () => actions[button.dataset['do'] ?? '']?.());
  });
}
