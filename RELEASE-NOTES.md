Blood checks install the compiler into the workspace so the build can find it.
The Blood desktop notes library still uses BloodHeroUI for the DEAR window.
Notes open as rendered Markdown, and Show Markdown switches to the source.
New notes ask for a name, and a rename keeps the same note.
Move to Trash asks first, and Restore brings the note back.
Added tests for failed saves, expired sessions, and recovery after sync interruptions.
Added tests for importing, exporting, searching, and deleting notes, including large libraries and accessibility.
Added tests for syncing bill service settings and retrieving account statements from Gmail.
