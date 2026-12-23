---
name: system-disk-cleanup
description: "Inspect and clean macOS disk usage on a dev Mac that runs coding agents: system and dev caches, agent worktrees, build artifacts and package stores. Use for low storage, disk full, finding storage hogs, checking free space, or safely freeing space."
---

# Disk cleanup for macOS

Two tools do the heavy lifting: **Mole** for system and dev-tool caches,
**devcleaner** for repos, worktrees and build artifacts. This skill adds the
judgment they don't have. Inspect first, delete only what was approved, and
report the `df` delta.

A read-only question authorizes inspection only. A cleanup request covers the
targets it names. List anything else you find and ask about it, with sizes.

## Tools

Install either tool when it's missing.

```sh
brew install mole                       # mo, Homebrew core
```

devcleaner (Apple Silicon only) isn't in Homebrew. Download
`devcleaner_<ver>_darwin_arm64.tar.gz`, `SHA256SUMS` and `SIGNING.txt` from
`gh release download -R semistrict/devcleaner` into a new, empty directory.
Check the archive with `shasum -a 256 -c` and the binary with `codesign -dv`
(it should be Developer ID signed and notarized). Then
`install -m 755 devcleaner ~/.local/bin/`.

## 1. Measure

```sh
df -h /System/Volumes/Data              # the real number; '/' is a sealed snapshot
scripts/scan.sh                         # one-pass rollup of the biggest trees, cached
scripts/scan.sh --top ~/Library/Caches 15
```

`du` totals overstate what deletion frees, because APFS clones and pnpm share
blocks. Read `df` before and after every batch, and report that delta.

The report also shows two things a home-folder rollup misses: the gap between
`df` used and what `du` could read (usually Trash or folders hidden without Full
Disk Access, so ask the user to check the Trash in Finder when it is large), and
simulator runtimes and devices by name and size. Runtimes can be 20 GB or more.

For an ad-hoc drill-down into one tree, `gdu -n -p <dir>` (`brew install gdu`) is
a fast parallel `du` with a non-interactive mode.

## 2. System and dev-tool caches: Mole

```sh
mo clean --dry-run                      # preview; full list in ~/.config/mole/clean-list.txt
```

The dry run sorts things into three groups:

- `○` items are disposable caches: npm, uv, pip, bun, Go, cargo, gem, VS Code,
  Cursor, Figma, Clang, logs, and Docker build cache older than 7 days.
- `⊙` items are flagged for review: simulator data, Android system images, the
  Hugging Face cache, extra Rust toolchains, Codex runtimes. Ask the user about
  each one.
- Mole skips caches whose tool is busy (for example `pnpm busy`) and skips apps
  that are running (Chrome, Xcode, Claude, Slack, Notion). Busy means in use, so
  leave them.

Run the cleanup only after the user approves that scope. Protect anything they
want kept with `mo clean --whitelist`. `mo analyze` is an interactive viewer for
humans, so agents should use `scan.sh` instead.

## 3. Repos, worktrees, artifacts: devcleaner

```sh
devcleaner scan --workers 8 --time-limit 240s --quiet   # inventory saved in SQLite
devcleaner list --kind worktree --older-than 7d
devcleaner plan --kind ignored --safety safe --older-than 7d   # writes a plan, deletes nothing
devcleaner show --plan PLAN_ID
devcleaner apply --plan PLAN_ID --yes                    # only after the user approves this plan
```

- Safety levels: `safe` covers recognized artifacts and caches and needs `--yes`.
  `review` covers clean worktrees, venvs and ambiguous build output and needs
  `--allow-review`. `unsafe` covers unrecognized ignored data such as config and
  local DBs and needs `--allow-unsafe`. Don't pass a level the user hasn't
  approved.
- To keep a worktree that has changes but free its space, plan only its
  `node_modules`, `target` or `.next`. devcleaner never puts a directory and its
  contents in the same plan.
- The scan warns `unavailable worktree` for registrations whose folder is gone,
  often under `/private/tmp`. Run `git -C <repo> worktree prune` on that repo to
  drop them. This frees no space, it only clears the warnings.
- A time-limited scan is partial. Re-scan before relying on completeness.

## Worktree removal: the judgment calls

Even when the user names worktrees to remove, check each one:

1. Find the owner repo with `git -C <wt> rev-parse --git-common-dir`. A worktree
   named `app-3-fix` can belong to the clone `app-3`, not `app`, and
   `git worktree remove` fails from the wrong repo.
2. `git status --short` must be empty, and `git log @{u}..HEAD` must be empty or
   say the work is pushed. A missing upstream or an error means unknown, not zero.
3. On a detached HEAD, run `git branch -a --contains HEAD`. If a local branch
   holds the commit, removing the worktree keeps it. If nothing holds it, ask
   first.
4. Remove with `git -C <owner> worktree remove <path>`, never `--force` or
   `rm -rf`. The branch stays.
5. If those worktrees used pnpm, run `pnpm store prune` afterwards; that is where
   the real space comes back. Run it only when the user asks, since it re-downloads
   later.

Permanent checkouts such as a repo's main clone and numbered sibling clones
(`app`, `app-1`, …) aren't cleanup candidates unless the user names them.

## Keep or ask

- **Never auto-delete:** Xcode Archives (release dSYMs), credentials, browser
  profiles, content vaults, eval results the user may want, and a running
  simulator's devices.
- **Gitignored dev state** (`.eve/`, `.workflow-data`, `.output`): fine to clear
  once nothing is running it (`pgrep -fl`). Mention eval or trace folders before
  you delete them.
- **Per-worktree build caches** outside the repo (for example
  `~/Library/Caches/<tool>/<app>/DerivedData/<worktree>`): clear the idle
  ones by mtime, and keep the one being built today.
- **Your own tool caches** (for example `~/Library/Caches/<tool>/jobs`): check
  that its watcher process hasn't written in the last 30 minutes.
- **Locked caches** (`uv cache clean` waits on `.lock`): skip and report. Don't
  kill the process holding the lock.
- **Docker:** inspect `docker system df` and prune only unused objects. Never
  delete `Docker.raw`.
- **Simulators:** `xcrun simctl delete unavailable` is safe. Erasing or deleting
  a working device deletes its apps and data. Remove runtimes through Xcode or
  `xcrun simctl runtime delete`, never `sudo rm`.
- **Shared package stores** (pnpm, Yarn, CocoaPods, Gradle `modules-2`): report
  the size, and keep them unless the user names that store.
- **App updater and code-sign scratch** (Chrome code-sign clones, Sparkle
  payloads): check the exact subfolder, its age and running updaters. Never
  delete the parent tree. Keep the current iOS DeviceSupport version.
- **APFS snapshots:** look at them if space is slow to come back. Don't delete
  backups to make a number match.

## Finish

Report the before and after `df`, what was removed, and what was skipped and
why. Then list bigger candidates for the user to decide on, with sizes.
