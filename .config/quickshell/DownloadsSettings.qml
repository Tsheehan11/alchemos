// Settings → SYSTEM → DOWNLOADS: the Downloads sorter (alchemos-sort; Sort.qml). Sorting existing files shows
// the dry run first; nothing is ever deleted (installer leftovers go to the Trash, `undo` brings them back).
import QtQuick
import Quickshell

Column {
    id: dl
    spacing: 10
    readonly property var days: [7, 14, 30, 60]
    function stepDays(d) {
        const i = Math.max(0, days.indexOf(Sort.leftoverDays));
        return days[Math.max(0, Math.min(days.length - 1, (days.indexOf(Sort.leftoverDays) < 0 ? 1 : i) + d))];
    }

    Text { text: "DOWNLOADS"; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 13 : 11; font.letterSpacing: 3 * Style.tracking }
    Text {
        width: parent.width; wrapMode: Text.WordWrap
        text: !Sort.enabled ? "Off · ~/Downloads stays as it is"
            : Sort.paused ? "Paused · new downloads wait at the top of ~/Downloads"
            : (Sort.serviceUp ? "Sorting new downloads into folders" : "On · the sorter service isn't running")
              + (Sort.sortedToday ? " · " + Sort.sortedToday + " today" : "")
        color: Sort.enabled && !Sort.paused ? Theme.textSoft : Theme.dim
        font.family: Style.fonts.body; font.pixelSize: 13
    }
    Toggle {
        width: parent.width; label: "Sort ~/Downloads"
        hint: "Into School/<course>, Documents, Installers… folders made only when needed · files under 2 min old are left alone"
        checked: Sort.enabled; onToggled: Sort.setEnabled(!Sort.enabled)
    }
    Toggle { width: parent.width; label: "Paused"; hint: "Also from the control center tile"; checked: Sort.paused; onToggled: Sort.togglePause() }
    Toggle {
        width: parent.width; label: "Clear installer leftovers"
        hint: "To the Trash, only when it's really installed: packages at this version or newer, fonts fc-list knows, unpacked archives"
        checked: Sort.cleanup; onToggled: Sort.setOpt("cleanup", !Sort.cleanup)
    }
    Stepper { visible: Theme.cfg.advancedSettings
        width: parent.width; label: "Offer leftovers after"
        hint: "Windows installers, packages not installed, AlchemOS bundles: offered below, never cleared by themselves"
        valueText: Sort.leftoverDays + " DAYS"
        onDec: Sort.setOpt("leftover_days", dl.stepDays(-1)); onInc: Sort.setOpt("leftover_days", dl.stepDays(1))
    }
    Row {
        spacing: 10
        SmallButton { text: Sort.busy ? "…" : "SORT EXISTING FILES NOW"; onClicked: Sort.dryRun() }
        SmallButton { visible: Theme.cfg.advancedSettings; text: "EDIT RULES"; onClicked: { Sort.editRules(); LauncherState.closeAll(); } }
        SmallButton { text: "UNDO LAST"; onClicked: Sort.undo() }
    }
    // the dry run, then the go
    Column {
        visible: Sort.preview !== null
        width: parent.width
        spacing: 6
        Text {
            width: parent.width; wrapMode: Text.WordWrap
            text: !Sort.preview ? "" : Sort.preview.moves === 0 && !Sort.preview.trash.length ? "Nothing to sort."
                : "Would move " + Sort.preview.moves + " file" + (Sort.preview.moves === 1 ? "" : "s")
                  + (Sort.preview.trash.length ? " and send " + Sort.preview.trash.length + " leftover" + (Sort.preview.trash.length === 1 ? "" : "s") + " to the Trash" : "") + ":"
            color: Theme.text; font.family: Style.fonts.body; font.pixelSize: 12
        }
        Repeater {
            model: Sort.preview ? Object.keys(Sort.preview.folders).sort((a, b) => Sort.preview.folders[b] - Sort.preview.folders[a]).slice(0, 12) : []
            delegate: Text {
                required property string modelData
                text: "   " + Sort.preview.folders[modelData] + "  →  " + modelData
                color: Theme.textSoft; font.family: Style.fonts.mono; font.pixelSize: 11
            }
        }
        Row {
            spacing: 10
            visible: Sort.preview && (Sort.preview.moves > 0 || Sort.preview.trash.length > 0)
            SmallButton { text: "SORT THEM"; active: true; onClicked: Sort.runNow() }
            SmallButton { text: "CANCEL"; onClicked: Sort.preview = null }
        }
    }
    Row {
        spacing: 10
        visible: Sort.leftovers > 0 || Sort.appimages > 0
        ConfirmButton {
            visible: Sort.leftovers > 0
            label: "CLEAR LEFTOVERS (" + Sort.leftovers + " · " + Sort.leftoverMb.toFixed(0) + " MB)"
            onConfirmed: Sort.clearLeftovers()
        }
        SmallButton {
            visible: Sort.appimages > 0
            text: "INSTALL " + Sort.appimages + " APPIMAGE" + (Sort.appimages === 1 ? "" : "S") + " → ~/Applications"
            onClicked: Sort.installAppImages()
        }
    }
    Text { visible: Sort.lastResult !== ""; width: parent.width; wrapMode: Text.Wrap; text: Sort.lastResult; color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 11 }
}
