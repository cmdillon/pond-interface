![Pond Interface](./docs/media/banner.png)

# Pond Interface

The interface for [Pond](https://www.butterfly.so/pond), a Linux operating system by Butterfly Interaction, Inc.

This repo features the core interface elements of Pond:
- Dynamic sidebar that adapts to context and brings useful information into one place. 
- Unique components such as the Minimap for easily managing your Niri windows. 
- Custom lock screen
- Boot menu
- [Network and DNS settings](./docs/network.md)
- Dialogs and modals
- Wallpapers

On Hyprland, install [Pond Spatial Overview](https://gitlab.com/cmdillon/pond-spatial-overview) with its `./install` script and reload Pond. Super + O opens the spatial grid. Super + Shift + O opens the classic overview, which also serves as the fallback when the extension is unavailable.

### Smooth mouse scrolling

Install [Pond Smooth Scroll](https://gitlab.com/cmdillon/pond-smooth-scroll) with its `./install` script. Open **Settings → System → Mouse sensitivity → Mouse** and choose **Smooth scrolling** to turn it on or off and tune momentum, braking, mouse buttons and per-app behavior. The extension manages a system-wide service and leaves trackpad settings unchanged.

### Screen zoom on Hyprland

Hold **Super + Alt** and scroll to zoom. **Super + Alt + 0** resets the display under the pointer. In **Settings → System → Screen zoom**, you can turn zoom off, adjust sensitivity, set a maximum, and choose how the view follows the pointer.

Pond supports stepped mouse wheel zoom out of the box. For continuous wheel and trackpad zoom, run [`./config/hypr/install-zoom`](./config/hypr/install-zoom) from this checkout. It downloads a pinned revision of [hyprland-macos-zoom](https://github.com/aastrand/hyprland-macos-zoom), builds and tests it, and installs it for your user. The build needs matching Hyprland development headers and dependencies, a C++23 compiler, CMake 3.27+, pkg-config, curl and jq.

Pond loads the matching plugin at the next Hyprland login. Rerun the installer after updating Hyprland. If the compositor ABI changes, Pond uses stepped zoom until a matching build is available. If you already load the plugin through HyprPM, skip the installer.

---

![Pond lock screen](./docs/media/lock-screen.gif)

![Pond clipboard and system information](./docs/media/clipboard-and-system-info.png)

![Pond sidebar, launcher, and Wi-Fi controls](./docs/media/sidebar-launcher-and-wifi.png)

# License

The source code is licensed under the [BSD 3-Clause License](https://github.com/bflycomputer/pond-interface/blob/main/LICENSE).

Pond Gramercy is licensed to Butterfly Interaction, Inc. by ABC Dinamo. The font files may not be redistributed.

---

[Website](https://www.butterfly.so/pond) | [X](https://x.com/bflycomputer) | [IG](https://instagram.com/bflycomputer/)
