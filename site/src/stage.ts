import * as THREE from 'three/webgpu';
import { motion, reducedMotion } from './motion';
import { sceneState } from './state';

const STEEL = 0x8d97a8;
const CRIMSON = 0xdc2626;
const WHITE = 0xffffff;

/** Where the core stands while a section is on screen. */
interface Pose {
  /** Gap between the layers. */
  open: number;
  /** Camera height angle in radians, and distance. */
  lift: number;
  distance: number;
  /** Side of the screen, from -1 (left) to 1 (right). */
  side: number;
  /** Layer in the middle of the picture, or null for the whole core. */
  layer: number | null;
  light: number;
  /** Lean of the core in radians. */
  lean: number;
  /** 1 turns the crimson parts white, for the crimson section. */
  invert: number;
}

const POSES: Record<string, Pose> = {
  top: { open: 0.1, lift: 0.5, distance: 10.2, side: 0.56, layer: null, light: 1, lean: -0.24, invert: 0 },
  working: { open: 0.75, lift: 0.62, distance: 7.6, side: -0.68, layer: 0, light: 1, lean: -0.1, invert: 0 },
  hippocampus: { open: 0.75, lift: 0.14, distance: 7, side: 0.74, layer: 1, light: 0.8, lean: 0, invert: 0 },
  neocortex: { open: 0.75, lift: 0.16, distance: 6.8, side: -0.74, layer: 2, light: 0.7, lean: 0, invert: 0 },
  sleep: { open: 0, lift: 0.22, distance: 10.5, side: 0.58, layer: null, light: 0.2, lean: 0.3, invert: 0 },
  rings: { open: 0, lift: 1.12, distance: 8.6, side: -0.58, layer: 0, light: 0.5, lean: 0, invert: 1 },
  size: { open: 0.55, lift: 0.24, distance: 12.6, side: 0.56, layer: null, light: 1, lean: -0.3, invert: 0 }
};

const mix = (a: number, b: number, t: number): number => a + (b - a) * t;
const ease = (t: number): number => t * t * (3 - 2 * t);

function blend(a: Pose, b: Pose, t: number): Pose {
  return {
    open: mix(a.open, b.open, t), lift: mix(a.lift, b.lift, t), distance: mix(a.distance, b.distance, t), side: mix(a.side, b.side, t),
    layer: t < 0.5 ? a.layer : b.layer, light: mix(a.light, b.light, t), lean: mix(a.lean, b.lean, t), invert: mix(a.invert, b.invert, t)
  };
}

/** Turns a profile with sharp corners into one with a small machined bevel, so that flat faces stay flat. */
function turned(corners: readonly (readonly [number, number])[], bevel = 0.026): THREE.LatheGeometry {
  const points: THREE.Vector2[] = [];
  corners.forEach(([x, y], index) => {
    const before = corners[index - 1];
    const after = corners[index + 1];
    const here = new THREE.Vector2(x, y);
    if (!before || !after) { points.push(here); return; }
    const back = new THREE.Vector2(before[0], before[1]).sub(here);
    const ahead = new THREE.Vector2(after[0], after[1]).sub(here);
    const size = Math.min(bevel, back.length() / 4.5, ahead.length() / 4.5);
    for (const [direction, length] of [[back, 2], [back, 1], [ahead, 1], [ahead, 2]] as const) {
      points.push(here.clone().add(direction.clone().setLength(size * length)));
    }
  });
  const segments = 160;
  const geometry = new THREE.LatheGeometry(points, segments);
  // The brush marks run around the axis. Without this the GPU guesses their direction and leaves specks.
  const tangents: number[] = [];
  for (let segment = 0; segment <= segments; segment++) {
    const angle = (segment / segments) * Math.PI * 2;
    for (let point = 0; point < points.length; point++) tangents.push(Math.cos(angle), 0, -Math.sin(angle), 1);
  }
  geometry.setAttribute('tangent', new THREE.Float32BufferAttribute(tangents, 4));
  return geometry;
}

interface Layer { group: THREE.Group; height: number }

/** Thin plate: four engraved trust rings. */
function workingMemory(steel: THREE.Material): Layer {
  const height = 0.3;
  const profile: [number, number][] = [[0, 0], [1.5, 0], [1.5, height]];
  for (const radius of [1.28, 0.98, 0.68]) profile.push([radius + 0.02, height], [radius + 0.02, height - 0.06], [radius - 0.02, height - 0.06], [radius - 0.02, height]);
  profile.push([0.34, height], [0.34, height - 0.1], [0, height - 0.1]);
  const group = new THREE.Group();
  group.add(new THREE.Mesh(turned(profile), steel));
  return { group, height };
}

