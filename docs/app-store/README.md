# DearNotes • US English submission kit

Prepared for iPhone and Mac. Hold upload pending the archive checks below. No Apple account settings have been changed.

## App information

| Field | Proposed value |
| --- | --- |
| Name | DearNotes |
| Subtitle | Markdown notes & checklists |
| Category | Productivity |
| Tagline | A notes app you'll fawn over |
| Marketing | https://dearnotes.app/ |
| Support | https://dearnotes.app/ |
| Privacy | https://dearnotes.app/privacy |
| Feedback | support@dearnotes.app |
| Copyright | © 2026 Levensailor, LLC |

Check name availability and rights holder before saving. The installed name is Dear. Confirm that branding on the store page and icon clearly identifies the same app. The home page includes the contact email. Test that mailbox and the in-app privacy link before review.

## iPhone listing

**Promotional text**

Pin your packing list, check off the last item and pick up your travel journal on your Mac with iCloud.

**Keywords**

journal,tasks,organizer,planner,folders,tags,writing,memo,kanban,ideas,voice,capture,lists

**Description**

Open Dear on your iPhone and the notes you pin are right at the top. Keep a grocery list close, jot down an idea or record a voice note while you're out.

Write in Markdown and read the formatted result. Add a photo, turn a line into a checkbox or switch to source to see exactly what you wrote.

Group notes in folders and use tags to connect ideas across projects. Search for a phrase when you can't remember where you put it. Add a Kanban board from the marketplace when a project needs more than a list.

Use iCloud to keep your library in sync across iPhone, Mac and the web.

## Mac listing

**Promotional text**

Browse your research while you work on a draft. Switch between formatted text and Markdown source as you write.

**Keywords**

editor,writing,organizer,journal,folders,tags,kanban,planner,tasks,outline,ideas,research,memo

**Description**

Browse folders, scan note previews and work on the selected note in one Mac window. Drag the dividers to give a long draft more room.

Write in Markdown, add inline images and check off tasks. Switch to the formatted view to read your draft. Pin the notes you return to every morning and find older ideas by tag or search.

Add a Kanban board to move work between lanes or use a mind map to explore connections between ideas.

With iCloud, the notes you write on your Mac are also available on your iPhone and on the web.

## Screenshots and search strategy

Choose one appearance per opening shot. The light and dark PNGs are alternatives from the same demo session. Compare with the shipping UI before publishing, especially the phone margins and the Mac Vault row. Refresh outdated captures with the demo library before upload. Run `python3 docs/app-store/render.py` on macOS with Chrome to lay out updated site captures.

| Order | iPhone 1320 × 2868 | Mac 2560 × 1600 |
| --- | --- | --- |
| 1 | iphone-light.png or iphone-dark.png • pinned library | mac-light.png or mac-dark.png • Markdown editor |
| 2 | Capture Field Notes rendered with a checked item • “Check things off as you go” | Capture the same note rendered • “Read your finished draft” |
| 3 | Capture a board with one visible lane • “See what's next” | Capture three lanes • “Move a task from idea to done” |

Only the first pair of scenes is included. Use fictional data throughout. Inspect UIDeviceFamily in the signed app because project.yml leaves it implicit. If iPad is supported, test split view and rotation and supply actual iPad captures in the required display slot.

The subtitle targets note format and task intent. Keywords emphasize quick capture on phone and editing on Mac. These are hypotheses without search volume data. Compare App Store Search impressions and conversion by platform after release. Test a rendered note against the library opener while keeping copy fixed.

## Before uploading

