import { useMemo, useState } from 'react';
import guide from '../../shared/welcome.md?raw';
import { renderHTML } from './RenderedEditor.tsx';
import { devices, welcomeSlice, type DeviceID } from './welcome.ts';

export const welcomeMarkdown = guide;

export function WelcomeGuide({ markdown }: { markdown: string }) {
  const [device, setDevice] = useState<DeviceID>('web');
  const html = useMemo(() => renderHTML(welcomeSlice(markdown, device)), [markdown, device]);
  return <div className="welcome-guide">
    <div className="device-switch" role="tablist" aria-label="Device">
      {devices.map(item => <button key={item.id} type="button" role="tab" aria-selected={device === item.id} onClick={() => setDevice(item.id)}>{item.label}</button>)}
    </div>
    <div className="markdown-body rendered-editor welcome-doc" dangerouslySetInnerHTML={{ __html: html }} />
  </div>;
}