/** Cooling fins: thin edges that keep only what matters. */
function hippocampus(steel: THREE.Material): Layer {
  const fins = 13;
  const pitch = 0.078;
  const profile: [number, number][] = [[0, 0]];
  for (let fin = 0; fin < fins; fin++) {
    const y = fin * pitch;
    profile.push([1.5, y], [1.5, y + pitch * 0.52], [1.2, y + pitch * 0.52], [1.2, y + pitch]);
  }
  const height = fins * pitch;
  profile.pop();
  profile.pop();
  profile.push([0, height - pitch * 0.48]);
  const group = new THREE.Group();
  group.add(new THREE.Mesh(turned(profile, 0.006), steel));
  return { group, height: height - pitch * 0.48 };
}

/** A repeatable random number, so that the core looks the same on every visit. */
function seeded(seed: number): () => number {
  let value = seed;
  return () => {
    value = (value * 1664525 + 1013904223) % 4294967296;
    return value / 4294967296;
  };
}

/** Solid wall with linked memories set into it. */
function neocortex(steel: THREE.Material, glow: THREE.Material): Layer {
  const height = 1;
  const radius = 1.5;
  const group = new THREE.Group();
  group.add(new THREE.Mesh(turned([[0, 0], [radius, 0], [radius, height], [0, height]]), steel));
  const random = seeded(11);
  const at = (angle: number, y: number): THREE.Vector3 => new THREE.Vector3(Math.cos(angle) * radius, y, Math.sin(angle) * radius);
  const nodes: THREE.Vector3[] = [];
  const count = 20;
  for (let index = 0; index < count; index++) {
    // Each path runs around the wall, steps up or down at an angle, and runs on.
    const start = (index / count) * Math.PI * 2;
    const first = 0.14 + random() * 0.72;
    const second = 0.14 + random() * 0.72;
    const run = 0.1 + random() * 0.16;
    const step = Math.abs(second - first) / radius;
    const points: THREE.Vector3[] = [];
    for (let part = 0; part <= 6; part++) points.push(at(start + (run * part) / 6, first));
    for (let part = 1; part <= 6; part++) points.push(at(start + run + (step * part) / 6, mix(first, second, part / 6)));
    for (let part = 1; part <= 6; part++) points.push(at(start + run + step + (run * part) / 6, second));
    const path = new THREE.CurvePath<THREE.Vector3>();
    points.slice(1).forEach((point, place) => {
      const previous = points[place];
      if (previous) path.add(new THREE.LineCurve3(previous, point));
    });
    group.add(new THREE.Mesh(new THREE.TubeGeometry(path, 60, 0.011, 6), glow));
    nodes.push(at(start, first), at(start + run * 2 + step, second));
  }
  const studs = new THREE.InstancedMesh(new THREE.SphereGeometry(0.038, 20, 14), glow, nodes.length);
  nodes.forEach((point, index) => studs.setMatrixAt(index, new THREE.Matrix4().makeTranslation(point.x, point.y, point.z)));
  studs.frustumCulled = false;
  group.add(studs);
  return { group, height };
}

/** The heavy base. */
function sleep(steel: THREE.Material): Layer {
  const height = 1.15;
  const group = new THREE.Group();
  group.add(new THREE.Mesh(turned([[0, 0], [1.26, 0], [1.5, 0.24], [1.5, 0.78], [1.44, 0.78], [1.44, 0.84], [1.5, 0.84], [1.5, height], [0, height]]), steel));
  return { group, height };
}

/** Soft boxes around the steel, as in a product photograph. */
function studio(): THREE.Scene {
  const room = new THREE.Scene();
  room.background = new THREE.Color(0x15181f);
  const panel = (width: number, height: number, strength: number, position: [number, number, number]): void => {
    const material = new THREE.MeshBasicMaterial({ color: new THREE.Color(1, 1, 1).multiplyScalar(strength), side: THREE.DoubleSide });
    const mesh = new THREE.Mesh(new THREE.PlaneGeometry(width, height), material);
    mesh.position.set(...position);
    mesh.lookAt(0, 0, 0);
    room.add(mesh);
  };
  panel(9, 9, 5, [0, 9, 1]);
  panel(2.2, 14, 9, [-7, 1, 5]);
  panel(0.5, 14, 6, [-2.2, 1, 9]);
  panel(1.4, 14, 7, [7, 1, 5]);
  panel(0.35, 14, 4, [3.4, 1, 9]);
  panel(14, 2, 2, [0, 2, -10]);
  return room;
}

