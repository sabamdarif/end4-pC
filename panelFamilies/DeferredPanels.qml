import QtQuick
import Quickshell

import qs.modules.common
import qs.modules.ii.clipboard
import qs.modules.ii.desktopMenu
import qs.modules.ii.emojiPicker
import qs.modules.ii.lock
import qs.modules.ii.mediaControls
import qs.modules.ii.notificationPopup
import qs.modules.ii.onScreenDisplay
import qs.modules.ii.overview
import qs.modules.ii.polkit
import qs.modules.ii.regionSelector
import qs.modules.ii.sessionScreen
import qs.modules.ii.settings
import qs.modules.ii.sidebarRight
import qs.modules.ii.wallpaperSelector

// Panels that have no surface on screen at startup. This document is compiled
// on the QML worker thread, so none of these type trees hold up the first
// frame. See IllogicalImpulseFamily for the eager half.
Scope {
    PanelLoader { component: ClipboardPanel {} }
    PanelLoader { component: DesktopMenu {} }
    PanelLoader { component: EmojiPicker {} }
    PanelLoader { component: Lock {} }
    PanelLoader { component: MediaControls {} }
    PanelLoader { component: NotificationPopup {} }
    PanelLoader { component: OnScreenDisplay {} }
    PanelLoader { component: Overview {} }
    PanelLoader { component: Polkit {} }
    PanelLoader { component: RegionSelector {} }
    PanelLoader { component: SessionScreen {} }
    PanelLoader { component: Settings {} }
    PanelLoader { component: SidebarRight {} }
    PanelLoader { component: WallpaperSelector {} }
}
