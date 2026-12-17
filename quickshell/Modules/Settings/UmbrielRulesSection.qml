import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Column {
    id: root
    spacing: Theme.spacingL

    property var keybinds: []
    property var workspaceRules: []
    property var layerRules: []

    property string kbSearch: ""
    property string kbChord: ""
    property string kbAction: ""
    property bool kbNoRepeat: false
    property bool kbAllowWhenLocked: false
    property string kbSubmap: ""

    property string wsName: ""
    property string wsOutput: ""
    property int wsLayoutIdx: 0
    property int wsGap: -1
    property bool wsPersistent: false

    property string lrNamespace: ""
    property int lrLayerIdx: 0
    property bool lrBlur: true
    property bool lrBlurPopups: true
    property bool lrBlockCapture: false
    property bool lrDimBehind: false

    readonly property var wsLayoutModes: ["", "scrolling", "dwindle", "master", "stacking"]
    readonly property var layerLevels: ["", "background", "bottom", "top", "overlay"]

    readonly property var filteredKeybinds: {
        const q = kbSearch.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < keybinds.length && out.length < 40; i++) {
            const kb = keybinds[i];
            if (q) {
                const hay = (String(kb.chord ?? "") + " " + String(kb.action ?? "") + " " + String(kb.submap ?? "")).toLowerCase();
                if (hay.indexOf(q) === -1)
                    continue;
            }
            out.push(kb);
        }
        return out;
    }

    function loadRules() {
        Proc.runCommand("umbriel-rules-list", [Proc.dmsBin, "umbriel", "rules", "list", "--json"], (output, exitCode) => {
            if (exitCode !== 0)
                return;
            try {
                const snap = JSON.parse(output);
                keybinds = snap.keybinds ?? [];
                workspaceRules = snap.workspaces ?? [];
                layerRules = snap.layers ?? [];
            } catch (e) {}
        }, 0, 10000);
    }

    function runRulesCmd(args, successMsg) {
        Proc.runCommand(null, [Proc.dmsBin, "umbriel", "rules", ...args], (output, exitCode) => {
            if (exitCode === 0) {
                ToastService.showInfo(I18n.tr("Umbriel"), successMsg);
                loadRules();
            } else {
                ToastService.showError(I18n.tr("Umbriel"), output.trim() || I18n.tr("Rule update failed"));
            }
        }, 0, 15000);
    }

    function saveKeybind() {
        if (!kbChord.trim() || !kbAction.trim()) {
            ToastService.showError(I18n.tr("Umbriel Keybinds"), I18n.tr("Chord and Action are required"));
            return;
        }
        const args = ["keybind", "set", "--chord", kbChord.trim(), "--action", kbAction.trim()];
        if (kbNoRepeat)
            args.push("--no-repeat");
        if (kbAllowWhenLocked)
            args.push("--allow-when-locked");
        if (kbSubmap.trim() !== "")
            args.push("--submap", kbSubmap.trim());
        runRulesCmd(args, I18n.tr("Saved keybind %1").arg(kbChord.trim()));
    }

    function addWorkspaceRule() {
        if (!wsName.trim()) {
            ToastService.showError(I18n.tr("Workspace Rules"), I18n.tr("Workspace name is required"));
            return;
        }
        const args = ["workspace", "add", "--name", wsName.trim()];
        if (wsOutput.trim() !== "")
            args.push("--output", wsOutput.trim());
        const mode = wsLayoutModes[wsLayoutIdx] ?? "";
        if (mode !== "")
            args.push("--layout-mode", mode);
        if (wsGap >= 0)
            args.push("--layout-gap", String(wsGap));
        if (wsPersistent)
            args.push("--persistent");
        runRulesCmd(args, I18n.tr("Added workspace rule %1").arg(wsName.trim()));
        wsName = "";
    }

    function addLayerRule() {
        const layer = layerLevels[lrLayerIdx] ?? "";
        if (!lrNamespace.trim() && !layer) {
            ToastService.showError(I18n.tr("Layer Rules"), I18n.tr("Namespace regex or layer level is required"));
            return;
        }
        const args = ["layer", "add", "--blur=" + (lrBlur ? "true" : "false")];
        if (lrNamespace.trim() !== "")
            args.push("--namespace", lrNamespace.trim());
        if (layer !== "")
            args.push("--layer", layer);
        if (lrBlurPopups)
            args.push("--blur-popups");
        if (lrBlockCapture)
            args.push("--block-capture");
        if (lrDimBehind)
            args.push("--dim-behind");
        runRulesCmd(args, I18n.tr("Added layer rule"));
        lrNamespace = "";
    }

    Component.onCompleted: loadRules()

    // 1. Keybinds Card
    SettingsCard {
        width: parent.width
        tags: ["umbriel", "keybinds", "shortcuts", "hotkeys"]
        title: I18n.tr("Umbriel Keybinds (%1)").arg(root.keybinds.length)
        settingKey: "umbrielKeybinds"
        iconName: "keyboard"

        SettingsTextFieldRow {
            text: I18n.tr("Chord")
            placeholderText: I18n.tr("e.g. Mod+Space, Mod+Return, XF86AudioMute")
            value: root.kbChord
            onValueEdited: val => root.kbChord = val
        }

        SettingsTextFieldRow {
            text: I18n.tr("Action")
            placeholderText: I18n.tr("e.g. spawn ghostty, workspace-next, overview-toggle")
            value: root.kbAction
            onValueEdited: val => root.kbAction = val
            onAccepted: root.saveKeybind()
        }

        SettingsTextFieldRow {
            text: I18n.tr("Submap (optional)")
            placeholderText: I18n.tr("Leave empty for default keymap")
            value: root.kbSubmap
            onValueEdited: val => root.kbSubmap = val
        }

        SettingsToggleRow {
            resetKeys: []
            text: I18n.tr("Disable key repeat")
            checked: root.kbNoRepeat
            onToggled: checked => root.kbNoRepeat = checked
        }

        SettingsToggleRow {
            resetKeys: []
            text: I18n.tr("Allow when locked")
            checked: root.kbAllowWhenLocked
            onToggled: checked => root.kbAllowWhenLocked = checked
        }

        Grid {
            width: parent.width
            columns: 2
            columnSpacing: Theme.spacingS
            readonly property real tileWidth: Math.max(100, (width - columnSpacing) / 2)

            SettingsActionTile {
                width: parent.tileWidth
                height: 60
                iconName: "add"
                text: I18n.tr("Save / Override Keybind")
                onActivated: root.saveKeybind()
            }

            SettingsActionTile {
                width: parent.tileWidth
                height: 60
                iconName: "refresh"
                text: I18n.tr("Reload Rules")
                onActivated: root.loadRules()
            }
        }

        SettingsTextFieldRow {
            text: I18n.tr("Filter keybinds")
            placeholderText: I18n.tr("Search chord or action...")
            value: root.kbSearch
            onValueEdited: val => root.kbSearch = val
        }

        Repeater {
            model: root.filteredKeybinds

            delegate: StyledRect {
                required property var modelData
                width: parent.width
                height: kbRow.implicitHeight + Theme.spacingM * 2
                radius: Theme.cornerRadius
                color: SettingsMetrics.controlColor

                Row {
                    id: kbRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Theme.spacingM
                    spacing: Theme.spacingS

                    Column {
                        width: parent.width - (modelData.editable ? 72 : 0)
                        spacing: 2

                        MouseArea {
                            width: parent.width
                            height: kbTextCol.implicitHeight
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.kbChord = String(modelData.chord ?? "");
                                root.kbAction = String(modelData.action ?? "");
                                root.kbNoRepeat = modelData.repeat === false;
                                root.kbAllowWhenLocked = Boolean(modelData.allow_when_locked);
                                root.kbSubmap = String(modelData.submap ?? "");
                            }

                            Column {
                                id: kbTextCol
                                width: parent.width
                                spacing: 2

                                StyledText {
                                    width: parent.width
                                    text: String(modelData.chord ?? "") + "  →  " + String(modelData.action ?? "")
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Theme.fontWeightMedium
                                    color: Theme.surfaceText
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    width: parent.width
                                    text: String(modelData.source ?? "") +
                                          (modelData.allow_when_locked ? " • locked" : "") +
                                          (modelData.repeat === false ? " • no-repeat" : "") +
                                          (modelData.submap ? (" • submap:" + modelData.submap) : "")
                                    font.pixelSize: Theme.fontSizeSmall - 1
                                    color: Theme.surfaceVariantText
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    SettingsActionTile {
                        visible: Boolean(modelData.editable)
                        width: 64
                        height: 44
                        iconName: "delete"
                        text: I18n.tr("Del")
                        onActivated: root.runRulesCmd(["keybind", "delete", "--chord", String(modelData.chord)], I18n.tr("Deleted keybind %1").arg(modelData.chord))
                    }
                }
            }
        }
    }

    // 2. Workspace Rules Card
    SettingsCard {
        width: parent.width
        tags: ["umbriel", "workspace", "rules", "layout", "persistent"]
        title: I18n.tr("Workspace Rules (%1)").arg(root.workspaceRules.length)
        settingKey: "umbrielWorkspaceRules"
        iconName: "workspaces"

        SettingsTextFieldRow {
            text: I18n.tr("Workspace name")
            placeholderText: I18n.tr("e.g. 1, code, browser, gaming")
            value: root.wsName
            onValueEdited: val => root.wsName = val
        }

        SettingsTextFieldRow {
            text: I18n.tr("Output (optional)")
            placeholderText: I18n.tr("e.g. eDP-1, DP-1 (leave blank for any)")
            value: root.wsOutput
            onValueEdited: val => root.wsOutput = val
        }

        SettingsButtonGroupRow {
            resetKeys: []
            text: I18n.tr("Workspace layout override")
            model: [I18n.tr("Default"), I18n.tr("Scrolling"), I18n.tr("Dwindle"), I18n.tr("Master"), I18n.tr("Stacking")]
            currentIndex: root.wsLayoutIdx
            onSelectionChanged: (index, selected) => {
                if (selected)
                    root.wsLayoutIdx = index;
            }
        }

        SettingsSliderRow {
            resetKeys: []
            text: I18n.tr("Gap override (-1 = inherit)")
            value: root.wsGap
            minimum: -1
            maximum: 40
            unit: "px"
            onSliderValueChanged: newValue => root.wsGap = newValue
        }

        SettingsToggleRow {
            resetKeys: []
            text: I18n.tr("Persistent workspace")
            checked: root.wsPersistent
            onToggled: checked => root.wsPersistent = checked
        }

        SettingsActionTile {
            width: parent.width
            height: 58
            iconName: "add"
            text: I18n.tr("Add Workspace Rule")
            onActivated: root.addWorkspaceRule()
        }

        Repeater {
            model: root.workspaceRules

            delegate: StyledRect {
                required property var modelData
                width: parent.width
                height: wsRow.implicitHeight + Theme.spacingM * 2
                radius: Theme.cornerRadius
                color: SettingsMetrics.controlColor

                Row {
                    id: wsRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Theme.spacingM
                    spacing: Theme.spacingS

                    Column {
                        width: parent.width - (modelData.editable ? 72 : 0)
                        spacing: 2

                        StyledText {
                            width: parent.width
                            text: I18n.tr("Workspace: %1").arg(String(modelData.name ?? ""))
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Theme.fontWeightMedium
                            color: Theme.surfaceText
                        }

                        StyledText {
                            width: parent.width
                            text: String(modelData.source ?? "") +
                                  (modelData.output ? (" • output:" + modelData.output) : "") +
                                  (modelData.layout_mode ? (" • layout:" + modelData.layout_mode) : "") +
                                  (modelData.layout_gap !== undefined && modelData.layout_gap !== null ? (" • gap:" + modelData.layout_gap + "px") : "") +
                                  (modelData.persistent ? " • persistent" : "")
                            font.pixelSize: Theme.fontSizeSmall - 1
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                        }
                    }

                    SettingsActionTile {
                        visible: Boolean(modelData.editable)
                        width: 64
                        height: 44
                        iconName: "delete"
                        text: I18n.tr("Del")
                        onActivated: root.runRulesCmd(["workspace", "delete", "--index", String(modelData.index)], I18n.tr("Deleted workspace rule"))
                    }
                }
            }
        }
    }

    // 3. Layer Rules Card
    SettingsCard {
        width: parent.width
        tags: ["umbriel", "layer", "rules", "blur", "namespace", "capture"]
        title: I18n.tr("Layer Rules (%1)").arg(root.layerRules.length)
        settingKey: "umbrielLayerRules"
        iconName: "layers"

        SettingsTextFieldRow {
            text: I18n.tr("Namespace regex")
            placeholderText: I18n.tr("e.g. ^(dms:|quickshell).* or ^notifications$")
            value: root.lrNamespace
            onValueEdited: val => root.lrNamespace = val
        }

        SettingsButtonGroupRow {
            resetKeys: []
            text: I18n.tr("Layer level")
            model: [I18n.tr("Any"), I18n.tr("Background"), I18n.tr("Bottom"), I18n.tr("Top"), I18n.tr("Overlay")]
            currentIndex: root.lrLayerIdx
            onSelectionChanged: (index, selected) => {
                if (selected)
                    root.lrLayerIdx = index;
            }
        }

        SettingsToggleRow {
            resetKeys: []
            text: I18n.tr("Enable backdrop blur")
            checked: root.lrBlur
            onToggled: checked => root.lrBlur = checked
        }

        SettingsToggleRow {
            resetKeys: []
            text: I18n.tr("Blur popups")
            checked: root.lrBlurPopups
            onToggled: checked => root.lrBlurPopups = checked
        }

        SettingsToggleRow {
            resetKeys: []
            text: I18n.tr("Block screen capture")
            checked: root.lrBlockCapture
            onToggled: checked => root.lrBlockCapture = checked
        }

        SettingsToggleRow {
            resetKeys: []
            text: I18n.tr("Dim behind layer")
            checked: root.lrDimBehind
            onToggled: checked => root.lrDimBehind = checked
        }

        SettingsActionTile {
            width: parent.width
            height: 58
            iconName: "add"
            text: I18n.tr("Add Layer Rule")
            onActivated: root.addLayerRule()
        }

        Repeater {
            model: root.layerRules

            delegate: StyledRect {
                required property var modelData
                width: parent.width
                height: lrRow.implicitHeight + Theme.spacingM * 2
                radius: Theme.cornerRadius
                color: SettingsMetrics.controlColor

                Row {
                    id: lrRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Theme.spacingM
                    spacing: Theme.spacingS

                    Column {
                        width: parent.width - (modelData.editable ? 72 : 0)
                        spacing: 2

                        StyledText {
                            width: parent.width
                            text: (modelData.namespace ? String(modelData.namespace) : I18n.tr("(any namespace)")) +
                                  (modelData.layer ? ("  [" + modelData.layer + "]") : "")
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Theme.fontWeightMedium
                            color: Theme.surfaceText
                            elide: Text.ElideRight
                        }

                        StyledText {
                            width: parent.width
                            text: String(modelData.source ?? "") +
                                  (modelData.blur ? " • blur" : " • no-blur") +
                                  (modelData.blur_popups ? " • blur-popups" : "") +
                                  (modelData.block_capture ? " • block-capture" : "") +
                                  (modelData.dim_behind ? " • dim-behind" : "")
                            font.pixelSize: Theme.fontSizeSmall - 1
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                        }
                    }

                    SettingsActionTile {
                        visible: Boolean(modelData.editable)
                        width: 64
                        height: 44
                        iconName: "delete"
                        text: I18n.tr("Del")
                        onActivated: root.runRulesCmd(["layer", "delete", "--index", String(modelData.index)], I18n.tr("Deleted layer rule"))
                    }
                }
            }
        }
    }
}
