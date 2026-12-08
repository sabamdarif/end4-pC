import qs
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Project")
    icon: "screen_share"
    hasStatusText: false
    toggled: ScreenProject.mirroring
    mainAction: () => GlobalStates.openSidebarDialog("screenproject")
    hasMenu: true
}
