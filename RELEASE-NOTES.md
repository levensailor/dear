Marketplace now opens inside the web app instead of a separate page, as it already does on the Mac and iPhone; the public marketplace website stays available, and choosing an integration still opens that integration’s own setup.
Pressing Return after a checklist item still starts another item of the same kind.
The web app now uses one shared implementation to generate identifiers for synced integration notes, and Repository, Kanban, Mind Map, and Raindrop notes keep their existing identifiers across devices; House, Accounts, and other notes now read shared integration metadata through one front matter parser, and removing duplicate code makes future maintenance of these integrations simpler.
The documentation now lists all eleven design systems and their default editor settings; the user guide explains how Return creates line breaks and paragraphs in rendered notes, the changelog describes the recent appearance changes and fixes for Mac, iPhone, and web, and developer documentation now covers additional configuration settings and testing steps.
Gmail scans now save all statement amounts together, preserving previous history if saving fails.
Gmail scans avoid saving previous balances or unclear amounts as monthly bills.
Gmail scans and the bill service report errors when they receive unreadable data.
Cleanup reports when some expired shared notes could not be deleted, and Top 10 reports an error when CloudKit cannot return all responses.
