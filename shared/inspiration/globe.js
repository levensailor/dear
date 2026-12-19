/* Inspiration globe. Classic script. Expects THREE. Mount with DearInspiration.mount. */
(function () {
  const KINDS = {
    text: { label: 'text', prompt: 'a line', color: '#8ea2d4' },
    clip: { label: 'clip', prompt: 'a link', color: '#e2a84a' },
    audio: { label: 'audio', prompt: 'a song idea', color: '#b39af2' },
    emotion: { label: 'emotion', prompt: 'a feeling', color: '#e07a9a' },
    about: { label: 'about', prompt: 'what is it about', color: '#7dcaa0' },
    irony: { label: 'irony', prompt: 'how it turns', color: '#e39a62' },
    audience: { label: 'audience', prompt: 'how it hits', color: '#6ec9d6' },
    vibe: { label: 'vibe', prompt: 'the marketable vibe', color: '#e4c56a' },
  };
  const KIND_ORDER = ['text', 'clip', 'audio', 'emotion', 'about', 'irony', 'audience', 'vibe'];
  const EMOTIONS = ['#e07a9a', '#e08a4f', '#e4c56a', '#7dcaa0', '#6ec9d6', '#8ea2d4', '#b39af2', '#f4f1ea'];
  const R = 2.15, DISC = 0.17, LIFT = 0.045, MIN_S = 0.55, MAX_S = 2.4;
  const CLICK = 5, SNAP = 28, PHI = 0.06, RING = 168;
  const LINE = '#d5dce8', HOT = '#f7f9fc';

  function clamp(n, a, b) { return Math.min(b, Math.max(a, n)); }
  function toCart(theta, phi, radius) {
    const s = Math.sin(phi);
    return [radius * s * Math.cos(theta), radius * Math.cos(phi), radius * s * Math.sin(theta)];
  }
  function toSph(x, y, z) {
    const radius = Math.hypot(x, y, z) || 1;
    return { theta: Math.atan2(z, x), phi: clamp(Math.acos(clamp(y / radius, -1, 1)), PHI, Math.PI - PHI) };
  }
  function center(e) { return toCart(e.theta, e.phi, R + LIFT); }
  function scaleR(scale) { return DISC * scale; }
  function norm(a) { const n = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / n, a[1] / n, a[2] / n]; }
  function sub(a, b) { return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]; }
  function add(a, b) { return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]; }
  function mul(a, s) { return [a[0] * s, a[1] * s, a[2] * s]; }
  function facing(c, cam) { const n = norm(c), d = norm(sub(cam, c)); return n[0] * d[0] + n[1] * d[1] + n[2] * d[2] > 0.08; }
  function rimToward(from, to, radius) { return add(from, mul(norm(sub(to, from)), radius)); }
  function liftMid(a, b) {
    const mid = mul(add(a, b), 0.5);
    const lift = 0.16 + Math.hypot(b[0] - a[0], b[1] - a[1], b[2] - a[2]) * 0.07;
    const outward = Math.hypot(mid[0], mid[1], mid[2]) > 0.35 ? norm(mid) : [0, 1, 0];
    return add(mid, mul(outward, lift));
  }
  function samePair(a, b, c, d) { return (a === c && b === d) || (a === d && b === c); }
  function uid() { return crypto.randomUUID(); }

  function parseUrl(value) {
    const trimmed = String(value || '').trim();
    if (!trimmed || /\s/.test(trimmed)) return null;
    const withProtocol = /^https?:\/\//i.test(trimmed) ? trimmed : 'https://' + trimmed;
    try {
      const url = new URL(withProtocol);
      if (url.protocol !== 'http:' && url.protocol !== 'https:') return null;
      if (!url.hostname.includes('.')) return null;
      return url.toString();
    } catch (e) { return null; }
  }
  function isVideoUrl(url) {
    try {
      const parsed = new URL(url);
      return /(^|\.)((youtube\.com)|(youtu\.be)|(vimeo\.com)|(tiktok\.com)|(dailymotion\.com)|(twitch\.tv))$/i.test(parsed.hostname) || /\.(mp4|webm|mov|ogv)(\?|#|$)/i.test(parsed.pathname);
    } catch (e) { return false; }
  }
  function hostOf(url) {
    try { return new URL(url).host.replace(/^www\./, ''); } catch (e) { return url; }
  }

  async function fitImage(file) {
    if (!file || (file.type && !file.type.startsWith('image/'))) return null;
    let bitmap;
    try { bitmap = await createImageBitmap(file); } catch (e) { return null; }
    const canvas = document.createElement('canvas');
    canvas.width = 512; canvas.height = 512;
    const ctx = canvas.getContext('2d');
    if (!ctx) { bitmap.close(); return null; }
    const scale = Math.max(512 / bitmap.width, 512 / bitmap.height);
    const w = bitmap.width * scale, h = bitmap.height * scale;
    ctx.beginPath();
    ctx.arc(256, 256, 256, 0, Math.PI * 2);
    ctx.clip();
    ctx.drawImage(bitmap, (512 - w) / 2, (512 - h) / 2, w, h);
    bitmap.close();
    return await new Promise(function (resolve) { canvas.toBlob(resolve, 'image/png'); });
  }

  function blobUrl(dataUrl) { return dataUrl || ''; }

  window.DearInspiration = {
    mount: function (host, options) {
      const THREE = window.THREE;
      if (!THREE) throw new Error('THREE missing');
      let board = options.board || { entities: [], edges: [], media: {} };
      const onChange = options.onChange || function () {};
      let selected = null, hovered = null, hotRim = null, placement = null, assign = null, link = null, ghost = null;
      let grabbing = false, yaw = 0, pitch = 0, radius = 7.43, vy = 0, vp = 0;
      const textures = {};

      host.classList.add('insp-stage');
      host.innerHTML = '';
      const canvasHost = document.createElement('div');
      canvasHost.className = 'insp-globe';
      const vignette = document.createElement('div');
      vignette.className = 'insp-vignette';
      const word = document.createElement('p');
      word.className = 'insp-word';
      word.textContent = 'Inspiration';
      const hint = document.createElement('p');
      hint.className = 'insp-hint';
      hint.textContent = 'Click the globe.';
      const labels = document.createElement('div');
      labels.className = 'insp-labels';
      const ui = document.createElement('div');
      ui.className = 'insp-ui';
      host.append(canvasHost, vignette, labels, word, hint, ui);

      const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false });
      renderer.setPixelRatio(Math.min(devicePixelRatio || 1, 2));
      renderer.setClearColor('#07080c');
      renderer.outputColorSpace = THREE.SRGBColorSpace;
      canvasHost.appendChild(renderer.domElement);
      const scene = new THREE.Scene();
      const camera = new THREE.PerspectiveCamera(42, 1, 0.1, 50);
      const material = new THREE.ShaderMaterial({
        uniforms: { uBase: { value: new THREE.Color('#0c0e14') }, uRim: { value: new THREE.Color('#9aadc8') } },
        vertexShader: 'varying vec3 vNormal; varying vec3 vWorld; void main(){ vec4 world = modelMatrix * vec4(position,1.0); vWorld = world.xyz; vNormal = normalize(mat3(modelMatrix)*normal); gl_Position = projectionMatrix * viewMatrix * world; }',
        fragmentShader: 'uniform vec3 uBase; uniform vec3 uRim; varying vec3 vNormal; varying vec3 vWorld; void main(){ vec3 normal = normalize(vNormal); vec3 viewDir = normalize(cameraPosition - vWorld); float fres = pow(1.0 - max(dot(normal, viewDir), 0.0), 2.15); float body = pow(max(dot(normal, normalize(vec3(-0.25, 0.75, 0.35))), 0.0), 1.6); vec3 color = uBase + vec3(0.035, 0.04, 0.055) * body; color = mix(color, uRim, fres * 0.78); gl_FragColor = vec4(color, 1.0); }',
      });
      const globe = new THREE.Mesh(new THREE.SphereGeometry(R, 96, 96), material);
      globe.userData.pick = 'sphere';
      scene.add(globe);
      const nodes = new THREE.Group();
      scene.add(nodes);
      const lines = new THREE.Group();
      scene.add(lines);

      function camPos() { return [camera.position.x, camera.position.y, camera.position.z]; }
      function fitRadius() {
        const pad = 1.34;
        const half = (camera.fov * Math.PI) / 360;
        const vertical = (R * pad) / Math.tan(half);
        const horizontal = vertical / Math.max(camera.aspect, 0.001);
        return Math.max(vertical, horizontal);
      }
      function placeCamera() {
        camera.position.set(radius * Math.cos(pitch) * Math.sin(yaw), radius * Math.sin(pitch), radius * Math.cos(pitch) * Math.cos(yaw));
        camera.lookAt(0, 0, 0);
      }
      function resize() {
        const w = host.clientWidth || 1, h = host.clientHeight || 1;
        renderer.setSize(w, h, true);
        renderer.domElement.style.width = '100%';
        renderer.domElement.style.height = '100%';
        camera.aspect = w / h;
        camera.updateProjectionMatrix();
        radius = fitRadius();
      }
      function save() { onChange(board); }
      function entity(id) { return board.entities.find(function (e) { return e.id === id; }); }

      function textureFor(url, fallback) {
        if (!url) return null;
        if (textures[url]) return textures[url];
        const tex = new THREE.Texture();
        const img = new Image();
        img.onload = function () { tex.image = img; tex.needsUpdate = true; tex.colorSpace = THREE.SRGBColorSpace; };
        img.src = url;
        textures[url] = tex;
        return tex;
      }

      function rebuild() {
        while (nodes.children.length) {
          const child = nodes.children.pop();
          child.traverse(function (obj) { if (obj.geometry) obj.geometry.dispose(); });
        }
        board.entities.forEach(function (item) {
          const group = new THREE.Group();
          const c = center(item);
          group.position.set(c[0], c[1], c[2]);
          group.userData.id = item.id;
          const color = item.kind === 'emotion' && item.color ? item.color : (KINDS[item.kind] || KINDS.text).color;
          const picture = (item.imageId && board.media[item.imageId]) || (item.clipType === 'image' && item.blobId && board.media[item.blobId]) || '';
          const disc = new THREE.Mesh(new THREE.CircleGeometry(DISC, 56), new THREE.MeshBasicMaterial({ color: picture ? '#ffffff' : color, map: picture ? textureFor(picture) : null, toneMapped: false, depthTest: false }));
          disc.userData.pick = 'body';
          disc.userData.id = item.id;
          disc.renderOrder = 2;
          const ring = new THREE.Mesh(new THREE.RingGeometry(DISC, DISC + 0.02, 64), new THREE.MeshBasicMaterial({ color: LINE, transparent: true, opacity: 0.28, depthWrite: false, depthTest: false, toneMapped: false }));
          ring.userData.ring = true;
          ring.renderOrder = 3;
          const rim = new THREE.Mesh(new THREE.RingGeometry(DISC * 0.72, DISC + 0.11, 64), new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, depthWrite: false, depthTest: false }));
          rim.userData.pick = 'rim';
          rim.userData.id = item.id;
          rim.renderOrder = 3;
          const bill = new THREE.Group();
          bill.add(disc, ring, rim);
          bill.scale.setScalar(item.scale);
          group.add(bill);
          group.userData.bill = bill;
          group.userData.ring = ring;
          nodes.add(group);
        });
        hint.style.display = board.entities.length || placement ? 'none' : 'block';
      }

      function tube(start, end, rad, color, opacity) {
        const a = new THREE.Vector3(start[0], start[1], start[2]);
        const b = new THREE.Vector3(end[0], end[1], end[2]);
        if (a.distanceTo(b) < 0.025) return null;
        const mid = liftMid(start, end);
        const curve = new THREE.QuadraticBezierCurve3(a, new THREE.Vector3(mid[0], mid[1], mid[2]), b);
        const mesh = new THREE.Mesh(new THREE.TubeGeometry(curve, 24, rad, 5, false), new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: opacity, depthWrite: false }));
        mesh.renderOrder = 1;
        return mesh;
      }

      function rebuildLines() {
        while (lines.children.length) {
          const child = lines.children.pop();
          if (child.geometry) child.geometry.dispose();
        }
        board.edges.forEach(function (edge) {
          const from = entity(edge.a), to = entity(edge.b);
          if (!from || !to) return;
          const a = center(from), b = center(to);
          const mesh = tube(rimToward(a, b, scaleR(from.scale)), rimToward(b, a, scaleR(to.scale)), 0.007, LINE, 0.82);
          if (mesh) lines.add(mesh);
        });
        if (link) {
          const from = entity(link.fromId);
          if (from) {
            const fromCenter = center(from);
            const target = link.snappedId ? entity(link.snappedId) : null;
            const end = target ? rimToward(center(target), fromCenter, scaleR(target.scale)) : link.end;
            const start = rimToward(fromCenter, end, scaleR(from.scale));
            const mesh = tube(start, end, target ? 0.011 : 0.007, target ? HOT : LINE, target ? 1 : 0.7);
            if (mesh) lines.add(mesh);
          }
        }
        if (ghost) {
          const mesh = tube(ghost.start, ghost.end, 0.007, LINE, 1);
          if (mesh) { mesh.userData.ghost = true; lines.add(mesh); }
        }
      }

      function project(pos) {
        const v = new THREE.Vector3(pos[0], pos[1], pos[2]).project(camera);
        if (v.z > 1) return null;
        const rect = renderer.domElement.getBoundingClientRect();
        return { x: rect.left + ((v.x + 1) / 2) * rect.width, y: rect.top + ((1 - v.y) / 2) * rect.height };
      }

      function drawLabels() {
        const cam = camPos();
        const rect = renderer.domElement.getBoundingClientRect();
        labels.innerHTML = '';
        board.entities.forEach(function (item) {
          const c = center(item);
          if (!facing(c, cam)) return;
          const screen = project(c);
          if (!screen) return;
          const node = document.createElement('div');
          node.className = 'insp-copy';
          const dist = Math.hypot(camera.position.x - c[0], camera.position.y - c[1], camera.position.z - c[2]);
          const fov = (camera.fov * Math.PI) / 360;
          const radiusPx = (DISC * item.scale * rect.height) / (2 * Math.max(dist, 0.001) * Math.tan(fov));
          node.style.transform = 'translate(-50%, 0) translate(' + (screen.x - rect.left) + 'px, ' + (screen.y - rect.top + radiusPx + 8) + 'px)';
          const kind = document.createElement('span');
          kind.className = 'insp-kind';
          kind.textContent = (KINDS[item.kind] || KINDS.text).label;
          const title = document.createElement('span');
          title.className = 'insp-title';
          title.textContent = item.title;
          node.append(kind, title);
          const media = item.blobId && board.media[item.blobId];
          if (selected === item.id && media && item.kind === 'audio') {
            const audio = document.createElement('audio');
            audio.controls = true;
            audio.src = media;
            audio.className = 'insp-media';
            node.appendChild(audio);
          } else if (selected === item.id && media && item.clipType === 'video') {
            const video = document.createElement('video');
            video.controls = true;
            video.playsInline = true;
            video.src = media;
            video.className = 'insp-media video';
            node.appendChild(video);
          }
          labels.appendChild(node);
        });
      }

      function closeMenus() { placement = null; assign = null; ui.innerHTML = ''; }

      function showRing(x, y) {
        ui.innerHTML = '';
        const scrim = document.createElement('div');
        scrim.className = 'insp-scrim';
        const opened = performance.now();
        scrim.onclick = function () { if (performance.now() - opened > 280) closeMenus(); };
        const origin = document.createElement('div');
        const wide = host.clientWidth >= 760;
        origin.className = wide ? 'insp-origin' : 'insp-origin stack';
        if (wide) { origin.style.left = clamp(x, 230, host.clientWidth - 230) + 'px'; origin.style.top = clamp(y, 230, host.clientHeight - 230) + 'px'; }
        KIND_ORDER.forEach(function (kind, index) {
          const button = document.createElement('button');
          button.type = 'button';
          button.className = 'insp-seed';
          button.style.setProperty('--seed', KINDS[kind].color);
          if (wide) {
            const angle = (index / KIND_ORDER.length) * Math.PI * 2 - Math.PI / 2;
            button.style.transform = 'translate(-50%, -50%) translate(' + (Math.cos(angle) * RING) + 'px, ' + (Math.sin(angle) * RING) + 'px)';
          }
          button.innerHTML = '<i style="background:' + KINDS[kind].color + '"></i>' + KINDS[kind].label;
          button.onclick = function () { chooseKind(kind); };
          origin.appendChild(button);
        });
        ui.append(scrim, origin);
      }

      function card(kind, note) {
        ui.innerHTML = '';
        const scrim = document.createElement('div');
        scrim.className = 'insp-scrim';
        scrim.onclick = closeMenus;
        const origin = document.createElement('div');
        origin.className = 'insp-origin';
        origin.style.left = '50%';
        origin.style.top = '50%';
        const form = document.createElement('form');
        form.className = 'insp-card';
        form.innerHTML = '<p class="insp-card-kind">' + KINDS[kind].label + '</p>';
        if (note) {
          const quiet = document.createElement('p');
          quiet.className = 'insp-quiet';
          quiet.textContent = note;
          form.appendChild(quiet);
        }
        const input = document.createElement('input');
        input.placeholder = KINDS[kind].prompt;
        input.setAttribute('aria-label', KINDS[kind].prompt);
        form.appendChild(input);
        let color = EMOTIONS[0];
        if (kind === 'emotion') {
          const row = document.createElement('div');
          row.className = 'insp-swatches';
          EMOTIONS.forEach(function (swatch) {
            const b = document.createElement('button');
            b.type = 'button';
            b.className = 'insp-swatch' + (swatch === color ? ' on' : '');
            b.style.background = swatch;
            b.onclick = function () { color = swatch; row.querySelectorAll('button').forEach(function (el) { el.classList.toggle('on', el === b); }); };
            row.appendChild(b);
          });
          form.appendChild(row);
        }
        if (kind === 'audio' || kind === 'clip') {
          const label = document.createElement('label');
          label.className = 'insp-file';
          label.textContent = kind === 'audio' ? 'or an audio file' : 'or a file';
          const file = document.createElement('input');
          file.type = 'file';
          file.accept = kind === 'audio' ? 'audio/*' : 'image/*,video/*';
          file.onchange = function () { if (file.files && file.files[0]) placeFile(kind, file.files[0], input.value); };
          label.appendChild(file);
          form.appendChild(label);
        }
        const place = document.createElement('button');
        place.className = 'insp-place';
        place.type = 'submit';
        place.textContent = 'place';
        form.appendChild(place);
        form.onsubmit = function (event) {
          event.preventDefault();
          const title = input.value.trim();
          if (!title || !placement) return;
          if (kind === 'clip') {
            const url = parseUrl(title);
            if (!url) return;
            addEntity({ id: uid(), kind: 'clip', theta: placement.theta, phi: placement.phi, scale: 1, title: hostOf(url), body: url, clipType: isVideoUrl(url) ? 'video' : 'link' });
            return;
          }
          addEntity({ id: uid(), kind: kind, theta: placement.theta, phi: placement.phi, scale: 1, title: title, color: kind === 'emotion' ? color : undefined });
        };
        origin.appendChild(form);
        ui.append(scrim, origin);
        input.focus();
      }

      async function chooseKind(kind) {
        if (!placement) return;
        if (kind !== 'clip') { card(kind); return; }
        card('clip', 'Reading the clipboard.');
        try {
          if (navigator.clipboard && navigator.clipboard.read) {
            const items = await navigator.clipboard.read();
            for (const item of items) {
              const imageType = item.types.find(function (type) { return type.startsWith('image/'); });
              if (imageType) { await placeBlob('clip', await item.getType(imageType), 'image', 'image'); return; }
              const videoType = item.types.find(function (type) { return type.startsWith('video/'); });
              if (videoType) { await placeBlob('clip', await item.getType(videoType), 'video', 'video'); return; }
            }
          }
          const text = navigator.clipboard ? (await navigator.clipboard.readText()).trim() : '';
          const url = parseUrl(text);
          if (url && placement) {
            addEntity({ id: uid(), kind: 'clip', theta: placement.theta, phi: placement.phi, scale: 1, title: hostOf(url), body: url, clipType: isVideoUrl(url) ? 'video' : 'link' });
            return;
          }
        } catch (e) { /* the card asks for a link or a file */ }
        card('clip', 'Paste a link or choose a file.');
      }

      function readData(blob) {
        return new Promise(function (resolve, reject) {
          const reader = new FileReader();
          reader.onload = function () { resolve(String(reader.result || '')); };
          reader.onerror = reject;
          reader.readAsDataURL(blob);
        });
      }

      async function placeBlob(kind, blob, clipType, title) {
        if (!placement) return;
        if (blob.size > 400000) { card(kind); return; }
        const id = uid();
        board.media[id] = await readData(blob);
        addEntity({ id: uid(), kind: kind, theta: placement.theta, phi: placement.phi, scale: 1, title: title || blob.name || kind, clipType: clipType, blobId: id });
      }

      function placeFile(kind, file, typed) {
        if (kind === 'audio' || (file.type && file.type.startsWith('audio/'))) placeBlob('audio', file, undefined, typed.trim() || file.name);
        else placeBlob('clip', file, file.type && file.type.startsWith('video/') ? 'video' : 'image', file.name);
      }

      function addEntity(item) {
        board.entities.push(item);
        selected = item.id;
        closeMenus();
        rebuild();
        save();
      }

      function openAssign(id) {
        selected = id;
        assign = id;
        const input = document.createElement('input');
        input.type = 'file';
        input.accept = 'image/*';
        input.onchange = async function () {
          const file = input.files && input.files[0];
          if (!file) { assign = null; return; }
          const fitted = await fitImage(file);
          if (!fitted || fitted.size > 400000) return;
          const imageId = uid();
          board.media[imageId] = await readData(fitted);
          const item = entity(id);
          if (item) item.imageId = imageId;
          assign = null;
          rebuild();
          save();
        };
        input.click();
      }

      function removeSelected() {
        if (!selected) return;
        const id = selected;
        board.entities = board.entities.filter(function (item) { return item.id !== id; });
        board.edges = board.edges.filter(function (edge) { return edge.a !== id && edge.b !== id; });
        selected = null;
        rebuild();
        save();
      }

      const raycaster = new THREE.Raycaster();
      const pointer = new THREE.Vector2();
      const sphere = new THREE.Sphere(new THREE.Vector3(), R);
      function aim(event) {
        const rect = renderer.domElement.getBoundingClientRect();
        pointer.x = ((event.clientX - rect.left) / rect.width) * 2 - 1;
        pointer.y = -((event.clientY - rect.top) / rect.height) * 2 + 1;
        raycaster.setFromCamera(pointer, camera);
      }
      function spherePoint(event) {
        aim(event);
        const hit = raycaster.ray.intersectSphere(sphere, new THREE.Vector3());
        if (!hit) return null;
        return hit.normalize().multiplyScalar(R + LIFT);
      }
      function pick(event) {
        aim(event);
        scene.updateMatrixWorld(true);
        const targets = [];
        scene.traverse(function (object) { if (object.userData.pick && object.visible) targets.push(object); });
        const hits = raycaster.intersectObjects(targets, false);
        if (!hits[0]) return null;
        const kind = hits[0].object.userData.pick;
        if (kind === 'sphere') {
          const p = hits[0].point;
          const sph = toSph(p.x, p.y, p.z);
          return { type: 'sphere', theta: sph.theta, phi: sph.phi };
        }
        if (kind === 'body' || kind === 'rim') return { type: kind, id: hits[0].object.userData.id };
        return null;
      }
      function snapTarget(event, fromId) {
        const cam = camPos();
        let best = null;
        board.entities.forEach(function (item) {
          if (item.id === fromId || !facing(center(item), cam)) return;
          const screen = project(center(item));
          if (!screen) return;
          const dist = Math.hypot(event.clientX - screen.x, event.clientY - screen.y);
          if (dist <= 28 + SNAP && (!best || dist < best.dist)) best = { id: item.id, dist: dist };
        });
        return best ? best.id : null;
      }

      let gesture = null;
      renderer.domElement.addEventListener('pointerdown', function (event) {
        if (event.button !== 0) return;
        const hit = pick(event);
        if (!hit) return;
        if (hit.type === 'body' || hit.type === 'rim') {
          event.preventDefault();
          gesture = { type: hit.type, id: hit.id, x: event.clientX, y: event.clientY, moved: false };
          return;
        }
        gesture = { type: 'sphere', x: event.clientX, y: event.clientY, moved: false };
        vy = 0; vp = 0;
      });
      window.addEventListener('pointermove', function (event) {
        if (!gesture) {
          const hit = event.target === renderer.domElement ? pick(event) : null;
          hovered = hit && (hit.type === 'body' || hit.type === 'rim') ? hit.id : null;
          hotRim = hit && hit.type === 'rim' ? hit.id : null;
          return;
        }
        const travel = Math.hypot(event.clientX - gesture.x, event.clientY - gesture.y);
        if (gesture.type === 'sphere') {
          if (travel > CLICK) {
            gesture.moved = true;
            yaw -= (event.clientX - gesture.x) * 0.005;
            pitch = clamp(pitch + (event.clientY - gesture.y) * 0.005, -1.2, 1.2);
            vy = -(event.movementX || 0) * 0.005;
            vp = (event.movementY || 0) * 0.005;
            gesture.x = event.clientX;
            gesture.y = event.clientY;
          }
          return;
        }
        if (travel <= CLICK) return;
        gesture.moved = true;
        if (gesture.type === 'body') {
          grabbing = true;
          host.classList.add('grabbing');
          const point = spherePoint(event);
          if (!point) return;
          const sph = toSph(point.x, point.y, point.z);
          const item = entity(gesture.id);
          if (item) { item.theta = sph.theta; item.phi = sph.phi; }
          return;
        }
        const point = spherePoint(event);
        const end = point ? [point.x, point.y, point.z] : center(entity(gesture.id) || { theta: 0, phi: 1 });
        if (!link) link = { fromId: gesture.id, snappedId: null, end: end };
        const snapped = snapTarget(event, gesture.id);
        if (snapped && snapped !== link.snappedId && navigator.vibrate) navigator.vibrate(14);
        link.snappedId = snapped;
        link.end = end;
      });
      window.addEventListener('pointerup', function (event) {
        const current = gesture;
        gesture = null;
        grabbing = false;
        host.classList.remove('grabbing');
        if (!current) return;
        if (current.type === 'sphere' && !current.moved) {
          if (placement) { closeMenus(); return; }
          const point = spherePoint(event);
          if (!point) return;
          const sph = toSph(point.x, point.y, point.z);
          selected = null;
          placement = { theta: sph.theta, phi: sph.phi };
          showRing(event.clientX - host.getBoundingClientRect().left, event.clientY - host.getBoundingClientRect().top);
          return;
        }
        if (current.type === 'body' && current.moved) { rebuild(); save(); return; }
        if (current.type === 'body' && !current.moved) { openAssign(current.id); return; }
        if (current.type === 'rim' && !current.moved) { openAssign(current.id); return; }
        if (current.type === 'rim' && link) {
          const draft = link;
          link = null;
          const from = entity(draft.fromId);
          const target = draft.snappedId ? entity(draft.snappedId) : null;
          const duplicate = draft.snappedId && board.edges.some(function (edge) { return samePair(edge.a, edge.b, draft.fromId, draft.snappedId); });
          if (from && target && draft.snappedId !== draft.fromId && !duplicate) {
            board.edges.push({ id: uid(), a: draft.fromId, b: draft.snappedId });
            save();
          } else if (from) {
            const fromCenter = center(from);
            const end = target ? rimToward(center(target), fromCenter, scaleR(target.scale)) : draft.end;
            ghost = { start: rimToward(fromCenter, end, scaleR(from.scale)), end: end, born: performance.now() };
          }
        }
      });
      function resizeSelected(delta) {
        const id = hovered || selected;
        if (!id) return;
        const item = entity(id);
        if (!item) return;
        item.scale = clamp(item.scale + delta, MIN_S, MAX_S);
        rebuild();
        save();
      }
      renderer.domElement.addEventListener('wheel', function (event) {
        event.preventDefault();
        const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? 120 : 1;
        const delta = Math.max(-80, Math.min(80, event.deltaY * unit));
        resizeSelected(-delta * 0.004);
      }, { passive: false });
      let pinch = 0;
      renderer.domElement.addEventListener('touchstart', function (event) {
        if (event.touches.length === 2) pinch = 0;
      }, { passive: true });
      renderer.domElement.addEventListener('touchmove', function (event) {
        if (event.touches.length !== 2) return;
        event.preventDefault();
        const dist = Math.hypot(event.touches[0].clientX - event.touches[1].clientX, event.touches[0].clientY - event.touches[1].clientY);
        if (pinch) resizeSelected((dist - pinch) * 0.0045);
        pinch = dist;
      }, { passive: false });
      renderer.domElement.addEventListener('touchend', function () { pinch = 0; });
      renderer.domElement.addEventListener('touchcancel', function () { pinch = 0; });
      window.addEventListener('keydown', function (event) {
        if (event.key === 'Escape') { closeMenus(); return; }
        if (event.key !== 'Backspace' && event.key !== 'Delete') return;
        const tag = event.target && event.target.tagName;
        if (tag === 'INPUT' || tag === 'TEXTAREA') return;
        event.preventDefault();
        removeSelected();
      });

      function frame() {
        if (!gesture || gesture.type !== 'sphere') {
          yaw += vy; pitch = clamp(pitch + vp, -1.2, 1.2);
          vy *= 0.92; vp *= 0.92;
        }
        placeCamera();
        const cam = camPos();
        nodes.children.forEach(function (group) {
          const item = entity(group.userData.id);
          if (!item) return;
          const c = center(item);
          group.position.set(c[0], c[1], c[2]);
          group.visible = facing(c, cam);
          group.userData.bill.quaternion.copy(camera.quaternion);
          group.userData.bill.scale.setScalar(item.scale);
          const hot = hotRim === item.id || (link && (link.snappedId === item.id || link.fromId === item.id));
          const ring = group.userData.ring.material;
          ring.color.set(hot || selected === item.id ? HOT : LINE);
          ring.opacity = hot ? 1 : selected === item.id ? 0.72 : 0.28;
        });
        rebuildLines();
        if (ghost && performance.now() - ghost.born > 180) ghost = null;
        renderer.render(scene, camera);
        drawLabels();
        requestAnimationFrame(frame);
      }
      resize();
      rebuild();
      placeCamera();
      frame();
      const observer = new ResizeObserver(resize);
      observer.observe(host);

      return {
        load: function (next) {
          board = next || { entities: [], edges: [], media: {} };
          if (!Array.isArray(board.entities)) board.entities = [];
          if (!Array.isArray(board.edges)) board.edges = [];
          if (!board.media) board.media = {};
          rebuild();
        },
      };
    },
  };
})();
