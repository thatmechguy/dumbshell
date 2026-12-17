import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Column {
    id: root
    spacing: Theme.spacingL

    property string layoutMode: "dwindle"
    property int layoutGap: 8
    property string scrollingCenter: "never"
    property string masterPosition: "left"
    property bool dwindlePreserveSplit: true

    property int cornerRadius: 12
    property int borderWidth: 2
    property int outerBorderWidth: 0
    property bool shadowEnabled: true
    property int shadowSoftness: 24

    property bool blurEnabled: true
    property int blurRadius: 8
    property int blurPasses: 3

    property bool animationEnabled: true
    property int animationDuration: 220
    property string windowsInStyle: "popin"
    property string workspacesStyle: "slide"

    property bool cursorFollowsFocus: false
    property bool touchpadTap: true
    property bool touchpadNaturalScroll: true

    property string schemaQuery: ""
    property string customKey: ""
    property string customValue: ""
    property string statusMessage: ""
    property string updateStatus: ""
    property bool updateRunning: false

    function runDumbShellUpdate(args, startMsg) {
        if (updateRunning)
            return;
        updateRunning = true;
        updateStatus = startMsg;
        Proc.runCommand("dumbshell-update", [Proc.dmsBin, "update", ...args], (output, exitCode) => {
            updateRunning = false;
            const trimmed = output.trim();
            updateStatus = trimmed || (exitCode === 0 ? I18n.tr("Completed successfully.") : I18n.tr("Exited with code %1").arg(exitCode));
            if (exitCode === 0)
                ToastService.showInfo(I18n.tr("DumbShell"), I18n.tr("Update command finished"));
            else
                ToastService.showError(I18n.tr("DumbShell"), I18n.tr("Update failed (exit %1)").arg(exitCode));
        }, 0, 300000);
    }

    readonly property var layoutModes: ["scrolling", "dwindle", "master", "stacking"]
    readonly property var scrollingCenters: ["never", "always", "on_overflow"]
    readonly property var masterPositions: ["left", "right", "center"]
    readonly property var windowAnimStyles: ["popin", "zoom", "slide", "fade", "none"]
    readonly property var workspaceAnimStyles: ["slide", "reveal"]

    readonly property var filteredSchemaOptions: {
        const opts = UmbrielService.schemaOptions ?? [];
        const q = schemaQuery.trim().toLowerCase();
        if (!q)
            return opts.slice(0, 25);
        const out = [];
        for (let i = 0; i < opts.length && out.length < 30; i++) {
            const item = opts[i];
            const path = String(item.path ?? item.key ?? "").toLowerCase();
            const desc = String(item.description ?? item.doc ?? "").toLowerCase();
            if (path.indexOf(q) !== -1 || desc.indexOf(q) !== -1)
                out.push(item);
        }
        return out;
    }

    function parseBool(raw, fallback) {
        const s = String(raw ?? "").trim().toLowerCase();
        if (s === "true" || s === "1" || s === "yes" || s === "on")
            return true;
        if (s === "false" || s === "0" || s === "no" || s === "off")
            return false;
        return fallback;
    }

    function parseIntVal(raw, fallback) {
        const n = parseInt(String(raw ?? "").trim(), 10);
        return isNaN(n) ? fallback : n;
    }

    function parseStr(raw, fallback) {
        const s = String(raw ?? "").trim().replace(/^"|"$/g, "");
        return s.length > 0 ? s : fallback;
    }

    function refreshLiveValues() {
        UmbrielService.getConfig("layout.mode", (v, ok) => { if (ok) layoutMode = parseStr(v, layoutMode); });
        UmbrielService.getConfig("layout.gap", (v, ok) => { if (ok) layoutGap = parseIntVal(v, layoutGap); });
        UmbrielService.getConfig("layout.scrolling.center_focused", (v, ok) => { if (ok) scrollingCenter = parseStr(v, scrollingCenter); });
        UmbrielService.getConfig("layout.master.position", (v, ok) => { if (ok) masterPosition = parseStr(v, masterPosition); });
        UmbrielService.getConfig("layout.dwindle.preserve_split", (v, ok) => { if (ok) dwindlePreserveSplit = parseBool(v, dwindlePreserveSplit); });

        UmbrielService.getConfig("appearance.corner_radius", (v, ok) => { if (ok) cornerRadius = parseIntVal(v, cornerRadius); });
        UmbrielService.getConfig("appearance.border_width", (v, ok) => { if (ok) borderWidth = parseIntVal(v, borderWidth); });
        UmbrielService.getConfig("appearance.outer_border_width", (v, ok) => { if (ok) outerBorderWidth = parseIntVal(v, outerBorderWidth); });
        UmbrielService.getConfig("appearance.shadow.enabled", (v, ok) => { if (ok) shadowEnabled = parseBool(v, shadowEnabled); });
        UmbrielService.getConfig("appearance.shadow.softness", (v, ok) => { if (ok) shadowSoftness = parseIntVal(v, shadowSoftness); });

        UmbrielService.getConfig("appearance.blur.enabled", (v, ok) => { if (ok) blurEnabled = parseBool(v, blurEnabled); });
        UmbrielService.getConfig("appearance.blur.radius", (v, ok) => { if (ok) blurRadius = parseIntVal(v, blurRadius); });
        UmbrielService.getConfig("appearance.blur.passes", (v, ok) => { if (ok) blurPasses = parseIntVal(v, blurPasses); });

        UmbrielService.getConfig("animation.enabled", (v, ok) => { if (ok) animationEnabled = parseBool(v, animationEnabled); });
        UmbrielService.getConfig("animation.duration_ms", (v, ok) => { if (ok) animationDuration = parseIntVal(v, animationDuration); });
        UmbrielService.getConfig("animation.windows_in.style", (v, ok) => { if (ok) windowsInStyle = parseStr(v, windowsInStyle); });
        UmbrielService.getConfig("animation.workspaces.style", (v, ok) => { if (ok) workspacesStyle = parseStr(v, workspacesStyle); });

        UmbrielService.getConfig("input.cursor.follows_focus", (v, ok) => { if (ok) cursorFollowsFocus = parseBool(v, cursorFollowsFocus); });
        UmbrielService.getConfig("input.touchpad.tap", (v, ok) => { if (ok) touchpadTap = parseBool(v, touchpadTap); });
        UmbrielService.getConfig("input.touchpad.natural_scroll", (v, ok) => { if (ok) touchpadNaturalScroll = parseBool(v, touchpadNaturalScroll); });
    }

    function applyConfig(key, value) {
        UmbrielService.setConfig(key, value, (ok, output) => {
            if (ok) {
                statusMessage = key + " = " + value;
            } else {
                statusMessage = output.trim() || ("Failed: " + key);
                ToastService.showError(I18n.tr("Umbriel"), statusMessage);
            }
        });
    }

    function applyPreset(name, entries) {
        for (let i = 0; i < entries.length; i++)
            UmbrielService.setConfig(entries[i][0], entries[i][1]);
        statusMessage = I18n.tr("Applied preset: %1").arg(name);
        ToastService.showInfo(I18n.tr("Umbriel"), statusMessage);
        refreshTimer.restart();
    }

    Timer {
        id: refreshTimer
        interval: 250
        onTriggered: root.refreshLiveValues()
    }

    Component.onCompleted: {
        refreshLiveValues();
        if ((UmbrielService.schemaOptions ?? []).length === 0)
            UmbrielService.loadSchema();
    }

    SettingsCard {
        width: parent.width
        tags: ["umbriel", "presets", "overview", "reload", "reset"]
        title: I18n.tr("Umbriel Presets & Actions")
        settingKey: "umbrielPresets"
        iconName: "auto_awesome"

        Grid {
            width: parent.width
            columns: 4
            columnSpacing: Theme.spacingS
            rowSpacing: Theme.spacingS

            readonly property real tileWidth: Math.max(80, (width - columnSpacing * (columns - 1)) / columns)

            SettingsActionTile {
                width: parent.tileWidth
                height: 76
                iconName: "blur_on"
                text: I18n.tr("DMS Glass")
                onActivated: root.applyPreset("DMS Glass", [
                    ["layout.gap", "10"],
                    ["appearance.corner_radius", "12"],
                    ["appearance.border_width", "2"],
                    ["appearance.shadow.enabled", "true"],
                    ["appearance.shadow.softness", "24"],
                    ["appearance.blur.enabled", "true"],
                    ["appearance.blur.radius", "8"],
                    ["appearance.blur.passes", "3"],
                    ["animation.enabled", "true"],
                    ["animation.duration_ms", "220"]
                ])
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 76
                iconName: "nights_stay"
                text: I18n.tr("Noctalia Soft")
                onActivated: root.applyPreset("Noctalia Soft", [
                    ["layout.gap", "12"],
                    ["appearance.corner_radius", "16"],
                    ["appearance.border_width", "2"],
                    ["appearance.shadow.enabled", "true"],
                    ["appearance.shadow.softness", "32"],
                    ["appearance.blur.enabled", "true"],
                    ["appearance.blur.radius", "10"],
                    ["appearance.blur.passes", "3"],
                    ["animation.enabled", "true"],
                    ["animation.duration_ms", "260"]
                ])
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 76
                iconName: "grid_view"
                text: I18n.tr("Sharp Tiling")
                onActivated: root.applyPreset("Sharp Tiling", [
                    ["layout.gap", "4"],
                    ["appearance.corner_radius", "0"],
                    ["appearance.border_width", "2"],
                    ["appearance.shadow.enabled", "false"],
                    ["appearance.blur.enabled", "false"],
                    ["animation.enabled", "true"],
                    ["animation.duration_ms", "140"]
                ])
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 76
                iconName: "bolt"
                text: I18n.tr("Gaming / Zero FX")
                onActivated: root.applyPreset("Gaming / Zero FX", [
                    ["layout.gap", "0"],
                    ["appearance.corner_radius", "0"],
                    ["appearance.border_width", "1"],
                    ["appearance.shadow.enabled", "false"],
                    ["appearance.blur.enabled", "false"],
                    ["animation.enabled", "false"]
                ])
            }
        }

        Grid {
            width: parent.width
            columns: 3
            columnSpacing: Theme.spacingS
            rowSpacing: Theme.spacingS

            readonly property real tileWidth: Math.max(90, (width - columnSpacing * (columns - 1)) / columns)

            SettingsActionTile {
                width: parent.tileWidth
                height: 68
                iconName: "dashboard"
                text: I18n.tr("Toggle Overview")
                onActivated: UmbrielService.toggleOverview()
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 68
                iconName: "refresh"
                text: I18n.tr("Reload Config")
                onActivated: {
                    UmbrielService.reloadConfig();
                    refreshTimer.restart();
                    ToastService.showInfo(I18n.tr("Umbriel"), I18n.tr("Configuration reloaded"));
                }
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 68
                iconName: "restart_alt"
                text: I18n.tr("Reset Overrides")
                onActivated: {
                    UmbrielService.unsetAllConfig(ok => {
                        if (ok) {
                            refreshTimer.restart();
                            ToastService.showInfo(I18n.tr("Umbriel"), I18n.tr("Live overrides cleared"));
                        }
                    });
                }
            }
        }
    }

    SettingsCard {
        width: parent.width
        tags: ["dumbshell", "dms", "update", "upstream", "sync", "upgrade"]
        title: I18n.tr("DumbShell Updates & Upstream Sync")
        settingKey: "dumbShellUpdates"
        iconName: "system_update_alt"

        Grid {
            width: parent.width
            columns: 3
            columnSpacing: Theme.spacingS
            rowSpacing: Theme.spacingS

            readonly property real tileWidth: Math.max(90, (width - columnSpacing * (columns - 1)) / columns)

            SettingsActionTile {
                width: parent.tileWidth
                height: 72
                enabled: !root.updateRunning
                iconName: "manage_search"
                text: I18n.tr("Check Updates")
                onActivated: root.runDumbShellUpdate(["check"], I18n.tr("Checking DumbShell & upstream DMS..."))
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 72
                enabled: !root.updateRunning
                iconName: "download"
                text: I18n.tr("Update DumbShell")
                onActivated: root.runDumbShellUpdate(["-y"], I18n.tr("Updating DumbShell from origin/main..."))
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 72
                enabled: !root.updateRunning
                iconName: "sync"
                text: I18n.tr("Sync Upstream DMS")
                onActivated: root.runDumbShellUpdate(["--upstream", "-y"], I18n.tr("Fetching & merging upstream DMS (dux-shell)..."))
            }
        }

        StyledText {
            visible: root.updateStatus !== ""
            width: parent.width
            text: root.updateStatus
            font.pixelSize: Theme.fontSizeSmall
            color: root.updateRunning ? Theme.primary : Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }
    }

    SettingsCard {
        width: parent.width
        tags: ["umbriel", "layout", "gaps", "scrolling", "dwindle", "master", "stacking"]
        title: I18n.tr("Layout & Gaps")
        settingKey: "umbrielLayout"
        iconName: "layers"

        SettingsButtonGroupRow {
            tags: ["umbriel", "layout", "mode", "scrolling", "dwindle", "master", "stacking"]
            settingKey: "umbrielLayoutMode"
            resetKeys: []
            text: I18n.tr("Tiling layout")
            description: I18n.tr("Active Umbriel workspace layout mode")
            model: [I18n.tr("Scrolling"), I18n.tr("Dwindle"), I18n.tr("Master"), I18n.tr("Stacking")]
            currentIndex: Math.max(0, root.layoutModes.indexOf(root.layoutMode))
            onSelectionChanged: (index, selected) => {
                if (!selected || index < 0 || index >= root.layoutModes.length)
                    return;
                const mode = root.layoutModes[index];
                root.layoutMode = mode;
                UmbrielService.setLayout(mode);
                root.applyConfig("layout.mode", mode);
            }
        }

        SettingsSliderRow {
            tags: ["umbriel", "gaps", "spacing"]
            settingKey: "umbrielLayoutGap"
            resetKeys: []
            text: I18n.tr("Window gaps")
            value: root.layoutGap
            minimum: 0
            maximum: 40
            unit: "px"
            onSliderValueChanged: newValue => {
                root.layoutGap = newValue;
                root.applyConfig("layout.gap", newValue);
            }
        }

        SettingsButtonGroupRow {
            tags: ["umbriel", "scrolling", "center"]
            settingKey: "umbrielScrollingCenter"
            resetKeys: []
            text: I18n.tr("Scrolling center focused")
            model: [I18n.tr("Never"), I18n.tr("Always"), I18n.tr("Overflow")]
            currentIndex: Math.max(0, root.scrollingCenters.indexOf(root.scrollingCenter))
            onSelectionChanged: (index, selected) => {
                if (!selected || index < 0 || index >= root.scrollingCenters.length)
                    return;
                root.scrollingCenter = root.scrollingCenters[index];
                root.applyConfig("layout.scrolling.center_focused", root.scrollingCenter);
            }
        }

        SettingsButtonGroupRow {
            tags: ["umbriel", "master", "position"]
            settingKey: "umbrielMasterPosition"
            resetKeys: []
            text: I18n.tr("Master area position")
            model: [I18n.tr("Left"), I18n.tr("Right"), I18n.tr("Center")]
            currentIndex: Math.max(0, root.masterPositions.indexOf(root.masterPosition))
            onSelectionChanged: (index, selected) => {
                if (!selected || index < 0 || index >= root.masterPositions.length)
                    return;
                root.masterPosition = root.masterPositions[index];
                root.applyConfig("layout.master.position", root.masterPosition);
            }
        }

        SettingsToggleRow {
            tags: ["umbriel", "dwindle", "split"]
            settingKey: "umbrielDwindlePreserveSplit"
            resetKeys: []
            text: I18n.tr("Preserve dwindle split")
            description: I18n.tr("Keep split orientation when resizing windows")
            checked: root.dwindlePreserveSplit
            onToggled: checked => {
                root.dwindlePreserveSplit = checked;
                root.applyConfig("layout.dwindle.preserve_split", checked);
            }
        }
    }

    SettingsCard {
        width: parent.width
        tags: ["umbriel", "appearance", "corners", "border", "shadow", "blur"]
        title: I18n.tr("Borders, Corners & Effects")
        settingKey: "umbrielAppearance"
        iconName: "rounded_corner"

        SettingsSliderRow {
            tags: ["umbriel", "corner", "radius", "rounding"]
            settingKey: "umbrielCornerRadius"
            resetKeys: []
            text: I18n.tr("Corner radius")
            value: root.cornerRadius
            minimum: 0
            maximum: 32
            unit: "px"
            onSliderValueChanged: newValue => {
                root.cornerRadius = newValue;
                root.applyConfig("appearance.corner_radius", newValue);
            }
        }

        SettingsSliderRow {
            tags: ["umbriel", "border", "width"]
            settingKey: "umbrielBorderWidth"
            resetKeys: []
            text: I18n.tr("Border width")
            value: root.borderWidth
            minimum: 0
            maximum: 10
            unit: "px"
            onSliderValueChanged: newValue => {
                root.borderWidth = newValue;
                root.applyConfig("appearance.border_width", newValue);
            }
        }

        SettingsSliderRow {
            tags: ["umbriel", "outer", "border"]
            settingKey: "umbrielOuterBorderWidth"
            resetKeys: []
            text: I18n.tr("Outer border width")
            value: root.outerBorderWidth
            minimum: 0
            maximum: 10
            unit: "px"
            onSliderValueChanged: newValue => {
                root.outerBorderWidth = newValue;
                root.applyConfig("appearance.outer_border_width", newValue);
            }
        }

        SettingsToggleRow {
            tags: ["umbriel", "shadow"]
            settingKey: "umbrielShadowEnabled"
            resetKeys: []
            text: I18n.tr("Window shadows")
            checked: root.shadowEnabled
            onToggled: checked => {
                root.shadowEnabled = checked;
                root.applyConfig("appearance.shadow.enabled", checked);
            }
        }

        SettingsSliderRow {
            tags: ["umbriel", "shadow", "softness"]
            settingKey: "umbrielShadowSoftness"
            resetKeys: []
            text: I18n.tr("Shadow softness")
            visible: root.shadowEnabled
            value: root.shadowSoftness
            minimum: 0
            maximum: 64
            unit: "px"
            onSliderValueChanged: newValue => {
                root.shadowSoftness = newValue;
                root.applyConfig("appearance.shadow.softness", newValue);
            }
        }

        SettingsToggleRow {
            tags: ["umbriel", "blur", "umbrielfx"]
            settingKey: "umbrielBlurEnabled"
            resetKeys: []
            text: I18n.tr("Background blur")
            description: I18n.tr("Requires Umbriel blur / umbrielfx support")
            checked: root.blurEnabled
            onToggled: checked => {
                root.blurEnabled = checked;
                root.applyConfig("appearance.blur.enabled", checked);
            }
        }

        SettingsSliderRow {
            tags: ["umbriel", "blur", "radius"]
            settingKey: "umbrielBlurRadius"
            resetKeys: []
            text: I18n.tr("Blur radius")
            visible: root.blurEnabled
            value: root.blurRadius
            minimum: 1
            maximum: 24
            unit: "px"
            onSliderValueChanged: newValue => {
                root.blurRadius = newValue;
                root.applyConfig("appearance.blur.radius", newValue);
            }
        }

        SettingsSliderRow {
            tags: ["umbriel", "blur", "passes"]
            settingKey: "umbrielBlurPasses"
            resetKeys: []
            text: I18n.tr("Blur passes")
            visible: root.blurEnabled
            value: root.blurPasses
            minimum: 1
            maximum: 6
            onSliderValueChanged: newValue => {
                root.blurPasses = newValue;
                root.applyConfig("appearance.blur.passes", newValue);
            }
        }
    }

    SettingsCard {
        width: parent.width
        tags: ["umbriel", "animation", "input", "cursor", "touchpad"]
        title: I18n.tr("Animations & Input")
        settingKey: "umbrielAnimationsInput"
        iconName: "animation"

        SettingsToggleRow {
            tags: ["umbriel", "animation"]
            settingKey: "umbrielAnimationEnabled"
            resetKeys: []
            text: I18n.tr("Enable animations")
            checked: root.animationEnabled
            onToggled: checked => {
                root.animationEnabled = checked;
                root.applyConfig("animation.enabled", checked);
            }
        }

        SettingsSliderRow {
            tags: ["umbriel", "animation", "duration", "speed"]
            settingKey: "umbrielAnimationDuration"
            resetKeys: []
            text: I18n.tr("Animation duration")
            visible: root.animationEnabled
            value: root.animationDuration
            minimum: 50
            maximum: 600
            unit: "ms"
            onSliderValueChanged: newValue => {
                root.animationDuration = newValue;
                root.applyConfig("animation.duration_ms", newValue);
            }
        }

        SettingsButtonGroupRow {
            tags: ["umbriel", "animation", "windows"]
            settingKey: "umbrielWindowsInStyle"
            resetKeys: []
            text: I18n.tr("Window open animation")
            visible: root.animationEnabled
            model: [I18n.tr("Pop-in"), I18n.tr("Zoom"), I18n.tr("Slide"), I18n.tr("Fade"), I18n.tr("None")]
            currentIndex: Math.max(0, root.windowAnimStyles.indexOf(root.windowsInStyle))
            onSelectionChanged: (index, selected) => {
                if (!selected || index < 0 || index >= root.windowAnimStyles.length)
                    return;
                root.windowsInStyle = root.windowAnimStyles[index];
                root.applyConfig("animation.windows_in.style", root.windowsInStyle);
            }
        }

        SettingsButtonGroupRow {
            tags: ["umbriel", "animation", "workspaces"]
            settingKey: "umbrielWorkspacesStyle"
            resetKeys: []
            text: I18n.tr("Workspace switch animation")
            visible: root.animationEnabled
            model: [I18n.tr("Slide"), I18n.tr("Reveal")]
            currentIndex: Math.max(0, root.workspaceAnimStyles.indexOf(root.workspacesStyle))
            onSelectionChanged: (index, selected) => {
                if (!selected || index < 0 || index >= root.workspaceAnimStyles.length)
                    return;
                root.workspacesStyle = root.workspaceAnimStyles[index];
                root.applyConfig("animation.workspaces.style", root.workspacesStyle);
            }
        }

        SettingsToggleRow {
            tags: ["umbriel", "input", "cursor", "focus"]
            settingKey: "umbrielCursorFollowsFocus"
            resetKeys: []
            text: I18n.tr("Cursor follows focus")
            checked: root.cursorFollowsFocus
            onToggled: checked => {
                root.cursorFollowsFocus = checked;
                root.applyConfig("input.cursor.follows_focus", checked);
            }
        }

        SettingsToggleRow {
            tags: ["umbriel", "input", "touchpad", "tap"]
            settingKey: "umbrielTouchpadTap"
            resetKeys: []
            text: I18n.tr("Touchpad tap-to-click")
            checked: root.touchpadTap
            onToggled: checked => {
                root.touchpadTap = checked;
                root.applyConfig("input.touchpad.tap", checked);
            }
        }

        SettingsToggleRow {
            tags: ["umbriel", "input", "touchpad", "scroll"]
            settingKey: "umbrielTouchpadNaturalScroll"
            resetKeys: []
            text: I18n.tr("Touchpad natural scrolling")
            checked: root.touchpadNaturalScroll
            onToggled: checked => {
                root.touchpadNaturalScroll = checked;
                root.applyConfig("input.touchpad.natural_scroll", checked);
            }
        }
    }

    UmbrielRulesSection {
        width: parent.width
    }

    SettingsCard {
        width: parent.width
        tags: ["umbriel", "schema", "all options", "advanced", "config"]
        title: I18n.tr("All Umbriel Options (%1)").arg((UmbrielService.schemaOptions ?? []).length)
        settingKey: "umbrielSchemaBrowser"
        iconName: "tune"

        SettingsTextFieldRow {
            text: I18n.tr("Filter schema options")
            placeholderText: I18n.tr("Search by key or description (e.g. border, blur, keybind, touchpad)...")
            value: root.schemaQuery
            onValueEdited: val => root.schemaQuery = val
        }

        SettingsTextFieldRow {
            text: I18n.tr("Config key")
            placeholderText: I18n.tr("e.g. appearance.corner_radius")
            value: root.customKey
            onValueEdited: val => root.customKey = val
        }

        SettingsTextFieldRow {
            text: I18n.tr("Value (press Enter to apply live)")
            placeholderText: I18n.tr("e.g. 12, true, dwindle")
            value: root.customValue
            onValueEdited: val => root.customValue = val
            onAccepted: val => {
                if (root.customKey.trim() !== "")
                    root.applyConfig(root.customKey.trim(), val.trim());
            }
        }

        StyledText {
            visible: root.statusMessage !== ""
            width: parent.width
            text: root.statusMessage
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.primary
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: root.filteredSchemaOptions

            delegate: StyledRect {
                required property var modelData
                width: parent.width
                height: optionCol.implicitHeight + Theme.spacingM * 2
                radius: Theme.cornerRadius
                color: SettingsMetrics.controlColor

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const path = String(modelData.path ?? modelData.key ?? "");
                        root.customKey = path;
                        UmbrielService.getConfig(path, (v, ok) => {
                            if (ok && v !== "")
                                root.customValue = v;
                            else if (modelData.default !== undefined && modelData.default !== null)
                                root.customValue = String(modelData.default);
                        });
                    }
                }

                Column {
                    id: optionCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Theme.spacingM
                    spacing: 2

                    StyledText {
                        width: parent.width
                        text: String(modelData.path ?? modelData.key ?? "") + (modelData.type ? ("  [" + modelData.type + "]") : "")
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceText
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: Boolean(modelData.description ?? modelData.doc)
                        width: parent.width
                        text: String(modelData.description ?? modelData.doc ?? "")
                        font.pixelSize: Theme.fontSizeSmall - 1
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
