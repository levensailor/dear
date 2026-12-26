import { DEAR, SITE } from 'astrowind:config';

import { getPermalink } from './utils/permalinks';

/** `base` makes every link absolute, for pages served from another host such as the marketplace. */
export function navigation(base = '') {
  const link = (path: string) => (base ? new URL(path, base).toString() : getPermalink(path));
  const year = new Date().getFullYear();

  const legalLinks = [
    { text: 'Privacy Policy', href: link('/privacy') },
    { text: 'Terms of Use', href: link('/terms') },
    { text: 'Data Retention', href: link('/data-retention') },
  ];

  const headerData = {
    links: [
      { text: 'Features', href: link('/#features') },
      { text: 'Sync', href: link('/#sync') },
      { text: 'Privacy', href: link('/#privacy') },
      { text: 'Switch', href: link('/switch') },
      { text: 'Marketplace', href: DEAR.marketplaceURL },
    ],
    actions: [{ text: 'Open Dear', href: DEAR.appURL, variant: 'primary' as const }],
    homeHref: base ? new URL('/', base).toString() : getPermalink('/'),
  };

  const footerData = {
    links: [
      {
        title: 'Product',
        links: [
          { text: 'Features', href: link('/#features') },
          { text: 'How sync works', href: link('/#sync') },
          { text: 'Clients', href: link('/#clients') },
          { text: 'Switch from another app', href: link('/switch') },
          { text: 'Switch from Mem', href: link('/switch-from-mem') },
          { text: 'Marketplace', href: DEAR.marketplaceURL },
        ],
      },
      {
        title: 'Get Dear',
        links: [
          { text: 'Download for Mac', href: DEAR.macDownloadURL },
          { text: 'Open the web app', href: DEAR.appURL },
          { text: `iPhone: ${DEAR.iPhoneAvailability}`, href: link('/#clients') },
        ],
      },
      { title: 'Legal', links: legalLinks },
      {
        title: 'Support',
        links: [
          { text: DEAR.contactEmail, href: `mailto:${DEAR.contactEmail}` },
          { text: 'Source code', href: DEAR.sourceURL },
          { text: 'Report an issue', href: `${DEAR.sourceURL}/issues` },
        ],
      },
    ],
    secondaryLinks: legalLinks,
    socialLinks: [{ ariaLabel: 'Dear on GitHub', icon: 'tabler:brand-github', href: DEAR.sourceURL }],
    footNote: `© ${year} ${DEAR.publisher}. ${DEAR.productName} keeps your notes in your own iCloud account.`,
    homeHref: headerData.homeHref,
  };

  return { headerData, footerData, legalLinks };
}

export const { headerData, footerData, legalLinks } = navigation();
export const siteNavigation = () => navigation(SITE.site);
