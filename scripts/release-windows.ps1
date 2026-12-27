param([string]$Notes, [switch]$VerifyOnly)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location "$PSScriptRoot/.."
$repo = 'runyangwu2097-cloud/ClipLite'
$version = '1.5.0'
$tag = "v$version"
$name = "ClipLite-$version-windows-x64.zip"
$dir = 'windows-native/out'
$archive = "$dir/$name"
$commit = git rev-parse HEAD
$original = git rev-parse "$tag^{commit}"
function Read-ClipRelease {
    $data = gh api "repos/$repo/releases/tags/$tag" | ConvertFrom-Json
    if ($data.draft -or $data.prerelease -or $data.tag_name -ne $tag) { throw 'Release metadata mismatch' }
    if ((gh api "repos/$repo/commits/$tag" --jq .sha) -ne $original) { throw 'Unexpected tag commit' }
    return $data
}
$before = Read-ClipRelease
$mac = "ClipLite-$version-arm64.zip"
foreach ($file in @($mac,"$mac.sha256")) {
    if ($file -notin $before.assets.name) { throw "Missing macOS asset $file" }
}
$source = "https://github.com/$repo/tree/$commit/windows-native"
if (!$VerifyOnly) {
    if (!$Notes -or !(Test-Path $Notes -PathType Leaf)) { throw 'Missing release notes' }
    if (git status --porcelain -- windows-native scripts README.md README.zh-CN.md) { throw 'Uncommitted release inputs' }
    if ((gh api "repos/$repo/commits/main" --jq .sha) -ne $commit) { throw 'Push this commit to main first' }
    if ($before.immutable) { throw 'This release is immutable' }
    $existing = @($before.assets | Where-Object { $_.name -in @($name,"$name.sha256") })
    if (!$existing.Count) { & ./windows-native/package.ps1 }
    if ((Get-Item "$dir/ClipLite.exe").VersionInfo.FileVersion -ne $version) { throw 'Version mismatch' }
    if (!$existing.Count) { Copy-Item "$dir/ClipLite-Native-win-x64.zip" $archive -Force }
    $hash = (Get-FileHash $archive).Hash.ToLowerInvariant()
    "$hash  $name" | Set-Content "$archive.sha256" -Encoding ascii
    foreach ($file in @($name,"$name.sha256")) {
        if ($file -in $existing.name) {
            $check = "$dir/check-$([guid]::NewGuid())"
            gh release download $tag --repo $repo --dir $check --pattern $file
            if ((Get-FileHash "$check/$file").Hash -ne (Get-FileHash "$dir/$file").Hash) { throw "Conflicting $file" }
        } else {
            gh release upload $tag "$dir/$file" --repo $repo
        }
    }
    $current = Read-ClipRelease
    if ($current.body -ne $before.body) { throw 'Release notes changed during upload' }
    if (!$current.body.Contains($source)) {
        $body = $current.body + "`n`n---`n`n" + (Get-Content $Notes -Raw) + "`n`n[Windows source · $($commit.Substring(0,7))]($source)"
        Set-Content "$dir/combined-notes.md" $body -Encoding utf8NoBOM
        gh release edit $tag --repo $repo --notes-file "$dir/combined-notes.md"
    }
}
$release = Read-ClipRelease
if (!$release.body.Contains($source) -or !$release.body.StartsWith($before.body)) { throw 'Release notes mismatch' }
foreach ($asset in $before.assets) {
    if ($asset.id -notin $release.assets.id) { throw "Original asset changed: $($asset.name)" }
}
$download = "$dir/verify-$([guid]::NewGuid())"
gh release download $tag --repo $repo --dir $download --pattern $name --pattern "$name.sha256" --pattern $mac --pattern "$mac.sha256"
if ((Get-Content "$download/$mac.sha256" -Raw).Trim().Split(' ')[0] -ne (Get-FileHash "$download/$mac").Hash) { throw 'Invalid macOS checksum' }
foreach ($file in @($name,"$name.sha256")) {
    if ((Get-FileHash "$download/$file").Hash -ne (Get-FileHash "$dir/$file").Hash) { throw "Mismatch for $file" }
}
if ((Get-Content "$download/$name.sha256" -Raw).Trim() -ne "$((Get-FileHash $archive).Hash)  $name") { throw 'Invalid checksum' }
Expand-Archive "$download/$name" -DestinationPath "$download/extracted"
if ((Get-FileHash "$download/extracted/ClipLite.exe").Hash -ne (Get-FileHash "$dir/ClipLite.exe").Hash) { throw 'Unexpected executable' }
Write-Output "Verified $tag at $commit"
