# Builds patchbay-panel.asi with the Microsoft build tools that are on this PC, and tests it. Nothing is downloaded or installed.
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
	"cl $flags test_panel.cpp /Fe:build\test\test_panel.exe", $stop,
	'build\test\test_panel.exe build\patchbay-panel.asi build\test\xinput1_4.dll', 'exit /b %errorlevel%')
$cmd = Join-Path $work 'build.cmd'
Set-Content -Path $cmd -Value $lines -Encoding ascii
& cmd.exe /c $cmd
if ($LASTEXITCODE -ne 0) { throw 'It did not build, or a check failed.' }
