# Builds dist\FireflySummerNight.scr and dist\FireflySummerNightSetup.exe (64-bit, .NET Framework 4.x, no other dependencies).
# The models in saver\assets come from tools\build_models.py (Blender); rebuild them with:
#   & "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" -b --factory-startup --python tools\build_models.py -- --render --icon
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$dist = "$root\dist"
New-Item -ItemType Directory -Force $dist | Out-Null
$icon = "$root\installer\firefly.ico"

# 1. the screensaver, with the models embedded
$res = Get-ChildItem "$root\saver\assets" -File | ForEach-Object { "/resource:$($_.FullName),$($_.Name)" }
& $csc /nologo /target:winexe /platform:x64 /optimize+ /win32icon:$icon /out:"$dist\FireflySummerNight.scr" `
    /r:System.Windows.Forms.dll /r:System.Drawing.dll @res "$root\saver\FireflySaver.cs"
if ($LASTEXITCODE -ne 0) { throw "screensaver build failed" }

# 2. the installer, with the screensaver embedded
& $csc /nologo /target:winexe /platform:x64 /optimize+ /win32icon:$icon /win32manifest:"$root\installer\app.manifest" `
    /out:"$dist\FireflySummerNightSetup.exe" /r:System.Windows.Forms.dll /r:System.Drawing.dll `
    "/resource:$dist\FireflySummerNight.scr,FireflySummerNight.scr" "$root\installer\Setup.cs"
if ($LASTEXITCODE -ne 0) { throw "installer build failed" }

Get-ChildItem $dist | Select-Object Name, Length
