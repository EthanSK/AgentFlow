#!/usr/bin/env python3
"""Assemble the standalone universal Bridge app for the public release packager."""
import argparse
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import json


def build(output, framework):
    root = Path(__file__).resolve().parents[1]
    output = output.resolve()
    for applications in (Path("/Applications"), Path.home() / "Applications"):
        protected = applications.resolve()
        if output == protected or protected in output.parents:
            raise ValueError("Build release candidates outside Applications")
    framework = framework.resolve()
    if output.exists():
        raise ValueError("The release output directory must be new")
    if framework.name != "Sparkle.framework":
        raise ValueError("Expected the verified Sparkle.framework directory")
    framework_info = plistlib.loads((framework / "Resources/Info.plist").read_bytes())
    if framework_info.get("CFBundleShortVersionString") != "2.10.1":
        raise ValueError("Expected the release lane's pinned Sparkle 2.10.1")
    if not (framework / "Modules/module.modulemap").is_file():
        raise ValueError("Sparkle's development module is required for compilation")
    version = json.loads((root / "scripts/bridge-app-version.json").read_text())
    common = [root / "shared/AgentFlowBridgeShared.swift", root / "shared/GeneratedVideoMusicProtocol.swift"]
    native_sources = common + [root / "native-host/AgentFlowBridgeNativeHost.swift"]
    menu_sources = common + sorted((root / "menu-bar").glob("*.swift")) + [
        root / "setup/ChromeVideoSetupModel.swift", root / "setup/ChromeVideoSetupWizard.swift"]
    for source in native_sources + menu_sources:
        if not source.is_file() or source.is_symlink():
            raise ValueError(f"Missing or linked compilation source: {source}")
    output.mkdir(parents=True)
    app = output / "Agent Flow Bridge.app"
    contents = app / "Contents"
    for folder in ("MacOS", "Helpers", "Resources", "Frameworks"):
        (contents / folder).mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="bridge-universal.noindex.") as temporary:
        scratch = Path(temporary)
        for name, sources, destination in (
            ("AgentFlowBridgeHost", native_sources, contents / "Helpers/AgentFlowBridgeHost"),
            ("AgentFlowBridge", menu_sources, contents / "MacOS/AgentFlowBridge"),
        ):
            slices = []
            for architecture in ("arm64", "x86_64"):
                binary = scratch / f"{name}-{architecture}"
                command = ["xcrun", "swiftc", "-target", f"{architecture}-apple-macos13.0",
                           *map(str, sources), "-framework", "AppKit", "-framework", "ApplicationServices",
                           "-o", str(binary)]
                if name == "AgentFlowBridge":
                    command += ["-F", str(framework.parent), "-framework", "Sparkle",
                                "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]
                subprocess.run(command, check=True)
                slices.append(str(binary))
            subprocess.run(["xcrun", "lipo", "-create", *slices, "-output", str(destination)], check=True)
            for architecture in ("arm64", "x86_64"):
                subprocess.run(["xcrun", "lipo", str(destination), "-verify_arch", architecture], check=True)
    subprocess.run(["/usr/bin/ditto", str(framework), str(contents / "Frameworks/Sparkle.framework")], check=True)
    for resource in ("AppIcon.icns", "MenuBarIcon.png"):
        shutil.copy2(root / "assets" / resource, contents / "Resources" / resource)
    subprocess.run(["bash", str(root / "scripts/package-extension.sh"),
                    str(contents / "Resources/ChromeExtension")], check=True)
    info = {
        "CFBundleDevelopmentRegion": "en", "CFBundleExecutable": "AgentFlowBridge",
        "CFBundleIdentifier": "com.ethan.youtubeSpotifyMediaKey", "CFBundleName": "Agent Flow Bridge",
        "CFBundleIconFile": "AppIcon", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": version["version"], "CFBundleVersion": version["build"],
        "LSMinimumSystemVersion": "13.0", "LSUIElement": True, "NSHighResolutionCapable": True,
        "NSAppleEventsUsageDescription": "Agent Flow Bridge reads Spotify playback status for its media controls.",
    }
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    print(app)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release-bundle", required=True, type=Path)
    parser.add_argument("--sparkle-framework", required=True, type=Path)
    options = parser.parse_args()
    build(options.release_bundle, options.sparkle_framework)
