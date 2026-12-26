# Builds patchbay-panel.asi with the Microsoft build tools that are on this PC, and tests it. Nothing is downloaded or installed.
# -Only menu runs just the checks of the pause menu, -Only shop the others, which take most of a minute.
param([ValidateSet('shop', 'menu')][string[]]$Only = @('shop', 'menu'))
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$vars = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vars)) { throw "The Microsoft C++ build tools are not here: $vars" }
$work = Join-Path $here 'build\test'
New-Item -ItemType Directory -Force $work | Out-Null
$flags = '/nologo /std:c++20 /O2 /W4 /WX /permissive- /utf-8 /EHsc /MT /Iinclude /Fo:build\test\'
$stop = 'if errorlevel 1 exit /b 1'
$lines = @('@echo off', "call `"$vars`" >nul 2>nul", "cd /d `"$here`"",
	'ml64 /nologo /c /Fo build\test\ways.obj ways.asm', $stop,
	"cl $flags /LD panel.cpp build\test\ways.obj /Fe:build\patchbay-panel.asi /link /NOIMPLIB /NOEXP", $stop,
	"cl $flags /LD fake_xinput.cpp /Fe:build\test\xinput1_4.dll /link /NOIMPLIB /NOEXP", $stop,
	'copy /y build\test\xinput1_4.dll build\test\windows_xinput.dll >nul', $stop,
	"cl $flags /LD fake_sdl.cpp /Fe:build\test\SDL3.dll /link /NOIMPLIB /NOEXP", $stop,
	"cl $flags /LD fake_vice_patch.cpp /Fe:build\test\VicePatch.dll /link /NOIMPLIB /NOEXP", $stop,
	"cl $flags test_panel.cpp /Fe:build\test\test_panel.exe", $stop,
	'exit /b 0')
$cmd = Join-Path $work 'build.cmd'
Set-Content -Path $cmd -Value $lines -Encoding ascii
& cmd.exe /c $cmd
if ($LASTEXITCODE -ne 0) { throw 'It did not build.' }
# The checks, in two runs at the same time. The plugin lies there as in VISE's folder, next to the sounds.
New-Item -ItemType Directory -Force (Join-Path $work 'plugins'), (Join-Path $work 'scripts\patchbay_sounds') | Out-Null
Copy-Item (Join-Path $here 'build\patchbay-panel.asi') (Join-Path $work 'plugins')
Copy-Item (Join-Path $here '..\patchbay_sounds\*.wav') (Join-Path $work 'scripts\patchbay_sounds')
$env:PATCHBAY_NO_PS = '1'
$runs = @(foreach ($part in $Only) {
	$run = Start-Process -PassThru -NoNewWindow -WorkingDirectory $here -FilePath (Join-Path $work 'test_panel.exe') -ArgumentList 'build\test\plugins\patchbay-panel.asi', 'build\test\xinput1_4.dll', $part -RedirectStandardOutput (Join-Path $work "$part.txt")
	$null = $run.Handle # or there is no exit code later
	$run
})
$runs | ForEach-Object { $_.WaitForExit() }
$Only | ForEach-Object { Get-Content (Join-Path $work "$_.txt") }
if ($runs | Where-Object { $_.ExitCode -ne 0 }) { throw 'A check failed.' }
