---
name: pr-workflow
description: "Use when preparing a Voice Trace PR description or reviewing a branch for a PR against main."
---

# Voice Trace PR workflow

1. Check the current branch, working tree, and diff against `origin/main`. Do not modify the working tree or run a fetch concurrently with another fetch. Confirm the branch is not `main`.
2. Read `.github/pull_request_template.md` and summarize the intent, behavior, and risks from the actual diff. Do not copy Data Master or SIA PR material.
3. Run relevant focused tests, `flutter analyze`, and `flutter test` from `apps/desktop` when available. Report exactly what was run and what could not be verified; do not claim a Windows build or download-dependent runtime test was run unless it was.
4. For app changes, check recording preservation, English and Hungarian localization, both themes, and the active Windows platform. Flag changes affecting future platforms as pending, not implemented.
5. Draft the PR title and description using the repository template. Never push a branch or create/update a GitHub PR without the user's explicit request. Target `main` when publication is requested.