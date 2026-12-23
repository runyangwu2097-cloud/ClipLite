# Local ClipLite releases

- Use `./scripts/deploy` for every local install or upgrade. Keep the bundle ID and ~/Applications/ClipLite.app path stable. Increment CFBundleVersion for each new release.
- For build-only checks, use `./scripts/build` and `./scripts/package-check`. Never replace the app with an ad hoc build or publish the locally signed archive.
- Compare both permission checks before and after deployment. A permission that was already unavailable is unverified for retention. Never change system privacy settings automatically.
- For public GitHub downloads only, use `./scripts/package-public`. Publish the versioned ZIP and SHA-256 file together. Never install this ad hoc artifact over a development-signed build.
