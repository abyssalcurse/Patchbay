# Tests setup/patchbay_setup.ps1 with pretend VISE folders in the temporary folder. Nothing on the PC is touched, and nothing is downloaded.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/setup.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$work = Join-Path ([IO.Path]::GetTempPath()) ('patchbay-test-' + [guid]::NewGuid().ToString('N'))
$script:bad = 0; $script:good = 0
function Check([bool]$ok, [string]$what) { if ($ok) { $script:good++ } else { $script:bad++; Write-Host "FAIL  $what" } }
$appdata = $env:APPDATA
try {
	$null = New-Item -ItemType Directory $work
	$env:APPDATA = Join-Path $work 'appdata'; $null = New-Item -ItemType Directory $env:APPDATA
	# What is in the zip, and a second one that says it is newer.
	function New-Pack([string]$name, [string]$version) {
		$to = Join-Path $work $name
		foreach ($d in 'plugins', 'scripts\lib', 'scripts\patchbay_sounds') { $null = New-Item -ItemType Directory -Force (Join-Path $to $d) }
		Copy-Item (Join-Path $root 'panel\build\patchbay-panel.asi') (Join-Path $to 'plugins')
		Copy-Item (Join-Path $root 'lib\patchbay_*.luau') (Join-Path $to 'scripts\lib')
		Copy-Item (Join-Path $root 'patchbay_sounds\*.wav') (Join-Path $to 'scripts\patchbay_sounds')
		Copy-Item (Join-Path $root 'setup\*') $to
		$text = [IO.File]::ReadAllText((Join-Path $root 'patchbay.luau'))
		if ($version) { $text = $text -replace '^-- PATCHBAY \d+\.\d+\.\d+', "-- PATCHBAY $version" }
		[IO.File]::WriteAllText((Join-Path $to 'scripts\patchbay.luau'), $text)
		$to
	}
	function New-Vise([string]$name) {
		$to = Join-Path $work $name
		foreach ($d in 'plugins', 'scripts\lib', 'scripts\.data', 'mods\stream\addon', 'mods\textures') { $null = New-Item -ItemType Directory -Force (Join-Path $to $d) }
		foreach ($f in 'vise_core.dll', 'vise.ini', 'plugins\vise-menu.asi', 'plugins\other.asi', 'scripts\lib\ui_kit_parts.luau', 'scripts\lib\patchwork.luau', 'scripts\other.luau', 'mods\stream\addon\other_kite_body.zdr') { [IO.File]::WriteAllText((Join-Path $to $f), "of others: $f") }
		[IO.File]::WriteAllText((Join-Path $to 'vise-bundle.json'), '{ "schema": "x", "version": "0.9.8" }')
		[IO.File]::WriteAllText((Join-Path $to 'vise.log'), 'of others: log')
		$to
	}
	# Everything in a folder and what is in it, as one text.
	function Get-State([string]$path) { (Get-ChildItem -LiteralPath $path -Recurse -Force -File | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($path.Length) + ' ' + (Get-FileHash -LiteralPath $_.FullName).Hash }) -join "`n" }
	# It never looks for runners on the PC itself: the menu could install into a real one.
	$nowhere = Join-Path $work 'nowhere'; $null = New-Item -ItemType Directory $nowhere
	function Start-Setup([string]$from, [string[]]$with, [string]$typed = '', [string]$look = $nowhere) {
		$with = @($with) + @('-LookIn', $look)
		$cmd = Join-Path $from 'Patchbay SETUP.cmd'
		$line = ($with | ForEach-Object { if ($_ -match '[ &;]') { '"' + $_ + '"' } else { $_ } }) -join ' '
		$info = New-Object Diagnostics.ProcessStartInfo 'cmd.exe', "/d /s /c `"`"$cmd`" $line`""
		$info.UseShellExecute = $false; $info.RedirectStandardInput = $true; $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true; $info.CreateNoWindow = $true
		$run = [Diagnostics.Process]::Start($info)
		$run.StandardInput.Write($typed); $run.StandardInput.Close()
		$errors = $run.StandardError.ReadToEndAsync(); $text = $run.StandardOutput.ReadToEnd(); $run.WaitForExit()
		@{ Code = $run.ExitCode; Text = $text + $errors.Result }
	}
	$here = [version]([regex]::Match([IO.File]::ReadAllText((Join-Path $root 'patchbay.luau')), '^-- PATCHBAY (\d+\.\d+\.\d+)').Groups[1].Value)
	$pack = New-Pack "The zip (1)" ''
	$vise = New-Vise "My [VISE] folder & co's"
	$others = Get-State $vise

	# Into an empty one, through the file that is double-clicked.
	$r = Start-Setup $pack @('-Do', 'install', '-Folder', $vise, '-Yes')
	Check ($r.Code -eq 0 -and $r.Text -match "Patchbay $here is installed\.") "install: $($r.Text)"
	foreach ($f in 'plugins\patchbay-panel.asi', 'scripts\patchbay.luau', 'scripts\lib\patchbay_keys.luau', 'scripts\patchbay_sounds\app_run.wav', 'Patchbay SETUP.cmd', 'patchbay_setup.ps1') { Check (Test-Path -LiteralPath (Join-Path $vise $f)) "missing after installing: $f" }
	Check (@(Get-ChildItem -LiteralPath (Join-Path $vise 'scripts\lib') -Filter 'patchbay_*').Count -eq @(Get-ChildItem (Join-Path $root 'lib\patchbay_*')).Count) 'not all of lib'
	$whole = Get-State $vise
	Check ((($others -split "`n") | Where-Object { $whole -notlike "*$([Management.Automation.WildcardPattern]::Escape($_))*" }).Count -eq 0) 'something of others has changed'
	Check ((Get-Content -LiteralPath (Join-Path $env:APPDATA 'Patchbay\folder.txt')) -eq $vise) 'the folder is not remembered'

	# Again from the menu: it knows the folder. Settings stay. What Enter does, and a wrong number.
	[IO.File]::WriteAllText((Join-Path $vise 'scripts\.data\patchbay.json'), '{"mine":1}')
	$r = Start-Setup $pack @() "`r`n`r`n"
	Check ($r.Code -eq 0 -and $r.Text -match "Installed: +Patchbay $here" -and $r.Text -match '1  Install Patchbay .* again' -and $r.Text -match 'is installed again') "the menu: $($r.Text)"
	Check ((Get-State $vise).Length -gt $whole.Length -and [IO.File]::ReadAllText((Join-Path $vise 'scripts\.data\patchbay.json')) -eq '{"mine":1}') 'the settings'
	$was = Get-State $vise
	$r = Start-Setup $pack @() "9`r`n`r`n"; Check ($r.Text -match 'Nothing was changed' -and (Get-State $vise) -eq $was) 'a wrong number does something'
	$r = Start-Setup $vise @() "5`r`n`r`n"; Check ($r.Text -match '2  Look for a newer' -and $r.Text -match '3  Uninstall' -and $r.Text -notmatch '1  ' -and (Get-State $vise) -eq $was) "the menu in the VISE folder: $($r.Text)"

	# While the game runs, nothing is written.
	$held = [IO.File]::Open((Join-Path $vise 'plugins\patchbay-panel.asi'), 'Open', 'Read', 'Read')
	try { foreach ($do in 'install', 'uninstall') { $r = Start-Setup $pack @('-Do', $do, '-Folder', $vise, '-Yes'); Check ($r.Code -eq 1 -and $r.Text -match 'The game is running') "$do while the game runs: $($r.Text)" } } finally { $held.Dispose() }
	Check ((Get-State $vise) -eq $was) 'it wrote while the game was running'

	# A wrong folder, a zip that was not extracted, and one that a virus scanner has been at.
	$r = Start-Setup $pack @('-Do', 'install', '-Folder', $work, '-Yes'); Check ($r.Code -eq 1 -and $r.Text -match 'not a VISE folder') "a wrong folder: $($r.Text)"
	$alone = Join-Path $work 'alone'; $null = New-Item -ItemType Directory $alone; Copy-Item (Join-Path $root 'setup\Patchbay SETUP.cmd') $alone
	$r = Start-Setup $alone @() "`r`n"; Check ($r.Code -eq 1 -and $r.Text -match 'Extract All') "only the starter: $($r.Text)"
	Copy-Item (Join-Path $root 'setup\patchbay_setup.ps1') $alone; $r = Start-Setup $alone @('-Do', 'install', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 1 -and $r.Text -match 'Extract All') "without the files: $($r.Text)"
	$eaten = New-Pack 'eaten' ''; Remove-Item (Join-Path $eaten 'plugins\patchbay-panel.asi'); $r = Start-Setup $eaten @('-Do', 'install', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 1 -and $r.Text -match 'virus scanner') "no plugin: $($r.Text)"
	Remove-Item (Join-Path $pack 'scripts\lib\patchbay_keys.luau'); $r = Start-Setup $pack @('-Do', 'install', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 1 -and $r.Text -match 'Some files are missing') 'half a zip'; Copy-Item (Join-Path $root 'lib\patchbay_keys.luau') (Join-Path $pack 'scripts\lib')
	Check ((Get-State $vise) -eq $was) 'a bad zip has changed something'

	# If it fails in the middle, all is as it was.
	$next = New-Pack 'next' '99.1.0'
	$stuck = New-Vise 'stuck'; $null = Start-Setup $pack @('-Do', 'install', '-Folder', $stuck, '-Yes'); Remove-Item -LiteralPath (Join-Path $stuck 'scripts\patchbay_sounds\lock_won.wav'); $null = New-Item -ItemType Directory (Join-Path $stuck 'scripts\patchbay_sounds\lock_won.wav'); $was = Get-State $stuck
	$r = Start-Setup $next @('-Do', 'install', '-Folder', $stuck, '-Yes'); 
	Check ($r.Code -eq 1 -and $r.Text -match 'everything is as it was: there is a folder' -and (Get-State $stuck) -eq $was) "a copy that fails: $($r.Text)"

	# Back to an older one, and with a VISE that is too old: only when asked for.
	$null = Start-Setup $next @('-Do', 'install', '-Folder', $vise, '-Yes'); $was = Get-State $vise
	$r = Start-Setup $pack @('-Do', 'install', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 1 -and $r.Text -match 'Nothing was changed' -and (Get-State $vise) -eq $was) "back to an older one: $($r.Text)"
	$r = Start-Setup $pack @() "1`r`ny`r`n`r`n"; Check ($r.Text -match "Patchbay is $here now\. It was 99\.1\.0") "back when asked for: $($r.Text)"
	$early = New-Vise 'early'; [IO.File]::WriteAllText((Join-Path $early 'vise-bundle.json'), '{ "version": "0.9.7" }'); $r = Start-Setup $pack @('-Do', 'install', '-Folder', $early, '-Yes'); Check ($r.Code -eq 1 -and $r.Text -match 'needs 0\.9\.8' -and -not (Test-Path (Join-Path $early 'scripts\patchbay.luau'))) "an old VISE: $($r.Text)"
	[IO.File]::WriteAllText((Join-Path $early 'vise-bundle.json'), '{ "version": "0.9.10" }'); $r = Start-Setup $pack @('-Do', 'install', '-Folder', $early, '-Yes'); Check ($r.Code -eq 0) '0.9.10 passes for older than 0.9.8'

	# Update, with a pretend GitHub: newer, the same, a damaged download, no checksum, another place, no answer.
	$zip = Join-Path $work 'next.zip'; Compress-Archive -Path (Join-Path $next '*') -DestinationPath $zip
	$plain = New-Pack 'plain' '98.0.0'; Get-ChildItem $plain -File | Remove-Item; $zip98 = Join-Path $work 'plain.zip'; Compress-Archive -Path (Join-Path $plain '*') -DestinationPath $zip98
	. (Join-Path $root 'setup\patchbay_setup.ps1') -Do none -Yes
	$url = 'https://github.com/abyssalcurse/Patchbay/releases/download/v99.1.0/Patchbay-99.1.0.zip'; $sum = 'sha256:' + (Get-FileHash $zip).Hash.ToLowerInvariant()
	$script:answer = $null; $script:file = $zip
	function Get-Newest { if ($null -eq $script:answer) { throw 'no way there.' }; $script:answer }
	function Save-Newest([string]$url, [string]$to) { Copy-Item -LiteralPath $script:file -Destination $to }
	function Fails([scriptblock]$what, [string]$with) { try { $null = & $what; $false } catch { $_.Exception.Message -match $with } }
	$was = Get-State $vise
	Check (Fails { Update-Patchbay $vise 6>$null } 'GitHub did not answer: no way there\.') 'no answer'
	$script:answer = @{ Version = [version]'99.1.0'; Url = $url; Sum = 'sha256:' + ('0' * 64) }; Check (Fails { Update-Patchbay $vise 6>$null } 'damaged') 'a damaged download'
	$script:answer.Sum = ''; Check (Fails { Update-Patchbay $vise 6>$null } 'no checksum') 'no checksum'
	$script:answer.Sum = $sum; $script:answer.Url = 'https://example.com/Patchbay-99.1.0.zip'; Check (Fails { Update-Patchbay $vise 6>$null } 'not where it should be') 'another place'
	Check ((Get-State $vise) -eq $was) 'a failed update has changed something'
	$script:answer.Url = $url; Check ((Update-Patchbay $vise 6>$null) -eq $true -and (Get-VersionIn (Join-Path $vise 'scripts')) -eq [version]'99.1.0' -and [IO.File]::ReadAllText((Join-Path $vise 'scripts\.data\patchbay.json')) -eq '{"mine":1}') 'the update'
	$was = Get-State $vise; Check ((Update-Patchbay $vise 6>$null) -eq $true -and (Get-State $vise) -eq $was) 'it is the newest already'
	$fresh = New-Vise 'fresh'; $script:file = $zip98; $script:answer = @{ Version = [version]'98.0.0'; Url = $url; Sum = 'sha256:' + (Get-FileHash $zip98).Hash }; Check ((Update-Patchbay $fresh 6>$null) -eq $true -and (Get-VersionIn (Join-Path $fresh 'scripts')) -eq [version]'98.0.0') 'a release without a script of its own'
	Check (@(Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'patchbay-*' | Where-Object { $_.FullName -ne $work -and $_.Name -match '^patchbay-[0-9a-f]{32}$' }).Count -eq 0) 'something is left in the temporary folder'

	# Which folder it takes: where VISE ran, the last one first, and unpacked downloads only if it ran nowhere.
	$many = Join-Path $work 'places'; foreach ($n in 'a\VISE bundle\VISE bundle', 'b\played', 'c\d\played long ago') { $null = New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $many $n)); Move-Item (New-Vise ('move-' + [guid]::NewGuid().ToString('N'))) (Join-Path $many $n) }
	Remove-Item (Join-Path $many 'a\VISE bundle\VISE bundle\vise.log'); (Get-Item (Join-Path $many 'c\d\played long ago\vise.log')).LastWriteTime = (Get-Date).AddDays(-9)
	$names = { (@(Search-Vise @($many)) | ForEach-Object { $_.Substring($many.Length + 1) }) -join ', ' }; Check ((& $names) -eq 'b\played, c\d\played long ago') "which folder: $(& $names)"
	Remove-Item (Join-Path $many 'b\played\vise.log'), (Join-Path $many 'c\d\played long ago\vise.log'); Check ((& $names) -match 'VISE bundle' -and @(Search-Vise @($many)).Count -eq 3) "VISE ran nowhere: $(& $names)"
	$r = Start-Setup $pack @('-Do', 'install', '-Folder', (Join-Path $many 'b\played'), '-Yes'); Check ($r.Code -eq 0 -and $r.Text -match 'VISE has not run in this folder yet') "a folder where VISE did not run: $($r.Text)"

	# Several runners: a list with their names, the one played last first, and none of the downloads that were only unpacked. Nothing happens to the others.
	$ours = Get-VersionIn (Join-Path $pack 'scripts'); $games = Join-Path $work 'games'; $null = New-Item -ItemType Directory $games
	foreach ($n in 'Vodka', 'New folder (5)', 'VISE-Runner-Bundle') { Move-Item (New-Vise ('game-' + [guid]::NewGuid().ToString('N'))) (Join-Path $games $n) }
	$vodka = Join-Path $games 'Vodka'; $tequila = Join-Path $games 'New folder (5)'
	foreach ($n in 'Vodka\vodka.exe', 'New folder (5)\tequila.exe') { [IO.File]::WriteAllText((Join-Path $games $n), 'x' * 900) }
	foreach ($n in 'Vodka\vodka-launcher.exe', 'New folder (5)\tequila-launcher.exe') { [IO.File]::WriteAllText((Join-Path $games $n), 'x' * 90) }
	Remove-Item -LiteralPath (Join-Path $tequila 'vise.log'), (Join-Path $games 'VISE-Runner-Bundle\vise.log')
	Check ((Get-Runner $vodka) -eq 'Vodka' -and (Get-Runner $tequila) -eq 'Tequila' -and (Get-Runner (Join-Path $games 'VISE-Runner-Bundle')) -eq '') 'the names of the runners'
	Remove-Item -LiteralPath (Join-Path $env:APPDATA 'Patchbay') -Recurse; $null = Start-Setup $pack @('-Do', 'install', '-Folder', $vodka, '-Yes'); $was = Get-State $vodka
	$note = { Get-Content -LiteralPath (Join-Path $env:APPDATA 'Patchbay\folder.txt') }
	$r = Start-Setup $pack @() "2`r`n1`r`n`r`n" $games
	Check ($r.Text -match "1  Vodka  \(has Patchbay $ours\)" -and $r.Text -match '2  Tequila  \(no Patchbay yet, not played with VISE yet\)' -and $r.Text -notmatch 'Runner-Bundle' -and $r.Text -match 'Runner: +Tequila') "the list: $($r.Text)"
	Check ($r.Text -match 'is installed\.' -and $r.Text -match 'not played with VISE in Tequila yet' -and (Get-VersionIn (Join-Path $tequila 'scripts')) -eq $ours -and (Get-State $vodka) -eq $was -and (& $note) -eq $tequila) "into the second one: $($r.Text)"
	$r = Start-Setup $next @() "2`r`n1`r`nr`r`n1`r`n1`r`n`r`n" $games; Check ((Get-VersionIn (Join-Path $tequila 'scripts')) -eq [version]'99.1.0' -and (Get-VersionIn (Join-Path $vodka 'scripts')) -eq [version]'99.1.0' -and (& $note) -eq $vodka) "one after the other: $($r.Text)"
	$r = Start-Setup $next @('-Do', 'install') "7`r`nx`r`n2`r`n" $games; Check ($r.Code -eq 0 -and $r.Text -match 'installed again' -and (& $note) -eq $tequila) "without the menu it asks too: $($r.Text)"
	$r = Start-Setup $next @('-Do', 'install', '-Yes') '' $games; Check ($r.Code -eq 0 -and $r.Text -notmatch 'Looking for' -and (& $note) -eq $tequila) "with -Yes it takes the one it knows: $($r.Text)"
	$r = Start-Setup $vodka @() "4`r`n2`r`n5`r`n`r`n" $games; Check ($r.Text -match 'Runner: +Vodka' -and $r.Text -match 'Runner: +Tequila' -and $r.Text -match 'Nothing was changed') "from one runner to the other: $($r.Text)"
	$r = Start-Setup $vodka @() "3`r`ny`r`ny`r`n`r`n" $games; Check ($null -eq (Get-VersionIn (Join-Path $vodka 'scripts')) -and (Get-VersionIn (Join-Path $tequila 'scripts')) -eq [version]'99.1.0' -and (& $note) -eq $tequila) "uninstalled from one, the other stays: $($r.Text)"
	$r = Start-Setup $pack @() "`r`n`r`n`r`n" (Join-Path $games 'New folder (5)'); Check ($r.Text -notmatch 'Which one' -and $r.Text -match 'Runner: +Tequila') "only one, and it is known: $($r.Text)"
	$null = Start-Setup $next @('-Do', 'install', '-Folder', $vise, '-Yes')

	# Whoever has made the model of the Kite, but not that of the Spider, is told so after an install, and nobody else.
	$models = Join-Path $vise 'mods\stream\addon'; $hint = 'not the detailed Spider yet'
	$r = Start-Setup $next @('-Do', 'install', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 0 -and $r.Text -notmatch $hint) "no models, no hint: $($r.Text)"
	$null = New-Item -ItemType Directory -Force $models; [IO.File]::WriteAllText((Join-Path $models 'patchbay_kite_body.zdr'), 'kite')
	$r = Start-Setup $next @('-Do', 'install', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 0 -and $r.Text -match $hint -and $r.Text -match 'Patchbay-Drone-models' -and $r.Text -match 'MAKE_DRONE\.cmd') "only the Kite, the hint: $($r.Text)"
	[IO.File]::WriteAllText((Join-Path $models 'patchbay_spider_body.zdr'), 'spider')
	$r = Start-Setup $next @('-Do', 'install', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 0 -and $r.Text -notmatch $hint) "both, no hint: $($r.Text)"
	Remove-Item -LiteralPath (Join-Path $models 'patchbay_kite_body.zdr'), (Join-Path $models 'patchbay_spider_body.zdr')

	# Uninstall from the VISE folder itself: settings and drone stay, then all of it. Then only what others put there is left.
	foreach ($f in 'mods\stream\addon\patchbay_kite_body.zdr', 'mods\stream\addon\patchbay_kite_body.ztyp', 'mods\stream\addon\patchbay_spider_body.zdr', 'mods\textures\patchbay_kite\patchbay_kite_body.dgtex', 'mods\textures\patchbay_kite\patchbay_spider_body.dgtex') { $null = New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $vise $f)); [IO.File]::WriteAllText((Join-Path $vise $f), 'drone') }
	[IO.File]::WriteAllText((Join-Path $vise 'plugins\patchbay-press.asi'), 'old')
	$was = Get-State $vise; $r = Start-Setup $vise @() "3`r`nn`r`n`r`n"; Check ((Get-State $vise) -eq $was -and $r.Text -match 'scripts\\patchbay\.luau') "no means no: $($r.Text)"
	$r = Start-Setup $vise @() "3`r`ny`r`n`r`n`r`n`r`n"; Check ($r.Text -match 'Patchbay is gone' -and $r.Text -match 'settings are still there') "uninstall: $($r.Text)"
	$left = (Get-State $vise) -split "`n" | Where-Object { $others -notlike "*$([Management.Automation.WildcardPattern]::Escape($_))*" } | ForEach-Object { ($_ -split ' [0-9A-F]{64}$')[0] }
	Check ((@($left) -join ', ') -eq '\mods\stream\addon\patchbay_kite_body.zdr, \mods\stream\addon\patchbay_kite_body.ztyp, \mods\stream\addon\patchbay_spider_body.zdr, \mods\textures\patchbay_kite\patchbay_kite_body.dgtex, \mods\textures\patchbay_kite\patchbay_spider_body.dgtex, \scripts\.data\patchbay.json') "what is left: $left"
	Check (-not (Test-Path (Join-Path $env:APPDATA 'Patchbay'))) 'the note about the folder stays'
	$null = Start-Setup $pack @('-Do', 'install', '-Folder', $vise, '-Yes'); $r = Start-Setup $vise @() "3`r`ny`r`ny`r`ny`r`n`r`n"; Check ((Get-State $vise) -eq $others) "all of it: $($r.Text)"
	$r = Start-Setup $pack @('-Do', 'uninstall', '-Folder', $vise, '-Yes'); Check ($r.Code -eq 0 -and $r.Text -match 'There is no Patchbay') 'nothing to uninstall'
} finally {
	$env:APPDATA = $appdata
	if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
Write-Host "setup: $script:good passed, $script:bad failed"
if ($script:bad -gt 0) { exit 1 }
