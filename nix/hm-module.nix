# Home Manager module: the `generals-online` command, a "Generals Online" entry
# in the app grid, and proper dock icons for the game's (Proton) windows.
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.generals-online;
  inherit (lib) mkOption types;
  appId = "2732960"; # C&C Generals - Zero Hour on Steam

  # GNOME picks a running window's dock icon by its window class. Steam's own
  # launchers don't carry one and Wine windows then get the generic gear, so
  # each class gets a hidden launcher (not in the app grid) with a name and icon.
  safe = builtins.replaceStrings [ " " "/" ] [ "_" "_" ];
  windowEntries = { name, icon, exec }: classes:
    lib.listToAttrs (map (class: lib.nameValuePair "window-${safe class}" {
      inherit name icon exec;
      terminal = false;
      noDisplay = true;
      settings.StartupWMClass = class;
    }) classes);
in
{
  options.programs.generals-online = {
    enable = lib.mkEnableOption "Generals Online for the Steam version of C&C Generals - Zero Hour";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ../package.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ./package.nix { }";
      description = "The generals-online package.";
    };

    gameIcon = mkOption {
      type = types.str;
      default = "steam_icon_${appId}";
      description = "Icon name of the game itself (Steam installs it as steam_icon_<appid>).";
    };

    launcherIcon = mkOption {
      type = types.str;
      default = cfg.gameIcon;
      defaultText = lib.literalExpression "config.programs.generals-online.gameIcon";
      description = "Icon name for the Generals Online menu entry and its windows.";
    };

    gameWindowClasses = mkOption {
      type = types.listOf types.str;
      default = [ "steam_app_${appId}" ];
      description = ''
        Window classes shown with the game's name and icon in the dock. Find a
        window's class with Alt+F2 → lg → Windows → wmclass.
      '';
    };

    launcherWindowClasses = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        Window classes of the Generals Online launcher, when it differs from the
        game's, so it gets its own dock icon.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    xdg.desktopEntries =
      {
        generals-online = {
          name = "Generals Online";
          comment = "Command & Conquer: Generals Zero Hour online multiplayer";
          exec = "generals-online launch";
          icon = cfg.launcherIcon;
          categories = [ "Game" ];
          terminal = false;
        };
      }
      // windowEntries {
        name = "Command & Conquer: Generals Zero Hour";
        icon = cfg.gameIcon;
        exec = "steam steam://rungameid/${appId}";
      } cfg.gameWindowClasses
      // windowEntries {
        name = "Generals Online";
        icon = cfg.launcherIcon;
        exec = "generals-online launch";
      } cfg.launcherWindowClasses;
  };
}
