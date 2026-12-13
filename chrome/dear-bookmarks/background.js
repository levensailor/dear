const host = 'com.levensailor.dear.bookmarks';
let port = null;
let quiet = 0;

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

function connect() {
  if (port) return;
  port = chrome.runtime.connectNative(host);
  port.onMessage.addListener(message => { void handle(message); });
  port.onDisconnect.addListener(() => {
    port = null;
    setTimeout(connect, 2000);
  });
  try { port.postMessage({ type: 'hello' }); } catch (_) { port = null; }
}

chrome.bookmarks.onCreated.addListener(notify);
chrome.bookmarks.onChanged.addListener(notify);
chrome.bookmarks.onMoved.addListener(notify);
chrome.bookmarks.onRemoved.addListener(notify);
connect();
