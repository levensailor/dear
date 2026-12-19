/* Inspiration globe. Classic script. Expects THREE. Mount with DearInspiration.mount. */
(function () {
  const R = 2.15, DISC = 0.22, LIFT = 0.045, PHI = 0.06;
  const CLICK = 5, BUBBLE = '#8ea2d4', LINE = '#d5dce8', HOT = '#f7f9fc';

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
  function norm(a) { const n = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / n, a[1] / n, a[2] / n]; }
  function sub(a, b) { return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]; }
  function facing(c, cam) { const n = norm(c), d = norm(sub(cam, c)); return n[0] * d[0] + n[1] * d[1] + n[2] * d[2] > 0.08; }
  function uid() { return crypto.randomUUID(); }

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

  function readData(blob) {
    return new Promise(function (resolve, reject) {
      const reader = new FileReader();
      reader.onload = function () { resolve(String(reader.result || '')); };
      reader.onerror = reject;
      reader.readAsDataURL(blob);
    });
  }

  function ready(raw) {
    const board = raw || { entities: [], edges: [], media: {} };
    if (!Array.isArray(board.entities)) board.entities = [];
    if (!Array.isArray(board.edges)) board.edges = [];
    if (!board.media || typeof board.media !== 'object') board.media = {};
    return board;
  }

  window.DearInspiration = {
    mount: function (host, options) {
      const THREE = window.THREE;
      if (!THREE) throw new Error('THREE missing');
      let board = ready(options.board);
      const onChange = options.onChange || function () {};
      let selected = null, editing = null, dragging = false, offer = null;
      let yaw = 0, pitch = 0, radius = 7.43, vy = 0, vp = 0, coasting = false;
      if (board.view && typeof board.view.yaw === 'number') yaw = board.view.yaw;
      if (board.view && typeof board.view.pitch === 'number') pitch = clamp(board.view.pitch, -1.2, 1.2);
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
      hint.textContent = 'Choose a spot on the globe to add a bubble.';
      const labels = document.createElement('div');
      labels.className = 'insp-labels';
      const ui = document.createElement('div');
      ui.className = 'insp-ui';
      const add = document.createElement('button');
      add.type = 'button';
      add.className = 'insp-add';
      add.setAttribute('aria-label', 'Add bubble');
      add.textContent = '+';
      add.hidden = true;
      host.append(canvasHost, vignette, labels, word, hint, ui, add);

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

      function camPos() { return [camera.position.x, camera.position.y, camera.position.z]; }
      function fitRadius() {
        const pad = 1.34;
        const half = (camera.fov * Math.PI) / 360;
        const vertical = (R * pad) / Math.tan(half);
        return Math.max(vertical, vertical / Math.max(camera.aspect, 0.001));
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
      function save() {
        board.view = { yaw: yaw, pitch: pitch };
        onChange({
          entities: board.entities,
          edges: board.edges,
          media: board.media,
          view: { yaw: yaw, pitch: pitch },
        });
      }
      function entity(id) { return board.entities.find(function (e) { return e.id === id; }); }
      function picture(item) {
        return (item.imageId && board.media[item.imageId]) || '';
      }
      function textureFor(url) {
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
          const photo = picture(item);
          const disc = new THREE.Mesh(new THREE.CircleGeometry(DISC, 64), new THREE.MeshBasicMaterial({ color: photo ? '#ffffff' : BUBBLE, map: photo ? textureFor(photo) : null, toneMapped: false, depthTest: false }));
          disc.userData.pick = 'body';
          disc.userData.id = item.id;
          disc.renderOrder = 2;
          const ring = new THREE.Mesh(new THREE.RingGeometry(DISC, DISC + 0.018, 64), new THREE.MeshBasicMaterial({ color: selected === item.id ? HOT : LINE, transparent: true, opacity: selected === item.id ? 0.9 : 0.34, depthWrite: false, depthTest: false, toneMapped: false }));
          ring.renderOrder = 3;
          const bill = new THREE.Group();
          bill.add(disc, ring);
          bill.scale.setScalar(item.scale || 1);
          group.add(bill);
          group.userData.bill = bill;
          group.userData.ring = ring;
          nodes.add(group);
        });
        hint.style.display = board.entities.length ? 'none' : 'block';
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
          if (!item.title) return;
          const c = center(item);
          if (!facing(c, cam)) return;
          const screen = project(c);
          if (!screen) return;
          const node = document.createElement('div');
          node.className = 'insp-copy';
          const dist = Math.hypot(camera.position.x - c[0], camera.position.y - c[1], camera.position.z - c[2]);
          const fov = (camera.fov * Math.PI) / 360;
          const radiusPx = (DISC * (item.scale || 1) * rect.height) / (2 * Math.max(dist, 0.001) * Math.tan(fov));
          node.style.transform = 'translate(-50%, 0) translate(' + (screen.x - rect.left) + 'px, ' + (screen.y - rect.top + radiusPx + 8) + 'px)';
          const title = document.createElement('span');
          title.className = 'insp-title';
          title.textContent = item.title;
          node.appendChild(title);
          labels.appendChild(node);
        });
      }

      function closeEditor() { editing = null; ui.innerHTML = ''; }

      function openEditor(id) {
        const item = entity(id);
        if (!item) return;
        selected = id;
        editing = id;
        rebuild();
        ui.innerHTML = '';
        const scrim = document.createElement('div');
        scrim.className = 'insp-scrim';
        scrim.addEventListener('pointerdown', function (event) {
          event.preventDefault();
          event.stopPropagation();
          closeEditor();
          save();
        });
        const form = document.createElement('form');
        form.className = 'insp-card';
        form.innerHTML = '<p class="insp-card-kind">Bubble</p>';
        const input = document.createElement('input');
        input.value = item.title || '';
        input.placeholder = 'Name';
        input.setAttribute('aria-label', 'Bubble name');
        input.addEventListener('input', function () {
          const current = entity(id);
          if (!current) return;
          current.title = input.value;
          save();
        });
        const note = document.createElement('p');
        note.className = 'insp-quiet';
        const label = document.createElement('label');
        label.className = 'insp-file';
        label.textContent = 'Add image';
        const file = document.createElement('input');
        file.type = 'file';
        file.accept = 'image/*';
        file.setAttribute('aria-label', 'Bubble image');
        file.addEventListener('change', function () {
          const chosen = file.files && file.files[0];
          if (chosen) void applyImage(id, chosen, note);
        });
        label.appendChild(file);
        form.append(input, note, label);
        form.addEventListener('submit', function (event) { event.preventDefault(); closeEditor(); save(); });
        ui.append(scrim, form);
        input.focus();
      }

      async function applyImage(id, file, note) {
        const fitted = await fitImage(file);
        const item = entity(id);
        if (!fitted || !item) { note.textContent = 'That file is not an image.'; return; }
        if (fitted.size > 400000) { note.textContent = 'That image is too large.'; return; }
        const imageId = uid();
        board.media[imageId] = await readData(fitted);
        item.imageId = imageId;
        rebuild();
        save();
        note.textContent = '';
      }

      function frontSpot() {
        const cam = camPos();
        const sph = toSph(cam[0], cam[1], cam[2]);
        const n = board.entities.length;
        return {
          theta: sph.theta + (n % 5) * 0.38 - 0.76,
          phi: clamp(sph.phi + ((n % 3) - 1) * 0.22, PHI, Math.PI - PHI),
        };
      }

      function offerAt(spot) {
        offer = spot;
        add.hidden = !spot;
        placeOffer();
      }

      /** Pins the plus to the clicked point on the sphere, and hides it while that point faces away. */
      function placeOffer() {
        if (!offer) return;
        const c = toCart(offer.theta, offer.phi, R + LIFT);
        const screen = facing(c, camPos()) ? project(c) : null;
        const rect = host.getBoundingClientRect();
        add.style.visibility = screen ? 'visible' : 'hidden';
        if (screen) add.style.transform = 'translate(' + (screen.x - rect.left) + 'px, ' + (screen.y - rect.top) + 'px) translate(-50%, -50%)';
      }

      function addBubble(spot) {
        offerAt(null);
        const item = { id: uid(), kind: 'bubble', theta: spot.theta, phi: spot.phi, scale: 1, title: '' };
        board.entities.push(item);
        closeEditor();
        rebuild();
        save();
        openEditor(item.id);
      }

      add.addEventListener('click', function (event) {
        event.preventDefault();
        event.stopPropagation();
        if (offer) addBubble(offer);
      });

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
        if (hits[0].object.userData.pick === 'body') return { type: 'body', id: hits[0].object.userData.id };
        const p = hits[0].point;
        const sph = toSph(p.x, p.y, p.z);
        return { type: 'sphere', theta: sph.theta, phi: sph.phi };
      }

      let gesture = null;
      renderer.domElement.addEventListener('pointerdown', function (event) {
        if (event.button !== 0 || editing) return;
        const hit = pick(event);
        if (!hit) {
          gesture = { type: 'empty', x: event.clientX, y: event.clientY, moved: false };
          return;
        }
        if (hit.type === 'body') {
          event.preventDefault();
          gesture = { type: 'body', id: hit.id, x: event.clientX, y: event.clientY, moved: false };
          return;
        }
        gesture = { type: 'sphere', x: event.clientX, y: event.clientY, moved: false, theta: hit.theta, phi: hit.phi };
        vy = 0; vp = 0; coasting = false;
      });
      window.addEventListener('pointermove', function (event) {
        if (!gesture) return;
        const travel = Math.hypot(event.clientX - gesture.x, event.clientY - gesture.y);
        if (travel <= CLICK) return;
        gesture.moved = true;
        if (offer) offerAt(null);
        if (gesture.type === 'empty') return;
        if (gesture.type === 'sphere') {
          yaw -= (event.clientX - gesture.x) * 0.005;
          pitch = clamp(pitch + (event.clientY - gesture.y) * 0.005, -1.2, 1.2);
          vy = -(event.movementX || 0) * 0.005;
          vp = (event.movementY || 0) * 0.005;
          gesture.x = event.clientX;
          gesture.y = event.clientY;
          return;
        }
        dragging = true;
        host.classList.add('grabbing');
        const point = spherePoint(event);
        if (!point) return;
        const sph = toSph(point.x, point.y, point.z);
        const item = entity(gesture.id);
        if (item) { item.theta = sph.theta; item.phi = sph.phi; }
      });
      window.addEventListener('pointerup', function () {
        const current = gesture;
        gesture = null;
        dragging = false;
        host.classList.remove('grabbing');
        if (!current || editing) return;
        if (current.type === 'body' && !current.moved) { offerAt(null); openEditor(current.id); return; }
        if (current.type === 'body' && current.moved) { rebuild(); save(); return; }
        if (current.type === 'sphere' && current.moved) coasting = true;
        offerAt(current.type === 'sphere' && !current.moved ? { theta: current.theta, phi: current.phi } : null);
        closeEditor();
        save();
      });
      window.addEventListener('keydown', function (event) {
        if (event.key === 'Escape') { offerAt(null); closeEditor(); save(); return; }
        if ((event.key === '+' || event.key === '=') && !editing) {
          const tag = event.target && event.target.tagName;
          if (tag !== 'INPUT' && tag !== 'TEXTAREA') { event.preventDefault(); addBubble(frontSpot()); }
          return;
        }
        if (event.key !== 'Backspace' && event.key !== 'Delete') return;
        const tag = event.target && event.target.tagName;
        if (tag === 'INPUT' || tag === 'TEXTAREA') return;
        if (!selected) return;
        const id = selected;
        board.entities = board.entities.filter(function (item) { return item.id !== id; });
        selected = null;
        closeEditor();
        rebuild();
        save();
      });

      function frame() {
        if (!gesture || gesture.type !== 'sphere') {
          yaw += vy; pitch = clamp(pitch + vp, -1.2, 1.2);
          vy *= 0.92; vp *= 0.92;
          if (coasting && Math.abs(vy) < 0.00005 && Math.abs(vp) < 0.00005) {
            coasting = false;
            save();
          }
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
          const ring = group.userData.ring.material;
          ring.color.set(selected === item.id ? HOT : LINE);
          ring.opacity = selected === item.id ? 0.9 : 0.34;
        });
        renderer.render(scene, camera);
        if (!dragging) drawLabels();
        placeOffer();
        requestAnimationFrame(frame);
      }
      resize();
      rebuild();
      placeCamera();
      frame();
      new ResizeObserver(resize).observe(host);

      return {
        load: function (next) {
          const incoming = ready(next);
          board = incoming;
          if (incoming.view && typeof incoming.view.yaw === 'number') yaw = incoming.view.yaw;
          if (incoming.view && typeof incoming.view.pitch === 'number') pitch = clamp(incoming.view.pitch, -1.2, 1.2);
          offerAt(null);
          closeEditor();
          rebuild();
        },
      };
    },
  };
})();
