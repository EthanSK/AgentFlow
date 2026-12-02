#!/usr/bin/env bash
set -euo pipefail

# First-use only: updates need a recording-idle check, active-swap recovery and an installed
# release signature. Refusing an existing bundle is safer than pretending this
# public, ad-hoc build script can perform Ethan's guarded in-place release.
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app_target="$HOME/Applications/AgentFlow.app"
system_app="/Applications/AgentFlow.app"
legacy_user_app="$HOME/Applications/VoiceInkPlusPlus.app"
legacy_system_app="/Applications/VoiceInkPlusPlus.app"
bridge_app="$HOME/Applications/Agent Flow Bridge.app"
legacy_bridge_app="$HOME/Applications/YouTube Spotify Media Key.app"
bridge_agent="$HOME/Library/LaunchAgents/com.ethan.youtubeSpotifyMediaKey.plist"
bridge_manifest="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.ethan.youtube_spotify_media_key.json"
skill_target="$HOME/.agents/skills/interpret-agent-flow-context"
with_bridge=false
with_skill=false
check_only=false

app_installed_or_running() {
  [[ -e "$app_target" || -L "$app_target" || -e "$system_app" || -L "$system_app" || \
     -e "$legacy_user_app" || -L "$legacy_user_app" || -e "$legacy_system_app" || -L "$legacy_system_app" ]] ||
    pgrep -x VoiceInkPlusPlus >/dev/null 2>&1 || pgrep -x AgentFlow >/dev/null 2>&1
}

build_staged_app() {
  local candidate="$1" bundle_id
  [[ "$candidate" == */payload.noindex/AgentFlow.app && -d "$(dirname "$candidate")" ]]
  echo "Building Agent Flow from this checkout into $(dirname "$candidate")..."
  make -C "$repo_root" local "LOCAL_APP_OUTPUT=$candidate"
  if [[ ! -d "$candidate" || -L "$candidate" ]]; then
    echo "Build completed without the expected app bundle: $candidate" >&2
    return 1
  fi
  bundle_id="$(plutil -extract CFBundleIdentifier raw -o - "$candidate/Contents/Info.plist")"
  if [[ "$bundle_id" != "com.ethansk.VoiceInkPlusPlus" ]]; then
    echo "Wrong bundle identifier: $bundle_id" >&2
    return 1
  fi
  codesign --verify --deep --strict "$candidate"

  if app_installed_or_running; then
    echo "Agent Flow or VoiceInk++ appeared during the build. Its installation was left alone." >&2
    return 1
  fi
}

usage() {
  echo "Usage: ./scripts/install-first-use.sh [--all | --with-youtube-bridge] [--with-codex-skill] [--check]"
  echo "Installs a new Agent Flow app into ~/Applications; never replaces an existing app."
  echo "--all adds the signed Agent Flow Bridge and Codex context skill."
  echo "Chrome extension loading, macOS permissions, provider keys and mouse mapping remain guided steps."
}

wait_for_process() {
  local executable_path="$1"
  local process_name="$2"
  local attempt
  for attempt in 1 2 3 4 5; do
    if pgrep -fl "$process_name" | grep -Fq "$executable_path"; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# The Swift installer owns publication and cleanup. This worker only builds and validates.
if [[ "${1:-}" == "--build-staged-app" && "$#" == 2 ]]; then
  build_staged_app "$2"
  exit 0
fi

for option in "$@"; do
  case "$option" in
    --all) with_bridge=true; with_skill=true ;;
    --with-youtube-bridge) with_bridge=true ;;
    --with-codex-skill) with_skill=true ;;
    --check) check_only=true ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Agent Flow requires macOS." >&2
  exit 1
fi

if "$check_only"; then
  for path in "$system_app" "$app_target" "$legacy_system_app" "$legacy_user_app" "$bridge_app" "$legacy_bridge_app" "$bridge_agent" "$bridge_manifest" "$skill_target"; do
    if [[ -e "$path" || -L "$path" ]]; then
      echo "Present: $path"
    else
      echo "Missing: $path"
    fi
  done
  "$repo_root/scripts/configure-screenshot-capture.sh" --check || true
  echo "Chrome extension, macOS permissions, provider access and physical mouse buttons need separate verification."
  exit 0
fi

