#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
for test_file in tests/test-*.mjs; do
  node "$test_file"
done

for source_file in extension/*.js; do
  node --check "$source_file"
done
python3 -m json.tool extension/manifest.json >/dev/null

# Decode the real native H Chat envelope without posting notifications or running audio.
contract_root="$(mktemp -d "${TMPDIR:-/tmp}/hchat-volume-contract.XXXXXX")"
contract_dir="$contract_root/build.noindex"
mkdir -p "$contract_dir"
trap 'rm -rf "$contract_root"' EXIT
for contract_source in tests/AgenticMousePlaybackToggleContractTests.swift tests/HelloChatYouTubeVolumeContractTests.swift tests/HelloChatReplyVideoHoldContractTests.swift tests/VideoMusicResumeContractTests.swift tests/HelloChatTabZoomContractTests.swift tests/HelloChatVideoPlaybackContractTests.swift; do
  swiftc -parse-as-library shared/GeneratedVideoMusicProtocol.swift shared/AgentFlowBridgeShared.swift menu-bar/VideoMusicResumeRelay.swift "$contract_source" -o "$contract_dir/contract"
  "$contract_dir/contract"
done

swiftc -parse-as-library menu-bar/BridgeHostRegistration.swift tests/BridgeHostRegistrationTests.swift -o "$contract_dir/registration"
"$contract_dir/registration"
