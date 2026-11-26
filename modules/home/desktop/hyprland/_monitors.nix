{ lib, ... }:
let
  workspacesOn =
    monitor: range:
    map (ws: {
      workspace = toString ws;
      inherit monitor;
    }) range;
in
{
  wayland.windowManager.hyprland.settings = {
    monitor = [
      {
        output = "eDP-1";
        mode = "1920x1080@144";
        position = "0x0";
        scale = 1;
      }
      # Any other display, whatever the port or model: its preferred (native) mode, placed to
      # the right, scale picked from its DPI. No per-monitor rules, so a display never gets a
      # mode it doesn't support (which leaves it black). The laptop panel rule above wins.
      {
        output = "";
        mode = "preferred";
        position = "auto";
        scale = "auto";
      }
    ];

    workspace_rule = workspacesOn "eDP-1" (lib.range 1 5) ++ workspacesOn "HDMI-A-1" (lib.range 6 10);
  };

  # Workspaces 6-10 are pinned to HDMI-A-1 above, which only helps if that is the port in use.
  # On every hotplug, hand them to the first external display, whichever port it is on. With
  # only the laptop panel they stay put (Hyprland puts them there).
  wayland.windowManager.hyprland.extraConfig = ''
    local function rebalance_external_workspaces()
      local target
      for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= "eDP-1" then
          target = m.name
          break
        end
      end
      if not target then
        return
      end
      for ws = 6, 10 do
        -- Later rules for the same workspace take over, so new workspaces open on the target too.
        hl.workspace_rule({ workspace = tostring(ws), monitor = target })
        local w = hl.get_workspace(tostring(ws))
        if w and w.monitor and w.monitor.name ~= target then
          hl.dispatch(hl.dsp.workspace.move({ id = ws, monitor = target }))
        end
      end
    end

    -- Give the new output a moment to finish setting up before moving workspaces onto it.
    local function schedule_rebalance()
      hl.timer(rebalance_external_workspaces, { timeout = 300, type = "oneshot" })
    end

    hl.on("monitor.added", schedule_rebalance)
    hl.on("monitor.removed", schedule_rebalance)
  '';
}
