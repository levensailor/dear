export const NATIVE_HOST = 'com.levensailor.dear.bookmarks';
export const STORE_EXTENSION_ID = 'aokndmcookanboiiklabmamfancgakoh';

/**
 * Builds the native messaging request sent from the Chrome extension to Dear on macOS.
 */
export function buildClipMessage({ id, title, url, markdown, selection = false }) {
  if (!id || typeof id !== 'string') {
    throw new Error('Clip request requires a string id.');
  }
  const cleanMarkdown = typeof markdown === 'string' ? markdown.trim() : '';
  if (!cleanMarkdown) {
    throw new Error('Clip request requires non-empty markdown.');
  }
  return {
    type: 'clip',
    id,
    title: typeof title === 'string' ? title.trim() : '',
    url: typeof url === 'string' ? url.trim() : '',
    markdown: cleanMarkdown,
    selection: Boolean(selection),
  };
}

/**
 * Validates and normalizes the native messaging response returned by Dear on macOS.
 */
export function parseClipResult(message) {
  if (!message || typeof message !== 'object' || message.type !== 'clipResult') {
    return null;
  }
  const id = typeof message.id === 'string' ? message.id : '';
  if (!id) return null;
  if (message.ok === true) {
    return {
      id,
      ok: true,
      noteId: typeof message.noteId === 'string' ? message.noteId : '',
      title: typeof message.title === 'string' ? message.title : '',
    };
  }
  return {
    id,
    ok: false,
    error: typeof message.error === 'string' && message.error ? message.error : 'Dear could not save the clip.',
  };
}
