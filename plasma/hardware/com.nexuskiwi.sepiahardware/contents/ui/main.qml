// Sepia Hardware: the Sepia Summit hardware panel as a desktop widget (replaces the conky panel).
// Fast-changing numbers come from Plasma's sensor service (ksystemstats, the same source as System
// Monitor); contents/code/sepia-hardware.py finds the hardware at runtime and covers the rest
// (top processes, drive usage, NVMe temps, GPU fan, weather lines). Section headings open System Monitor.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    readonly property color cream: "#f5e8ca"
    readonly property color values: "#e4cca2"
    readonly property color tan: "#c4a074"
    readonly property color dim: "#b89b7c"
    readonly property color warn: "#d9822b"
    readonly property bool onDesktop: Plasmoid.formFactor === PlasmaCore.Types.Planar
    readonly property Item wallpaper: onDesktop && Plasmoid.containment ? Plasmoid.containment.wallpaperGraphicsObject : null
    readonly property color sheet: Qt.rgba(0x1c / 255, 0x12 / 255, 0x0c / 255, onDesktop ? 105 / 255 : 0.92)
    readonly property string helper: Qt.resolvedUrl("../code/sepia-hardware.py").toString().replace("file://", "")
    readonly property int rate: 500   // ms, sensor updates (conky used 1500)
    readonly property int liveRate: 1000   // ms, the helper (top processes, drives, fan, weather)

    // what to watch, from `sepia-hardware info`
    property var hw: ({ cpu: "", threads: 0, kernel: "", iface: "", disk: "", drives: [], gpu: "" })
    // the slower half, from `sepia-hardware live`
    property var live: ({ top: [], drives: [], nvme: [], fan: "--", weather: null })
    property date now: new Date()

    readonly property string infoCommand: "python3 -I " + quoted(helper) + " info"
    readonly property string liveCommand: "python3 -I " + quoted(helper) + " live " + hw.drives.map(d => quoted(d.path)).join(" ")

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    switchWidth: 0
    switchHeight: 0

    function quoted(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }

    // conky's format_human_readable + short_units: 1024-based, three significant digits
    function human(bytes) {
        let v = Number(bytes) || 0
        const units = ["B", "K", "M", "G", "T", "P"]
        let i = 0
        while (v >= 1000 && i < units.length - 1) { v /= 1024; i++ }
        if (i === 0) return Math.round(v) + "B"
        return (v >= 100 ? v.toFixed(0) : v >= 10 ? v.toFixed(1) : v.toFixed(2)) + units[i]
    }
    function uptime(sec) {
        sec = Math.floor(Number(sec) || 0)
        const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60)
        return d ? d + "d " + h + "h" : h ? h + "h " + m + "m" : m + "m " + sec % 60 + "s"
    }
    function pct(v) { return Math.round(Number(v) || 0) }
    function pad(v) { return (Number(v) || 0).toFixed(2) + "%" }
    // a "label value" pair in the panel's two colours
    function kv(label, value) {
        return "<font color='" + dim + "'>" + label + "</font> <font color='" + values + "'>" + value + "</font>"
    }
    function openMonitor(page) {
        runner.connectSource("systemd-run --user --collect -q plasma-systemmonitor --page-id " + page + " ; echo " + Date.now())
    }

    // --- sensors ---------------------------------------------------------------
    component S: Sensors.Sensor { updateRateLimit: root.rate }
    S { id: cpuUsage; sensorId: "cpu/all/usage" }
    S { id: cpuFreq; sensorId: "cpu/all/averageFrequency" }
    S { id: cpuTemp; sensorId: "cpu/all/maximumTemperature" }
    S { id: gpuUsage; sensorId: "gpu/gpu0/usage" }
    S { id: gpuTemp; sensorId: "gpu/gpu0/temperature" }
    S { id: gpuVram; sensorId: "gpu/gpu0/usedVram" }
    S { id: gpuVramTotal; sensorId: "gpu/gpu0/totalVram" }
    S { id: gpuPower; sensorId: "gpu/gpu0/power" }
    S { id: gpuClock; sensorId: "gpu/gpu0/coreFrequency" }
    S { id: memUsed; sensorId: "memory/physical/used" }
    S { id: memTotal; sensorId: "memory/physical/total" }
    S { id: swapUsed; sensorId: "memory/swap/used" }
    S { id: swapTotal; sensorId: "memory/swap/total" }
    S { id: upSeconds; sensorId: "os/system/uptime" }
    S { id: diskRead; sensorId: root.hw.disk ? "disk/" + root.hw.disk + "/read" : "" }
    S { id: diskWrite; sensorId: root.hw.disk ? "disk/" + root.hw.disk + "/write" : "" }
    S { id: netDown; sensorId: root.hw.iface ? "network/" + root.hw.iface + "/download" : "" }
    S { id: netUp; sensorId: root.hw.iface ? "network/" + root.hw.iface + "/upload" : "" }
    S { id: netTotalDown; sensorId: root.hw.iface ? "network/" + root.hw.iface + "/totalDownload" : "" }
    S { id: netTotalUp; sensorId: root.hw.iface ? "network/" + root.hw.iface + "/totalUpload" : "" }
    S { id: netAddr; sensorId: root.hw.iface ? "network/" + root.hw.iface + "/ipv4address" : "" }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (source, data) => {
            try {
                if (source === root.infoCommand) root.hw = JSON.parse(data.stdout)
                else if (source === root.liveCommand) root.live = JSON.parse(data.stdout)
            } catch (e) {}
            disconnectSource(source)
        }
    }
    function poll(cmd) { runner.disconnectSource(cmd); runner.connectSource(cmd) }
    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.now = new Date() }
    Timer { interval: root.liveRate; running: root.hw.threads > 0; repeat: true; triggeredOnStart: true; onTriggered: root.poll(root.liveCommand) }
    // drives get mounted, the network can change: look again every 10 minutes
    Timer { interval: 600000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.poll(root.infoCommand) }

    // --- pieces ------------------------------------------------------------------
    // conky's bars: a thin outline with the used part filled
    component Bar: Item {
        property real frac: 0
        property color colour: root.tan
        Layout.fillWidth: true
        implicitHeight: 5
        Rectangle { anchors.fill: parent; color: "transparent"; border.color: parent.colour; border.width: 1 }
        Rectangle {
            height: parent.height
            width: Math.max(0, Math.min(1, parent.frac)) * parent.width
            color: parent.colour
            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
        }
    }
    component Mono: Text {
        color: root.values
        font.family: "Noto Sans Mono"
        font.pointSize: 10
        textFormat: Text.StyledText
    }
    // conky's 8 pt small print measures about 7.3 pt here
    component Small: Mono { font.pointSize: 7.3; color: root.dim }
    // one line with a left and a right part
    component Line: Item {
        property alias leftText: l.text
        property alias rightText: r.text
        property real size: 10
        Layout.fillWidth: true
        implicitHeight: Math.max(l.implicitHeight, r.implicitHeight)
        Mono { id: l; font.pointSize: parent.size; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.width - r.implicitWidth - 8); elide: Text.ElideRight }
        Mono { id: r; font.pointSize: parent.size; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
    }
    // spaced-out section heading with small print on the right; clicking opens System Monitor
    component Heading: Item {
        id: heading
        property string title
        property string note
        property string page: "overview"
        Layout.fillWidth: true
        Layout.topMargin: 22
        implicitHeight: t.implicitHeight
        Text {
            id: t
            text: heading.title.split("").join(" ")
            color: mouse.containsMouse ? root.cream : root.tan
            font.family: "Noto Sans"
            font.pointSize: 9
            font.bold: true
        }
        Small { anchors.right: parent.right; anchors.verticalCenter: t.verticalCenter; text: heading.note }
        MouseArea {
            id: mouse
            anchors.fill: t
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openMonitor(heading.page)
        }
    }

    fullRepresentation: Item {
        Layout.preferredWidth: 406
        Layout.minimumWidth: 406
        implicitWidth: 406
        Layout.preferredHeight: card.contentHeight
        Layout.minimumHeight: Layout.preferredHeight

        Rectangle {
            id: card
            readonly property real contentHeight: column.implicitHeight + 44
            // Desktop positions snap to a 16 px grid: the applet sits at a multiple of 16 and the card
            // 4 px in from its right edge and top, which puts it 36 px from the screen edges like conky was
            anchors.right: parent.right
            anchors.rightMargin: root.onDesktop && parent.width > 406 ? Math.min(4, parent.width - 406) : 0
            width: Math.min(406, parent.width)
            // hug the content: Plasma grows the applet to the minimum height but never shrinks it
            height: Math.min(parent.height, contentHeight)
            transform: Translate { y: root.onDesktop ? 4 : 0 }
            color: root.sheet
            radius: 16

            Rectangle {
                anchors.fill: parent
                z: 10
                color: "transparent"
                radius: parent.radius
                border.color: Qt.rgba(0xf5 / 255, 0xe8 / 255, 0xca / 255, 0.10)
                border.width: 1.5
            }

            // frosted glass, as in the Hue card: a blurred copy of the live wallpaper behind the card
            Item {
                id: glass
                visible: root.wallpaper !== null
                z: -1
                readonly property int m: 40
                // The Sepia Summit wallpaper keeps one blurred, quarter-size copy of the screen for every card
                // (sepiaGlass): copy this card's piece of it, live. Any other wallpaper: blur it here, 10 times
                // a second (re-blurring every frame at full size cost ~10% of a CPU core per card).
                readonly property Item shared: root.wallpaper && root.wallpaper.sepiaGlass ? root.wallpaper.sepiaGlass : null
                readonly property real k: shared ? root.wallpaper.sepiaGlassScale : 1
                x: -m; y: -m; width: parent.width + 2 * m; height: parent.height + 2 * m
                property point at: Qt.point(0, 0)
                function place() { if (root.wallpaper) at = glass.mapToItem(root.wallpaper, 0, 0) }
                Component.onCompleted: place()
                onWidthChanged: place()
                onHeightChanged: place()
                Timer { interval: 5000; running: glass.visible; repeat: true; onTriggered: glass.place() }
                Timer { interval: 100; running: glass.visible && !glass.shared; repeat: true; onTriggered: glassSrc.scheduleUpdate() }
                ShaderEffectSource {
                    id: glassSrc
                    anchors.fill: parent
                    visible: false
                    live: glass.shared !== null
                    smooth: true
                    sourceItem: glass.shared || root.wallpaper
                    sourceRect: Qt.rect(glass.at.x * glass.k, glass.at.y * glass.k, glass.width * glass.k, glass.height * glass.k)
                    textureSize: glass.shared ? Qt.size(Math.ceil(glass.width * glass.k), Math.ceil(glass.height * glass.k)) : Qt.size(0, 0)
                }
                Item {
                    id: glassMask
                    anchors.fill: parent
                    visible: false; layer.enabled: true
                    Rectangle { anchors.fill: parent; anchors.margins: glass.m + 1; radius: 15 }
                }
                MultiEffect {
                    anchors.fill: parent
                    source: glassSrc
                    autoPaddingEnabled: false
                    blurEnabled: !glass.shared; blur: 1; blurMax: 40; blurMultiplier: 0.6
                    brightness: glass.shared ? 0 : 0.05   // the shared copy is already brightened
                    maskEnabled: true; maskSource: glassMask; maskThresholdMin: 0.5; maskSpreadAtMin: 0
                }
            }

            ColumnLayout {
                id: column
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 22
                spacing: 4

                // --- clock, date, weather -------------------------------------------------
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Qt.formatTime(root.now, "HH:mm")
                    color: root.cream
                    font.family: "Noto Serif"
                    font.pointSize: 46
                    font.weight: Font.Light
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: -16
                    text: Qt.formatDate(root.now, "dddd, dd MMMM yyyy")
                    color: root.tan
                    font.family: "Noto Serif"
                    font.pointSize: 11
                    font.italic: true
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 4
                    text: root.live.weather ? root.live.weather.now : "weather unavailable"
                    color: root.live.weather ? root.values : root.dim
                    font.family: "Noto Serif"
                    font.pointSize: 11
                    font.italic: true
                }
                // the day's details, spelled out: a label over each value, three to a row
                GridLayout {
                    visible: root.live.weather !== null
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    columns: 3
                    columnSpacing: 0
                    rowSpacing: 6
                    Repeater {
                        model: root.live.weather ? [
                            ["Highest temp", root.live.weather.high + "°"],
                            ["Lowest temp", root.live.weather.low + "°"],
                            ["Rain", root.live.weather.rain + "%"],
                            ["Wind", root.live.weather.wind],
                            ["Sunrise", root.live.weather.sunrise],
                            ["Sunset", root.live.weather.sunset]] : []
                        // equal-width cells: a cell's own text width must not size its column
                        delegate: Item {
                            id: cell
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.minimumWidth: 0
                            implicitHeight: cellLabel.implicitHeight + cellValue.implicitHeight
                            Small { id: cellLabel; anchors.horizontalCenter: parent.horizontalCenter; text: cell.modelData[0]; textFormat: Text.PlainText }
                            Mono { id: cellValue; anchors.top: cellLabel.bottom; anchors.horizontalCenter: parent.horizontalCenter; text: cell.modelData[1]; textFormat: Text.PlainText }
                        }
                    }
                }
                Small {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    Layout.topMargin: 10
                    text: "up " + root.uptime(upSeconds.value) + "   ·   " + root.hw.kernel
                    textFormat: Text.PlainText
                }

                // --- processor ------------------------------------------------------------
                Heading { title: "PROCESSOR"; note: root.hw.cpu }
                Line {
                    leftText: root.kv("load", root.pct(cpuUsage.value) + "%")
                    rightText: root.kv("temp", root.pct(cpuTemp.value) + "°C") + "  " + root.kv("clk", ((cpuFreq.value || 0) / 1000).toFixed(2) + "GHz")
                }
                Bar { frac: (cpuUsage.value || 0) / 100 }
                // one small bar per thread, eight to a row
                GridLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 10
                    columns: 8
                    columnSpacing: 6
                    rowSpacing: 14
                    Repeater {
                        model: root.hw.threads
                        delegate: Bar {
                            id: coreBar
                            required property int index
                            implicitHeight: 3
                            colour: root.dim
                            frac: (core.value || 0) / 100
                            S { id: core; sensorId: "cpu/cpu" + coreBar.index + "/usage" }
                        }
                    }
                }

                // --- graphics -------------------------------------------------------------
                Heading { title: "GRAPHICS"; note: root.hw.gpu }
                Line {
                    leftText: root.kv("load", root.pct(gpuUsage.value) + "%")
                    rightText: root.kv("temp", root.pct(gpuTemp.value) + "°C") + "  " + root.kv("fan", root.live.fan + "%")
                }
                Bar { frac: (gpuUsage.value || 0) / 100 }
                Line {
                    Layout.topMargin: 6
                    leftText: root.kv("vram", ((gpuVram.value || 0) / 1073741824).toFixed(1) + " / " + Math.round((gpuVramTotal.value || 0) / 1073741824) + " GiB")
                    rightText: root.kv("power", root.pct(gpuPower.value) + "W") + "  " + root.kv("core", root.pct(gpuClock.value) + "MHz")
                }
                Bar { colour: root.dim; frac: gpuVramTotal.value ? gpuVram.value / gpuVramTotal.value : 0 }

                // --- memory ---------------------------------------------------------------
                Heading { title: "MEMORY"; page: "applications" }
                Line {
                    leftText: root.kv("ram", root.human(memUsed.value) + " / " + root.human(memTotal.value))
                    rightText: "<font color='" + root.values + "'>" + (memTotal.value ? root.pct(memUsed.value * 100 / memTotal.value) : 0) + "%</font>"
                }
                Bar { frac: memTotal.value ? memUsed.value / memTotal.value : 0 }
                Line {
                    Layout.topMargin: 6
                    leftText: root.kv("swap", root.human(swapUsed.value) + " / " + root.human(swapTotal.value))
                    rightText: "<font color='" + root.values + "'>" + (swapTotal.value ? root.pct(swapUsed.value * 100 / swapTotal.value) : 0) + "%</font>"
                }
                Bar { colour: root.dim; frac: swapTotal.value ? swapUsed.value / swapTotal.value : 0 }

                // --- storage --------------------------------------------------------------
                Heading { title: "STORAGE" }
                Repeater {
                    model: root.hw.drives
                    delegate: ColumnLayout {
                        id: drive
                        required property var modelData
                        required property int index
                        readonly property var u: root.live.drives[index] || { used: 0, total: 0, percent: 0 }
                        Layout.fillWidth: true
                        Layout.topMargin: index > 0 ? 6 : 0
                        spacing: 4
                        Line {
                            leftText: root.kv(drive.modelData.label, root.human(drive.u.used) + " / " + root.human(drive.u.total))
                            rightText: "<font color='" + root.values + "'>" + drive.u.percent + "%</font>"
                        }
                        Bar { colour: drive.index === 0 ? root.tan : root.dim; frac: drive.u.percent / 100 }
                    }
                }
                Line {
                    Layout.topMargin: 6
                    leftText: root.kv("nvme temp", root.live.nvme.length ? root.live.nvme.map(t => t + "°").join(" ") : "--")
                    rightText: root.kv("r", root.human(diskRead.value)) + "  " + root.kv("w", root.human(diskWrite.value))
                }

                // --- network --------------------------------------------------------------
                Heading { title: "NETWORK"; note: root.hw.iface + (netAddr.value ? " · " + netAddr.value : "") }
                Line {
                    leftText: root.kv("down", root.human(netDown.value))
                    rightText: root.kv("up", root.human(netUp.value))
                }
                Line {
                    size: 7.3
                    leftText: "<font color='" + root.dim + "'>total  ↓ " + root.human(netTotalDown.value) + "</font>"
                    rightText: "<font color='" + root.dim + "'>↑ " + root.human(netTotalUp.value) + "</font>"
                }

                // --- top processes --------------------------------------------------------
                Item {
                    Layout.fillWidth: true
                    Layout.topMargin: 22
                    implicitHeight: topHeading.implicitHeight
                    Heading { id: topHeading; anchors.left: parent.left; anchors.right: parent.right; Layout.topMargin: 0; title: "TOP"; page: "processes" }
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        Small { width: 66; horizontalAlignment: Text.AlignRight; text: "cpu" }
                        Small { width: 70; horizontalAlignment: Text.AlignRight; text: "mem" }
                    }
                }
                Repeater {
                    model: root.live.top
                    delegate: Item {
                        id: proc
                        required property var modelData
                        required property int index
                        readonly property color c: index === 0 ? root.values : index === 1 ? root.cream : root.dim
                        Layout.fillWidth: true
                        implicitHeight: pname.implicitHeight
                        Mono { id: pname; color: proc.c; text: proc.modelData.name; textFormat: Text.PlainText; width: parent.width - 150; elide: Text.ElideRight }
                        Row {
                            anchors.right: parent.right
                            Mono { width: 66; horizontalAlignment: Text.AlignRight; color: proc.c; text: root.pad(proc.modelData.cpu) }
                            Mono { width: 70; horizontalAlignment: Text.AlignRight; color: proc.c; text: root.pad(proc.modelData.mem) }
                        }
                    }
                }
            }
        }
    }
}
