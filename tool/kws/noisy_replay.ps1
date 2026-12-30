$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Speech
$dir=New-Item -ItemType Directory -Force build/noise
$s=New-Object System.Speech.Synthesis.SpeechSynthesizer
$fmt=[System.Speech.AudioFormat.SpeechAudioFormatInfo]::new(16000,[System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen,[System.Speech.AudioFormat.AudioChannel]::Mono)
function Write-Fixture($name,$phrase,$rate) {
    $s.Rate=$rate
    $mem=[IO.MemoryStream]::new()
    $s.SetOutputToAudioStream($mem,$fmt)
    $s.Speak($phrase)
    $s.SetOutputToNull()
    [IO.File]::WriteAllBytes((Join-Path $dir.FullName "$name.pcm"),$mem.ToArray())
    $mem.Dispose()
}
try {
    $s.SelectVoice('Microsoft David Desktop')
    foreach ($word in 'Tulong','Tulog','Kulong') {
        foreach ($speed in -2,0,2,1,-1) { Write-Fixture "$word$speed" $word $speed }
    }
    Write-Fixture 'street' 'The next bus will be here soon. We can take the train back home.' 1
    $s.SelectVoice('Microsoft Zira Desktop')
    Write-Fixture 'people' 'Please turn the music down, I was just looking for my keys.' 0
} finally { $s.Dispose() }
& ./tool/kws/check_stream.ps1
$java="$env:JAVA_HOME/bin/java.exe"
foreach ($mode in 'baseline','adaptive','isolate','combined','boundary','highpass','spectral') {
 & $java -Xmx128m -cp "build/stream.jar;build/kws-stdlib.jar" com.example.guardme.NoisyReplayKt 409 room $mode > "build/$mode.log"
 if($LASTEXITCODE){exit 2}
 Get-Content "build/$mode.log" -Tail 1
}
$java="$env:JAVA_HOME/bin/java.exe"
foreach ($mode in 'baseline','combined','boundary') {
 & $java -Xmx128m -cp "build/stream.jar;build/kws-stdlib.jar" com.example.guardme.NoisyReplayKt 932 room $mode validation > "build/val$mode.log"
 if($LASTEXITCODE){exit 2}
 Get-Content "build/val$mode.log" -Tail 1
}
foreach ($mode in 'combined','boundary') {
 & $java -Xmx128m -cp "build/stream.jar;build/kws-stdlib.jar" com.example.guardme.NoisyReplayKt 781 room $mode late > "build/late$mode.log"
 if($LASTEXITCODE){exit 2}
}
