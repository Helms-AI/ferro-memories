import '@fontsource/syne/700.css';
import '@fontsource/ibm-plex-mono/400.css';
import './tokens.css';
import './base.css';
import './site.css';
import { startMotion } from './motion';
import { startMemory } from './memory';
import { startNoise } from './noise';
import { startRings } from './rings';

startNoise();
startMemory();
startRings();
startMotion();

const canvas = document.querySelector<HTMLCanvasElement>('#stage');
// The words do not wait for the 3D code.
if (canvas) import('./stage').then(({ startStage }) => startStage(canvas)).catch((error: unknown) => {
  canvas.hidden = true;
  document.documentElement.dataset['still'] = '';
  console.error('The 3D scene did not start', error);
});
