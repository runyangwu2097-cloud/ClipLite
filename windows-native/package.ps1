param([string]$Toolchain="C:\code\llvm-mingw-20261215-ucrt-x86_64",[string]$CppWinRT="C:\code\cppwinrt",[string]$Projection="C:\code\projection")
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    & .\build.ps1 -Toolchain $Toolchain -Projection $Projection
    New-Item -ItemType Directory out/portable -Force | Out-Null
    Copy-Item out/ClipLite.exe out/portable/ClipLite.exe
    Copy-Item ../LICENSE out/portable/LICENSE.txt
    Copy-Item "$Toolchain/LICENSE.TXT" out/portable/LLVM-LICENSE.txt
    Copy-Item "$CppWinRT/LICENSE" out/portable/CppWinRT-LICENSE.txt
    Copy-Item README.md out/portable/README.md
    $zip='out/ClipLite-Native-win-x64.zip'
    $files='ClipLite.exe','LICENSE.txt','LLVM-LICENSE.txt','CppWinRT-LICENSE.txt','README.md'
    Compress-Archive -LiteralPath ($files | ForEach-Object {"out/portable/$_"}) -DestinationPath $zip -Force
    Expand-Archive $zip -DestinationPath out/package-check -Force
    foreach($file in $files){
        if((Get-FileHash "out/portable/$file").Hash -ne (Get-FileHash "out/package-check/$file").Hash){throw "Mismatch: $file"}
    }
    Get-Item $zip | Select-Object Name,Length
    Get-FileHash $zip | Format-List
} finally {Pop-Location}
