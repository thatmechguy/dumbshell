import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

SettingsCard {
    id: root

    tags: ["matugen", "noctalia", "official", "community", "templates", "theming"]
    title: I18n.tr("Noctalia Official & Community Templates (%1)").arg(allTemplates.length)
    settingKey: "noctaliaTemplates"
    iconName: "palette"

    property var allTemplates: []
    property int sourceFilter: 0 // 0=All, 1=Official, 2=Community, 3=Enabled
    property string searchQuery: ""
    property bool busy: false
    property string statusText: ""

    readonly property var filteredTemplates: {
        const q = searchQuery.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < allTemplates.length && out.length < 40; i++) {
            const t = allTemplates[i];
            if (sourceFilter === 1 && t.source !== "official")
                continue;
            if (sourceFilter === 2 && t.source !== "community")
                continue;
            if (sourceFilter === 3 && !t.enabled)
                continue;
            if (q) {
                const hay = (String(t.name ?? "") + " " + String(t.id ?? "") + " " + String(t.category ?? "") + " " + String(t.source ?? "")).toLowerCase();
                if (hay.indexOf(q) === -1)
                    continue;
            }
            out.push(t);
        }
        return out;
    }

    function loadTemplates() {
        Proc.runCommand("noctalia-templates-list", [Proc.dmsBin, "matugen", "noctalia", "list", "--json"], (output, exitCode) => {
            if (exitCode !== 0)
                return;
            try {
                const parsed = JSON.parse(output);
                allTemplates = Array.isArray(parsed) ? parsed : [];
            } catch (e) {}
        }, 0, 15000);
    }

    function syncTemplates() {
        if (busy)
            return;
        busy = true;
        statusText = I18n.tr("Syncing Noctalia official & community templates from GitHub...");
        Proc.runCommand("noctalia-templates-sync", [Proc.dmsBin, "matugen", "noctalia", "sync"], (output, exitCode) => {
            busy = false;
            statusText = output.trim() || (exitCode === 0 ? I18n.tr("Templates synced.") : I18n.tr("Sync failed (exit %1)").arg(exitCode));
            if (exitCode === 0) {
                ToastService.showInfo(I18n.tr("Noctalia Templates"), statusText);
                loadTemplates();
            } else {
                ToastService.showError(I18n.tr("Noctalia Templates"), statusText);
            }
        }, 0, 180000);
    }

    function toggleTemplate(tmpl, enable) {
        const action = enable ? "enable" : "disable";
        Proc.runCommand(null, [Proc.dmsBin, "matugen", "noctalia", action, tmpl.key], (output, exitCode) => {
            if (exitCode !== 0) {
                ToastService.showError(I18n.tr("Noctalia Templates"), output.trim() || I18n.tr("Failed to %1 %2").arg(action).arg(tmpl.name));
                loadTemplates();
                return;
            }
            const next = [];
            for (let i = 0; i < allTemplates.length; i++) {
                const item = Object.assign({}, allTemplates[i]);
                if (item.key === tmpl.key)
                    item.enabled = enable;
                next.push(item);
            }
            allTemplates = next;
            statusText = enable ? I18n.tr("Enabled %1 (will apply with Matugen)").arg(tmpl.name) : I18n.tr("Disabled %1").arg(tmpl.name);
            if (typeof Theme !== "undefined" && typeof Theme.generateSystemThemesFromCurrentTheme === "function")
                Theme.generateSystemThemesFromCurrentTheme();
        }, 0, 30000);
    }

    Component.onCompleted: loadTemplates()

    Grid {
        width: parent.width
        columns: 2
        columnSpacing: Theme.spacingS
        rowSpacing: Theme.spacingS

        readonly property real tileWidth: Math.max(100, (width - columnSpacing) / 2)

        SettingsActionTile {
            width: parent.tileWidth
            height: 68
            enabled: !root.busy
            iconName: "cloud_download"
            text: root.busy ? I18n.tr("Syncing...") : I18n.tr("Sync Official & Community")
            onActivated: root.syncTemplates()
        }

        SettingsActionTile {
            width: parent.tileWidth
            height: 68
            enabled: !root.busy
            iconName: "refresh"
            text: I18n.tr("Reload Template List")
            onActivated: root.loadTemplates()
        }
    }

    SettingsButtonGroupRow {
        tags: ["noctalia", "filter", "official", "community"]
        settingKey: "noctaliaTemplatesFilter"
        resetKeys: []
        text: I18n.tr("Source")
        model: [I18n.tr("All"), I18n.tr("Official"), I18n.tr("Community"), I18n.tr("Enabled")]
        currentIndex: root.sourceFilter
        onSelectionChanged: (index, selected) => {
            if (selected)
                root.sourceFilter = index;
        }
    }

    SettingsTextFieldRow {
        text: I18n.tr("Filter templates")
        placeholderText: I18n.tr("Search by app name or category (e.g. btop, fastfetch, bat, helix, cava)...")
        value: root.searchQuery
        onValueEdited: val => root.searchQuery = val
    }

    StyledText {
        visible: root.statusText !== ""
        width: parent.width
        text: root.statusText
        font.pixelSize: Theme.fontSizeSmall
        color: root.busy ? Theme.primary : Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    StyledText {
        visible: root.allTemplates.length === 0 && !root.busy
        width: parent.width
        text: I18n.tr("No Noctalia templates cached yet. Click 'Sync Official & Community' above to fetch them.")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: root.filteredTemplates

        delegate: SettingsToggleRow {
            required property var modelData
            enabled: SettingsData.runDmsMatugenTemplates
            resetKeys: []
            text: String(modelData.name ?? modelData.id ?? "")
            description: "[" + String(modelData.source ?? "") + " • " + String(modelData.category ?? "misc") + "] " + String(modelData.output_path ?? "")
            checked: Boolean(modelData.enabled)
            onToggled: checked => root.toggleTemplate(modelData, checked)
        }
    }
}
