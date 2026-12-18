import { next, rewrite } from '@vercel/functions';

// Vercel serves an existing file before vercel.json rewrites, so the marketplace host's
// root has to be rewritten here, ahead of the static index.html.
const marketplaceHost = process.env.MARKETPLACE_HOST || 'marketplace.dearnotes.app';
const marketplacePath = '/marketplace';

export const config = {
  matcher: '/',
};

export default function middleware(request: Request) {
  const url = new URL(request.url);
  const host = request.headers.get('host') ?? url.host;
  return host === marketplaceHost ? rewrite(new URL(marketplacePath, url)) : next();
}
