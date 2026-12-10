// Tells the wallpaper whether this monitor is hidden behind a window, so it can stop animating.
// Loaded through a Loader: if org.kde.taskmanager isn't available (the lock screen), the Loader
// just fails and the wallpaper never pauses.
import QtQuick
import QtQuick.Window
import org.kde.taskmanager as TaskManager

Item {
    id: watch
    // true while a fullscreen window, or one filling most of this monitor, is on top of the desktop
    property bool covered: false
    // a window this big (share of the monitor's area) hides the wallpaper; a maximised window
    // still leaves the floating dock's strip, so this is a little under 1
    readonly property real threshold: 0.85

    TaskManager.VirtualDesktopInfo { id: desktops }
    TaskManager.ActivityInfo { id: activities }

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        virtualDesktop: desktops.currentDesktop
        activity: activities.currentActivity
        filterByVirtualDesktop: true
        filterByActivity: true
        filterMinimized: true
        onRowsInserted: recheck.restart()
        onRowsRemoved: recheck.restart()
        onModelReset: recheck.restart()
        onDataChanged: recheck.restart()
    }

    // window moves and resizes send bursts of dataChanged; look once things settle
    Timer { id: recheck; interval: 250; onTriggered: watch.update() }
    Component.onCompleted: recheck.restart()

    function update() {
        const sx = Screen.virtualX, sy = Screen.virtualY, sw = Screen.width, sh = Screen.height
        if (!(sw > 0 && sh > 0)) { covered = false; return }
        const A = TaskManager.AbstractTasksModel
        let hidden = false
        for (let i = 0; i < tasks.count && !hidden; i++) {
            const ix = tasks.index(i, 0)
            if (tasks.data(ix, A.IsMinimized)) continue
            const g = tasks.data(ix, A.Geometry)
            if (!g || !(g.width > 0)) continue
            const w = Math.min(sx + sw, g.x + g.width) - Math.max(sx, g.x)
            const h = Math.min(sy + sh, g.y + g.height) - Math.max(sy, g.y)
            if (w <= 0 || h <= 0) continue
            if (tasks.data(ix, A.IsFullScreen) || w * h >= threshold * sw * sh) hidden = true
        }
        covered = hidden
    }
}
