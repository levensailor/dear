Marketplace now opens inside the web app instead of a separate page, as it already does on the Mac and iPhone.
The public marketplace website stays available, and choosing an integration still opens that integration’s own setup.
Pressing Return after a checklist item still starts another item of the same kind.
The web app now uses one shared implementation to generate identifiers for synced integration notes, and Repository, Kanban, Mind Map, and Raindrop notes keep their existing identifiers across devices.
House, Accounts, and other notes now read shared integration metadata through one front matter parser, and removing duplicate code makes future maintenance of these integrations simpler.
The documentation now lists all eleven design systems and their default editor settings, explains how Return creates line breaks and paragraphs in rendered notes, and covers additional configuration settings and testing steps; the changelog describes the recent appearance changes and fixes for Mac, iPhone, and web.
Additional tests verify that the web app preserves cached notes across reloads and separates accounts, and cover exported line breaks, saved appearance settings, and clipboard history.
Automated web checks now run the new browser tests for persistence and mobile appearance settings.
