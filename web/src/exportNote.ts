import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import Markdown, { defaultUrlTransform, type Components } from 'react-markdown';
import remarkGfm from 'remark-gfm';

/** Single newlines stay line breaks, as the Mac and iPhone renderers already do. */
export const remarkHardBreaks = () => (tree: { type?: string; children?: { type: string; value?: string; children?: unknown[] }[] }) => {
  const walk = (node: { type?: string; children?: { type: string; value?: string; children?: unknown[] }[] }) => {
    if (!node.children) return;
    const next: { type: string; value?: string; children?: unknown[] }[] = [];
    for (const child of node.children) {
      if (child.type === 'text' && child.value?.includes('\n') && node.type === 'paragraph') {
        child.value.split('\n').forEach((part, index) => {
          if (index) next.push({ type: 'break' });
          if (part) next.push({ type: 'text', value: part });
        });
      } else {
        walk(child);
        next.push(child);
      }
    }
    node.children = next;
  };
  walk(tree);
};
import { frontMatterProperties, frontMatterStrip, splitFrontMatter } from './frontMatter.ts';

// A note as a standalone HTML page, matching the Mac and iPhone export (NoteExport.swift).
// Pictures pasted into a note are data URLs and stay; anything on the web is shown as a link, never loaded.

export const exportPolicy = "default-src 'none'; img-src data:; style-src 'unsafe-inline'";

/** Keeps pasted pictures (data URLs) that the default transform would drop. */
export const noteURL = (value: string) => /^data:image\/(png|jpeg|gif|webp);base64,[a-z0-9+/]+=*$/i.test(value) && value.length <= 1_200_000 ? value : defaultUrlTransform(value);
const safeLink = (href = '') => /^(https?:|mailto:)/i.test(href);
const escapeHTML = (text: string) => text.replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

const components: Components = {
  img: ({ alt, src }) => {
    if (typeof src === 'string' && src.startsWith('data:image/')) return createElement('img', { src, alt: alt ?? '' });
    if (typeof src === 'string' && safeLink(src)) return createElement('a', { href: src, className: 'remote-image' }, alt || src);
    return createElement('span', { className: 'image-chip' }, `[Image: ${alt || 'attachment'}]`);
  },
  a: ({ href, children }) => createElement('a', { href: safeLink(href) ? href : undefined }, children),
  input: ({ type, checked }) => type === 'checkbox' ? createElement('input', { type: 'checkbox', defaultChecked: !!checked, disabled: true }) : null,
};

/** Front matter as the editor's property strip, then the rendered note. */
export function exportFragment(markdown: string): string {
  const { head, rest } = splitFrontMatter(markdown);
  const { tags, rows } = frontMatterStrip(frontMatterProperties(head));
  const strip = tags.length || rows.length
    ? '<div class="front-matter">' + rows.map(row => `<span class="front-matter-row"><span class="front-matter-key">${escapeHTML(row.key)}</span> ${escapeHTML(row.text)}</span>`).join('')
      + tags.map(tag => `<span class="front-matter-tag">#${escapeHTML(tag)}</span>`).join('') + '</div>\n'
    : '';
  return strip + renderToStaticMarkup(createElement(Markdown, { remarkPlugins: [remarkGfm, remarkHardBreaks], skipHtml: true, urlTransform: noteURL, components }, rest));
}

export const exportCSS = `:root { color-scheme: light; }
body { margin: 0; padding: 32px 24px 48px; color: #222; background: #fff; font: 16px/1.5 -apple-system, system-ui, sans-serif; }
article { max-width: 46em; margin: 0 auto; overflow-wrap: break-word; }
h1, h2, h3, h4, h5, h6 { color: #111; line-height: 1.15; margin: 1.1em 0 .45em; break-after: avoid; }
article > :first-child { margin-top: 0; }
p, ul, ol, pre, table, blockquote { margin: 0 0 .9em; }
a { color: #2F6F8F; }
code { font-family: ui-monospace, 'SF Mono', Menlo, monospace; font-size: .92em; background: #EEE; padding: .1em .3em; }
pre { background: #EEE; padding: 12px 14px; border: 1px solid #222; overflow-x: auto; white-space: pre-wrap; line-height: 1.4; }
pre code { padding: 0; background: none; }
blockquote { padding: 0 1em; border-left: 3px solid #E61919; color: #777; }
img { display: block; max-width: 100%; height: auto; break-inside: avoid; }
table { border-collapse: collapse; } th, td { border: 1px solid #BBB; padding: 4px 10px; vertical-align: top; }
th { background: #EEE; text-align: left; } tr { break-inside: avoid; }
ul, ol { padding-left: 1.6em; } li.task-list-item { list-style: none; } li.task-list-item > input { margin: 0 .45em 0 -1.35em; }
del { color: #888; }
.front-matter { display: flex; flex-wrap: wrap; gap: .3em .9em; margin: 0 auto .9em; max-width: 46em; padding-bottom: .55em; border-bottom: 1px solid #DDD; color: #888; font-size: .85em; }
.front-matter-key { font-weight: 700; color: #222; } .front-matter-tag { color: #7A5AA6; }
hr { border: 0; border-top: 1px solid #888; opacity: .5; margin: 1.4em 0; }
@media print { body { padding: 0; } pre { border-color: #888; } }`;

export function exportHTML(title: string, markdown: string): string {
  return `<!DOCTYPE html>
<html><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="${exportPolicy}">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHTML(title)}</title>
<style>${exportCSS}</style></head>
<body><article>
${exportFragment(markdown)}
</article></body></html>
`;
}

/** The note's file name with a new extension, as the Mac names exports. */
export function exportFileName(name: string, ext: string): string {
  const base = name.replace(/\.md$/i, '').replace(/[/:\\?*"<>|\r\n]/g, '-').trim();
  return `${base || 'Note'}.${ext}`;
}
