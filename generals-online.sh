#!/usr/bin/env bash
# generals-online: install and start Generals Online inside the Steam (Proton)
# prefix of "Command & Conquer: Generals - Zero Hour" (Steam app 2732960).
#
# Nothing here modifies the game files itself: the Generals Online setup is run
# in the game's own Wine prefix, exactly like running it by hand.

APPID=2732960
SETUP_URL="https://cdn.generals.online/genonline_setup.exe"
GAME_DIR_NAME="Command & Conquer Generals - Zero Hour"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/generals-online"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/generals-online"

# Wine starts tabtip.exe (the touch keyboard helper) in every prefix. It talks to
# an app's UI Automation provider through Wine's incomplete uiautomationcore, and
# apps built on modern GUI toolkits (like the Generals Online setup) crash in there
# as soon as they change page. Keeping tabtip from starting avoids that; Wine just
# logs "Couldn't start tabtip.exe", which is harmless. Set
# GENERALS_ONLINE_KEEP_TABTIP=1 to turn this off.
if [ -z "${GENERALS_ONLINE_KEEP_TABTIP:-}" ]; then
  export WINEDLLOVERRIDES="tabtip.exe=d${WINEDLLOVERRIDES:+;$WINEDLLOVERRIDES}"
fi

# Set by `launch` when it isn't run from a terminal (the app grid, the dock), where
# nobody would see what is printed: problems are then shown as a notification too.
NOTIFY=""

notify() {
  [ -n "$NOTIFY" ] || return 0
  notify-send --app-name="Generals Online" --icon="steam_icon_$APPID" "$1" "$2" || true
}

die() {
  echo "generals-online: $*" >&2
  notify "Generals Online could not start" "$*"
  exit 1
}

usage() {
  cat <<'USAGE'
Usage: generals-online [command]

  launch               start the Generals Online launcher through Steam (default)
  launch --wine        start it directly in the prefix instead (no internet or GPU on NixOS)
  install              download the latest launcher setup and run it in the Steam prefix
  status               show the prefix, game folder, launcher and Steam launch option
  find                 list programs and shortcuts in the prefix, to locate the launcher
  steam-option         print the Launch Options line for Steam (always the current launcher)
  set-launcher PATH    use this launcher (.lnk or .exe) instead of auto-detecting
  set-launcher auto    go back to auto-detecting

Before the first install: install Zero Hour in Steam, set Properties >
Compatibility > Force Proton, run the game once, then quit it.
USAGE
}

# Steam keeps one Wine prefix per game; ask protontricks where this one is.
wine_prefix() {
  local out
  # shellcheck disable=SC2016 # $WINEPREFIX must expand inside protontricks, not here
  out="$(protontricks -c 'printf "%s\n" "$WINEPREFIX"' "$APPID" 2>/dev/null | tail -n 1)" || true
  if [ -z "$out" ] || [ ! -d "$out" ]; then
    die "no Wine prefix found for Zero Hour (Steam app $APPID).
Install the game in Steam, force Proton in its Properties > Compatibility, run it once and quit."
  fi
  printf '%s\n' "$out"
}

# <library>/steamapps/compatdata/<appid>/pfx  ->  <library>/steamapps/common/<game>
game_dir() {
  local steamapps
  steamapps="$(dirname "$(dirname "$(dirname "$1")")")"
  printf '%s/common/%s\n' "$steamapps" "$GAME_DIR_NAME"
}

# Linux path -> the Z: drive path Wine programs see.
win_path() { printf 'Z:%s\n' "${1//\//\\}"; }

# find, run from inside the prefix's C: drive; prints absolute paths. Patterns like
# './windows/*' then only ever see paths *inside* the prefix. (Filtering on the full
# path is a trap: the prefix itself lives under .../Steam/..., so a "*/Steam/*" filter
# would match every single file in it.)
find_in_c() {
  local prefix="$1" f
  shift
  ( cd "$prefix/drive_c" && find . "$@" ) 2>/dev/null \
    | while IFS= read -r f; do printf '%s\n' "$prefix/drive_c/${f#./}"; done || true
}