/** The sections on the page, in order, that have a pose. */
function readPose(sections: readonly HTMLElement[]): Pose {
  const middle = innerHeight / 2;
  let before: { pose: Pose; edge: number } | null = null;
  for (const section of sections) {
    const pose = POSES[section.id];
    if (!pose) continue;
    const box = section.getBoundingClientRect();
    // A section holds its pose while its middle part covers the middle of the screen.
    const hold = Math.min(box.height / 2, innerHeight * 0.34);
    const start = box.top + hold;
    const end = box.bottom - hold;
    if (middle < start) {
      if (!before) return pose;
      return blend(before.pose, pose, ease((middle - before.edge) / Math.max(1, start - before.edge)));
    }
    if (middle <= end) return pose;
    before = { pose, edge: end };
  }
  return before?.pose ?? blend(POSES['top'] as Pose, POSES['top'] as Pose, 0);
}

/** On tall screens the core has a place above the words of each section and moves with it. */
function nearestSlot(sections: readonly HTMLElement[]): { pose: Pose; id: string; middle: number; end: number } {
  let best = { pose: POSES['top'] as Pose, id: 'top', middle: 0, end: innerHeight / 2 };
  let least = Infinity;
  for (const section of sections) {
    const pose = POSES[section.id];
    if (!pose) continue;
    const box = section.getBoundingClientRect();
    // A pinned section keeps its place at the top while it is held.
    const held = section.querySelector('[data-pin]');
    const start = held ? Math.min(Math.max(box.top, 0), Math.max(box.top, box.bottom - innerHeight)) : box.top;
    const middle = start + innerHeight * (section.id === 'top' ? 0.31 : 0.27);
    const away = Math.abs(middle - innerHeight / 2);
    if (away < least) { least = away; best = { pose, id: section.id, middle, end: start + innerHeight * 0.5 }; }
  }
  return best;
}

