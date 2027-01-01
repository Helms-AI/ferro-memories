import './fonts';
import './tokens.css';
import './base.css';
import './site.css';
import { startCopy } from './copy';
import { startDrawers } from './drawers';
import { startInstall } from './install';
import { startMemory } from './memory';
import { startMotion } from './motion';
import { startNoise } from './noise';

startNoise();
startDrawers();
startMemory();
startMotion();
startCopy();
startInstall();