# Where is the launcher? Order: environment, set-launcher, a shortcut the
# installer created in the prefix, then a *launcher*.exe in a Generals Online folder.
find_launcher() {
  local prefix="$1" found=()
  if [ -n "${GENERALS_ONLINE_LAUNCHER:-}" ]; then
    printf '%s\n' "$GENERALS_ONLINE_LAUNCHER"; return 0
  fi
  if [ -s "$STATE_DIR/launcher" ]; then
    cat "$STATE_DIR/launcher"; return 0
  fi
  mapfile -t found < <(find_in_c "$prefix" -type f -iname '*generals*online*.lnk' \
    ! -iname '*uninstall*' ! -iname '*unins*' | sort)
  if [ "${#found[@]}" -gt 0 ]; then printf '%s\n' "${found[0]}"; return 0; fi
  mapfile -t found < <(find_in_c "$prefix" -type f -iname '*launcher*.exe' \
    \( -ipath '*generals*online*' -o -ipath '*genonline*' \) \
    ! -iname '*unins*' ! -iname '*setup*' | sort)
  if [ "${#found[@]}" -gt 0 ]; then printf '%s\n' "${found[0]}"; return 0; fi
  return 1
}

# The Steam launch option that swaps Zero Hour's executable for the launcher.
steam_option_line() {
  # shellcheck disable=SC2016 # %command% and ${cmd[@]} are for Steam's shell, not ours
  printf 'cmd=(%%command%%); cmd[-1]=%q; WINEDLLOVERRIDES="tabtip.exe=d" "${cmd[@]}"\n' "$1"
}

# The launch option Steam currently has for Zero Hour (raw, as stored in
# localconfig.vdf: apps > "<appid>" > "LaunchOptions"). Empty if there is none.
steam_option_value() {
  local f opt
  for f in "$HOME"/.local/share/Steam/userdata/*/config/localconfig.vdf \
           "$HOME"/.steam/steam/userdata/*/config/localconfig.vdf; do
    [ -f "$f" ] || continue
    opt="$(awk -v id="\"$APPID\"" '
      $1 == id && !inapp { want = 1; next }
      want && /^[[:space:]]*\{/ { inapp = 1; depth = 1; want = 0; next }
      want && !/^[[:space:]]*$/ { want = 0 }
      inapp {
        if ($0 ~ /\{/) depth++
        if ($0 ~ /\}/) { depth--; if (depth == 0) inapp = 0 }
        if ($1 == "\"LaunchOptions\"") { print; exit }
      }
    ' "$f")"
    if [ -n "$opt" ]; then printf '%s\n' "$opt"; return 0; fi
  done
}

# Is a launch option that swaps the executable set for Zero Hour in Steam?
steam_option_set() {
  case "$(steam_option_value)" in *"cmd[-1]"*) return 0 ;; esac
  return 1
}

# Does that launch option point at this exe? Steam's file escapes backslashes
# and quotes, so compare with the backslashes taken out of both sides.
steam_option_points_at() {
  local have want
  have="$(steam_option_value | tr -d '\134')"
  want="$(printf '%s' "$1" | tr -d '\134')"
  case "$have" in *"$want"*) return 0 ;; esac
  return 1
}

# Programs that exist in the prefix (and next to the game), minus Windows' own and Steam's.
prefix_programs() {
  local prefix="$1" game="${2:-}"
  find_in_c "$prefix" -type f -iname '*.exe' \
    ! -ipath './windows/*' ! -ipath '*/Windows NT/*' ! -ipath '*/Internet Explorer/*' \
    ! -ipath '*/Windows Media Player/*' ! -ipath '*/Common Files/*' ! -ipath '*/Steam/*' \
    ! -iname 'unins*'
  if [ -d "$game" ]; then
    find "$game" -maxdepth 3 -type f -iname '*.exe' ! -iname 'unins*' 2>/dev/null || true
  fi
}

