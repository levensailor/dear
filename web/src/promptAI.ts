// Optimize model list: saved provider keys on every client. CLI routes are Mac-only and stay off the web.

import { aiProviders, savedAIKey, type AIProvider } from './aiCredentials.ts';

export type PromptAIOption = { id: string; label: string; source: string };

export const fallbackModels: Record<AIProvider, string[]> = {
  anthropic: ['claude-sonnet-4-5', 'claude-opus-4-5', 'claude-haiku-4-5'],
  openai: ['gpt-5.5', 'gpt-5.4'],
  google: ['gemini-2.5-pro', 'gemini-2.5-flash'],
  xai: ['grok-4.7', 'grok-4'],
  cursor: ['composer-2.5'],
};

const labels: Record<AIProvider, string> = {
  anthropic: 'Anthropic',
  openai: 'OpenAI',
  google: 'Google',
  xai: 'xAI',
  cursor: 'Cursor',
};

export function splitModelID(modelID: string): { route: string; model: string } {
  const cut = modelID.indexOf(':');
  const known = new Set([...aiProviders, 'claude', 'codex', 'gemini', 'grok', 'agent', 'kilocli', 'kilo']);
  if (cut > 0 && known.has(modelID.slice(0, cut))) return { route: modelID.slice(0, cut), model: modelID.slice(cut + 1) };
  return { route: 'cursor', model: modelID };
}

export function apiOptions(keys: Partial<Record<AIProvider, string>>, models: Partial<Record<AIProvider, string[]>>): PromptAIOption[] {
  return aiProviders.flatMap(provider => {
    if (!keys[provider]) return [];
    const ids = models[provider]?.length ? models[provider]! : fallbackModels[provider];
    return ids.slice(0, 12).map(model => ({ id: `${provider}:${model}`, label: `${labels[provider]} · ${model}`, source: labels[provider] }));
  });
}

export function savedKeys(): Partial<Record<AIProvider, string>> {
  const keys: Partial<Record<AIProvider, string>> = {};
  for (const provider of aiProviders) {
    const key = savedAIKey(provider);
    if (key) keys[provider] = key;
  }
  return keys;
}
