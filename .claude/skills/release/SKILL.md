---
name: release
description: Publish a new PulseBar release (tag, build, sign, notarize, GitHub Release). Use after changes land on main, or when the user asks to release or ship a version. Always asks the user for the version number first.
---

# Release PulseBar

1. **Make sure the work is on `main`.** Run `git fetch origin` and check that `main` is clean and matches `origin/main`. If the change is still on a branch or in an open PR, finish that first. Never release from a branch.

2. **Ask the user for the version. Never pick it yourself.**
   - Find the last release with `git tag --list 'v*' --sort=-v:refname | head -1`.
   - List what would ship with `git log --no-merges --oneline <last-tag>..origin/main`.
   - Ask with AskUserQuestion. Offer the next patch, minor and major versions, and put the patch version first. In the question, say what's shipping.
   - If the user already named a version in this conversation for this release, use it and don't ask again.

3. **Run the release:** `./scripts/release.sh <version>` from the repo root, with a timeout of at least 30 minutes. Run it in the background and wait for it to finish; don't poll it. The script refuses a dirty tree, an out-of-date `main`, a version that isn't newer than the last tag, and failing tests. It then pushes the tag and watches `release.yml`.

4. **Report:**
   - **Success:** give the release URL.
   - **Script refused:** pass on its message and don't work around it.
   - **Workflow failed:** use `gh run view <id> --log-failed` to find the failing step, and tell the user. Don't delete or re-push tags unless they ask.

Commit subjects become the "What's New" lines in the app's update window, so they should read well to users. Never add a Claude `Co-Authored-By` trailer to PulseBar commits.
