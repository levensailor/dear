/* Inspiration globe. Classic script. Expects THREE. Mount with DearInspiration.mount. */
(function () {
  const R = 2.15, DISC = 0.22, LIFT = 0.045, PHI = 0.06;
  const CLICK = 5;
  // The globe takes its colors from the Dear theme: the page, its text, and the accent.
  const THEME_VARS = { page: ['--dear-background', '#FBFAF7'], ink: ['--dear-text', '#2A2826'], accent: ['--dear-accent', '#5B6CFF'] };
  const THEME_CHECK = 30;
  // Bubble photos are stored inside the board note, and a CloudKit record holds at most 1 MB.
  const PHOTO = 128, LOOK = 512, PHOTO_LIMIT = 45000, BOARD_LIMIT = 900000, TITLE_MAX = 15, TITLE_MIN = 3;
  const GENERIC = /^(image|img|photo|picture|pic|screenshot|screen shot|clipboard|pasted|untitled|download|file|unnamed|blob)\b/i;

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

  /** `rgb(...)` or `color(srgb ...)` from getComputedStyle as 0-1 channels. */
  function channels(text) {
    const values = (String(text).match(/-?[\d.]+/g) || []).map(Number);
    if (values.length < 3) return null;
    const unit = /^color\(/.test(text) ? 1 : 255;
    return [values[0] / unit, values[1] / unit, values[2] / unit];
  }
  function mixed(a, b, t) { return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]; }
  function luminance(c) { return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]; }

  /** Reads the theme colors through a hidden probe, so CSS variables resolve the same way the page sees them. */
  function readTheme(host) {
    const probe = document.createElement('span');
    probe.style.display = 'none';
    host.appendChild(probe);
    const out = {};
    Object.keys(THEME_VARS).forEach(function (key) {
      const pair = THEME_VARS[key];
      probe.style.color = 'var(' + pair[0] + ', ' + pair[1] + ')';
      out[key] = channels(getComputedStyle(probe).color) || [0.5, 0.5, 0.5];
    });
    probe.remove();
    const dark = luminance(out.page) < 0.45;
    return {
      key: JSON.stringify(out),
      sphere: mixed(out.page, out.ink, dark ? 0.1 : 0.05),
      shade: mixed(out.page, out.ink, dark ? 0.02 : 0.16),
      rim: mixed(out.page, out.accent, dark ? 0.7 : 0.55),
      bubble: mixed(out.page, out.accent, dark ? 0.6 : 0.42),
      line: mixed(out.page, out.ink, 0.4),
      hot: out.accent,
    };
  }

  /** A JPEG no larger than `size`. `square` crops to fill; the bubble's circle hides the corners. */
  async function fitImage(blob, size, square, quality) {
    if (!blob || (blob.type && !blob.type.startsWith('image/'))) return null;
    let bitmap;
    try { bitmap = await createImageBitmap(blob); } catch (e) { return null; }
    const scale = square ? Math.max(size / bitmap.width, size / bitmap.height) : Math.min(1, size / Math.max(bitmap.width, bitmap.height));
    const w = Math.max(1, Math.round(bitmap.width * scale)), h = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width = square ? size : w;
    canvas.height = square ? size : h;
    const ctx = canvas.getContext('2d');
    if (!ctx) { bitmap.close(); return null; }
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(bitmap, (canvas.width - w) / 2, (canvas.height - h) / 2, w, h);
    bitmap.close();
    return await new Promise(function (resolve) { canvas.toBlob(resolve, 'image/jpeg', typeof quality === 'number' ? quality : 0.82); });
  }

  /** Serialized UTF-8 byte length of the board note, matching `boardBody` / `Inspiration.body`. */
  function boardByteLength(board) {
    const payload = '# Inspiration\n\n<!-- dear-inspiration ' + JSON.stringify({
      version: 1,
      entities: board.entities || [],
      edges: board.edges || [],
      media: board.media || {},
      view: board.view,
    }) + ' -->\n';
    return new TextEncoder().encode(payload).length;
  }

  function fitsBoardBudget(board, limit) {
    return boardByteLength(board) <= (typeof limit === 'number' ? limit : BOARD_LIMIT);
  }

  /** Up to 15 characters of whole words, or '' when fewer than 3 are left. */
  function bubbleTitle(raw) {
    const words = String(raw || '').replace(/_+/g, ' ').replace(/[^\p{L}\p{N}'&\- ]+/gu, ' ').replace(/\s+/g, ' ').trim().split(' ').filter(Boolean);
    let out = '';
    for (const word of words) {
      const next = out ? out + ' ' + word : word;
      if (next.length > TITLE_MAX) break;
      out = next;
    }
    if (!out && words[0]) out = words[0].slice(0, TITLE_MAX);
    out = out.replace(/^[-'&\s]+|[-'&\s]+$/g, '');
    if (out.length < TITLE_MIN) return '';
    return out.charAt(0).toUpperCase() + out.slice(1);
  }

  function nameWords(name) {
    return String(name || '').replace(/\.[a-z0-9]{2,5}$/i, '').replace(/[_.\-]+/g, ' ').replace(/\b\d+\b/g, ' ');
  }

  /** A title from the alt text, title, file name or link that came with a pasted image. */
  function hintTitle(hints) {
    const h = hints || {};
    let path = '';
    try { if (h.url) path = decodeURIComponent(new URL(h.url).pathname.split('/').filter(Boolean).pop() || ''); } catch (e) { path = ''; }
    const candidates = [h.alt, h.title, nameWords(h.name), nameWords(path)];
    for (const candidate of candidates) {
      const title = bubbleTitle(candidate);
      if (!title || GENERIC.test(title)) continue;
      if (/\d/.test(title) && /^[0-9a-f ]+$/i.test(title)) continue;
      return title;
    }
    return '';
  }

  function clip(text, limit) { return String(text || '').replace(/\s+/g, ' ').trim().slice(0, limit || 200); }

  /** Alt text, title, source and words from copied HTML. The parsed document is inert: nothing loads or runs. */
  function htmlHints(html) {
    const hints = {};
    if (!html) return { hints: hints, src: '' };
    const doc = new DOMParser().parseFromString(html, 'text/html');
    const img = doc.querySelector('img');
    if (img) {
      hints.alt = clip(img.getAttribute('alt'));
      hints.title = clip(img.getAttribute('title'));
    }
    hints.text = clip(doc.body && doc.body.textContent);
    return { hints: hints, src: (img && img.getAttribute('src')) || '' };
  }

  function linkable(src) { return /^https?:\/\//i.test(src || ''); }
  function imageLink(text) { return /^https?:\/\/\S+\.(png|jpe?g|gif|webp|avif|heic|bmp)(\?\S*)?$/i.test(String(text || '').trim()); }

  /** What a paste offers: an image file or an image link, plus hints about its topic. Reads synchronously, as clipboard data is only readable during the event. */
  function readClipboard(data) {
    const items = Array.from(data.items || []);
    const item = items.find(function (entry) { return entry.kind === 'file' && entry.type.startsWith('image/'); });
    const file = (item && item.getAsFile()) || Array.from(data.files || []).find(function (entry) { return entry.type.startsWith('image/'); }) || null;
    const parsed = htmlHints(data.getData('text/html'));
    const plain = data.getData('text/plain');
    const hints = parsed.hints;
    if (!hints.text && plain) hints.text = clip(plain);
    const src = parsed.src || (imageLink(plain) ? plain.trim() : '');
    if (linkable(src)) hints.url = clip(src, 500);
    if (file && file.name) hints.name = clip(file.name, 120);
    if (file) return { file: file, src: '', hints: hints };
    if (linkable(src)) return { file: null, src: src, hints: hints };
    return null;
  }

  async function fetchImage(src) {
    try {
      const response = await fetch(src, { credentials: 'omit' });
      if (!response.ok) return null;
      const blob = await response.blob();
      return blob.type.startsWith('image/') ? blob : null;
    } catch (e) {
      return null;
    }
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
      const describe = typeof options.describe === 'function' ? options.describe : null;
      let selected = null, editing = null, editorInput = null, dragging = false, offer = null, stopped = false;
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
      hint.textContent = 'Choose a spot on the globe, or paste an image, to add a bubble.';
      const notice = document.createElement('p');
      notice.className = 'insp-notice';
      notice.hidden = true;
      let noticeTimer = 0;
      function showNotice(message) {
        if (!message) return;
        notice.textContent = message;
        notice.hidden = false;
        clearTimeout(noticeTimer);
        noticeTimer = setTimeout(function () { notice.hidden = true; }, 4500);
      }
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
      host.append(canvasHost, vignette, labels, word, hint, notice, ui, add);

      const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
      renderer.setPixelRatio(Math.min(devicePixelRatio || 1, 2));
      renderer.setClearColor(0x000000, 0);
      let palette = readTheme(host);
      const tint = function (rgb) { return new THREE.Color(rgb[0], rgb[1], rgb[2]); };
      renderer.outputColorSpace = THREE.SRGBColorSpace;
      canvasHost.appendChild(renderer.domElement);
      const scene = new THREE.Scene();
      const camera = new THREE.PerspectiveCamera(42, 1, 0.1, 50);
      const material = new THREE.ShaderMaterial({
        uniforms: { uBase: { value: tint(palette.sphere) }, uShade: { value: tint(palette.shade) }, uRim: { value: tint(palette.rim) } },
        vertexShader: 'varying vec3 vNormal; varying vec3 vWorld; void main(){ vec4 world = modelMatrix * vec4(position,1.0); vWorld = world.xyz; vNormal = normalize(mat3(modelMatrix)*normal); gl_Position = projectionMatrix * viewMatrix * world; }',
        fragmentShader: 'uniform vec3 uBase; uniform vec3 uShade; uniform vec3 uRim; varying vec3 vNormal; varying vec3 vWorld; void main(){ vec3 normal = normalize(vNormal); vec3 viewDir = normalize(cameraPosition - vWorld); float fres = pow(1.0 - max(dot(normal, viewDir), 0.0), 2.15); float body = pow(max(dot(normal, normalize(vec3(-0.25, 0.75, 0.35))), 0.0), 1.2); vec3 color = mix(uShade, uBase, 0.35 + 0.65 * body); color = mix(color, uRim, fres * 0.78); gl_FragColor = vec4(color, 1.0); }',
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
      function pruneMedia() {
        const used = new Set(board.entities.map(function (item) { return item.imageId; }).filter(Boolean));
        Object.keys(board.media).forEach(function (key) { if (!used.has(key)) delete board.media[key]; });
      }
      function save() {
        pruneMedia();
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
          const disc = new THREE.Mesh(new THREE.CircleGeometry(DISC, 64), new THREE.MeshBasicMaterial({ color: photo ? '#ffffff' : tint(palette.bubble), map: photo ? textureFor(photo) : null, toneMapped: false, depthTest: false }));
          disc.userData.pick = 'body';
          disc.userData.id = item.id;
          disc.renderOrder = 2;
          const ring = new THREE.Mesh(new THREE.RingGeometry(DISC, DISC + 0.018, 64), new THREE.MeshBasicMaterial({ color: tint(selected === item.id ? palette.hot : palette.line), transparent: true, opacity: selected === item.id ? 0.9 : 0.45, depthWrite: false, depthTest: false, toneMapped: false }));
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

      function closeEditor() { editing = null; editorInput = null; ui.innerHTML = ''; }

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
        label.textContent = item.imageId ? 'Change image' : 'Add image';
        const file = document.createElement('input');
        file.type = 'file';
        file.accept = 'image/*';
        file.setAttribute('aria-label', 'Bubble image');
        file.addEventListener('change', function () {
          const chosen = file.files && file.files[0];
          file.value = '';
          if (!chosen) return;
          void applyImage(id, chosen).then(function (error) {
            note.textContent = error;
            const current = entity(id);
            if (!error && current && !current.title) void nameBubble(id, chosen, { name: clip(chosen.name, 120) });
          });
        });
        label.appendChild(file);
        const trash = document.createElement('button');
        trash.type = 'button';
        trash.className = 'insp-trash';
        trash.title = 'Remove bubble';
        trash.setAttribute('aria-label', 'Remove bubble');
        trash.innerHTML = '<svg viewBox="0 0 24 24" width="15" height="15" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3"/></svg>';
        trash.addEventListener('click', function (event) {
          event.preventDefault();
          event.stopPropagation();
          removeBubble(id);
        });
        const actions = document.createElement('div');
        actions.className = 'insp-actions';
        actions.append(label, trash);
        form.append(input, note, actions);
        form.addEventListener('submit', function (event) { event.preventDefault(); closeEditor(); save(); });
        ui.append(scrim, form);
        editorInput = input;
        input.focus();
      }

      /** Removes the bubble, its links, and (on save) its picture. */
      function removeBubble(id) {
        board.entities = board.entities.filter(function (item) { return item.id !== id; });
        board.edges = board.edges.filter(function (edge) { return edge.a !== id && edge.b !== id; });
        if (selected === id) selected = null;
        closeEditor();
        rebuild();
        save();
      }

      /** Projects the board with `imageId` -> `dataUrl` on `item`, pruning any unreferenced media. */
      function projectedBoard(item, imageId, dataUrl) {
        const entities = board.entities.map(function (entry) {
          return entry.id === item.id ? Object.assign({}, entry, { imageId: imageId }) : entry;
        });
        const used = new Set(entities.map(function (entry) { return entry.imageId; }).filter(Boolean));
        const media = {};
        Object.keys(board.media).forEach(function (key) { if (used.has(key)) media[key] = board.media[key]; });
        media[imageId] = dataUrl;
        return { entities: entities, edges: board.edges, media: media, view: { yaw: yaw, pitch: pitch } };
      }

      /** Puts the image on the bubble and returns '' or a reason it could not. */
      async function applyImage(id, blob) {
        const attempts = [[PHOTO, 0.82], [PHOTO, 0.6], [PHOTO, 0.4], [96, 0.5]];
        let item = entity(id);
        if (!item) return 'That file is not an image.';
        const imageId = uid();
        let accepted = '';
        let tooLarge = false;
        for (let i = 0; i < attempts.length; i++) {
          const fitted = await fitImage(blob, attempts[i][0], true, attempts[i][1]);
          item = entity(id);
          if (!fitted || !item) return 'That file is not an image.';
          if (fitted.size > PHOTO_LIMIT) { tooLarge = true; continue; }
          const dataUrl = await readData(fitted);
          if (fitsBoardBudget(projectedBoard(item, imageId, dataUrl))) {
            accepted = dataUrl;
            break;
          }
          tooLarge = false;
        }
        if (!accepted) {
          return tooLarge ? 'That image is too large.' : 'Board is full (1 MB iCloud limit). Remove a photo to add another.';
        }
        board.media[imageId] = accepted;
        item.imageId = imageId;
        rebuild();
        save();
        return '';
      }

      function setTitle(id, title) {
        const item = entity(id);
        if (!item) return;
        item.title = title;
        if (editing === id && editorInput) editorInput.value = title;
        save();
      }

      /** Names an untitled bubble from hints right away, then from image analysis when that answers. A title typed meanwhile wins. */
      async function nameBubble(id, blob, hints) {
        const guess = hintTitle(hints) || 'Image';
        setTitle(id, guess);
        if (!describe) return;
        let named = '';
        try {
          const look = await fitImage(blob, LOOK, false);
          if (look) named = bubbleTitle(await describe(await readData(look), Object.assign({ guess: hintTitle(hints) }, hints)));
        } catch (e) {
          named = '';
        }
        const item = entity(id);
        if (named && item && item.title === guess) setTitle(id, named);
      }

      /** A pasted image goes on the bubble being edited, or on a new bubble at the offered spot. */
      async function pasteImage(blob, hints) {
        let id = editing;
        if (!id || !entity(id)) {
          const spot = offer || frontSpot();
          offerAt(null);
          const item = { id: uid(), kind: 'bubble', theta: spot.theta, phi: spot.phi, scale: 1, title: '' };
          board.entities.push(item);
          selected = item.id;
          id = item.id;
          rebuild();
        }
        const error = await applyImage(id, blob);
        if (error) {
          const item = entity(id);
          if (item && !item.imageId && !item.title && editing !== id) {
            board.entities = board.entities.filter(function (entry) { return entry.id !== id; });
            rebuild();
            save();
          }
          showNotice(error);
          return null;
        }
        const item = entity(id);
        if (item && !item.title) await nameBubble(id, blob, hints || {});
        return id;
      }

      function onPaste(event) {
        if (stopped || !host.isConnected || !event.clipboardData) return;
        const target = event.target;
        const typing = !!target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable);
        if (typing && !host.contains(target)) return;
        const found = readClipboard(event.clipboardData);
        if (!found || (typing && !found.file)) return;
        event.preventDefault();
        void (found.file ? Promise.resolve(found.file) : fetchImage(found.src)).then(function (blob) {
          if (blob) return pasteImage(blob, found.hints);
          return null;
        });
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
      function onPointerMove(event) {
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
      }
      function onPointerUp() {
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
      }
      function onKeyDown(event) {
        if (!host.isConnected) return;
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
        removeBubble(selected);
      }
      window.addEventListener('pointermove', onPointerMove);
      window.addEventListener('pointerup', onPointerUp);
      window.addEventListener('keydown', onKeyDown);
      window.addEventListener('paste', onPaste);

      let frames = 0;
      /** Follows a theme or light and dark change without a reload. */
      function followTheme() {
        const next = readTheme(host);
        if (next.key === palette.key) return;
        palette = next;
        material.uniforms.uBase.value = tint(palette.sphere);
        material.uniforms.uShade.value = tint(palette.shade);
        material.uniforms.uRim.value = tint(palette.rim);
        rebuild();
      }

      function frame() {
        if (stopped) return;
        if (++frames % THEME_CHECK === 0) followTheme();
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
          ring.color.copy(tint(selected === item.id ? palette.hot : palette.line));
          ring.opacity = selected === item.id ? 0.9 : 0.45;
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
      const sizer = new ResizeObserver(resize);
      sizer.observe(host);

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
        paste: pasteImage,
        destroy: function () {
          stopped = true;
          clearTimeout(noticeTimer);
          window.removeEventListener('pointermove', onPointerMove);
          window.removeEventListener('pointerup', onPointerUp);
          window.removeEventListener('keydown', onKeyDown);
          window.removeEventListener('paste', onPaste);
          sizer.disconnect();
          renderer.dispose();
        },
      };
    },
    PHOTO: PHOTO,
    BOARD_LIMIT: BOARD_LIMIT,
    boardByteLength: boardByteLength,
    fitsBoardBudget: fitsBoardBudget,
    title: bubbleTitle,
    hintTitle: hintTitle,
    htmlHints: function (html) { return htmlHints(html).hints; },
  };
})();
