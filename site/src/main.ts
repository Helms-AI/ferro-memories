import './fonts';
import './tokens.css';
import './base.css';
import './site.css';
import { startCopy } from './copy';
import { startInstall } from './install';
import { startMemory } from './memory';
import { startMotion } from './motion';
import { startNoise } from './noise';
import { startRings } from './rings';

startNoise();
startMemory();
startRings();
startMotion();
startCopy();
startInstall();

const canvas = document.querySelector<HTMLCanvasElement>('#stage');
// The words do not wait for the 3D code.
if (canvas) import('./stage').then(({ startStage }) => startStage(canvas)).catch((error: unknown) => {
  canvas.hidden = true;
  document.documentElement.dataset['still'] = '';
  console.error('The 3D scene did not start', error);
});
