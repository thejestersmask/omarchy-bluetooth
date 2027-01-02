# Bluetooth for Omarchy

A fork of Omarchy's built-in `omarchy.bluetooth` bar widget (`clonedFrom: "omarchy.bluetooth"`) adding a pinned `Bluetooth Settings…` footer button in the dropdown popup that opens a full theme-synced standalone `Bluetooth Settings` window.

## Features

- **Pinned `Bluetooth Settings…` footer:** Matches macOS-style dropdown footer ergonomics, navigable by mouse and keyboard.
- **Standalone `Bluetooth Settings` window:** Shares live BlueZ state, discovery lifecycle, search/filtering (`/`), connect/disconnect/forget actions, and adapter toggle (`b`) with the bar popup.
- **Adaptive close button:** Automatically hides the header `✕` close button while the window is floating in Hyprland, showing it only when tiled (`Esc` always closes).
- **IPC support:** `omarchy-shell omarchy.bluetooth openWindow | closeWindow | toggleWindow`.

## Installation

Replaces `omarchy.bluetooth` in-place while preserving your existing bar position:

```bash
omarchy plugin add https://github.com/thejestersmask/omarchy-bluetooth.git --enable --yes
```

### Optional Hyprland Rule (Float & Center Window)

Add to `~/.config/hypr/hyprland.lua` to keep the standalone settings window floating and centered:

```lua
o.window(
  { class = "^org\\.quickshell$", title = "^Bluetooth Settings$" },
  { float = true, center = true, size = { 620, 660 } }
)
```

## License

[MIT](LICENSE)
