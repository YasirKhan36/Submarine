# dmgbuild settings for Submarine's installer window.
# Run through `bash macos/install.sh --dmg`, which passes -D app=... -D background=... -D icon=...
# Layout: a 640 × 440 window, the app on the left and Applications on the right, no toolbar or sidebar.

import os.path

app = defines["app"]  # noqa: F821  (dmgbuild provides `defines`)
appname = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
size = None

files = [app]
symlinks = {"Applications": "/Applications"}

icon = defines.get("icon")  # noqa: F821  the volume's own icon, from the app
background = defines["background"]  # noqa: F821

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
sidebar_width = 0

# 640 × 440 background canvas + 28 pt for the Finder title bar.
window_rect = ((240, 160), (640, 468))
default_view = "icon-view"
show_icon_preview = False
include_icon_view_settings = True
include_list_view_settings = False

arrange_by = None
grid_offset = (0, 0)
grid_spacing = 100
scroll_position = (0, 0)
label_pos = "bottom"
text_size = 13
icon_size = 104

icon_locations = {
    appname: (170, 196),
    "Applications": (470, 196),
}