1. **Separate Mac distribution.** The regular Release configuration in project.yml embeds Sparkle and Dear/Model/Updater.swift starts it. Create a store configuration without that dependency, updater UI, SU keys in Info.plist or installer mach exceptions. Keep direct downloads separate. Retain App Sandbox, replace the home directory exceptions including dev/ with user-selected access and test bookmark restoration. Review Chrome host installation and any helper execution against [Mac distribution rules](https://developer.apple.com/app-store/review/guidelines/#software-requirements) before enabling them.
2. **Audit privacy.** No first-party PrivacyInfo.xcprivacy was found. Audit UserDefaults and file timestamps including RepoSources.swift, select applicable [approved reasons](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api), include manifests in relevant targets and inspect Organizer's privacy report including dependencies. Test denial of Calendar, microphone, speech, camera and Face ID requests. Verify voice processing matches the permission text.
3. **Complete disclosures.** Distinguish local processing and private iCloud sync from public share records, challenge responses, linked accounts and optional Gmail statement processing. Document recipients, identifiers, retention, linkage and purposes for each flow, including third parties. Reconcile with the policy and [App Privacy answers](https://developer.apple.com/app-store/app-privacy-details/). Verify consent, revocation and deletion. If users can create an account, test in-app deletion. Check shared content controls, age rating and content rights. Review actual encryption including Vault and dependencies before answering export questions.
4. **Check production.** Compare cloudkit/Schema.ckdb with Production in CloudKit Console and deploy reviewed changes before beta. Test a fresh iCloud library, cross-device edits, trash and one-time shares with disposable data. Confirm icons, extension signatures, sandbox entitlements and production CloudKit in the archives.

## Upload and install on Jeff's iPhone

1. In [App Store Connect](https://appstoreconnect.apple.com/) check agreements and search Apps for com.levensailor.dear. Reuse the record or choose Apps → + → New App, select iOS and macOS, English (US), the registered ID and an unused SKU such as DEAR-001. Add a missing platform on the existing record.
2. Generate the project with XcodeGen from the reviewed store specification. Open Dear.xcodeproj. Select team HU4EE3MB4T and automatic signing. Verify iCloud.com.levensailor.dear and the embedded iOS extension com.levensailor.dear.widgets. Replace source defaults 0.1.0 (1) with the agreed version and unused increasing build numbers matching the extension.
3. Select Dear and a generic iOS device, then Product → Archive. In Organizer validate and choose Distribute App → App Store Connect → Upload. Avoid internal-only distribution so this build can go to review. Repeat for My Mac with the store configuration. Resolve processing and compliance messages for each build.
4. For iPhone testing, verify Jeff's Apple Account has app access under Users and Access. In Apps → DearNotes → TestFlight → Internal Testing create a group, choose Add Builds, select the processed iOS build and enter the test text below. Choose Invite Testers and select Jeff. [Apple's internal testing instructions](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)
5. On an iPhone running iOS 18 or later install [TestFlight](https://apps.apple.com/app/testflight/id899247664). Open the invitation on that phone with the invited account, accept and tap Install. No cable or UDID is needed. Back up existing notes first. Use the same iCloud account on macOS 15 or later to test sync. If the build is missing, check group membership, platform, build processing and compliance.

**What to Test**

Create a note named Trip, add a checkbox and photo, then pin it. Open it on the other device. Rename it there and check that only one copy remains. Edit offline, reconnect and verify the change. Trash and restore the note. Send feedback in TestFlight with your device, OS and steps, omitting personal note content.

## Submit both versions

Enter the listing and selected screenshots for each platform. Set price, territories, age rating, privacy, review contact and a working phone number. Attach the matching processed build. Supply authorized test access or a fully featured review mode for gated functionality. The DEBUG demo library is unavailable in Release. Never share personal Apple credentials.

**Review notes draft**

The installed app is named Dear. For sync, sign into iCloud in system settings. Open All Notes, create a note named Trip and add a checklist. Switch between formatted text and Markdown source. Pin the note and reopen All Notes. Open Marketplace and choose Kanban to create a board. Optional services can be left disconnected for these steps. To verify sync, open Dear on another device using the same iCloud account.

Choose manual release for coordinated launch. For each platform choose Add for Review, inspect the submission contents and click Submit for Review. Track both statuses separately and release after both approvals.

[Apple screenshot sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) · [Listing fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)
