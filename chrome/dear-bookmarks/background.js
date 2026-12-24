const host = 'com.levensailor.dear.bookmarks';
let port = null;
let quiet = 0;
const pendingClips = new Map();

function flatten(nodes, parentId) {
  const out = [];
  for (const node of nodes) {
    if (node.id !== '0') {
      out.push({
        id: node.id,
        parentId: parentId || node.parentId || '0',
        title: node.title || '',
        ...(node.url ? { url: node.url } : {}),
        unmodifiable: node.unmodifiable === 'managed',
      });
    }
    if (node.children) out.push(...flatten(node.children, node.id));
  }
  return out;
}

function reply(message) {
  try { port?.postMessage(message); } catch (error) {
    port?.postMessage({ type: 'result', ok: false, error: String(error) });
  }
}

async function tree() {
  const nodes = flatten(await chrome.bookmarks.getTree(), null);
  reply({ type: 'tree', nodes });
}

async function handle(message) {
  if (message?.type === 'clipResult') {
    const pending = pendingClips.get(message.id);
    if (pending) {
      pendingClips.delete(message.id);
      clearTimeout(pending.timer);
      pending.resolve(message);
    }
    return;
  }

  quiet += 1;
  try {
    if (message.type === 'getTree') {
      await tree();
      return;
    }
    if (message.type === 'create') {
      const created = await chrome.bookmarks.create({
        parentId: message.parentId,
        title: message.title || '',
        ...(message.url ? { url: message.url } : {}),
      });
      reply({ type: 'result', ok: true, id: created.id });
      return;
    }
    if (message.type === 'update') {
      const changes = { title: message.title || '' };
      if (message.url) changes.url = message.url;
      await chrome.bookmarks.update(message.id, changes);
      reply({ type: 'result', ok: true, id: message.id });
      return;
    }
    if (message.type === 'move') {
      await chrome.bookmarks.move(message.id, { parentId: message.parentId });
      reply({ type: 'result', ok: true, id: message.id });
      return;
    }
    if (message.type === 'remove') {
      if (message.folder) await chrome.bookmarks.removeTree(message.id);
      else await chrome.bookmarks.remove(message.id);
      reply({ type: 'result', ok: true, id: message.id });
      return;
    }
    reply({ type: 'result', ok: false, error: 'Unknown request.' });
  } catch (error) {
    reply({ type: 'result', ok: false, error: error?.message || String(error) });
  } finally {
    setTimeout(() => { quiet = Math.max(0, quiet - 1); }, 500);
  }
}

function notify() {
  if (quiet > 0 || !port) return;
  try { port.postMessage({ type: 'changed' }); } catch (_) { /* the next connection retries */ }
}

function rejectPendingClips(errorMessage) {
  for (const [id, pending] of pendingClips.entries()) {
    clearTimeout(pending.timer);
    pending.resolve({ type: 'clipResult', id, ok: false, error: errorMessage });
  }
  pendingClips.clear();
}

function connect() {
  if (port) return;
  port = chrome.runtime.connectNative(host);
  port.onMessage.addListener(message => { void handle(message); });
  port.onDisconnect.addListener(() => {
    port = null;
    rejectPendingClips('Open Dear on your Mac to clip pages.');
    setTimeout(connect, 2000);
  });
  try { port.postMessage({ type: 'hello' }); } catch (_) { port = null; }
}

function sendClipToDear(payload) {
  connect();
  if (!port) {
    return Promise.resolve({
      type: 'clipResult',
      id: payload.id,
      ok: false,
      error: 'Open Dear on your Mac to clip pages.',
    });
  }

  return new Promise(resolve => {
    const timer = setTimeout(() => {
      pendingClips.delete(payload.id);
      resolve({
        type: 'clipResult',
        id: payload.id,
        ok: false,
        error: 'Dear did not respond. Make sure Dear is open on your Mac.',
      });
    }, 8000);

    pendingClips.set(payload.id, { resolve, timer });
    try {
      port.postMessage(payload);
    } catch (error) {
      clearTimeout(timer);
      pendingClips.delete(payload.id);
      resolve({
        type: 'clipResult',
        id: payload.id,
        ok: false,
        error: error?.message || 'Could not reach Dear on your Mac.',
      });
    }
  });
}

async function clipActiveTab() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (!tab?.id) {
    return { ok: false, error: 'No active tab to clip.' };
  }
  if (!tab.url || (!tab.url.startsWith('http://') && !tab.url.startsWith('https://'))) {
    return { ok: false, error: 'Only web pages can be clipped.' };
  }

  const results = await chrome.scripting.executeScript({
    target: { tabId: tab.id },
    files: ['clip-content.js'],
  });
  const clipped = results?.[0]?.result;
  const markdown = typeof clipped?.markdown === 'string' ? clipped.markdown.trim() : '';
  if (!markdown) {
    return { ok: false, error: 'No readable content found on this page.' };
  }

  const id = crypto.randomUUID();
  const payload = {
    type: 'clip',
    id,
    title: (clipped.title || tab.title || '').trim(),
    url: (clipped.url || tab.url || '').trim(),
    markdown,
    selection: Boolean(clipped.selection),
  };

  const result = await sendClipToDear(payload);
  return {
    ok: Boolean(result?.ok),
    noteId: result?.noteId || '',
    title: result?.title || payload.title,
    selection: payload.selection,
    error: result?.error || '',
  };
}

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type === 'clipActiveTab') {
    clipActiveTab()
      .then(sendResponse)
      .catch(error => sendResponse({ ok: false, error: error?.message || String(error) }));
    return true;
  }
  return false;
});

chrome.bookmarks.onCreated.addListener(notify);
chrome.bookmarks.onChanged.addListener(notify);
chrome.bookmarks.onMoved.addListener(notify);
chrome.bookmarks.onRemoved.addListener(notify);
connect();
