param([string]$Toolchain="C:\code\llvm-mingw-20261215-ucrt-x86_64",[string]$Projection="C:\code\projection",[switch]$Test)
$ErrorActionPreference='Stop'
$env:PATH="$Toolchain\bin;$env:PATH"
Push-Location $PSScriptRoot
try {
 New-Item -ItemType Directory out -Force | Out-Null
 if(!(Test-Path "$Projection\winrt\Windows.Media.Ocr.h")){throw 'Generate WinRT headers first'}
 llvm-dlltool -m i386:x86-64 -d winsqlite3.def -l out/libwinsqlite3.a
 if($LASTEXITCODE){throw 'SQLite imports'}
 windres app.rc -O coff -o out/app.res
 if($LASTEXITCODE){throw 'resources'}
 if(!(Test-Path out/ocr.o) -or (Get-Item ocr.cpp).LastWriteTime -gt (Get-Item out/ocr.o).LastWriteTime){
    clang++ -std=c++20 -Oz -DNOMINMAX -isystem $Projection -c ocr.cpp -o out/ocr.o
    if($LASTEXITCODE){throw 'OCR'}
 }
 $name='ClipLite'
 $argsBuild=@('-mwindows')
 if($Test){$argsBuild=@('-DTESTING');$name='NativeTests'}
 clang++ -std=c++20 -Oz -ffunction-sections -fdata-sections -Wall -Wextra -Wno-missing-field-initializers -static -municode @argsBuild main.cpp out/ocr.o out/app.res -Lout -lwinsqlite3 -luser32 -lkernel32  -lruntimeobject -lcomctl32 -lcomdlg32 -ldwmapi -luxtheme -lshlwapi -lshell32 -lgdiplus -lgdi32 -lole32 -loleaut32 -luuid -lbcrypt -lwtsapi32 -ladvapi32 -lpsapi -s '-Wl,--gc-sections' -o "out/$name.exe"
 if($LASTEXITCODE){throw 'native compile'}
 Get-Item "out/$name.exe" | Select-Object Name,Length
} finally {Pop-Location}
