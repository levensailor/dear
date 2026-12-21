Open bugs only. Remove an item once it ships on the Mac, iPhone, and web.

github and gitlab folders on the web add a note for every repository on the host, ignoring the repositories chosen on the Mac or iPhone and the personal / team and "add new repositories automatically" options. The web has no controls for these options. See `web/src/hostProjects.ts` (`projectsToAdd`), `web/src/main.tsx:1872`. Tracked in LEVE-15.

integration folders on the web can't be sorted (alphabet, date created, date modified, last updated by default), and the web has no default sort direction. See `web/src/main.tsx:1064`, `web/src/library.ts:45`. Tracked in LEVE-16.

vault should be a default feature, not an integration. The 2026-12-18 release made it a marketplace integration instead (`Dear/Integrations/Marketplace.swift`, `shared/integrations.json`). Waiting on the owner's decision in LEVE-5.
