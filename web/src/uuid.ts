/** A version 5 UUID, so every client derives the same CloudKit id for a name. */
export async function uuidV5(namespace: string, name: string): Promise<string> {
  const encoded = new TextEncoder().encode(name);
  const payload = new Uint8Array(16 + encoded.length);
  const namespaceHex = namespace.replace(/-/g, '');
  for (let i = 0; i < 16; i++) payload[i] = Number.parseInt(namespaceHex.slice(i * 2, i * 2 + 2), 16);
  payload.set(encoded, 16);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-1', payload));
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = [...digest.slice(0, 16)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`.toUpperCase();
}
