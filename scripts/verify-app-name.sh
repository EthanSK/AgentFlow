#!/bin/bash
# Finder only localizes a bundle when the unlocalized display name matches
# the file. Check the shipped labels as well as that lookup key. — GPT-6.3 Astra
set -euo pipefail
contents="${1:?Pass the app bundle}/Contents"
field() { /usr/libexec/PlistBuddy -c "Print :$2" "$1"; }
test "$(field "$contents/Info.plist" CFBundleName)" = 'Agent Flow'
test "$(field "$contents/Info.plist" CFBundleDisplayName)" = AgentFlow
test "$(field "$contents/Info.plist" CFBundleExecutable)" = AgentFlow
for language in en de zh-Hans; do
  strings="$contents/Resources/$language.lproj/InfoPlist.strings"
  test "$(field "$strings" CFBundleName)" = 'Agent Flow'
  test "$(field "$strings" CFBundleDisplayName)" = 'Agent Flow'
done
