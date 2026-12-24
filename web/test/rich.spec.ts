import { expect, test } from '@playwright/test';
import { readFileSync } from 'node:fs';

const shared = new URL('../../shared/', import.meta.url);
const fixtures = JSON.parse(readFileSync(new URL('rich-fixtures.json', shared), 'utf8')) as { note: string; invalid: { diagram: string; math: string } };
const note = readFileSync(new URL(fixtures.note, shared), 'utf8');

test('math and diagrams render offline, a broken one shows its source and error, and the Markdown stays as typed', async ({ page }) => {
  const outside: string[] = [];
  page.on('request', request => {
    const url = new URL(request.url());
    if (url.protocol.startsWith('http') && url.hostname !== '127.0.0.1' && url.hostname !== 'cdn.apple-cloudkit.com') outside.push(request.url());
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const toggle = page.getByRole('button', { name: /^(Show Markdown|Render Markdown)$/ });
  const editor = page.getByRole('textbox', { name: 'Markdown source' });
  const rendered = page.getByRole('textbox', { name: 'Rendered note' });
  await toggle.click();
  const body = `${note}\n\`\`\`mermaid\n${fixtures.invalid.diagram}\n\`\`\`\n\nBroken: $${fixtures.invalid.math}$ here\n`;
  await editor.fill(body);
  await toggle.click();

  await expect(rendered.locator('.dear-math:not(.dear-math-display) .katex').first()).toBeVisible();
  await expect(rendered.locator('.dear-math-display .katex-display')).toBeVisible();
  const diagram = rendered.locator('.dear-diagram svg[aria-roledescription="flowchart"]');
  await expect(diagram).toBeVisible();
  await expect(rendered.getByText('a ticket still costs $5 or $10.')).toBeVisible();
  const broken = rendered.locator('.dear-diagram.dear-render-failed');
  await expect(broken.locator('.dear-render-source')).toHaveText(fixtures.invalid.diagram);
  await expect(broken.locator('.dear-render-error')).toContainText('Diagram error');
  await expect(rendered.locator('.dear-math.dear-render-failed .dear-render-error')).toContainText('Math error');
  // Diagram lines take the theme's text color, so light and dark mode both read.
  const colors = await diagram.evaluate(svg => {
    const css = getComputedStyle(svg);
    return { line: css.getPropertyValue('--mermaid-lineColor').trim(), ink: getComputedStyle(svg.closest('.markdown-body')!).getPropertyValue('--dear-text').trim() };
  });
  expect(colors.line).toBe(colors.ink);

  const closing = rendered.getByText('Show Markdown keeps the source above as typed.');
  await closing.click();
  await closing.evaluate(paragraph => {
    const range = document.createRange();
    range.selectNodeContents(paragraph);
    range.collapse(false);
    getSelection()!.removeAllRanges();
    getSelection()!.addRange(range);
  });
  await page.keyboard.type(' Edited.');
  await toggle.click();
  const value = await editor.inputValue();
  expect(value).toContain("Euler's identity is $e^{i\\pi} + 1 = 0$, and a ticket still costs $5 or $10.\n\n$$\n\\int_0^1 x^2\\,dx = \\frac{1}{3}\n$$\n\n```mermaid\nflowchart LR\n");
  expect(value).toContain('Show Markdown keeps the source above as typed. Edited.');
  expect(value).toContain(`\`\`\`mermaid\n${fixtures.invalid.diagram}\n\`\`\`\n\nBroken: $${fixtures.invalid.math}$ here`);
  expect(outside).toEqual([]);
});
