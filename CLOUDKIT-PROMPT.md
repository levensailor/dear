# Prompt

Edit the Dear apps so CloudKit uses the records, fields, and indexes in `CLOUDKIT.md`. The schema catalog is the source of truth for names and types. Where the running code and that catalog disagree about behavior that already ships, follow the code and update the catalog.

Dear is the CloudKit notes app for macOS, iOS, and the web. Apply each change on all three unless a row in the catalog is marked device-local. The native sync engine is `Dear/Model/CloudSync.swift`. The web client is `web/src/cloud.ts`. Appearance, tokens, clipboard, and the bill bridge are separate savers in `Dear/Model/AppearanceSync.swift`, `Dear/Integrations/HostTokenSync.swift`, `Dear/Integrations/Clipboard.swift`, `Dear/Integrations/Statements.swift`, and the matching files under `web/src/`.

## Rules

Keep `Note.body` as the markdown document. New `Note` fields are a copy of facts the clients already derive. An old record that lacks a new field still opens.

Keep writing every field that exists today. Add fields on the next save. Read a reference when it is present, and the old string when it is not.

A new record type that Production has not deployed yet must fail softly, the way a missing `Attachment` type already does. Keep the previous record until a save of the new type succeeds. Do not delete `Dear-Host-Tokens-v1`, `Dear-Clipboard-v1`, `Dear-Bill-Bridge-v1`, or the appearance payload in the same change that introduces the replacement.

Private records stay in the private database. `DearShare` stays in the public database. Do not put a token, a bill credential, or a security-scoped bookmark in a note or in `DearShare`. Do not log those values.

The web zone fetch requests the types listed in `noteRecordTypes` in `web/src/cloudSchema.ts`. Add each new type that lives in the `Notes` zone to that list, or those records will never arrive. The native applier must handle the same types. Ignore a type the client does not know.

Indexes are created in the CloudKit dashboard. If a query fails because an index is missing, skip that query and continue with the zone fetch. Do not blank the library.

Match the existing conflict rule: the same record name updates in place, a newer `modified` wins for a note, and a repository that is already linked is not created again.

## Order

1. On every note save, also write `title`, `folder`, `kind`, `tags`, `trashed`, `snippet`, and, for a repository note, `repoHost` and `repoFullName`. Derive them with the parsers the apps already use. On fetch, prefer the field when it is present.
2. Teach the list queries to filter `kind`, `folder`, and `trashed` when those indexes answer. Until they do, keep building the list from `path` and `body`.
3. Save an `ExternalLink` for each linked GitHub, GitLab, and Dev note. Before creating a repository note, fetch a link with the same `host` and `fullName`. Use that note. A `hidden` link trashes the note on every client and choosing it again restores it. Leave the security-scoped bookmark on the Mac that granted it.
4. When an attachment saves, write `note` as a reference and still write the UUID string while older clients are out. Read whichever form arrives.
5. A `KanbanCard` record is the only copy of a card; the board note holds only the lanes (`dear-kanban2`). A card drag saves that card's `lane` and `rank`. Lane rename still saves the board note. A note from an older client with cards inside it is moved to card records once, as `CLOUDKIT.md` describes.
6. Write one `Statement` per month beside the account note. Keep `bill_history` in the note as the fallback. A Gmail amount and the typed amount stay distinct. The typed `bill` field is never replaced by a statement.
7. Split the shared `DearAppearance` payload into `Appearance`, `Folder`, `HostToken`, `ClipboardItem`, and `BillBridge`, in that order. Read the old payload when the new record is absent. A clipboard image is an asset. A token record's newer `modified` wins, using the merge the token book already implements.
8. Store the source note id on `DearShare`. Leave the one-time `used` and `expires` behavior in place.

## Checks

Add web tests for a note save that includes the new fields, a repository fetch that adopts an `ExternalLink` instead of creating a second note, a kanban card that merges by id, and a statement that does not replace the typed amount. Extend the native writers in the same shapes. The Mac compile is the GitHub Actions release, not a local `xcodebuild`.

After the code matches `CLOUDKIT.md`, say which Production record types and indexes still have to be deployed in the CloudKit dashboard before those writes will stick.
