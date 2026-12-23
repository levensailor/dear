Fixed CORS headers on the Gmail bill scan endpoint so the web app can trigger manual account scans reliably.
Added a regression test verifying allowed web origins receive proper CORS headers on the bill scan route.
Completed the backend integrity audit covering API contracts, CloudKit schema parity, external integrations, and configuration.
Project documentation has been reconciled with recent Mind Map, Vault, and CloudKit changes.
The changelog now includes interactive Mind Map editing, drag-to-reparent, the iPhone action bar, and undo/redo.
The main README now lists Kanban, Mind Map, Accounts, and Skills integrations and updates Bookmarks and CloudKit setup notes.
The CloudKit schema guide now reflects the server-to-server share deletion flow and the mindmap note kind.
Removed unused imports and an unused helper function from the web app to keep the codebase clean.
Verified that TypeScript strict unused checks, all 227 web unit tests, and the production build pass.
Recorded remaining complexity and bundle-size opportunities for future maintenance cycles.
