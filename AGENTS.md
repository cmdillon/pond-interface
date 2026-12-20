# Agent Guidelines

## Version Control (`jj`)

- This repository uses **Jujutsu (`jj`)** (colocated with git). Always use `jj` commands rather than `git` commands (`jj --no-pager status`, `jj --no-pager diff`, `jj --no-pager log`, `jj describe`, `jj new`, `jj squash`, `jj bookmark`, `jj git push`).
- Use **`jj` workflow terminology** in conversation: refer to **changes**, the **working copy (`@`)**, **describing**, **squashing**, **bookmarks**, **abandoning**, and **pushing** — do not talk about "staging" or "committing" changes (the working copy is always a live change in `jj`).
- Keep `jj` configuration (such as `user.name` / `user.email`) at the **repo level only** (`jj config set --repo`); do not edit global `jj` config.

### Hosting and SSH identities

- Before pushing, run `jj git remote list` and `jj bookmark list --all-remotes` in the target repository. Verify the host, owner, SSH alias, and bookmark. Use `jj git push --remote origin --bookmark <bookmark>` and preserve the configured SSH alias.
- **Pond Interface** uses personal GitHub at `git@github-personal:cmdillon/pond-interface.git` on `hyprland-zones`. Reserve `upstream` for fetching from `bflycomputer/pond-interface`.
- **Standalone Pond extensions** use separate GitLab projects at `git@gitlab.com:cmdillon/<project>.git` on `main`, following `pond-shortcut-guide` and `pond-spatial-overview`. For a new extension, use GitLab's SSH push-to-create workflow when publishing is requested.
- Personal and work GitHub accounts are separate. Never replace `github-personal` with `github.com` or infer the account from a CLI or connector session. If the remote is missing or a repository lookup fails, check the project path, provider, and SSH identity first. If the intended account is still unclear, ask before changing remotes or publishing.
- Use `jj` over SSH for pushes. Do not install `gh`, start a login, switch accounts, or request a token as a workaround. If a task specifically requires GitHub API access, confirm the intended account and verify the active identity before making changes. Discuss any new authentication with the user first.

## Pond Interface Design

- **All mockups, prototypes, and interface changes must follow Pond’s existing theme and visual style.**
- Before designing, inspect the closest existing Pond interface and its theme definitions. Match its colours, typography, spacing, proportions, corner radii, translucency, iconography, and motion.
- Use Pond’s actual assets and theme values in mockups. Reuse existing components and interaction patterns wherever possible, and check the result alongside the surrounding interface.

## Running & Verifying Pond Shell

- The live Hyprland Quickshell instance runs from `qs -c pond-hypr`, symlinked at `~/.config/quickshell/pond-hypr` → `shell/`.
- Edits under `shell/` hot-reload automatically; verify reloads with `qs -c pond-hypr log --tail 25` and IPC calls like `qs -c pond-hypr ipc call settings open updates`.
- **Layering:** `shell/settings/Window.qml` stays on `WlrLayer.Top`, while `shell/polkit/Window.qml`, notifications, battery alerts, and OSDs stay on `WlrLayer.Overlay` so system prompts and notifications render directly above Settings without closing or hiding it.
