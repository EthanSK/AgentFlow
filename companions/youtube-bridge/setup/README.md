# Chrome video setup

Agent Flow’s Dashboard and the Bridge window can compile `ChromeVideoSetupModel.swift` and `ChromeVideoSetupWizard.swift` from this directory. Agent Flow’s Xcode project references these files directly. A standalone Bridge build can pass the same files to its existing menu app Swift compilation. The native messaging host and the Chrome package need neither file.

Create one `ChromeVideoSetupModel` per window and present `ChromeVideoSetupWizard(model:step:)` with the initial `.bridge` or `.chrome` step. The wizard owns the manual instructions, draft-only **Ask Agent** action and **Copy Prompt** fallback.

- `installation.bridgeApplication` reports the Mac bundle’s version, build, signature and running state. `installation.nativeRegistration` checks Chrome’s registration and signed host. `installation.bridge` combines those facts for the existing setup action. `launchAgentConfigured` describes the login plist separately.
- `installation.extensionPackage` is a local unpacked folder with the expected extension ID and native messaging permission. Its version is independent of the Mac app. Legacy source installs look under `dist` and `dist.noindex` at the registered host’s source root and keep using that path when available.
- Signed app distributions can include `Contents/Resources/ChromeExtension`. In **Chrome Video Setup → Chrome Extension**, choose **Copy Extension Files** to prepare the package at `~/Library/Application Support/Agent Flow Bridge/ChromeExtension`. Then use **Copy Folder Path** and choose that folder from **Load unpacked** in Chrome. The folder inside the app is the source for the copy. Only the external folder is a Chrome load location.
- Setup reuses a valid external package and refuses to overwrite an occupied folder. Updating the Mac app leaves the external package and any loaded Chrome worker alone. A subsequent Chrome package update or Reload is a separate operation.
- `installation.chrome` is evidence from Chrome’s saved profile. If the profile is ambiguous or unreadable, report it as unverified. A saved extension entry does not establish a live connection.
- `connection` reports the result of one fresh, correlated version-one status exchange through the existing H Chat video protocol. An available reply takes priority over a negative reply during the same check. A timeout cannot prove that the extension is absent. This exchange sends no playback command.

Keep the private native runtime source and the public companion packaging ownership intact. Compiling the shared setup files into another consumer does not authorize replacing its installed executable.