# Where does a Windows shortcut (.lnk) point? Shortcut files come in several layouts,
# but every one of them contains the target's file name. So instead of parsing the
# format, take the programs that really exist and keep the one named in the shortcut
# (longest name wins; if two share a name, the one whose folder is also named).
lnk_target() {
  local prefix="$1" lnk="$2" game="${3:-}" text prog base dir score best="" bestscore=0
  text="$(mktemp)"
  tr -d '\0' < "$lnk" > "$text"
  while IFS= read -r prog; do
    base="$(basename "$prog")"
    grep -a -i -F -q -- "$base" "$text" || continue
    dir="$(basename "$(dirname "$prog")")"
    score=$(( ${#base} * 10 ))
    if grep -a -i -F -q -- "$dir" "$text"; then score=$(( score + 1 )); fi
    if [ "$score" -gt "$bestscore" ]; then best="$prog"; bestscore="$score"; fi
  done < <(prefix_programs "$prefix" "$game")
  rm -f "$text"
  [ -n "$best" ] || return 1
  printf '%s\n' "$best"
}

# The launcher as a real .exe, even when all we found is its shortcut.
launcher_exe() {
  local target
  target="$(find_launcher "$1")" || return 1
  case "${target,,}" in
    *.exe) printf '%s\n' "$target" ;;
    *.lnk) lnk_target "$1" "$target" "$(game_dir "$1")" ;;
    *) return 1 ;;
  esac
}

run_target() {
  local target="$1"
  [ -e "$target" ] || die "launcher not found: $target"
  case "${target,,}" in
    *.lnk) protontricks -c "wine start /unix $(printf '%q' "$target")" "$APPID" ;;
    *.exe) protontricks-launch --appid "$APPID" "$target" ;;
    *) die "don't know how to start $target (expected a .lnk or .exe)" ;;
  esac
}

cmd_install() {
  local prefix game setup
  prefix="$(wine_prefix)"
  game="$(game_dir "$prefix")"
  mkdir -p "$CACHE_DIR"
  setup="$CACHE_DIR/genonline_setup.exe"

  echo "Downloading the Generals Online launcher setup..."
  curl --fail --location --silent --show-error --output "$setup.part" "$SETUP_URL"
  if [ "$(head -c 2 "$setup.part")" != "MZ" ]; then
    rm -f "$setup.part"
    die "the download is not a Windows program (is $SETUP_URL still correct?)"
  fi
  mv "$setup.part" "$setup"

  # A Wine session left over from an earlier (crashed) run would still have
  # tabtip.exe running, and the override only applies to a fresh session.
  protontricks -c 'wineserver -k' "$APPID" >/dev/null 2>&1 || true

  echo
  echo "Running the setup inside the Steam prefix:"
  echo "  $prefix"
  echo "If it asks for the game folder, use:"
  echo "  $(win_path "$game")"
  echo "Pick the built-in Generals Online anti-cheat unless you know you want Easy Anti-Cheat."
  echo
  protontricks-launch --appid "$APPID" "$setup"

  echo
  if find_launcher "$prefix" >/dev/null; then
    rm -f "$setup" # 40+ MB, and every install downloads the latest one anyway
    echo "Done. Start it with: generals-online launch"
  else
    echo "Setup finished, but I could not find the launcher it installed."
    echo "Run 'generals-online status', then 'generals-online set-launcher <path>'."
  fi
}

cmd_launch() {
  local prefix target
  [ -t 2 ] || NOTIFY=1

  if [ "${1:-}" = "--wine" ]; then
    prefix="$(wine_prefix)"
    target="$(find_launcher "$prefix")" \
      || die "no Generals Online launcher found in the prefix. Run 'generals-online install' first."
    run_target "$target"
    return
  fi

  # Steam runs it in its own runtime, which has working TLS (internet) and the GPU.
  if steam_option_set; then
    # Best effort: if we can tell which exe is the launcher, make sure Steam's option points at it.
    if prefix="$(NOTIFY=""; wine_prefix 2>/dev/null)" && target="$(launcher_exe "$prefix")" \
        && ! steam_option_points_at "$target"; then
      {
        echo "Steam's Launch Options point at a different file than the launcher I found:"
        echo "  $target"
        echo "Replace the Launch Options with this line (or fix it with 'generals-online set-launcher'):"
        echo
        steam_option_line "$target"
      } >&2
      notify "Steam's Launch Options need an update" \
        "They point at a different file than the Generals Online launcher. Run 'generals-online status' in a terminal for the line to paste."
      exit 1
    fi
    exec steam -applaunch "$APPID"
  fi

  prefix="$(wine_prefix)"
  echo "Steam is not set up to start the launcher yet." >&2
  if target="$(launcher_exe "$prefix")"; then
    {
      echo "In Steam: Zero Hour > Properties > Launch Options, paste this line, then run"
      echo "'generals-online launch' again (or press Play in Steam):"
      echo
      steam_option_line "$target"
    } >&2
    notify "One step left in Steam" \
      "Zero Hour needs a Launch Option to start Generals Online. Run 'generals-online status' in a terminal for the line to paste."
  else
    {
      echo "I could not work out the launcher's .exe. List the programs in the prefix with:"
      echo "  generals-online find"
      echo "then run: generals-online set-launcher <path to the launcher .exe>"
    } >&2
    notify "Generals Online launcher not found" \
      "Run 'generals-online install' in a terminal, or 'generals-online find' if it is already installed."
  fi
  exit 1
}

