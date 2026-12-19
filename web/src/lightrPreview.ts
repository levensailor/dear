import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';
import { bodyHex, trim, type BodyColor } from './lightr.ts';

export type LighterPose = { yaw: number; pitch: number; distance: number };
export const startingPose: LighterPose = { yaw: 0.42, pitch: 0.14, distance: 6.3 };

const radius = 0.33;
const fillet = 0.058;
const filletSteps = 6;
const perimeter = trim.width / 300;
const halfStraight = (perimeter - 2 * Math.PI * radius) / 4;
const height = trim.height / 300;

type Sample = { x: number; z: number; nx: number; nz: number; u: number };

function perimeterSamples(arcSteps = 32): Sample[] {
  const points: Sample[] = [];
  const add = (x: number, z: number, nx: number, nz: number, distance: number) => {
    points.push({ x, z, nx, nz, u: distance / perimeter });
  };
  const s = halfStraight;
  const r = radius;
  const arc = Math.PI * r;
  add(0, -r, 0, -1, 0);
  for (let i = 0; i <= arcSteps; i += 1) {
    const fraction = i / arcSteps;
    const theta = fraction * Math.PI;
    add(-s - r * Math.sin(theta), -r * Math.cos(theta), -Math.sin(theta), -Math.cos(theta), s + arc * fraction);
  }
  for (let i = 0; i <= arcSteps; i += 1) {
    const fraction = i / arcSteps;
    const theta = fraction * Math.PI;
    add(s + r * Math.sin(theta), r * Math.cos(theta), Math.sin(theta), Math.cos(theta), 3 * s + arc * (1 + fraction));
  }
  add(0, -r, 0, -1, perimeter);
  return points;
}

function profileAt(y: number) {
  if (y < fillet) {
    const dy = fillet - y;
    const horiz = Math.sqrt(Math.max(0, fillet * fillet - dy * dy));
    return { shrink: fillet - horiz, ny: -dy / fillet, side: horiz / fillet };
  }
  if (y > height - fillet) {
    const dy = y - (height - fillet);
    const horiz = Math.sqrt(Math.max(0, fillet * fillet - dy * dy));
    return { shrink: fillet - horiz, ny: dy / fillet, side: horiz / fillet };
  }
  return { shrink: 0, ny: 0, side: 1 };
}

function bodyHeights() {
  const ys: number[] = [];
  for (let i = 0; i <= filletSteps; i += 1) ys.push((fillet * i) / filletSteps);
  ys.push(height - fillet);
  for (let i = 1; i <= filletSteps; i += 1) ys.push(height - fillet + (fillet * i) / filletSteps);
  return ys;
}

function bodyGeometry() {
  const ring = perimeterSamples();
  const heights = bodyHeights();
  const positions: number[] = [];
  const normals: number[] = [];
  const uvs: number[] = [];
  const indices: number[] = [];
  for (const y of heights) {
    const profile = profileAt(y);
    for (const sample of ring) {
      positions.push(sample.x - sample.nx * profile.shrink, y, sample.z - sample.nz * profile.shrink);
      normals.push(sample.nx * profile.side, profile.ny, sample.nz * profile.side);
      uvs.push(sample.u, 1 - y / height);
    }
  }
  for (let row = 0; row < heights.length - 1; row += 1) {
    for (let i = 0; i < ring.length - 1; i += 1) {
      const a = row * ring.length + i;
      const b = a + ring.length;
      indices.push(a, a + 1, b, a + 1, b + 1, b);
    }
  }
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geometry.setAttribute('normal', new THREE.Float32BufferAttribute(normals, 3));
  geometry.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  geometry.setIndex(indices);
  return geometry;
}

function capGeometry() {
  const ring = perimeterSamples();
  const positions: number[] = [];
  const normals: number[] = [];
  const indices: number[] = [];
  for (const [y, up] of [[0, -1], [height, 1]] as const) {
    const profile = profileAt(y);
    const center = positions.length / 3;
    positions.push(0, y, 0);
    normals.push(0, up, 0);
    for (const sample of ring) {
      positions.push(sample.x - sample.nx * profile.shrink, y, sample.z - sample.nz * profile.shrink);
      normals.push(0, up, 0);
    }
    for (let i = 1; i < ring.length; i += 1) {
      const a = center + i;
      if (up > 0) indices.push(center, a, a + 1);
      else indices.push(center, a + 1, a);
    }
  }
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geometry.setAttribute('normal', new THREE.Float32BufferAttribute(normals, 3));
  geometry.setIndex(indices);
  return geometry;
}

function plastic(color: string, roughness: number, metalness = 0) {
  return new THREE.MeshStandardMaterial({ color, roughness, metalness });
}

function wrapMaterial() {
  return new THREE.MeshStandardMaterial({ color: '#ffffff', roughness: 0.38, metalness: 0 });
}

function roundedBox(width: number, heightPx: number, depth: number, radius: number) {
  return new RoundedBoxGeometry(width, heightPx, depth, 3, radius);
}

