param([switch]$Baseline)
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
$engine = 'android/app/src/main/kotlin/com/example/guardme/AcousticKeyword.kt'
$adapter = 'tool/kws/Batch.kt'
$output = 'build/kws.jar'
$registry = @()
if (-not $Baseline) { $registry = @('android/app/src/main/kotlin/com/example/guardme/PhraseRegistry.kt') }
if ($Baseline) {
    git show "11c17b1:$engine" | Set-Content build/AcousticKeyword.kt -Encoding utf8
    if ($LASTEXITCODE) {throw 'Missing 1C engine'}
    git show "1fed9a3:$adapter" | Set-Content build/Batch.kt -Encoding utf8
    if ($LASTEXITCODE) {throw 'Missing 1D adapter'}
    $engine = 'build/AcousticKeyword.kt'
    $adapter = 'build/Batch.kt'
    $output = 'build/kws-original.jar'
}
& $java -Xmx384m -cp $cp org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -classpath $std -d $output $engine $adapter @registry
if ($LASTEXITCODE) {throw 'Kotlin compile failed'}
Copy-Item $std build/kws-stdlib.jar -Force