cmd_status() {
  local prefix game target exe
  prefix="$(wine_prefix)"
  game="$(game_dir "$prefix")"
  echo "Wine prefix : $prefix"
  if [ -d "$game" ]; then echo "Game folder : $game"; else echo "Game folder : not found at $game"; fi
  if target="$(find_launcher "$prefix")"; then
    echo "Launcher    : $target"
    exe="$(launcher_exe "$prefix")" || exe=""
    if [ -n "$exe" ] && [ "$exe" != "$target" ]; then echo "Launcher exe: $exe"; fi
    if steam_option_set && { [ -z "$exe" ] || steam_option_points_at "$exe"; }; then
      echo "Steam option: set (generals-online launch starts it through Steam)"
    elif steam_option_set; then
      echo "Steam option: set, but for a DIFFERENT file than the launcher above."
      echo "              Replace Steam's Launch Options (clear the box first) with:"
      echo
      steam_option_line "$exe"
    elif [ -n "$exe" ]; then
      echo "Steam option: NOT set. In Steam: Zero Hour > Properties > Launch Options, paste:"
      echo
      steam_option_line "$exe"
    else
      echo "Steam option: NOT set, and I could not find the launcher's .exe."
      echo "              Run 'generals-online find', then 'generals-online set-launcher <the .exe>'."
    fi
  else
    echo "Launcher    : not found (run 'generals-online install')"
  fi
}

# List what could be the launcher, without relying on file dates (installers
# often keep the original dates of the files they extract).
cmd_find() {
  local prefix game
  prefix="$(wine_prefix)"
  game="$(game_dir "$prefix")"
  echo "Programs in the prefix and next to the game, outside Windows' own folders:"
  prefix_programs "$prefix" "$game" | sort | sed 's/^/  /'
  echo
  echo "Shortcuts the setup may have made:"
  find_in_c "$prefix" -type f -iname '*.lnk' ! -ipath './windows/*' \
    | sort | sed 's/^/  /'
  echo
  echo "Pick the launcher's .exe, then: generals-online set-launcher <path>"
}

cmd_steam_option() {
  local prefix exe
  prefix="$(wine_prefix)"
  exe="$(launcher_exe "$prefix")" \
    || die "I could not work out the launcher's .exe. Run 'generals-online find', then 'generals-online set-launcher <the .exe>'."
  steam_option_line "$exe"
}

cmd_set_launcher() {
  local path="${1:-}"
  [ -n "$path" ] || die "usage: generals-online set-launcher PATH|auto"
  if [ "$path" = auto ]; then
    rm -f "$STATE_DIR/launcher"
    echo "Auto-detecting the launcher again."
    return 0
  fi
  [ -e "$path" ] || die "no such file: $path"
  mkdir -p "$STATE_DIR"
  realpath "$path" > "$STATE_DIR/launcher"
  echo "Launcher set to $(cat "$STATE_DIR/launcher")"
}

case "${1:-launch}" in
  launch) shift; cmd_launch "${1:-}" ;;
  install) cmd_install ;;
  status) cmd_status ;;
  find) cmd_find ;;
  steam-option) cmd_steam_option ;;
  set-launcher) shift; cmd_set_launcher "${1:-}" ;;
  -h|--help|help) usage ;;
  *) usage >&2; exit 2 ;;
esac
