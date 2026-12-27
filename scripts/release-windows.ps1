param([string]$Notes, [switch]$VerifyOnly)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location "$PSScriptRoot/.."
$repo = 'runyangwu2097-cloud/ClipLite'
$version = '1.5.0'
$tag = "windows-v$version"
$name = "ClipLite-$version-windows-x64.zip"
$dir = 'windows-native/out'
$archive = "$dir/$name"
$commit = git rev-parse HEAD
if (!$VerifyOnly) {
    if (!$Notes -or !(Test-Path $Notes -PathType Leaf)) { throw 'Missing release notes' }
    if (git status --porcelain -- windows-native scripts README.md README.zh-CN.md) { throw 'Uncommitted release inputs' }
    if ((gh api "repos/$repo/commits/main" --jq .sha) -ne $commit) { throw 'Push this commit to main first' }
    & ./windows-native/package.ps1
    if ((Get-Item "$dir/ClipLite.exe").VersionInfo.FileVersion -ne $version) { throw 'Version mismatch' }
    Copy-Item "$dir/ClipLite-Native-win-x64.zip" $archive -Force
    $hash = (Get-FileHash $archive).Hash.ToLowerInvariant()
    "$hash  $name" | Set-Content "$archive.sha256" -Encoding ascii
    gh release create $tag $archive "$archive.sha256" --repo $repo --target $commit --title "ClipLite $version for Windows" --notes-file $Notes --latest=false
}
$release = gh api "repos/$repo/releases/tags/$tag" | ConvertFrom-Json
if ($release.draft -or $release.prerelease -or $release.tag_name -ne $tag) { throw 'Release metadata mismatch' }
if ((gh api "repos/$repo/commits/$tag" --jq .sha) -ne $commit) { throw 'Unexpected tag commit' }
$download = "$dir/verify-$([guid]::NewGuid())"
gh release download $tag --repo $repo --dir $download --pattern $name --pattern "$name.sha256"
foreach ($file in @($name,"$name.sha256")) {
    if ((Get-FileHash "$download/$file").Hash -ne (Get-FileHash "$dir/$file").Hash) { throw "Mismatch for $file" }
}
if ((Get-Content "$download/$name.sha256" -Raw).Trim() -ne "$((Get-FileHash $archive).Hash)  $name") { throw 'Invalid checksum' }
Expand-Archive "$download/$name" -DestinationPath "$download/extracted"
if ((Get-FileHash "$download/extracted/ClipLite.exe").Hash -ne (Get-FileHash "$dir/ClipLite.exe").Hash) { throw 'Unexpected executable' }
Write-Output "Verified $tag at $commit"
