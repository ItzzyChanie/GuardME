$ErrorActionPreference = 'Stop'
# Use the same cached compiler as the existing native checks.
$cache = Join-Path $env:USERPROFILE '.gradle/caches/modules-2/files-2.1'
function Resolve-SensorJar($path) {
    $jar = Get-ChildItem (Join-Path $cache $path) -Recurse -Filter '*.jar' | Select-Object -First 1
    if (!$jar) { throw "Missing cached jar $path" }
    $jar.FullName
}
$std = Resolve-SensorJar 'org.jetbrains.kotlin/kotlin-stdlib/2.2.20'
$cp = @(
    $std
    Resolve-SensorJar 'org.jetbrains.kotlin/kotlin-compiler-embeddable/2.2.20'
    Resolve-SensorJar 'org.jetbrains.kotlin/kotlin-script-runtime/2.2.20'
    Resolve-SensorJar 'org.jetbrains.kotlin/kotlin-reflect/1.6.10'
    Resolve-SensorJar 'org.jetbrains.kotlin/kotlin-daemon-embeddable/2.2.20'
    Resolve-SensorJar 'org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm/1.8.0'
    Resolve-SensorJar 'org.jetbrains/annotations'
) -join ';'
New-Item -ItemType Directory -Force build | Out-Null
$files = @('android/app/src/main/kotlin/com/example/guardme/ShakeDetector.kt',
    'test/native/HardFallDetector.kt', 'test/native/HardFallDetectorCheck.kt',
    'android/app/src/main/kotlin/com/example/guardme/SensorSession.kt', 'test/native/SensorSessionCheck.kt',
    'android/app/src/main/kotlin/com/example/guardme/FallEpisode.kt', 'test/native/FallReplayCheck.kt',
    'android/app/src/main/kotlin/com/example/guardme/SosGate.kt',
    'android/app/src/main/kotlin/com/example/guardme/ImpactTicket.kt',
    'test/native/ImpactTicketCheck.kt')
java -Xmx384m -cp $cp org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -classpath $std -d build/sensors.jar @files
if ($LASTEXITCODE) { throw 'Sensor compilation failed' }
foreach ($name in 'HardFallDetectorCheckKt','SensorSessionCheckKt','FallReplayCheckKt','ImpactTicketCheckKt') {
    java -Xmx128m -cp "build/sensors.jar;$std" "com.example.guardme.$name"
    if ($LASTEXITCODE) { throw "Failed $name" }
}
