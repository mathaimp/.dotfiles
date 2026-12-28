pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// VPN state shared by every bar. Quickshell's Networking API only covers Wi-Fi and wired devices, so
// this asks NetworkManager through nmcli whenever a network interface or address changes.
Singleton {
    id: root

    // VPNs saved in NetworkManager: [{ uuid, name, state }], state being nmcli's
    // ("activating", "activated", "deactivating", or "" when down).
    property var profiles: []
    // Interface of an OpenVPN started by hand ("tun0"), if any. Tailscale is always on, so it doesn't count.
    property string manualTunnel: ""

    // Name to show while a VPN is up, else "".
    readonly property string activeName: profiles.find(p => p.state === "activated")?.name ?? manualTunnel
    readonly property bool connected: activeName !== ""

    // Last profile that failed to connect.
    property string failedUuid: ""

    function setEnabled(uuid, on) {
        failedUuid = "";
        if (on) {
            if (up.running)
                return;
            up.uuid = uuid;
            up.cancelled = false;
            up.running = true;
        } else {
            // Also stops an attempt that is still connecting, which isn't a failure.
            up.cancelled = true;
            down.command = ["nmcli", "connection", "down", "uuid", uuid];
            down.running = true;
        }
    }

    function parse(text) {
        const found = [];
        let tunnel = "";
        for (const line of text.split("\n")) {
            // The name is last because it's the only field that can contain colons (escaped by nmcli).
            const m = line.match(/^([^:]*):([^:]*):([^:]*):(.*)$/);
            if (!m)
                continue;
            const [, uuid, type, state, rawName] = m;
            const name = rawName.replace(/\\(.)/g, "$1");
            if (type === "vpn" || type === "wireguard")
                found.push({ uuid, name, state });
            else if (type === "tun" && state && /^tun\d+$/.test(name))
                tunnel = name;
        }
        // Reassigning rebuilds the rows that show them, so only do it when something changed.
        if (JSON.stringify(found) !== JSON.stringify(profiles))
            profiles = found;
        manualTunnel = tunnel;
    }

    Process {
        id: list
        running: true
        command: ["nmcli", "-t", "-f", "UUID,TYPE,STATE,NAME", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    Process {
        id: up

        property string uuid: ""
        property bool cancelled: false

        command: ["nmcli", "connection", "up", "uuid", uuid]
        onStarted: refresh.restart()
        onExited: exitCode => {
            if (exitCode !== 0 && !cancelled)
                root.failedUuid = uuid;
            refresh.restart();
        }
    }

    Process {
        id: down
        onExited: refresh.restart()
    }

    // Prints a line when a tunnel comes or goes (and for every other interface or address change).
    Process {
        running: true
        command: ["ip", "-o", "monitor", "link", "address"]
        stdout: SplitParser {
            onRead: refresh.restart()
        }
    }

    // Changes come in bursts; wait until they settle, which also gives NetworkManager time to catch up.
    Timer {
        id: refresh
        interval: 300
        onTriggered: list.running = true
    }
}