for command in make xcodebuild swift codesign ditto plutil open defaults; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Missing required command: $command" >&2
    exit 1
  fi
done

staging_tool="$repo_root/scripts/install-first-use-staging.swift"
if [[ -e "$HOME/Library/Caches/com.ethansk.agentflow.first-install/transaction.json" ||
      -L "$HOME/Library/Caches/com.ethansk.agentflow.first-install/transaction.json" ]]; then
  swift "$staging_tool" reconcile "$HOME" "$app_target" "${BASH_SOURCE[0]}"
fi
if app_installed_or_running; then
  echo "Agent Flow or VoiceInk++ is already installed or running. This first-use installer will not replace it." >&2
  echo "Use BUILDING.md and the guarded update procedure instead." >&2
  exit 1
fi

if "$with_bridge"; then
  if [[ -e "$bridge_app" || -L "$bridge_app" || -e "$legacy_bridge_app" || -L "$legacy_bridge_app" || \
        -e "$bridge_agent" || -L "$bridge_agent" || \
        -e "$bridge_manifest" || -L "$bridge_manifest" ]] || \
     pgrep -x AgentFlowBridge >/dev/null 2>&1 || pgrep -f 'youtube-spotify-media-key-app' >/dev/null 2>&1; then
    echo "Agent Flow Bridge is already installed or running. Use its signed update or repair procedure." >&2
    exit 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    echo "Python 3 is required by the signed Bridge installer." >&2
    exit 1
  fi
  python3 "$repo_root/scripts/bridge-distribution/install-first-use.py" --check
fi

if "$with_skill"; then
  command -v python3 >/dev/null || { echo 'Python 3 is required to install the context skill.' >&2; exit 1; }
  # Exit 2 means not installed yet; a conflicting user skill fails before the app build.
  skill_check=0
  python3 "$repo_root/scripts/install-context-skill.py" --check || skill_check=$?
  [[ "$skill_check" = 0 || "$skill_check" = 2 ]] || exit "$skill_check"
fi

mkdir -p "$HOME/Applications"
swift "$staging_tool" build "$HOME" "$app_target" "${BASH_SOURCE[0]}"
echo "Installed Agent Flow at $app_target"

"$repo_root/scripts/configure-screenshot-capture.sh"

if "$with_skill"; then
  python3 "$repo_root/scripts/install-context-skill.py"
fi

if "$with_bridge"; then
  python3 "$repo_root/scripts/bridge-distribution/install-first-use.py"
  bridge_executable="$bridge_app/Contents/MacOS/AgentFlowBridge"
  native_host="$bridge_app/Contents/Helpers/AgentFlowBridgeHost"
  extension_source="$bridge_app/Contents/Resources/ChromeExtension"
  if [[ ! -x "$bridge_executable" || ! -x "$native_host" || ! -f "$extension_source/manifest.json" || \
        ! -f "$bridge_manifest" || ! -f "$bridge_agent" ]] || \
     ! plutil -lint "$bridge_agent" >/dev/null || \
     ! python3 -m json.tool "$bridge_manifest" >/dev/null || \
     ! launchctl print "gui/$(id -u)/com.ethan.youtubeSpotifyMediaKey" >/dev/null 2>&1 || \
     ! wait_for_process "$bridge_executable" AgentFlowBridge; then
    echo "Bridge installation is incomplete. Check its app, native host and login LaunchAgent. Chrome needs a separate connection check." >&2
    exit 1
  fi
  echo "Signed Bridge, bundled native host and login LaunchAgent verified. Chrome still needs its unpacked extension loaded."
fi

open -g "$app_target"
if ! wait_for_process "$app_target/Contents/MacOS/AgentFlow" AgentFlow; then
  echo "Agent Flow was installed but did not remain running. The app is at $app_target; check the macOS launch error before recording." >&2
  exit 1
fi
echo "Agent Flow is running from $app_target"
echo
echo "Next: grant Microphone and Accessibility access, choose your microphone and a local or cloud voice model, then verify one short recording."
if "$with_bridge"; then
  echo "Open Bridge's Chrome Video Setup, choose Copy Extension Files, then load the displayed folder at chrome://extensions."
fi
echo "Agentic Mouse and physical mouse mappings are optional and installed/configured separately."
echo "Read SETUP.md for the complete component and acceptance checklist."