function addHardware(root: THREE.Group, button: THREE.MeshStandardMaterial) {
  const steel = plastic('#b8b8b8', 0.29, 0.62);
  const wheelMetal = plastic('#575757', 0.39, 0.56);
  const dark = plastic('#171717', 0.55);
  const add = (geometry: THREE.BufferGeometry, material: THREE.Material, x: number, y: number, z: number) => {
    const mesh = new THREE.Mesh(geometry, material);
    mesh.position.set(x, y, z);
    root.add(mesh);
    return mesh;
  };
  const top = height;
  add(roundedBox(0.86, 0.085, 0.46, 0.04), dark, 0, top + 0.034, 0);
  add(roundedBox(0.52, 0.44, 0.51, 0.105), steel, -0.174, top + 0.26, 0);
  for (const side of [-1, 1]) {
    for (let step = 0; step < 3; step += 1) {
      add(roundedBox(0.049, 0.12, 0.008, 0.003), dark, -0.29 + step * 0.11, top + 0.30, side * 0.255);
    }
    add(roundedBox(0.22, 0.095, 0.105, 0.025), button, 0.20, top + 0.23, side * 0.13);
  }
  add(roundedBox(0.14, 0.11, 0.36, 0.035), button, 0.35, top + 0.21, 0);
  const wheel = add(new THREE.CylinderGeometry(0.125, 0.125, 0.205, 40), wheelMetal, 0.13, top + 0.41, 0);
  wheel.rotation.z = Math.PI / 2;
  for (let step = 0; step < 20; step += 1) {
    const theta = step * 2 * Math.PI / 20;
    const tooth = add(roundedBox(0.202, 0.016, 0.025, 0.002), steel, 0.13, top + 0.41 + 0.125 * Math.cos(theta), 0.125 * Math.sin(theta));
    tooth.rotation.x = theta;
  }
}

export type LighterHandle = {
  resize: (width: number, height: number) => void;
  setPose: (pose: LighterPose) => void;
  setShell: (color: BodyColor) => void;
  setWrap: (source: HTMLCanvasElement) => void;
  inspect: (clientX: number, clientY: number) => [number, number] | null;
  dispose: () => void;
};

export function mountLighter(canvas: HTMLCanvasElement): LighterHandle {
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: false });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  const scene = new THREE.Scene();
  scene.background = new THREE.Color('#181b21');
  const vinyl = wrapMaterial();
  vinyl.map = null;
  const wrap = new THREE.Mesh(bodyGeometry(), vinyl);
  scene.add(wrap);
  const shell = plastic(bodyHex.red, 0.41);
  scene.add(new THREE.Mesh(capGeometry(), shell));
  const button = plastic(bodyHex.red, 0.43);
  const hardware = new THREE.Group();
  addHardware(hardware, button);
  scene.add(hardware);
  scene.add(new THREE.AmbientLight(0xffffff, 1.05));
  const key = new THREE.DirectionalLight(0xffffff, 0.55);
  key.position.set(3, 5, 6);
  scene.add(key);
  const fill = new THREE.DirectionalLight(0xffffff, 0.55);
  fill.position.set(-3, 4, -4);
  scene.add(fill);
  const rim = new THREE.DirectionalLight(0xffffff, 0.22);
  rim.position.set(-5, 0, 2);
  scene.add(rim);
  renderer.toneMapping = THREE.NoToneMapping;
  const camera = new THREE.PerspectiveCamera(39, 1, 0.02, 40);
  const raycaster = new THREE.Raycaster();
  const pointer = new THREE.Vector2();
  let texture: THREE.CanvasTexture | null = null;

  const look = (pose: LighterPose) => {
    const target = new THREE.Vector3(0, 1.58, 0);
    const horizontal = pose.distance * Math.cos(pose.pitch);
    camera.position.set(horizontal * Math.sin(pose.yaw), target.y + pose.distance * Math.sin(pose.pitch), horizontal * Math.cos(pose.yaw));
    camera.up.set(0, 1, 0);
    camera.lookAt(target);
  };
  look(startingPose);

  const draw = () => renderer.render(scene, camera);

  return {
    resize(width, heightPx) {
      const w = Math.max(1, width);
      const h = Math.max(1, heightPx);
      renderer.setSize(w, h, false);
      camera.aspect = w / h;
      camera.updateProjectionMatrix();
      draw();
    },
    setPose(pose) {
      look(pose);
      draw();
    },
    setShell(color) {
      shell.color.set(bodyHex[color]);
      button.color.set(bodyHex[color]);
      draw();
    },
    setWrap(source) {
      if (!texture) {
        texture = new THREE.CanvasTexture(source);
        texture.colorSpace = THREE.SRGBColorSpace;
        texture.flipY = true;
        texture.wrapS = THREE.ClampToEdgeWrapping;
        texture.wrapT = THREE.ClampToEdgeWrapping;
        vinyl.map = texture;
        vinyl.needsUpdate = true;
      } else {
        texture.image = source;
        texture.needsUpdate = true;
      }
      draw();
    },
    inspect(clientX, clientY) {
      const box = canvas.getBoundingClientRect();
      pointer.x = ((clientX - box.left) / box.width) * 2 - 1;
      pointer.y = -((clientY - box.top) / box.height) * 2 + 1;
      raycaster.setFromCamera(pointer, camera);
      const hit = raycaster.intersectObject(wrap, false)[0];
      if (!hit?.uv) return null;
      return [hit.uv.x * trim.width, (1 - hit.uv.y) * trim.height];
    },
    dispose() {
      texture?.dispose();
      renderer.dispose();
    },
  };
}
