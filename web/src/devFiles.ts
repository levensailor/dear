// Access to a Dev folder the user picked in this browser. The handle stays in IndexedDB and is never synced.

const databaseName = 'dear-dev';
const storeName = 'roots';
const rootKey = 'dev';

type DirectoryHandle = FileSystemDirectoryHandle;
type Permitted = DirectoryHandle & {
  queryPermission(descriptor: { mode: 'readwrite' }): Promise<PermissionState>;
  requestPermission(descriptor: { mode: 'readwrite' }): Promise<PermissionState>;
};

export function devFolderSupported(): boolean {
  return typeof window !== 'undefined' && 'showDirectoryPicker' in window;
}

function openDB(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(databaseName, 1);
    request.onupgradeneeded = () => request.result.createObjectStore(storeName);
    request.onerror = () => reject(request.error);
    request.onsuccess = () => resolve(request.result);
  });
}

export async function savedDevRoot(): Promise<DirectoryHandle | null> {
  try {
    const db = await openDB();
    const handle = await new Promise<DirectoryHandle | undefined>((resolve, reject) => {
      const request = db.transaction(storeName).objectStore(storeName).get(rootKey);
      request.onerror = () => reject(request.error);
      request.onsuccess = () => resolve(request.result as DirectoryHandle | undefined);
    });
    db.close();
    if (!handle) return null;
    const permitted = handle as Permitted;
    const permission = await permitted.queryPermission({ mode: 'readwrite' });
    if (permission !== 'granted') {
      const next = await permitted.requestPermission({ mode: 'readwrite' });
      if (next !== 'granted') return null;
    }
    return handle;
  } catch {
    return null;
  }
}

export async function chooseDevRoot(): Promise<DirectoryHandle> {
  const picker = (window as Window & { showDirectoryPicker?: (options: { mode: 'readwrite'; id: string }) => Promise<DirectoryHandle> }).showDirectoryPicker;
  if (!picker) throw new Error('This browser cannot edit local folders. Open the project on the Mac that has the folder.');
  const handle = await picker({ mode: 'readwrite', id: 'dear-dev' });
  const db = await openDB();
  await new Promise<void>((resolve, reject) => {
    const request = db.transaction(storeName, 'readwrite').objectStore(storeName).put(handle, rootKey);
    request.onerror = () => reject(request.error);
    request.onsuccess = () => resolve();
  });
  db.close();
  return handle;
}

export type DevEntry = { path: string; name: string; directory: boolean };

const skipped = new Set(['node_modules']);

async function projectHandle(root: DirectoryHandle, project: string): Promise<DirectoryHandle> {
  if (root.name === project) return root;
  return root.getDirectoryHandle(project);
}

function childParts(relative: string): string[] {
  const parts = relative.split('/').filter(Boolean);
  if (parts.some(part => part === '.' || part === '..')) throw new Error('That file is outside the project.');
  return parts;
}

async function directoryAt(project: DirectoryHandle, relative: string): Promise<DirectoryHandle> {
  let current = project;
  for (const part of childParts(relative)) current = await current.getDirectoryHandle(part);
  return current;
}

export async function devEntries(root: DirectoryHandle, project: string, relative = ''): Promise<DevEntry[]> {
  const folder = await directoryAt(await projectHandle(root, project), relative);
  const entries: DevEntry[] = [];
  for await (const [name, handle] of folder.entries()) {
    if (name.startsWith('.') || skipped.has(name)) continue;
    const path = relative ? `${relative}/${name}` : name;
    entries.push({ path, name, directory: handle.kind === 'directory' });
  }
  entries.sort((a, b) => (a.directory === b.directory ? a.name.localeCompare(b.name) : a.directory ? -1 : 1));
  return entries;
}

const images = new Set(['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico', 'heic']);

export async function devRead(root: DirectoryHandle, project: string, relative: string): Promise<{ text?: string; imageURL?: string; binary?: boolean }> {
  const parts = childParts(relative);
  const name = parts.pop();
  if (!name) throw new Error('Choose a file.');
  const folder = await directoryAt(await projectHandle(root, project), parts.join('/'));
  const file = await (await folder.getFileHandle(name)).getFile();
  const ext = name.split('.').pop()?.toLowerCase() ?? '';
  if (images.has(ext)) return { imageURL: URL.createObjectURL(file) };
  if (file.size > 1_000_000) return { binary: true };
  const text = await file.text();
  if (text.includes('\0')) return { binary: true };
  return { text };
}

export async function devWrite(root: DirectoryHandle, project: string, relative: string, text: string): Promise<void> {
  const parts = childParts(relative);
  const name = parts.pop();
  if (!name) throw new Error('Choose a file.');
  const folder = await directoryAt(await projectHandle(root, project), parts.join('/'));
  const handle = await folder.getFileHandle(name);
  const writable = await handle.createWritable();
  await writable.write(text);
  await writable.close();
}
