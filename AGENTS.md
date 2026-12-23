# Local ClipLite releases

- Use `./scripts/deploy` for every local install or upgrade. Keep the bundle ID and ~/Applications/ClipLite.app path stable. Increment CFBundleVersion for each new release.
- For build-only checks, use `./scripts/build` and `./scripts/package-check`. Never replace the app with an ad hoc build or publish the locally signed archive.
- Compare both permission checks before and after deployment. A permission that was already unavailable is unverified for retention. Never change system privacy settings automatically.
- When a GitHub Release is requested, push the approved release commit to main and run `./scripts/release --notes .build/release-notes.md` with the release notes prepared first. It calls `scripts/package-public`, publishes both assets, downloads them, verifies the tag, bytes, SHA-256 and package, then cleans eligible dist files. Do not manually publish or clean around these checks.
- If publishing succeeded but verification failed, retry with `./scripts/release --verify-only` on the same commit. Never install the public archive over a development-signed build.
