import QtQuick
import Quickshell
import Quickshell.Services.UPower

// Low battery popups: at 10%, and a critical one at 5% that stays and shows through do-not-disturb.
// UPower hibernates at 3% (modules/nixos/hardware/sleep.nix).
Scope {
    id: root

    property var device: UPower.displayDevice

    // 0 = fine, 1 = low, 2 = critical. Back to 0 when plugged in, so the next discharge warns again.
    readonly property int level: {
        if (!device.ready || !device.isLaptopBattery || device.state !== UPowerDeviceState.Discharging)
            return 0;
        const percent = Math.round(device.percentage * 100);
        return percent <= 5 ? 2 : percent <= 10 ? 1 : 0;
    }
    property int warned: 0

    onLevelChanged: {
        if (level > warned)
            notify(level === 2);
        warned = level;
    }

    // Sent over D-Bus to this shell's own notification server, so it also lands in the history.
    function notify(critical) {
        const summary = critical ? "Battery critically low" : "Battery low";
        const body = Math.round(device.percentage * 100) + "% left. Plug in the charger.";
        Quickshell.execDetached(["busctl", "--user", "--quiet", "call", "--", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", "Battery", "0", "battery-caution", summary, body, "0", "1", "urgency", "y", critical ? "2" : "1", "-1"]);
    }
}
