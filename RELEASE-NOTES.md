Inspiration bubble photos are now resized to 128×128 JPEGs so boards hold 20 or more photos well within iCloud's 1 MB record limit.
Before saving a new photo, the globe checks the serialized board against a 900 KB budget and compresses the image further if needed.
If a board is full, the globe refuses the new photo with a clear notice on macOS, iOS, and web instead of silently failing to sync.
Added unit tests covering the 128×128 photo size and 900 KB board budget check.
