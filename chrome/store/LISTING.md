# Dear Bookmarks — Chrome Web Store Listing (v0.2.0)

## Summary
Syncs Chrome bookmarks with Dear and clips web pages as Markdown notes. Talks only to Dear on your Mac.

## Description
Dear Bookmarks connects Google Chrome to the Dear notes app on your Mac using Chrome Native Messaging.

- **Two-way bookmark sync:** Keeps your Chrome bookmarks in sync with your Dear Bookmarks folder.
- **Web clipper:** Click the Dear toolbar icon and choose **Clip page** to save the current page's title, source URL, and clean Markdown into your Dear Inbox. If text is selected on the page, only the selection is clipped.
- **Private by design:** Makes zero network requests and sends no data to any external server. Everything stays on your Mac and syncs through your private iCloud via Dear.

## Permission Justifications
- `bookmarks`: Read and update Chrome bookmarks so Dear can keep them in sync.
- `nativeMessaging`: Communicate only with the Dear app installed on the same Mac (`com.levensailor.dear.bookmarks`).
- `activeTab`: Access the current tab's URL, title, and DOM only when you explicitly click **Clip page**.
- `scripting`: Inject the local Markdown extractor (`clip-content.js`) into the active tab when you click **Clip page**.
