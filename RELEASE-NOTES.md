Vault scans long notes faster by checking which key prefixes a note contains before running the matching patterns.
The pre-check now uses the system's lowercase conversion and a lookup table instead of a slower byte loop.
Detection results are unchanged; only the time to scan a very long note improves.
