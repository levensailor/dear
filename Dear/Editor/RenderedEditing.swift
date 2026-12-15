#if os(macOS)
/// Runs in a private WebKit content world; the note itself cannot execute scripts.
enum RenderedEditing {
    static let script = #"""
    (() => {
      const doc = document.getElementById('doc');
      if (!doc) return;
      const bridge = window.webkit.messageHandlers.renderedEditor;
      const generation = doc.dataset.generation;
      const originals = new Map(Array.from(doc.children, node => [node.dataset.block, {
        html: node.outerHTML, source: node.dataset.source, before: node.dataset.before
      }]));
      const tag = node => node.localName;
      const children = node => Array.from(node.childNodes);
      const literal = text => text.replace(/\u00a0/g, ' ').replace(/[\\*_`~\[\]<>]/g, '\\$&');
      const plain = text => text.replace(/\u00a0/g, ' ');
      const escapeLabel = text => text.replace(/[\\\[\]]/g, '\\$&');
      const protectLine = line => line.replace(/^(\s*)(#{1,6}\s|[-+>](?:\s|$)|\|)/, '$1\\$2')
        .replace(/^(\s*\d{1,9})([.)])(?=\s)/, '$1\\$2')
        .replace(/^(\s*)(-(?:\s*-){2,}\s*)$/, '$1\\$2');

      function marks(marker, text) {
        return text.replace(/\S(?:.*\S)?/g, part => marker + part + marker);
      }

      function inlineNodes(nodes) {
        // WebKit uses a final BR as a caret placeholder in new or split paragraphs.
        const end = tag(nodes.at(-1) || {}) === 'br' ? -1 : nodes.length;
        return nodes.slice(0, end).map(inline).join('');
      }

      function inline(node) {
        if (node.nodeType === Node.TEXT_NODE) return literal(node.data);
        if (node.nodeType !== Node.ELEMENT_NODE) return '';
        const name = tag(node), text = () => inlineNodes(children(node));
        if (name === 'br') return '\n';
        if (name === 'strong' || name === 'b') return marks('**', text());
        if (name === 'em' || name === 'i') return marks('*', text());
        if (name === 'del' || name === 's' || name === 'strike') return marks('~~', text());
        if (name === 'code') {
          const value = plain(node.textContent);
          const ticks = '`'.repeat(1 + Math.max(0, ...Array.from(value.matchAll(/`+/g), m => m[0].length)));
          return value ? ticks + (value.startsWith('`') || value.endsWith('`') ? ` ${value} ` : value) + ticks : '';
        }
        if (node.classList && node.classList.contains('canvas-image')) {
          const alt = escapeLabel(node.dataset.alt || '');
          const dest = node.dataset.destination || '';
          const w = node.dataset.width, x = node.dataset.x, y = node.dataset.y;
          return w && x !== '' && y !== '' ? `![${alt}](${dest} "${w} ${x} ${y}")` : `![${alt}](${dest})`;
        }
        if (name === 'img') return `![${escapeLabel(node.alt)}](${node.dataset.destination || node.getAttribute('src')})`;
        if (name === 'a') {
          const label = plain(node.textContent), dest = node.dataset.destination;
          if (!dest) return text();
          if (node.classList.contains('wiki')) return label === dest ? `[[${dest}]]` : `[[${dest}|${escapeLabel(label)}]]`;
          if (node.classList.contains('remote-image')) {
            const alt = label === node.dataset.alt || label !== node.getAttribute('href') ? label : '';
            return `![${escapeLabel(alt)}](${dest})`;
          }
          if (node.hasAttribute('data-autolink') && label === dest) return dest;
          return `[${text()}](${dest})`;
        }
        if (name === 'input') return '';
        if (name === 'span') {
          let value = text();
          if (/^(bold|[6-9]00)$/.test(node.style.fontWeight)) value = marks('**', value);
          if (node.style.fontStyle === 'italic') value = marks('*', value);
          if (node.style.textDecorationLine.includes('line-through')) value = marks('~~', value);
          return value;
        }
        return text();
      }

      const paragraph = nodes => inlineNodes(nodes).split('\n').map(protectLine).join('\n');
      function block(node, depth = 0) {
        const name = tag(node);
        if (/^h[1-6]$/.test(name)) {
          const value = inlineNodes(children(node)).replace(/\s+(#+)\s*$/, part => part.replace(/#/g, '\\' + '#'));
          return value ? '#'.repeat(Number(name[1])) + ' ' + value : '';
        }
        if (name === 'pre') {
          const code = node.firstElementChild;
          const lang = code?.className.match(/^language-([\w+#.-]+)$/)?.[1] || '';
          const value = plain(node.innerText);
          const fence = '`'.repeat(1 + Math.max(2, ...Array.from(value.matchAll(/`+/g), m => m[0].length)));
          return `${fence}${lang}\n${value}\n${fence}`;
        }
        if (name === 'hr') return '---';
        if (name === 'blockquote') return flow(children(node)).split('\n').map(line => line ? '> ' + line : '>').join('\n');
        if (name === 'ul' || name === 'ol') {
          return Array.from(node.children).filter(li => tag(li) === 'li').map((li, index) => {
            const nodes = children(li);
            const nested = nodes.filter(n => ['ul', 'ol'].includes(tag(n)));
            const body = nodes.filter(n => !nested.includes(n));
            const task = li.querySelector(':scope > input[type=checkbox]');
            const marker = name === 'ol' ? `${node.start + index}. ` : '- ';
            const indent = '  '.repeat(depth);
            const value = flow(body).trim().split('\n').join('\n' + indent + '  ');
            if (!value && !task && !nested.length) return '';
            return indent + marker + (task ? (task.checked ? '[x] ' : '[ ] ') : '') + value
              + nested.map(list => '\n' + block(list, depth + 1)).join('');
          }).filter(Boolean).join('\n');
        }
        if (name === 'table') {
          const rows = Array.from(node.rows);
          if (!rows.length) return '';
          const cells = Array.from(rows[0].cells);
          const align = cells.map(cell => ({left: ':---', center: ':---:', right: '---:'})[cell.style.textAlign] || '---');
          const row = values => '| ' + values.join(' | ') + ' |';
          const values = r => Array.from(r.cells, cell => inlineNodes(children(cell)).replace(/\n/g, ' ').replace(/\|/g, '\\|'));
          return [row(values(rows[0])), row(align), ...rows.slice(1).map(r => row(values(r)))].join('\n');
        }
        return flow(children(node));
      }

      function flow(nodes, preserveSource = false) {
        const parts = [];
        let run = [];
        const flush = () => {
          if (run.length) parts.push({text: paragraph(run)});
          run = [];
        };
        for (const node of nodes) {
          if (!/^(p|div|h[1-6]|pre|hr|blockquote|ul|ol|table)$/.test(tag(node))) {
            run.push(node);
            continue;
          }
          // Ignore the renderer's structural whitespace, not the user's inline spaces.
          if (run.every(n => n.nodeType === Node.TEXT_NODE && /^[\t\n ]*\n[\t\n ]*$/.test(n.data))) run = [];
          flush();
          const original = preserveSource && originals.get(node.dataset.block);
          const unchanged = original && original.html === node.outerHTML;
          parts.push({text: unchanged ? original.source : block(node), original, unchanged});
        }
        flush();
        const used = new Set();
        return parts.filter(p => p.text !== '').map(({text, original, unchanged}, i, kept) => {
          // WebKit can clone a block's attributes when Return splits it.
          const before = original && !used.has(original) ? original.before : null;
          if (original) used.add(original);
          if (!i) return (before || '') + text;
          return (before && (before !== '\n' || unchanged && kept[i - 1].unchanged) ? before : '\n\n') + text;
        }).join('');
      }

      function source() {
        return flow(children(doc), true) + doc.dataset.trailing;
      }

      let last = source(), composing = false;
      function commit() {
        const text = source();
        if (text === last) return;
        last = text;
        bridge.postMessage({generation, text});
      }
      doc.addEventListener('compositionstart', () => composing = true);
      doc.addEventListener('compositionend', () => { composing = false; commit(); });
      doc.addEventListener('input', event => { if (!composing && !event.isComposing) commit(); });
      const chunkSize = 200000;
      function imageFiles(data) {
        const out = [];
        for (const item of Array.from((data && data.items) || [])) {
          if (item.kind === 'file' && String(item.type || '').indexOf('image/') === 0) {
            const file = item.getAsFile();
            if (file) out.push(file);
          }
        }
        return out;
      }
      function pictureWins(text, files) {
        if (!files.length) return false;
        const trimmed = String(text || '').trim();
        if (!trimmed) return true;
        if (trimmed.indexOf('\n') !== -1 || trimmed.length > 300) return false;
        return /^https?:\/\//i.test(trimmed) || /\.(png|jpe?g|gif|webp|heic|tiff?|bmp)$/i.test(trimmed);
      }
      function sendFile(file) {
        if (!file || file.size <= 0 || file.size > 20000000) return Promise.resolve();
        return new Promise(resolve => {
          const reader = new FileReader();
          reader.onload = () => {
            const raw = String(reader.result || '');
            const data = raw.slice(raw.indexOf(',') + 1);
            if (!data) { resolve(); return; }
            const id = String(Date.now()) + Math.random().toString(16).slice(2);
            const total = Math.ceil(data.length / chunkSize);
            bridge.postMessage({generation, imageStart: id, type: file.type || 'image/png', total: String(total)});
            for (let i = 0; i < total; i++) {
              bridge.postMessage({generation, imageChunk: id, index: String(i), data: data.slice(i * chunkSize, (i + 1) * chunkSize)});
            }
            bridge.postMessage({generation, imageEnd: id});
            resolve();
          };
          reader.onerror = () => resolve();
          reader.readAsDataURL(file);
        });
      }
      async function sendFiles(files) {
        for (const file of files) await sendFile(file);
      }
      // Never insert arbitrary HTML or a remote image address. A picture becomes an attachment.
      doc.addEventListener('paste', event => {
        event.preventDefault();
        const text = event.clipboardData ? event.clipboardData.getData('text/plain') : '';
        const files = imageFiles(event.clipboardData);
        if (pictureWins(text, files)) { sendFiles(files); return; }
        // A screenshot has no file the page can read. A paragraph of text still wins.
        const trimmed = text.trim();
        if (trimmed.indexOf('\n') !== -1 || trimmed.length > 300) {
          if (text) document.execCommand('insertText', false, text);
          return;
        }
        bridge.postMessage({generation, readPasteboard: '1', fallback: text});
      });
      doc.addEventListener('drop', event => {
        const files = imageFiles(event.dataTransfer);
        if (files.length) { event.preventDefault(); sendFiles(files); return; }
        if (Array.from(event.dataTransfer?.types || []).some(t => t !== 'text/plain') || !doc.contains(getSelection()?.anchorNode)) {
          event.preventDefault();
        }
      });
      doc.addEventListener('click', event => {
        const link = event.target.closest('a');
        if (!link) return;
        event.preventDefault();
        if (event.metaKey) bridge.postMessage({generation, link: link.getAttribute('href')});
      });

      // Publish formatting through the same input and undo path as typing.
      window.dearEdit = (command, value, expectedGeneration) => {
        if (expectedGeneration !== generation) return;
        doc.focus();
        if (!doc.contains(getSelection()?.anchorNode)) getSelection()?.collapse(doc, 0);
        if (command === 'checklist') {
          const selection = getSelection();
          const currentItem = () => (selection.anchorNode?.parentElement?.closest('li'));
          if (!currentItem()) {
            if (selection.anchorNode?.parentElement?.closest('h1,h2,h3,h4,h5,h6,pre')) {
              document.execCommand('formatBlock', false, 'p');
            }
            document.execCommand('insertUnorderedList');
          }
          const item = currentItem();
          if (item && !item.querySelector(':scope > input')) {
            const caret = selection.getRangeAt(0).cloneRange();
            selection.collapse(item, 0);
            document.execCommand('insertHTML', false, '<input type="checkbox" disabled> ');
            selection.removeAllRanges();
            selection.addRange(caret);
          }
        } else {
          document.execCommand(command, false, value);
        }
        if (!composing) commit();
      };
      let drag = null;
      function place(node, width, x, y) {
        const bounds = doc.getBoundingClientRect();
        const maxW = Math.max(48, bounds.width);
        const maxH = Math.max(bounds.height, doc.scrollHeight);
        width = Math.round(Math.max(48, Math.min(width, maxW)));
        x = Math.round(Math.max(0, Math.min(x, maxW - 24)));
        y = Math.round(Math.max(0, Math.min(y, maxH - 24)));
        node.classList.add('placed');
        node.dataset.width = String(width);
        node.dataset.x = String(x);
        node.dataset.y = String(y);
        node.style.width = width + 'px';
        node.style.left = x + 'px';
        node.style.top = y + 'px';
      }
      function targetElement(event) {
        const node = event.target;
        return node && node.nodeType === 1 ? node : node && node.parentElement;
      }
      doc.addEventListener('pointerdown', event => {
        const target = targetElement(event);
        const frame = target && target.closest('.canvas-image');
        if (!frame || !doc.contains(frame)) return;
        event.preventDefault();
        const rect = frame.getBoundingClientRect();
        const canvas = doc.getBoundingClientRect();
        drag = {
          frame,
          mode: target.closest('.canvas-resize') ? 'resize' : 'move',
          sx: event.clientX, sy: event.clientY,
          x: rect.left - canvas.left + doc.scrollLeft,
          y: rect.top - canvas.top + doc.scrollTop,
          width: rect.width || Number(frame.dataset.width) || 320,
        };
        frame.setPointerCapture(event.pointerId);
      });
      doc.addEventListener('pointermove', event => {
        if (!drag) return;
        if (drag.mode === 'resize') place(drag.frame, drag.width + event.clientX - drag.sx, drag.x, drag.y);
        else place(drag.frame, drag.width, drag.x + event.clientX - drag.sx, drag.y + event.clientY - drag.sy);
      });
      const endDrag = () => { if (!drag) return; drag = null; commit(); };
      doc.addEventListener('pointerup', endDrag);
      doc.addEventListener('pointercancel', endDrag);
      document.execCommand('defaultParagraphSeparator', false, 'p');
      doc.focus({preventScroll: true});
    })();
    """#
}
#endif
