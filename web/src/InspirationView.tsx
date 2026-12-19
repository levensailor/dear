import { useEffect, useRef } from 'react';
import { boardBody, readBoard, type InspirationBoard } from './inspiration.ts';
import type { Note } from './library.ts';

declare global {
  interface Window {
    THREE?: unknown;
    DearInspiration?: { mount: (host: HTMLElement, options: { board: InspirationBoard; onChange: (board: InspirationBoard) => void }) => { load: (board: InspirationBoard) => void } };
  }
}

function loadScript(src: string): Promise<void> {
  const existing = document.querySelector(`script[src="${src}"]`);
  if (existing) return existing.getAttribute('data-ready') === '1' ? Promise.resolve() : new Promise((resolve, reject) => {
    existing.addEventListener('load', () => resolve());
    existing.addEventListener('error', () => reject(new Error(src)));
  });
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = src;
    script.onload = () => { script.dataset.ready = '1'; resolve(); };
    script.onerror = () => reject(new Error(src));
    document.head.appendChild(script);
  });
}

export function InspirationView({ note, onSave }: { note: Note | undefined; onSave: (note: Note, body: string) => void }) {
  const host = useRef<HTMLDivElement>(null);
  const handle = useRef<{ load: (board: InspirationBoard) => void } | null>(null);
  const applied = useRef('');
  const noteRef = useRef(note);
  noteRef.current = note;
  const saveRef = useRef(onSave);
  saveRef.current = onSave;

  useEffect(() => {
    let cancel = false;
    const el = host.current;
    if (!el) return;
    void (async () => {
      if (!document.querySelector('link[data-inspiration]')) {
        const link = document.createElement('link');
        link.rel = 'stylesheet';
        link.href = '/inspiration/inspiration.css';
        link.dataset.inspiration = '1';
        document.head.appendChild(link);
      }
      await loadScript('/inspiration/three.min.js');
      await loadScript('/inspiration/globe.js');
      if (cancel || !host.current || !window.DearInspiration) return;
      const body = noteRef.current?.body ?? '';
      applied.current = body;
      handle.current = window.DearInspiration.mount(host.current, {
        board: readBoard(body),
        onChange: next => {
          const current = noteRef.current;
          if (!current) return;
          const text = boardBody(next);
          applied.current = text;
          saveRef.current(current, text);
        },
      });
    })();
    return () => { cancel = true; };
  }, []);

  useEffect(() => {
    if (!note || !handle.current || note.body === applied.current) return;
    applied.current = note.body;
    handle.current.load(readBoard(note.body));
  }, [note?.id, note?.body]);

  return <div className="inspiration-board" ref={host} />;
}
