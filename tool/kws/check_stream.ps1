$ErrorActionPreference = 'Stop'
$cache = Join-Path $env:USERPROFILE '.gradle/caches/modules-2/files-2.1'
function Resolve-CheckJar($path) {
    $jar = Get-ChildItem (Join-Path $cache $path) -Recurse -Filter '*.jar' | Select-Object -First 1
    if (!$jar) { throw "Missing cached jar $path" }
    $jar.FullName
}
$std = Resolve-CheckJar 'org.jetbrains.kotlin/kotlin-stdlib/2.2.20'
$cp = @(
    $std
    Resolve-CheckJar 'org.jetbrains.kotlin/kotlin-compiler-embeddable/2.2.20'
    Resolve-CheckJar 'org.jetbrains.kotlin/kotlin-script-runtime/2.2.20'
    Resolve-CheckJar 'org.jetbrains.kotlin/kotlin-reflect/1.6.10'
    Resolve-CheckJar 'org.jetbrains.kotlin/kotlin-daemon-embeddable/2.2.20'
    Resolve-CheckJar 'org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm/1.8.0'
    Resolve-CheckJar 'org.jetbrains/annotations'
) -join ';'
$java = Join-Path $env:JAVA_HOME 'bin/java.exe'
New-Item -ItemType Directory -Force build | Out-Null
$src = 'android/app/src/main/kotlin/com/example/guardme'
$checks = @('AcousticKeyword','CompassHeading','CountdownCue','MotionStats','ReceiptPolicy',
    'ShakeDetector','SosGate','TileRequest','WidgetRequest')
$files = foreach ($name in $checks) {
    "$src/$name.kt"
    "test/native/${name}Check.kt"
}
$files += @("$src/Exclusions.kt","test/native/ConfusableCheck.kt","$src/MonitorGate.kt","test/native/MonitorCheck.kt")
$files += @("$src/VoiceVault.kt","$src/EnrollmentDraft.kt","test/native/EnrollmentCheck.kt")
$files += @("$src/PhraseRegistry.kt","$src/Template.kt","test/native/BilingualCheck.kt","tool/kws/BilingualReplay.kt","tool/kws/NoisyReplay.kt")
$files += @("$src/SpeechStream.kt","$src/AudioSession.kt","test/native/StreamingCheck.kt")
if (Test-Path tool/kws/StreamReplay.kt) { $files += 'tool/kws/StreamReplay.kt' }
& $java -Xmx384m -cp $cp org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -classpath $std -d build/stream.jar @files
if ($LASTEXITCODE) {throw 'Compile failed'}
foreach ($name in ($checks + 'Streaming' + 'Bilingual' + 'Enrollment' + 'Monitor' + 'Confusable')) {
    & $java -Xmx128m -cp "build/stream.jar;$std" "com.example.guardme.${name}CheckKt"
    if ($LASTEXITCODE) {throw "Failed $name"}
    if ($name -in $checks) { Write-Output "PASS $name" }
}
Copy-Item $std build/kws-stdlib.jar -Force
