import { useEffect, useRef, type CSSProperties } from 'react';
import type { Theme } from './appearance.ts';
import type { ImageHints } from './describe.ts';
import { boardBody, readBoard, type InspirationBoard } from './inspiration.ts';
import type { Note } from './library.ts';

export type DescribeImage = (image: string, hints: ImageHints) => Promise<string>;
type GlobeHandle = { load: (board: InspirationBoard) => void; destroy?: () => void };

declare global {
  interface Window {
    THREE?: unknown;
    DearInspiration?: { mount: (host: HTMLElement, options: { board: InspirationBoard; onChange: (board: InspirationBoard) => void; describe?: DescribeImage }) => GlobeHandle };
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

export function InspirationView({ note, onSave, describe, theme }: {
  note: Note | undefined;
  onSave: (note: Note, body: string) => void;
  describe?: DescribeImage;
  theme: Theme;
}) {
  const host = useRef<HTMLDivElement>(null);
  const handle = useRef<GlobeHandle | null>(null);
  const applied = useRef('');
  const noteRef = useRef(note);
  noteRef.current = note;
  const saveRef = useRef(onSave);
  saveRef.current = onSave;
  const describeRef = useRef(describe);
  describeRef.current = describe;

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
        describe: (image, hints) => describeRef.current ? describeRef.current(image, hints) : Promise.resolve(''),
      });
    })();
    return () => {
      cancel = true;
      handle.current?.destroy?.();
      handle.current = null;
    };
  }, []);

  useEffect(() => {
    if (!note || !handle.current || note.body === applied.current) return;
    applied.current = note.body;
    handle.current.load(readBoard(note.body));
  }, [note?.id, note?.body]);

  // Update the same stage as the native host. Remounting loses the camera and open inspector.
  const style = {
    '--dear-background': theme.background,
    '--dear-sidebar': theme.sidebar,
    '--dear-text': theme.text,
    '--dear-accent': theme.accent,
    '--dear-link': theme.link,
    colorScheme: theme.isDark ? 'dark' : 'light',
  } as CSSProperties;
  return <div className="inspiration-board" ref={host} style={style}
    data-insp-profile={theme.id.replace(/-(light|dark)$/, '')} />;
}
