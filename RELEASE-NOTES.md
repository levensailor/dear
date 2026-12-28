The web app now uses one shared implementation to generate identifiers for synced integration notes.
Repository, Kanban, Mind Map, and Raindrop notes keep their existing identifiers across devices.
House, Accounts, and other notes now read shared integration metadata through one front matter parser.
Removing duplicate code makes future maintenance of these integrations simpler.
