# RX113 lightweight desktop (labwc session)

Installed 2026-12-02 (`--no-install-recommends`, ~100 packages): waybar, fuzzel, swaybg, mako-notifier,
thunar (+gvfs), mousepad, libnotify-bin, fonts-font-awesome, fonts-dejavu-core, adwaita-icon-theme, xdg-utils.
Falkon and foot were already present.

- `labwc/`, `waybar/` → `/home/lumia/.config/`; `fuzzel.ini` → `~/.config/fuzzel/fuzzel.ini`;
  `foot.ini` → `~/.config/foot/foot.ini`; `mako.config` → `~/.config/mako/config`.
- Fonts are 12 pt everywhere: labwc rc.xml, waybar 16 px, foot, GTK via `gsettings` in autostart
  (needs libglib2.0-bin), Qt via `QT_FONT_DPI=128` in labwc/environment. fuzzel stays at 13.
- `lumia-gui-dbus.conf` → `/etc/systemd/system/lumia-gui.service.d/10-dbus-session.conf`. labwc had no session
  D-Bus, so waybar/mako exited ("Failed to connect to user bus"). It now runs under `dbus-run-session`.
- Keys: Super+Space launcher, Super+Return terminal, Super+E files, Super+Q close, Super+Up maximize.
  Right-click the desktop for the root menu. The "Apps" button in the panel opens fuzzel.
- No on-screen keyboard: the touchscreen has no driver yet (input devices are only the NanoKVM HID and pwrkey).
  Add `wvkbd` once touch works. No battery/backlight modules: no power_supply/backlight drivers.
