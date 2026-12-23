{
  lib,
  writeShellApplication,
  protontricks,
  curl,
  coreutils,
  findutils,
  gawk,
  gnugrep,
  gnused,
  libnotify,
}:

# `steam` itself is not a dependency: the command talks to the Steam you
# already have installed (programs.steam on NixOS).
writeShellApplication {
  name = "generals-online";
  runtimeInputs = [
    protontricks
    curl
    coreutils
    findutils
    gawk
    gnugrep
    gnused
    libnotify
  ];
  text = builtins.readFile ./generals-online.sh;

  meta = {
    description = "Install and launch Generals Online for the Steam version of C&C Generals - Zero Hour on Linux";
    homepage = "https://github.com/KaleniG/generals-online";
    license = lib.licenses.mit;
    mainProgram = "generals-online";
    platforms = lib.platforms.linux;
  };
}
