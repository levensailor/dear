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
        // Math keeps the Markdown it came from, drawn or not.
        if (node.dataset.markdown) return node.dataset.markdown;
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
        if (node.dataset.markdown) return node.dataset.markdown;
        if (/^h[1-6]$/.test(name)) {
          const value = inlineNodes(children(node)).replace(/\s+(#+)\s*$/, part => part.replace(/#/g, '\\' + '#'));
          return value ? '#'.repeat(Number(name[1])) + ' ' + value : '';
        }
        if (name === 'pre') {
          const code = node.querySelector('code') || node.firstElementChild;
          const lang = code?.className.match(/^language-([\w+#.-]+)$/)?.[1] || '';
          let value = plain(code ? code.innerText : node.innerText);
          if (code && code.firstChild && code.firstChild.localName === 'br') value = value.replace(/^\n/, '');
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
        return (doc.dataset.titlePrefix || '') + flow(children(doc), true) + doc.dataset.trailing;
      }

      // RichRender draws math and diagrams after this runs. A block untouched before drawing stays untouched.
      window.dearRenderedBlocks = drawn => {
        for (const [node, html] of drawn) {
          const original = originals.get(node.dataset.block);
          if (original && original.html === html) original.html = node.outerHTML;
        }
      };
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
        const insideCode = getSelection()?.anchorNode?.parentElement?.closest('pre, code') ? '1' : '0';
        if (trimmed.indexOf('\n') !== -1 || trimmed.length > 300) {
          if (text) bridge.postMessage({generation, pasteText: text, insideCode});
          return;
        }
        bridge.postMessage({generation, readPasteboard: '1', fallback: text, insideCode});
      });
      doc.addEventListener('drop', event => {
        const files = imageFiles(event.dataTransfer);
        if (files.length) { event.preventDefault(); sendFiles(files); return; }
        if (Array.from(event.dataTransfer?.types || []).some(t => t !== 'text/plain') || !doc.contains(getSelection()?.anchorNode)) {
          event.preventDefault();
        }
      });
      // Remember the box before the click. WebKit may toggle it, or leave it alone inside the editable note.
      let boxBefore = null;
      doc.addEventListener('pointerdown', event => {
        const target = event.target;
        const box = target && target.closest ? target.closest('input[type=checkbox]') : null;
        boxBefore = box && doc.contains(box) ? box.checked : null;
      }, true);
      doc.addEventListener('click', event => {
        const target = event.target;
        const box = target && target.closest ? target.closest('input[type=checkbox]') : null;
        if (box && doc.contains(box)) {
          const start = boxBefore;
          boxBefore = null;
          setTimeout(() => {
            if (start !== null && box.checked === start) box.checked = !start;
            box.toggleAttribute('checked', box.checked);
            const item = box.closest('li');
            if (item) item.classList.toggle('done', box.checked);
            commit();
          }, 0);
          return;
        }
        const link = target && target.closest ? target.closest('a') : null;
        if (!link) return;
        event.preventDefault();
        if (event.metaKey) bridge.postMessage({generation, link: link.getAttribute('href')});
      }, true);

      // Publish formatting through the same input and undo path as typing.
      window.dearInsertPaste = (text, language, expectedGeneration) => {
        if (expectedGeneration !== generation) return;
        doc.focus();
        if (language === null || language === undefined) {
          document.execCommand('insertText', false, text);
        } else {
          const lang = String(language);
          const code = String(text).replace(/\r\n/g, '\n').replace(/\n$/, '');
          const escape = value => value.replace(/[&<>"]/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[ch]));
          const body = '<br>' + escape(code).replace(/\n/g, '<br>');
          const html = '<pre data-code-lang="' + escape(lang) + '"><code' + (lang ? ' class="language-' + escape(lang) + '"' : '') + '>' + body + '</code></pre><p><br></p>';
          if (!document.execCommand('insertHTML', false, html)) {
            const pre = document.createElement('pre');
            pre.dataset.codeLang = lang;
            const codeEl = document.createElement('code');
            if (lang) codeEl.className = 'language-' + lang;
            codeEl.textContent = code;
            pre.append(codeEl);
            doc.append(pre);
          }
          const selection = getSelection();
          const node = selection && selection.anchorNode;
          const el = node && (node.nodeType === 1 ? node : node.parentElement);
          const pre = (el && el.closest('pre'))
            || (el && el.localName === 'p' && el.previousElementSibling)
            || (el && el.previousElementSibling)
            || doc.querySelector('pre:last-of-type');
          placeCaretAfterCode(pre && pre.localName === 'pre' ? pre : null);
        }
        commit();
      };
      function caretAtEnd(block, range) {
        if (!range.collapsed) return false;
        const tail = document.createRange();
        tail.selectNodeContents(block);
        tail.setStart(range.endContainer, range.endOffset);
        return tail.toString().replace(/\u00a0/g, ' ').trim() === '';
      }
      function placeCaretAfterCode(known) {
        const selection = getSelection();
        const node = selection && selection.anchorNode;
        const pre = known || (node && (node.nodeType === 1 ? node : node.parentElement) && (node.nodeType === 1 ? node : node.parentElement).closest('pre'))
          || doc.querySelector('pre:last-of-type');
        if (!pre || !doc.contains(pre)) return;
        if (pre.parentElement && pre.parentElement !== doc) pre.parentElement.after(pre);
        let next = pre.nextElementSibling;
        if (!next || next.localName !== 'p') {
          next = document.createElement('p');
          next.append(document.createElement('br'));
          pre.after(next);
        }
        const range = document.createRange();
        range.setStart(next, 0);
        range.collapse(true);
        if (selection) { selection.removeAllRanges(); selection.addRange(range); }
      }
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
            const box = document.createElement('input');
            box.type = 'checkbox';
            box.contentEditable = 'false';
            item.insertBefore(document.createTextNode(' '), item.firstChild);
            item.insertBefore(box, item.firstChild);
          }
          const placed = currentItem();
          if (placed) {
            const box = placed.querySelector(':scope > input');
            const range = document.createRange();
            const span = placed.querySelector(':scope > span');
            const text = box && box.nextSibling;
            if (span) range.setStart(span, 0);
            else if (text && text.nodeType === Node.TEXT_NODE) range.setStart(text, text.data.startsWith(' ') ? 1 : 0);
            else if (box) range.setStartAfter(box);
            else range.setStart(placed, 0);
            range.collapse(true);
            selection.removeAllRanges();
            selection.addRange(range);
          }
        } else {
          document.execCommand(command, false, value);
        }
        if (!composing) commit();
      };
      const imageSelector = '.canvas-image, .image-chip';
      let stickUntil = 0;
      const imageFrames = () => Array.from(doc.querySelectorAll(imageSelector));
      const clearImages = () => imageFrames().forEach(frame => frame.classList.remove('is-selected'));
      const selectImage = frame => { clearImages(); frame.classList.add('is-selected'); };
      const imageOf = target => {
        const node = target && target.nodeType === 1 ? target : target && target.parentElement;
        const frame = node && node.closest(imageSelector);
        return frame && doc.contains(frame) ? frame : null;
      };
      const removeImage = frame => {
        const parent = frame.parentNode, next = frame.nextSibling;
        frame.remove();
        document.querySelectorAll('.image-menu').forEach(node => node.remove());
        if (parent) {
          const range = document.createRange();
          range.setStart(parent, next ? Array.prototype.indexOf.call(parent.childNodes, next) : parent.childNodes.length);
          range.collapse(true);
          const selection = getSelection();
          if (selection) { selection.removeAllRanges(); selection.addRange(range); }
        }
        commit();
      };
      function openImageMenu(x, y, onDelete) {
        document.querySelectorAll('.image-menu').forEach(node => node.remove());
        const panel = document.createElement('div');
        panel.className = 'image-menu';
        panel.setAttribute('role', 'menu');
        const button = document.createElement('button');
        button.type = 'button';
        button.textContent = 'Delete Image';
        const close = () => { panel.remove(); document.removeEventListener('pointerdown', dismiss, true); };
        button.addEventListener('click', event => { event.preventDefault(); close(); onDelete(); });
        panel.append(button);
        const paint = getComputedStyle(doc);
        panel.style.setProperty('--menu-bg', paint.getPropertyValue('--bg').trim() || paint.backgroundColor);
        panel.style.setProperty('--menu-fg', paint.getPropertyValue('--text').trim() || paint.color);
        panel.style.setProperty('--menu-accent', paint.getPropertyValue('--accent').trim() || paint.color);
        document.body.append(panel);
        panel.style.left = Math.min(x, innerWidth - panel.offsetWidth - 8) + 'px';
        panel.style.top = Math.min(y, innerHeight - panel.offsetHeight - 8) + 'px';
        const dismiss = event => { if (panel.contains(event.target)) return; close(); };
        document.addEventListener('pointerdown', dismiss, true);
      }
      const stepNode = (node, backward) => {
        if (!node || node === doc) return null;
        const sibling = backward ? node.previousSibling : node.nextSibling;
        if (sibling) return sibling;
        return node.parentNode && node.parentNode !== doc ? stepNode(node.parentNode, backward) : null;
      };
      const imageNeighbor = (range, backward) => {
        let node = range.startContainer;
        if (node.nodeType === Node.TEXT_NODE) {
          if (backward ? range.startOffset > 0 : range.startOffset < node.length) return null;
          node = stepNode(node, backward);
        } else node = node.childNodes[backward ? range.startOffset - 1 : range.startOffset] || stepNode(node, backward);
        for (let i = 0; node && i < 6; i++) {
          if (node.nodeType === 1 && node.matches(imageSelector)) return node;
          if (node.nodeType === 1 && node.localName === 'br') { node = stepNode(node, backward); continue; }
          if (node.nodeType === Node.TEXT_NODE && /^[\s\u00a0]*$/.test(node.data)) { node = stepNode(node, backward); continue; }
          return null;
        }
        return null;
      };
      doc.addEventListener('pointerdown', event => {
        const frame = imageOf(event.target);
        if (!frame) { if (event.button === 0) clearImages(); return; }
        stickUntil = Date.now() + 400;
        selectImage(frame);
        doc.focus();
      });
      // Return keeps the line break, the way the Markdown source does. A blank line starts a new paragraph.
      const lineIsEmpty = (range, paragraph) => {
        let node = range.startContainer, offset = range.startOffset;
        if (node.nodeType === Node.TEXT_NODE) {
          const text = node.data.replace(/\u00a0/g, ' ');
          if (text.slice(0, offset).trim() || text.slice(offset).trim()) return false;
          node = node.previousSibling;
        } else node = node.childNodes[offset - 1] || null;
        while (node && node !== paragraph) {
          if (node.nodeType === 1 && node.localName === 'br') return true;
          if (node.nodeType === 1 && node.matches('img, .canvas-image, input')) return false;
          if ((node.textContent || '').replace(/\u00a0/g, ' ').trim()) return false;
          node = node.previousSibling;
        }
        return true;
      };
      const taskInput = item => item.querySelector(':scope > input[type=checkbox]');
      const itemIsEmpty = item => {
        const copy = item.cloneNode(true);
        copy.querySelectorAll('input[type=checkbox], ul, ol').forEach(node => node.remove());
        return !(copy.textContent || '').replace(/\u00a0/g, ' ').trim();
      };
      const placeCaret = item => {
        const selection = getSelection();
        const box = taskInput(item);
        const range = document.createRange();
        const span = item.querySelector(':scope > span');
        if (span) range.setStart(span, 0);
        else {
          const after = box && box.nextSibling;
          if (after && after.nodeType === Node.TEXT_NODE) range.setStart(after, after.data.startsWith(' ') ? 1 : 0);
          else if (box) range.setStartAfter(box);
          else range.setStart(item, 0);
        }
        range.collapse(true);
        selection.removeAllRanges();
        selection.addRange(range);
      };
      const continueItem = item => {
        const selection = getSelection();
        const range = selection.getRangeAt(0);
        if (!range.collapsed) range.deleteContents();
        const list = item.parentElement;
        if (!list) return;
        if (itemIsEmpty(item) && !item.querySelector(':scope > ul, :scope > ol')) {
          const paragraph = document.createElement('p');
          paragraph.append(document.createElement('br'));
          const following = item.nextElementSibling;
          item.remove();
          if (!list.children.length) list.replaceWith(paragraph);
          else if (!following) list.after(paragraph);
          else {
            const rest = document.createElement(list.localName);
            let next = following;
            while (next) {
              const sibling = next.nextElementSibling;
              rest.append(next);
              next = sibling;
            }
            list.after(paragraph);
            paragraph.after(rest);
          }
          const caret = document.createRange();
          caret.setStart(paragraph, 0);
          caret.collapse(true);
          selection.removeAllRanges();
          selection.addRange(caret);
          return;
        }
        const box = taskInput(item);
        const afterBox = document.createRange();
        if (box) afterBox.setStartAfter(box);
        if (box && range.compareBoundaryPoints(Range.START_TO_START, afterBox) < 0) {
          const after = box.nextSibling;
          if (after && after.nodeType === Node.TEXT_NODE) range.setStart(after, after.data.startsWith(' ') ? 1 : 0);
          else range.setStartAfter(box);
          range.collapse(true);
        }
        const next = document.createElement('li');
        if (item.className) next.className = item.className.replace(/\bdone\b/, '').trim();
        const tail = document.createRange();
        tail.setStart(range.startContainer, range.startOffset);
        tail.setEnd(item, item.childNodes.length);
        next.append(tail.extractContents());
        next.querySelectorAll('input[type=checkbox]').forEach(node => node.remove());
        if (box) {
          const input = document.createElement('input');
          input.type = 'checkbox';
          input.contentEditable = 'false';
          const span = document.createElement('span');
          while (next.firstChild) span.append(next.firstChild);
          next.append(input, document.createTextNode(' '), span);
        } else if (!(next.textContent || '').replace(/\u00a0/g, ' ').trim() && !next.querySelector('ul, ol, br')) {
          next.append(document.createElement('br'));
        }
        item.after(next);
        placeCaret(next);
      };
      const nestItem = (item, outdent) => {
        const list = item.parentElement;
        if (!list || (list.localName !== 'ul' && list.localName !== 'ol')) return false;
        if (outdent) {
          const host = list.parentElement;
          if (!host || host.localName !== 'li') return false;
          host.after(item);
          if (!list.children.length) list.remove();
          placeCaret(item);
          return true;
        }
        const previous = item.previousElementSibling;
        if (!previous || previous.localName !== 'li') return false;
        let nested = Array.from(previous.children).find(child => child.localName === list.localName);
        if (!nested) {
          nested = document.createElement(list.localName);
          previous.append(nested);
        }
        nested.append(item);
        placeCaret(item);
        return true;
      };
      doc.addEventListener('keydown', event => {
        if ((event.metaKey || event.ctrlKey) && !event.altKey && (event.key === 'z' || event.key === 'Z' || event.key === 'y')) {
          setTimeout(commit, 0);
        }
        if (event.key === 'Tab' && !event.altKey && !event.metaKey && !event.ctrlKey && !event.isComposing) {
          const selection = getSelection();
          const start = selection && selection.anchorNode ? (selection.anchorNode.nodeType === 1 ? selection.anchorNode : selection.anchorNode.parentElement) : null;
          const item = start && start.closest('li');
          if (item && doc.contains(item) && nestItem(item, event.shiftKey)) {
            event.preventDefault();
            commit();
            return;
          }
        }
        if (event.key === 'Enter' && !event.shiftKey && !event.altKey && !event.metaKey && !event.ctrlKey && !event.isComposing) {
          const selection = getSelection();
          if (selection.rangeCount && doc.contains(selection.anchorNode)) {
            const start = selection.anchorNode.nodeType === 1 ? selection.anchorNode : selection.anchorNode.parentElement;
            const item = start && start.closest('li');
            if (item && doc.contains(item)) {
              event.preventDefault();
              continueItem(item);
              commit();
              return;
            }
            const pre = start && start.closest('pre');
            if (pre && doc.contains(pre)) {
              const range = selection.getRangeAt(0);
              if (caretAtEnd(pre, range)) {
                event.preventDefault();
                placeCaretAfterCode(pre);
                commit();
              }
              return;
            }
            if (start && !start.closest('table, h1, h2, h3, h4, h5, h6')) {
              const paragraph = start.closest('p');
              if (paragraph || start === doc || doc.contains(start)) {
                event.preventDefault();
                const range = selection.getRangeAt(0);
                if (!range.collapsed) range.deleteContents();
                const block = paragraph || doc;
                document.execCommand(lineIsEmpty(selection.getRangeAt(0), block) && block !== doc ? 'insertParagraph' : 'insertLineBreak');
                commit();
                return;
              }
            }
          }
        }
        if ((event.key !== 'Backspace' && event.key !== 'Delete') || event.altKey || event.metaKey || event.ctrlKey) return;
        const selected = doc.querySelector(imageSelector + '.is-selected');
        if (selected) { event.preventDefault(); removeImage(selected); return; }
        const selection = getSelection();
        if (!selection.rangeCount || !doc.contains(selection.anchorNode)) return;
        const range = selection.getRangeAt(0);
        if (!range.collapsed) {
          const hit = imageFrames().filter(frame => range.intersectsNode(frame));
          if (!hit.length) return;
          event.preventDefault();
          hit.forEach(frame => frame.remove());
          commit();
          return;
        }
        const frame = imageNeighbor(range, event.key === 'Backspace');
        if (!frame) return;
        event.preventDefault();
        removeImage(frame);
      });
      doc.addEventListener('contextmenu', event => {
        const frame = imageOf(event.target);
        if (!frame) return;
        event.preventDefault();
        selectImage(frame);
        openImageMenu(event.clientX, event.clientY, () => removeImage(frame));
      });
      document.addEventListener('selectionchange', () => { if (Date.now() < stickUntil) return; clearImages(); });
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
        if (event.button !== 0) return;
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
    })();
    """#
}
#endif
