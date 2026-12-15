# Dear workflow

After completing and verifying a requested repository update, commit the changes for that update and push the current branch to its upstream in the same session, unless the user asks otherwise. Treat this as standing authorization for those commits and pushes. Do not include unrelated changes or secrets, commit empty updates, or force-push.

After that push, check GitHub Actions for the commit with `gh`. If a job this change triggered failed, read the failed log, fix the cause, commit, and push again. Repeat until those jobs pass. Do not ask for a pasted log. Warnings are not failures. Stop only when the failure is outside this repo, such as missing secrets, billing, or an offline runner, and say what is blocking it. Use the Actions log as the Mac compile check instead of a local `xcodebuild`.
