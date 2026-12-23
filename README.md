# generals-online

Play [Generals Online](https://www.playgenerals.online/) with the **Steam**
version of *Command & Conquer: Generals – Zero Hour* on Linux.

Generals Online ships as an interactive Windows installer that has to run inside
the game's own Proton prefix, which only exists after the game has been started
once. This command does those steps for you, finds the launcher it installed,
and starts it through Steam (whose runtime has working internet and GPU access,
unlike a bare Wine on NixOS).

Nothing here touches the game files itself: the setup is run in the game's
prefix exactly as if you ran it by hand.

## Before the first install

In Steam: install Zero Hour, then **Properties ▸ Compatibility ▸ Force Proton**
(Proton Experimental or GE), run the game once and quit it.

## Usage

```
generals-online install         download the latest launcher setup and run it in the Steam prefix
generals-online launch          start the Generals Online launcher through Steam (default)
generals-online launch --wine   start it directly in the prefix instead
generals-online status          show the prefix, game folder, launcher and Steam launch option
generals-online find            list programs and shortcuts in the prefix
generals-online steam-option    print the Launch Options line for Steam
generals-online set-launcher P  use this launcher (.lnk or .exe) instead of auto-detecting
generals-online set-launcher auto
```

`launch` needs a one-time **Launch Option** in Steam (it swaps the game's
executable for the launcher); `generals-online launch` and `status` print the
exact line to paste when it's missing or points at the wrong file. Started from
the app grid, it tells you about such problems in a notification.

The setup crashes in Wine when it changes page, because of Wine's touch-keyboard
helper (`tabtip.exe`); the command keeps that helper from starting. Set
`GENERALS_ONLINE_KEEP_TABTIP=1` to turn this off.

## Use with Home Manager (flakes)

```nix
# flake.nix
inputs.generals-online = {
  url = "github:KaleniG/generals-online";
  inputs.nixpkgs.follows = "nixpkgs";
};

# Home Manager (standalone: modules = [ ... ];
# inside NixOS: home-manager.sharedModules = [ ... ];)
inputs.generals-online.homeManagerModules.default
```

```nix
programs.generals-online = {
  enable = true;
  launcherIcon = "generals-online"; # optional: an icon of your own for the menu entry
};
```

This adds the command, a **Generals Online** entry in the app grid, and hidden
entries that give the game's Proton windows (`steam_app_2732960`) their proper
name and icon in the dock instead of Wine's gear. Add more window classes with
`gameWindowClasses` / `launcherWindowClasses` (find one with Alt+F2 → `lg` →
Windows → `wmclass`).

You need Steam itself (on NixOS: `programs.steam.enable = true;`).

Without Home Manager: `nix run github:KaleniG/generals-online -- status`.

## License

MIT. Not affiliated with Electronic Arts or the Generals Online team.
