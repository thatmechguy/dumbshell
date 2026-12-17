pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon

Singleton {
    id: root
    readonly property var log: Log.scoped("UmbrielService")

    readonly property string socketPath: Quickshell.env("UMBRIEL_SOCKET")

    property bool active: false
    property var workspaces: []
    property var windows: []
    property var outputs: []
    property bool inOverview: false
    property string currentKeyboardLayout: ""
    property string activeSubmap: ""
    property var schemaOptions: []
    property bool schemaLoading: false
    property string lastConfigError: ""

    readonly property var focusedWorkspace: workspaces.find(ws => ws.focused) ?? null
    readonly property string focusedOutput: focusedWorkspace?.output ?? ""
    readonly property string activeWorkspaceLayout: focusedWorkspace?.layout ?? ""
    readonly property var focusedWindow: windows.find(w => w.focused) ?? null

    signal configApplied(string key, string value, bool ok)
    signal schemaLoaded(int count)

    DCommon.DSocket {
        path: root.socketPath
        connected: root.active && root.socketPath !== ""

        onConnectionStateChanged: {
            if (linkUp)
                send({
                    "cmd": "subscribe",
                    "events": ["workspaces", "windows", "overview", "keyboard_layout", "submap", "outputs"]
                });
        }

        parser: SplitParser {
            onRead: line => root._handleEvent(line)
        }
    }

    function _handleEvent(line) {
        let message;
        try {
            message = JSON.parse(line);
        } catch (e) {
            log.warn("Failed to parse event:", e);
            return;
        }
        switch (message.event) {
        case "workspaces":
            workspaces = message.data ?? [];
            return;
        case "windows":
            windows = message.data ?? [];
            return;
        case "outputs":
            outputs = message.data ?? [];
            return;
        case "overview":
            if (typeof message.data === "boolean")
                inOverview = message.data;
            else if (message.data && typeof message.data.active === "boolean")
                inOverview = message.data.active;
            else if (message.data && typeof message.data.open === "boolean")
                inOverview = message.data.open;
            return;
        case "keyboard_layout":
            if (typeof message.data === "string")
                currentKeyboardLayout = message.data;
            else if (message.data)
                currentKeyboardLayout = message.data.layout ?? message.data.name ?? "";
            return;
        case "submap":
            if (typeof message.data === "string")
                activeSubmap = message.data;
            else if (message.data)
                activeSubmap = message.data.name ?? "";
            else
                activeSubmap = "";
            return;
        }
    }

    function action(...words) {
        Proc.runCommand(null, ["umbriel", "msg", ...words], (output, exitCode) => {
            if (exitCode !== 0)
                log.warn("umbriel msg", words.join(" "), "exited with", exitCode);
        }, 0);
    }

    function toggleOverview() {
        action("overview-toggle");
    }

    function setLayout(mode) {
        action("workspace-set-layout", String(mode));
    }

    function cycleLayout() {
        action("workspace-set-layout", "toggle");
    }

    function reloadConfig() {
        action("config-reload");
    }

    function _needsTomlQuotes(v) {
        if (v === "" || v === "true" || v === "false")
            return false;
        if (/^-?\d+(\.\d+)?$/.test(v))
            return false;
        if ((v.startsWith("\"") && v.endsWith("\"")) || (v.startsWith("'") && v.endsWith("'")))
            return false;
        if ((v.startsWith("[") && v.endsWith("]")) || (v.startsWith("{") && v.endsWith("}")))
            return false;
        return true;
    }

    function setConfig(key, value, callback) {
        const k = String(key);
        const raw = String(value);
        const formatted = (typeof value === "string" && _needsTomlQuotes(raw)) ? JSON.stringify(raw) : raw;
        const runSet = (val, allowFallback) => {
            Proc.runCommand(null, ["umbriel", "config", "set", k, val], (output, exitCode) => {
                if (exitCode !== 0 && allowFallback && val !== raw) {
                    runSet(raw, false);
                    return;
                }
                const ok = exitCode === 0;
                if (!ok) {
                    lastConfigError = output.trim() || ("Failed to set " + k + " = " + val);
                    log.warn("umbriel config set", k, val, "exited with", exitCode, output);
                } else {
                    lastConfigError = "";
                }
                configApplied(k, val, ok);
                if (callback)
                    callback(ok, output);
            }, 0);
        };
        runSet(formatted, formatted !== raw);
    }

    function getConfig(key, callback) {
        Proc.runCommand(null, ["umbriel", "config", "get", String(key)], (output, exitCode) => {
            if (callback)
                callback(exitCode === 0 ? output.trim() : "", exitCode === 0);
        }, 0);
    }

    function unsetConfig(key, callback) {
        Proc.runCommand(null, ["umbriel", "config", "unset", String(key)], (output, exitCode) => {
            const ok = exitCode === 0;
            if (!ok)
                log.warn("umbriel config unset", key, "exited with", exitCode);
            if (callback)
                callback(ok, output);
        }, 0);
    }

    function unsetAllConfig(callback) {
        Proc.runCommand(null, ["umbriel", "config", "unset", "--all"], (output, exitCode) => {
            const ok = exitCode === 0;
            if (!ok)
                log.warn("umbriel config unset --all exited with", exitCode);
            if (callback)
                callback(ok, output);
        }, 0);
    }

    function validateConfig(callback) {
        Proc.runCommand("umbriel-validate", ["umbriel", "config", "validate", "--json"], (output, exitCode) => {
            let parsed = null;
            try {
                parsed = JSON.parse(output);
            } catch (e) {}
            if (callback)
                callback(exitCode === 0, parsed, output);
        }, 0);
    }

    function loadSchema(callback) {
        if (schemaLoading)
            return;
        schemaLoading = true;
        Proc.runCommand("umbriel-schema", ["umbriel", "config", "schema", "--json"], (output, exitCode) => {
            schemaLoading = false;
            if (exitCode !== 0) {
                log.warn("umbriel config schema --json exited with", exitCode);
                if (callback)
                    callback([], false);
                return;
            }
            try {
                const parsed = JSON.parse(output);
                const opts = Array.isArray(parsed) ? parsed : (parsed.options ?? []);
                schemaOptions = opts;
                schemaLoaded(opts.length);
                if (callback)
                    callback(opts, true);
            } catch (e) {
                log.warn("Failed to parse umbriel schema:", e);
                if (callback)
                    callback([], false);
            }
        }, 0, 10000);
    }
}
