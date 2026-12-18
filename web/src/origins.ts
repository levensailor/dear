/** Where the app and the public marketplace live. Node tests have no `import.meta.env`. */
const env = import.meta.env as Partial<Record<string, string>> | undefined;

export const defaultAppOrigin = 'https://my.dearnotes.app';
export const defaultMarketplaceURL = 'https://marketplace.dearnotes.app';

export const appOrigin = (env?.VITE_APP_ORIGIN?.trim() || defaultAppOrigin).replace(/\/$/, '');
export const marketplaceURL = env?.VITE_MARKETPLACE_URL?.trim() || defaultMarketplaceURL;
