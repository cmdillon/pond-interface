# Agent Guidelines

## Version Control (`jj`)

- This repository uses **Jujutsu (`jj`)** (colocated with git). Always use `jj` commands rather than `git` commands (`jj --no-pager status`, `jj --no-pager diff`, `jj --no-pager log`, `jj describe`, `jj new`, `jj squash`, `jj bookmark`, `jj git push`).
- Use **`jj` workflow terminology** in conversation: refer to **changes**, the **working copy (`@`)**, **describing**, **squashing**, **bookmarks**, **abandoning**, and **pushing** — do not talk about "staging" or "committing" changes (the working copy is always a live change in `jj`).
- Keep `jj` configuration (such as `user.name` / `user.email`) at the **repo level only** (`jj config set --repo`); do not edit global `jj` config.
- Active bookmark: `hyprland-zones` on `origin` (`upstream` tracks `bflycomputer/pond-interface`).

## Pond Interface Design

- **All mockups, prototypes, and interface changes must follow Pond’s existing theme and visual style.**
- Before designing, inspect the closest existing Pond interface and its theme definitions. Match its colours, typography, spacing, proportions, corner radii, translucency, iconography, and motion.
- Use Pond’s actual assets and theme values in mockups. Reuse existing components and interaction patterns wherever possible, and check the result alongside the surrounding interface.

## Running & Verifying Pond Shell

- The live Hyprland Quickshell instance runs from `qs -c pond-hypr`, symlinked at `~/.config/quickshell/pond-hypr` → `shell/`.
- Edits under `shell/` hot-reload automatically; verify reloads with `qs -c pond-hypr log --tail 25` and IPC calls like `qs -c pond-hypr ipc call settings open updates`.
- **Layering:** `shell/settings/Window.qml` stays on `WlrLayer.Top`, while `shell/polkit/Window.qml`, notifications, battery alerts, and OSDs stay on `WlrLayer.Overlay` so system prompts and notifications render directly above Settings without closing or hiding it.
