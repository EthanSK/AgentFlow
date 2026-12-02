# Agent Flow Bridge releases

Bridge has an independent updater and build number. The first updater-enabled app bundles the Chrome native host at `Contents/Helpers/AgentFlowBridgeHost` and keeps the existing Bridge app identifier, Chrome host name and extension origin. The companion's version source is [bridge-app-version.json](../../companions/youtube-bridge/scripts/bridge-app-version.json). Its signed feed is served from `bridge-appcast/bridge-appcast.xml` on the public repository. Versioned Bridge releases use `bridge-v<VERSION>-build.<BUILD>`; Agent Flow keeps the repository's latest release and its existing feed.

The standalone app checks for updates automatically. Automatic installation is opt-in through Sparkle, as in the main app. The Bridge runtime owns update readiness, Chrome host registration and migration. Setup copies the packaged unpacked extension to a stable user directory. Chrome still manages Load unpacked and Reload. See the [shared Chrome setup guide](../../companions/youtube-bridge/setup/README.md).

## First release

Review and qualify the native updater, host migration and shared setup before freezing the commit. The public key in [policy.json](policy.json) must match the separate Bridge Sparkle identity. The manual workflow requires its encrypted `BRIDGE_SPARKLE_ED25519_PRIVATE_KEY` and the Bridge notarization credential in `BRIDGE_APPLE_APP_SPECIFIC_PASSWORD`. The Developer ID certificate, certificate password, Apple account and team come from the existing hosted signing inputs. Keep private key material out of the repository, release assets and logs. The workflow refuses to package a release until the public key is pinned, and checks that the imported key matches before signing.

After coordinated release approval, run **Release signed Agent Flow Bridge** from `main` with `publish`, the full reviewed main commit at dispatch and its exact build. It tests the companion, builds both architectures, signs and notarizes the bundle, verifies its ZIP and signed appcast, and uploads a draft at a new tag. The feed advances only after a fresh public download passes its checks. The workflow refuses to reuse an existing tag or move the feed to an older build. Its temporary credentials are removed even on failure.

If the signed release is public and only the feed step failed, use `resume-feed` with that exact commit and build. It downloads and re-verifies the original public files before finishing the feed. It needs neither signing credentials nor a rebuild. A failed draft still needs inspection before another publication attempt.
