/** The rules of version 0.1.0, measured with `get` and `sleep --elapsed-days 30`. */
const strengthen = (weight: number): number => Math.min(1, weight + 0.12 * (1 - weight));
const fade = (weight: number): number => weight * 0.75;

export function startMemory(): void {
  const strength = document.querySelector<HTMLOutputElement>('#weight');
  const verdict = document.querySelector<HTMLElement>('#verdict');
  if (!strength || !verdict) return;
  const picture = document.querySelector<HTMLElement>('.dim');
  let weight = 0.78, changes = 0;

  const show = (text: string): void => {
    strength.textContent = weight.toFixed(2);
    verdict.textContent = text;
    picture?.style.setProperty('--weight', weight.toFixed(3));
  };
  const actions: Record<string, () => void> = {
    help: () => {
      weight = strengthen(weight);
      show(changes ? 'Stronger, but its file has changed.' : 'Stronger. It comes up sooner next time.');
    },
    wait: () => {
      weight = fade(weight);
      show('A quarter weaker. Nobody needed it.');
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
