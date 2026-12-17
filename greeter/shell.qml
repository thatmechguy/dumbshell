//@ pragma UseQApplication
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd

ShellRoot {
    id: root

    // Dynamic DMS Matugen palette (loaded from /var/cache/dms-greeter/colors.json with sleek dark fallback)
    property color cBackground: "#0d1117"
    property color cSurface: "#161b22"
    property color cSurfaceVariant: "#21262d"
    property color cPrimary: "#7ee787"
    property color cOnPrimary: "#0b1a10"
    property color cText: "#f0f6fc"
    property color cTextMuted: "#8b949e"
    property color cError: "#f85149"
    property color cOutline: "#30363d"
    property string wallpaperPath: ""

    property var users: []
    property int selectedUserIdx: 0
    property string username: ""

    property var sessions: [
        { name: "Umbriel", exec: "start-umbriel", desktop: "Umbriel", type: "wayland" }
    ]
    property int selectedSessionIdx: 0

    property string password: ""
    property bool showPassword: false
    property string statusText: ""
    property bool statusError: false
    property bool busy: false
    property bool awaitingResponse: false
    property bool pendingLaunch: false

    property string timeString: Qt.formatTime(new Date(), "HH:mm")
    property string dateString: Qt.formatDate(new Date(), "dddd, MMMM d")

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            const now = new Date();
            root.timeString = Qt.formatTime(now, "HH:mm");
            root.dateString = Qt.formatDate(now, "dddd, MMMM d");
        }
    }

    // Load synced DMS Matugen colors if available
    FileView {
        id: colorsFile
        path: "/var/cache/dms-greeter/colors.json"
        onLoaded: {
            try {
                const raw = JSON.parse(text());
                const c = raw.colors?.dark ?? raw.colors ?? raw;
                const pick = (k, fallback) => {
                    const v = c[k];
                    if (typeof v === "string" && v.startsWith("#"))
                        return v;
                    if (v && typeof v.default === "string")
                        return v.default;
                    return fallback;
                };
                root.cBackground = pick("background", root.cBackground);
                root.cSurface = pick("surface_container", pick("surface", root.cSurface));
                root.cSurfaceVariant = pick("surface_container_high", pick("surface_variant", root.cSurfaceVariant));
                root.cPrimary = pick("primary", root.cPrimary);
                root.cOnPrimary = pick("on_primary", root.cOnPrimary);
                root.cText = pick("on_surface", root.cText);
                root.cTextMuted = pick("on_surface_variant", root.cTextMuted);
                root.cError = pick("error", root.cError);
                root.cOutline = pick("outline_variant", pick("outline", root.cOutline));
            } catch (e) {}
        }
    }

    // Detect wallpaper file
    Process {
        id: wallpaperProbe
        command: ["sh", "-c", "for f in /var/cache/dms-greeter/wallpaper /var/cache/dms-greeter/wallpaper.*; do [ -f \"$f\" ] && echo \"$f\" && exit 0; done"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim();
                if (p.length > 0)
                    root.wallpaperPath = "file://" + p;
            }
        }
    }

    // Load login users (UID 1000..60000)
    Process {
        id: usersLoader
        command: ["sh", "-c", "awk -F: '$3 >= 1000 && $3 < 60000 && $7 !~ /nologin|false/ { print $1 }' /etc/passwd"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const u = line.trim();
                if (!u)
                    return;
                const next = root.users.slice();
                if (next.indexOf(u) === -1) {
                    next.push(u);
                    root.users = next;
                    if (root.username === "")
                        root.username = u;
                }
            }
        }
    }

    // Load Wayland / X11 sessions from /usr/share/wayland-sessions & xsessions
    Process {
        id: sessionsLoader
        command: ["python3", "-c", "import glob, json, os\nout=[]\nfor d,t in [('/usr/share/wayland-sessions','wayland'),('/usr/share/xsessions','x11')]:\n for p in sorted(glob.glob(os.path.join(d,'*.desktop'))):\n  name=exec_cmd=desk=''\n  for line in open(p,errors='ignore'):\n   line=line.strip()\n   if line.startswith('Name=') and not name: name=line[5:]\n   elif line.startswith('Exec=') and not exec_cmd: exec_cmd=line[5:]\n   elif line.startswith('DesktopNames=') and not desk: desk=line[13:].rstrip(';')\n  if name and exec_cmd: out.append({'name':name,'exec':exec_cmd,'desktop':desk or name,'type':t})\nout.sort(key=lambda s: (0 if 'umbriel' in s['name'].lower() else 1, s['name'].lower()))\nprint(json.dumps(out))"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    const parsed = JSON.parse(line);
                    if (Array.isArray(parsed) && parsed.length > 0) {
                        root.sessions = parsed;
                        root.selectedSessionIdx = 0;
                    }
                } catch (e) {}
            }
        }
    }

    function currentSession() {
        if (sessions.length === 0)
            return { name: "Umbriel", exec: "start-umbriel", desktop: "Umbriel", type: "wayland" };
        return sessions[Math.max(0, Math.min(selectedSessionIdx, sessions.length - 1))];
    }

    function submitLogin() {
        const u = username.trim();
        if (!u) {
            statusError = true;
            statusText = "Enter a username";
            return;
        }
        if (busy)
            return;

        statusError = false;
        if (!Greetd.available) {
            statusError = true;
            statusText = "Preview mode (GREETD_SOCK not set)";
            return;
        }

        busy = true;
        statusText = "Authenticating...";
        if (awaitingResponse) {
            Greetd.respond(password);
            password = "";
            awaitingResponse = false;
        } else {
            Greetd.createSession(u);
        }
    }

    function runPower(action) {
        powerProc.command = ["systemctl", action];
        powerProc.running = true;
    }

    Process {
        id: powerProc
    }

    Connections {
        target: Greetd

        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (error) {
                root.busy = false;
                root.statusError = true;
                root.statusText = message || "Authentication error";
                return;
            }
            if (responseRequired) {
                if (root.password.length > 0) {
                    const pw = root.password;
                    root.password = "";
                    root.awaitingResponse = false;
                    Greetd.respond(pw);
                } else {
                    root.busy = false;
                    root.awaitingResponse = true;
                    root.statusError = false;
                    root.statusText = message || "Password required";
                }
            } else if (message) {
                root.statusError = false;
                root.statusText = message;
            }
        }

        function onAuthFailure(message) {
            root.busy = false;
            root.awaitingResponse = false;
            root.password = "";
            root.statusError = true;
            root.statusText = message || "Authentication failed";
            Greetd.cancelSession();
        }

        function onReadyToLaunch() {
            const sess = root.currentSession();
            root.statusError = false;
            root.statusText = "Starting " + sess.name + "...";
            const cmd = ["sh", "-lc", "exec " + sess.exec];
            const env = [
                "XDG_SESSION_TYPE=" + (sess.type || "wayland"),
                "XDG_CURRENT_DESKTOP=" + (sess.desktop || sess.name),
                "XDG_SESSION_DESKTOP=" + (sess.desktop || sess.name).toLowerCase()
            ];
            Greetd.launch(cmd, env, true);
        }

        function onLaunched() {
            Qt.quit();
        }

        function onError(err) {
            root.busy = false;
            root.awaitingResponse = false;
            root.statusError = true;
            root.statusText = err || "Greetd error";
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "dms-greeter"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore
            color: root.cBackground

            // Background wallpaper + soft dark scrim
            Image {
                anchors.fill: parent
                source: root.wallpaperPath
                fillMode: Image.PreserveAspectCrop
                visible: root.wallpaperPath !== ""
                asynchronous: true
            }

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(root.cBackground.r, root.cBackground.g, root.cBackground.b, 0.55) }
                    GradientStop { position: 0.5; color: Qt.rgba(root.cBackground.r, root.cBackground.g, root.cBackground.b, 0.42) }
                    GradientStop { position: 1.0; color: Qt.rgba(root.cBackground.r, root.cBackground.g, root.cBackground.b, 0.72) }
                }
            }

            // Top Clock & Date
            Column {
                anchors.top: parent.top
                anchors.topMargin: Math.round(parent.height * 0.11)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.timeString
                    color: root.cText
                    font.pixelSize: 84
                    font.weight: Font.Bold
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.dateString
                    color: root.cTextMuted
                    font.pixelSize: 20
                    font.weight: Font.Medium
                }
            }

            // Center Glassmorphic Login Card
            Rectangle {
                id: card
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 36
                width: Math.min(420, parent.width - 48)
                height: cardCol.implicitHeight + 56
                radius: 24
                color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 0.86)
                border.width: 1
                border.color: Qt.rgba(root.cPrimary.r, root.cPrimary.g, root.cPrimary.b, 0.35)

                ColumnLayout {
                    id: cardCol
                    anchors.fill: parent
                    anchors.margins: 28
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 44
                            height: 44
                            radius: 22
                            color: Qt.rgba(root.cPrimary.r, root.cPrimary.g, root.cPrimary.b, 0.2)
                            border.width: 1
                            border.color: root.cPrimary

                            Text {
                                anchors.centerIn: parent
                                text: (root.username.length > 0 ? root.username.charAt(0).toUpperCase() : "D")
                                color: root.cPrimary
                                font.pixelSize: 20
                                font.weight: Font.Bold
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                text: "DumbShell"
                                color: root.cText
                                font.pixelSize: 18
                                font.weight: Font.DemiBold
                            }

                            Text {
                                text: "Umbriel Wayland Session"
                                color: root.cTextMuted
                                font.pixelSize: 12
                            }
                        }
                    }

                    // User selector pills (if multiple users) + editable username box
                    Rectangle {
                        Layout.fillWidth: true
                        height: 44
                        radius: 12
                        color: root.cSurfaceVariant
                        border.width: userInput.activeFocus ? 1.5 : 1
                        border.color: userInput.activeFocus ? root.cPrimary : root.cOutline

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 10
                            spacing: 8

                            TextInput {
                                id: userInput
                                Layout.fillWidth: true
                                text: root.username
                                color: root.cText
                                font.pixelSize: 14
                                selectByMouse: true
                                onTextEdited: root.username = text
                                Keys.onReturnPressed: passInput.forceActiveFocus()
                            }

                            Rectangle {
                                visible: root.users.length > 1
                                width: 28
                                height: 28
                                radius: 8
                                color: "transparent"
                                Text {
                                    anchors.centerIn: parent
                                    text: "⇄"
                                    color: root.cTextMuted
                                    font.pixelSize: 14
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.selectedUserIdx = (root.selectedUserIdx + 1) % root.users.length;
                                        root.username = root.users[root.selectedUserIdx];
                                    }
                                }
                            }
                        }
                    }

                    // Password input
                    Rectangle {
                        Layout.fillWidth: true
                        height: 46
                        radius: 12
                        color: root.cSurfaceVariant
                        border.width: passInput.activeFocus ? 1.5 : 1
                        border.color: passInput.activeFocus ? root.cPrimary : root.cOutline

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 10
                            spacing: 8

                            TextInput {
                                id: passInput
                                Layout.fillWidth: true
                                text: root.password
                                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                                color: root.cText
                                font.pixelSize: 15
                                selectByMouse: true
                                focus: true
                                onTextEdited: root.password = text
                                Keys.onReturnPressed: root.submitLogin()
                                Keys.onEnterPressed: root.submitLogin()
                            }

                            Text {
                                visible: passInput.text.length === 0
                                anchors.left: passInput.left
                                anchors.verticalCenter: passInput.verticalCenter
                                text: "Password"
                                color: root.cTextMuted
                                font.pixelSize: 14
                            }

                            Rectangle {
                                width: 32
                                height: 28
                                radius: 8
                                color: "transparent"
                                Text {
                                    anchors.centerIn: parent
                                    text: root.showPassword ? "Hide" : "Show"
                                    color: root.cTextMuted
                                    font.pixelSize: 11
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.showPassword = !root.showPassword
                                }
                            }
                        }
                    }

                    // Session selector row + Sign In button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.fillWidth: true
                            height: 42
                            radius: 12
                            color: root.cSurfaceVariant
                            border.width: 1
                            border.color: root.cOutline

                            Text {
                                anchors.centerIn: parent
                                text: "Session: " + root.currentSession().name
                                color: root.cText
                                font.pixelSize: 13
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.sessions.length > 1)
                                        root.selectedSessionIdx = (root.selectedSessionIdx + 1) % root.sessions.length;
                                }
                            }
                        }

                        Rectangle {
                            width: 116
                            height: 42
                            radius: 12
                            color: root.busy ? root.cSurfaceVariant : root.cPrimary

                            Text {
                                anchors.centerIn: parent
                                text: root.busy ? "..." : "Sign In"
                                color: root.busy ? root.cTextMuted : root.cOnPrimary
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                enabled: !root.busy
                                onClicked: root.submitLogin()
                            }
                        }
                    }

                    Text {
                        visible: root.statusText !== ""
                        Layout.fillWidth: true
                        text: root.statusText
                        color: root.statusError ? root.cError : root.cPrimary
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }

            // Bottom Power Controls Bar
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 28
                anchors.horizontalCenter: parent.horizontalCenter
                height: 44
                width: powerRow.implicitWidth + 24
                radius: 22
                color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 0.8)
                border.width: 1
                border.color: root.cOutline

                Row {
                    id: powerRow
                    anchors.centerIn: parent
                    spacing: 16

                    Repeater {
                        model: [
                            { label: "Suspend", action: "suspend" },
                            { label: "Reboot", action: "reboot" },
                            { label: "Power Off", action: "poweroff" }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            width: lbl.implicitWidth + 20
                            height: 30
                            radius: 15
                            color: ma.containsMouse ? root.cSurfaceVariant : "transparent"

                            Text {
                                id: lbl
                                anchors.centerIn: parent
                                text: modelData.label
                                color: root.cText
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: ma
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.runPower(modelData.action)
                            }
                        }
                    }
                }
            }
        }
    }
}