/** Runs the scene on WebGPU, or on WebGL 2 where WebGPU is missing. */
export async function startStage(canvas: HTMLCanvasElement): Promise<void> {
  const renderer = new THREE.WebGPURenderer({ canvas, antialias: true, alpha: true });
  await renderer.init();
  renderer.toneMapping = THREE.NeutralToneMapping;
  renderer.setClearColor(0x000000, 0);

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(30, 1, 0.1, 100);
  const light = new THREE.PMREMGenerator(renderer);
  scene.environment = light.fromScene(studio(), 0.02).texture;

  const steel = new THREE.MeshPhysicalNodeMaterial({ color: STEEL, metalness: 1, roughness: 0.3, anisotropy: 0.45 });
  const crimson = new THREE.Color(CRIMSON);
  const white = new THREE.Color(WHITE);
  const glow = new THREE.MeshStandardNodeMaterial({ color: CRIMSON, emissive: CRIMSON, emissiveIntensity: 1, roughness: 0.4 });
  const signal = new THREE.MeshStandardNodeMaterial({ color: CRIMSON, emissive: CRIMSON, emissiveIntensity: 2, roughness: 0.3 });

  const core = new THREE.Group();
  const layers = [workingMemory(steel), hippocampus(steel), neocortex(steel, glow), sleep(steel)];
  for (const layer of layers) core.add(layer.group);
  const solid = layers.reduce((sum, layer) => sum + layer.height, 0);

  // The red hexagon from the app icon, in the middle of the top plate.
  const top = layers[0] as Layer;
  const gem = new THREE.Mesh(new THREE.CylinderGeometry(0.15, 0.22, 0.16, 6), signal);
  (gem.material as THREE.MeshStandardNodeMaterial).flatShading = true;
  gem.position.y = top.height - 0.03;
  top.group.add(gem);

  // One thin light in each trust ring.
  const rings = [0.34, 0.68, 0.98, 1.28].map(radius => {
    const material = new THREE.MeshStandardNodeMaterial({ color: CRIMSON, emissive: CRIMSON, emissiveIntensity: 0, roughness: 0.4 });
    const mesh = new THREE.Mesh(new THREE.TorusGeometry(radius, 0.017, 8, 160), material);
    mesh.rotation.x = Math.PI / 2;
    mesh.position.y = top.height - 0.035;
    top.group.add(mesh);
    return { material, strength: 0 };
  });

  // Filaments that join the layers. They show when the core opens.
  const wires = new THREE.InstancedMesh(new THREE.CylinderGeometry(0.014, 0.014, 1, 6), signal, 18);
  wires.frustumCulled = false;
  core.add(wires);
  const lamps = [0, 1, 2].map(() => {
    const lamp = new THREE.PointLight(CRIMSON, 0, 3, 2);
    core.add(lamp);
    return lamp;
  });
  scene.add(core);

  const sections = [...document.querySelectorAll<HTMLElement>('main > section')];
  let current = readPose(sections);
  let focus = 0;
  let turn = 0;
  let last = 0;
  let slot = '';
  /** Seconds since the reader last moved the page or the pointer. */
  let rest = 0;

  const draw = (time: number, still: boolean): void => {
    const step = Math.min(0.05, Math.max(0, time - last));
    last = time;
    rest += step;
    // Nothing may move by itself for more than 5 seconds.
    const energy = still ? 0 : Math.min(1, Math.max(0, (4 - rest) / 2));
    const tall = innerWidth < innerHeight;
    const place = tall ? nearestSlot(sections) : null;
    const wanted = place?.pose ?? readPose(sections);
    const jump = place !== null && place.id !== slot;
    slot = place?.id ?? '';
    const follow = still || jump ? 1 : 1 - Math.exp(-step * 7);
    current = { ...blend(current, wanted, follow), layer: wanted.layer };

    // Stack the layers from the top down.
    let y = (solid + current.open * 3) / 2;
    const middles: number[] = [];
    layers.forEach((layer, index) => {
      y -= layer.height;
      layer.group.position.y = y;
      middles.push(y + layer.height / 2);
      const lamp = lamps[index];
      if (lamp) {
        lamp.position.y = y - current.open / 2;
        lamp.intensity = Math.min(1, current.open * 2) * 2.2 * (1 - current.invert);
      }
      y -= current.open;
    });
    const span = solid + current.open * 3 - 0.5;
    for (let index = 0; index < wires.count; index++) {
      const angle = (index / wires.count) * Math.PI * 2;
      const radius = index % 3 === 0 ? 0.35 : 0.95;
      wires.setMatrixAt(index, new THREE.Matrix4().compose(
        new THREE.Vector3(Math.cos(angle) * radius, 0, Math.sin(angle) * radius), new THREE.Quaternion(), new THREE.Vector3(1, span, 1)));
    }
    wires.instanceMatrix.needsUpdate = true;

    turn += step * 0.12 * energy;
    focus = mix(focus, current.layer === null ? 0 : middles[current.layer] ?? 0, follow);
    core.rotation.set(motion.pointerY * 0.05, turn + motion.scroll * 5 + motion.pointerX * 0.12, current.lean);

    const distance = tall ? Math.max(12.5, current.distance * 1.72) : current.distance * Math.max(1, 1.68 / (innerWidth / innerHeight));
    camera.position.set(0, focus + Math.sin(current.lift) * distance, Math.cos(current.lift) * distance);
    camera.lookAt(0, focus, 0);
    // Move the picture, not the core, so that the perspective stays straight.
    const shiftX = tall ? 0 : -current.side * innerWidth * 0.44;
    const shiftY = place ? innerHeight / 2 - place.middle : 0;
    canvas.style.setProperty('--cut', place ? `${place.end}px` : '200%');
    camera.setViewOffset(innerWidth, innerHeight, shiftX, shiftY, innerWidth, innerHeight);

    scene.environmentIntensity = current.light;
    const color = crimson.clone().lerp(white, current.invert);
    const breath = 0.85 + Math.sin(turn * 8) * 0.15;
    for (const material of [glow, signal]) { material.color.copy(color).multiplyScalar(0.25); material.emissive.copy(color); }
    signal.emissiveIntensity = 0.95 * breath;
    glow.emissiveIntensity = mix(0.05, 1.5, sceneState.weight) * (current.light < 0.3 ? breath : 1);
    rings.forEach((ring, index) => {
      const shine = sceneState.ring === index ? 1.2 : current.invert * (sceneState.ring === null ? 0.7 : 0);
      ring.strength = mix(ring.strength, shine, follow);
      ring.material.color.copy(color).multiplyScalar(0.15);
      ring.material.emissive.copy(color);
      ring.material.emissiveIntensity = ring.strength;
    });
    renderer.render(scene, camera);
  };

  const resize = (): void => {
    renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
    renderer.setSize(innerWidth, innerHeight, false);
    camera.aspect = innerWidth / innerHeight;
    camera.updateProjectionMatrix();
  };
  /** Frames still to draw with reduced motion. A few, so that the scroll position and the steel are both ready. */
  let due = 3;
  const wake = (): void => { rest = 0; due = 3; };
  // The renderer updates its camera only inside its own loop, so the loop also runs with reduced motion.
  const run = (): void => {
    wake();
    void renderer.setAnimationLoop(document.hidden ? null : (time: number) => {
      if (!reducedMotion.matches) draw(time / 1000, false);
      else if (due > 0) { due--; draw(time / 1000, true); }
    });
  };
  resize();
  addEventListener('resize', () => { resize(); wake(); });
  addEventListener('scroll', wake, { passive: true });
  addEventListener('pointermove', wake, { passive: true });
  addEventListener('click', wake);
  document.addEventListener('visibilitychange', run);
  reducedMotion.addEventListener('change', run);
  run();
  canvas.dataset['ready'] = '';
}
