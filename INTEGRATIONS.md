The current integrations and the platforms that support them are listed in [shared/integrations.json](shared/integrations.json) and described in the [README](README.md). This file keeps the original Accounts request and the notes on retiring Chrome Bookmarks.

# Accounts

Add an integration called Accounts. 
For this view, remove the list pane and use the rest of the screen to show tiles for accounts such as:

- Power
- Water
- Mortgage/Rent
- Gym
- Internet

each tile should be about the 1.5x the size of the skills tiles and show all details for each account such as:

POWER
Progress Energy
Account number
Sign in Link
Autopay?
Last months bill amount

At the end of the tiles, a blank tile with a plus can be clicked on to add a new account. 

Research how I can leverage sign in services like plaid or use AI integrations already setup within claude, etc to find the bill amount by reading bank data. 

The intent is to have one clear view of all monthly expenses. 

# Raindrop (replaces Chrome Bookmarks)

Raindrop.io is Dear's only bookmarks integration across Mac, iPhone, and web. The Chrome Bookmarks integration (the Dear Bookmarks Chrome extension, native-messaging host, and Unix socket) has been retired.

- Existing bookmark notes under `Bookmarks/…` are never deleted. If you decline or do not connect Raindrop, they stay as ordinary notes in a `Bookmarks` folder with no sync.
- When you connect Raindrop, Dear offers a one-time **Import my Dear bookmarks into Raindrop** action that batch-creates raindrops (at most 100 per request, throttled), preserves nested folders as Raindrop collections, and links each note so nothing is duplicated.
- Older app versions that still have Chrome Bookmarks do not trash or rewrite notes after this release: untouched `Bookmarks/…` notes match their saved base hash, and notes moved to `Raindrop/…` are outside the `Bookmarks` root and not trashed.
- **Manual step:** Unpublish the Dear Bookmarks extension from the Chrome Web Store.