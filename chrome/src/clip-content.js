import Defuddle, { createMarkdownContent } from 'defuddle/full';

function extractSelectionHtml() {
  const selection = window.getSelection();
  if (!selection || selection.isCollapsed || selection.rangeCount === 0) {
    return null;
  }
  const text = selection.toString().trim();
  if (!text) return null;

  const container = document.createElement('div');
  for (let i = 0; i < selection.rangeCount; i += 1) {
    container.appendChild(selection.getRangeAt(i).cloneContents());
  }
  return { html: container.innerHTML, text };
}

function clipCurrentPage() {
  const url = window.location.href;
  const fallbackTitle = (document.title || '').trim();
  const selected = extractSelectionHtml();

  if (selected) {
    const markdown = (createMarkdownContent(selected.html, url) || selected.text).trim();
    return {
      title: fallbackTitle,
      url,
      markdown,
      selection: true,
    };
  }

  const clone = document.cloneNode(true);
  const parsed = new Defuddle(clone, {
    url,
    markdown: true,
    allowAsyncExtractors: false,
  }).parse();

  const title = (parsed.title || fallbackTitle || '').trim();
  const markdown = (parsed.content || '').trim();

  return {
    title,
    url,
    markdown,
    selection: false,
  };
}

globalThis.__dearClipResult = clipCurrentPage();
