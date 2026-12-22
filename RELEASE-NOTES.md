Skills now point out lines in a SKILL.md that are worth a second look before an agent runs them.
Dear looks for downloads piped into a shell, decoded base64 that gets run, downloaded files that are run, throwaway hosts and raw IP addresses, and instructions to hide steps or turn off safety checks.
It also notes lines that read SSH keys, the Keychain, browser profiles, or crypto wallets.
A skill tile with any of these shows a small badge, and opening the skill lists each line with its reason.
The check runs entirely on your device, never blocks the skill, and never changes the file.
Only SKILL.md is checked, because scripts inside the skill folder are not synced.
