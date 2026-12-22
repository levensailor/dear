1 - [WEB] when the notes app loads, it takes a while to show notes. for components with significant load times, utilize the skullet ui project - https://github.com/lochie/skullet/tree/main

2 - [WEB] when a user signs in, it syncs the appearance to the last setting in one of the 3 app targets (ios, macos, web), however it loads an initial appearance and then switches. it should retrieve the appearance setting prior to loading for a more seamless experience. 

3 - [WEB,IOS,MAC] add a button to copy the entire note to the clipboard. use feedback from https://torph.lochie.me/

4 - [WEB,IOS,MAC] add a blihking cursor when the user is typing in a note. use feedback from https://torph.lochie.me/

5 - [WEB,IOS,MAC] add a button to share a note. the note should be sharable as a link either by email or imsg. the link should be a one time use link that will allow the user to view the note. the link should expire after 7 days. the note could also be airdropped as a file. use feedback from https://torph.lochie.me/

6 - [WEB,IOS,MAC] during development I noticed several duplicate notes "Welcome to Dear" created. ensure only a single note is created for new users. find when and where in the code these are created and add a hook to check for existing before creating a new one.

7 - [WEB,IOS,MAC] add an integration for Skills. each new skill created will add a SKILL.md file inside a new subfolder in ~/.agents/skills directory. the file should be named after the skill name. the file should contain the skill name and description. the file should be created when the skill is created. the file should be updated when the skill is updated. the file should be deleted when the skill is deleted. add scaffolding to new skills like the following:

<scaffolding>
---
name: skill-name
description: >
  Describe what this skill accomplishes, when an agent
  should use it, and which tasks should trigger it.
metadata:
  author: "Author Name"
  version: "1.0.0"
---

# Skill Name

## Objective

Describe the purpose and desired outcome of this skill.

## When to Use

- Describe a relevant use case.
- Describe another triggering scenario.

## When Not to Use

- Describe scenarios outside the scope of this skill.

## Inputs

- Required input.
- Optional input.
- Environmental prerequisites.

## Instructions

1. Inspect the available context.
2. Validate required inputs.
3. Perform the primary workflow.
4. Verify the results.
5. Generate the expected output.

## Constraints

- Follow existing project conventions.
- Do not make assumptions about missing information.
- Obtain approval before destructive operations.
- Do not expose credentials or sensitive information.

## Output Format

Describe the expected deliverable, structure,
format and level of detail.

## Supporting Resources

Load these resources only when necessary:

- `references/guidelines.md`
- `assets/template.md`
- `scripts/validate.py`

## Completion Criteria

- All required inputs have been processed.
- The output conforms to the expected format.
- Results have been validated.
- Limitations and errors have been reported.
</scaffolding>


8 - [WEB,IOS,MAC] notes that are tied to an integration should not be included in All Notes. 