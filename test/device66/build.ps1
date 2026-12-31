$ErrorActionPreference='Stop'
$sdk=Join-Path $env:LOCALAPPDATA 'Android/Sdk'
$tools=Join-Path $sdk 'build-tools/36.0.0'
$android=Join-Path $sdk 'platforms/android-36/android.jar'
$out='build/replay66'
$src='test/device66'
New-Item -ItemType Directory -Force "$out/classes" | Out-Null
javac -source 8 -target 8 -classpath $android -d "$out/classes" "$src/Replay.java"
if($LASTEXITCODE){throw 'compile'}
$files=Get-ChildItem "$out/classes/dev/guardme/replay/*.class" | ForEach-Object FullName
& "$tools/d8.bat" --lib $android --min-api 31 --output $out @files
if($LASTEXITCODE){throw 'dex'}
& "$tools/aapt.exe" package -f -M "$src/AndroidManifest.xml" -I $android -F "$out/unsigned.apk"
if($LASTEXITCODE){throw 'manifest'}
Push-Location $out
try {
 & "$tools/aapt.exe" add unsigned.apk classes.dex
 if($LASTEXITCODE){throw 'add'}
 & "$tools/zipalign.exe" -f 4 unsigned.apk aligned.apk
 if($LASTEXITCODE){throw 'align'}
 & "$tools/apksigner.bat" sign --ks "$env:USERPROFILE/.android/debug.keystore" --ks-key-alias androiddebugkey --out replay.apk aligned.apk
 if($LASTEXITCODE){throw 'sign'}
 & "$tools/apksigner.bat" verify --print-certs replay.apk | Select-String 'certificate SHA-256' | ForEach-Object Line
} finally {Pop-Location}
