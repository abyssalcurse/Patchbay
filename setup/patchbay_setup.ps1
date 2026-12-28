# Installs, updates and removes Patchbay, the hacking mod by @abyssalcurse. Start it with "Patchbay SETUP.cmd".
#
# What it does, and nothing else:
#   Install    copies the files of Patchbay that lie next to this script into your VISE folder. If a copy fails, the old files come back.
#   Update     asks GitHub for the newest release of Patchbay, downloads it, compares its checksum, and installs it. Only when you pick it.
#   Uninstall  deletes the files of Patchbay by name, after showing them. Your settings and the detailed drone stay unless you say otherwise.
# It never touches files of VISE, of the game or of other mods, needs no administrator, and sends nothing about you or your PC.
#
# Without the menu: patchbay_setup.ps1 -Do install|update|uninstall [-Folder "<your VISE folder>"] [-Yes]
# It looks for your runners on the desktop, in Documents and Downloads and on all drives. -LookIn "<folder>;<folder>" makes it look there instead.
param(
	[ValidateSet('menu', 'install', 'update', 'uninstall', 'none')][string]$Do = 'menu',
	[string]$Folder = '',
	[string]$LookIn = '',
	[switch]$Yes # answers every question with what is suggested
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$page = 'https://github.com/abyssalcurse/Patchbay'
$newest = 'https://api.github.com/repos/abyssalcurse/Patchbay/releases/latest'
$remembered = Join-Path $env:APPDATA 'Patchbay\folder.txt'
$setup = 'Patchbay SETUP.cmd', 'patchbay_setup.ps1'

function Write-Line([string]$text = '', [string]$color = 'Gray') { Write-Host "  $text" -ForegroundColor $color }
function Read-Answer([string]$question, [string]$suggested) {
	if ($Yes) { return $suggested }
	$answer = Read-Host "  $question"
	if ([string]::IsNullOrWhiteSpace($answer)) { return $suggested }
	$answer.Trim()
}
# True for yes. The big letter is what Enter means.
function Confirm-That([string]$question, [bool]$suggested = $true) {
	$hint = if ($suggested) { '[Y/n]' } else { '[y/N]' }
	$short = if ($suggested) { 'y' } else { 'n' }
	(Read-Answer "$question $hint" $short) -match '^\s*[yYjJ]'
}

# ---- where things are

function Test-Vise([string]$path) {
	if ([string]::IsNullOrWhiteSpace($path)) { return $false }
	try { (Test-Path -LiteralPath (Join-Path $path 'vise_core.dll') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $path 'plugins') -PathType Container) -and (Test-Path -LiteralPath (Join-Path $path 'scripts') -PathType Container) } catch { $false }
}

# VISE writes its log each time the game starts. A download that was only unpacked has none.
function Get-LastRun([string]$path) {
	$log = Join-Path $path 'vise.log'
	if (Test-Path -LiteralPath $log -PathType Leaf) { (Get-Item -LiteralPath $log).LastWriteTime } else { [datetime]::MinValue }
}

# The runner in a folder, by the name of its biggest program: Vodka for vodka.exe. Nothing if there is none, as in a VISE download that was only unpacked.
function Get-Runner([string]$path) {
	$all = @(Get-ChildItem -LiteralPath $path -Filter '*.exe' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '^(vise|unins|crash)|setup|install' } | Sort-Object Length -Descending)
	$game = @($all | Where-Object { $_.BaseName -notmatch 'launcher' }) + $all
	if ($game.Count -eq 0) { return '' }
	$name = $game[0].BaseName -replace '[-_ ]*launcher$', ''
	if ($name -ceq $name.ToLowerInvariant()) { $name = (Get-Culture).TextInfo.ToTitleCase($name) }
	$name
}

# Looks through the places where people put it, three folders deep and for ten seconds at most. Those with a runner in them, or where VISE has run: the last one
# first, and those where it did not run yet at the end. If there is no such folder, all of them.
function Search-Vise([string[]]$tops) {
	if ($tops.Count -eq 0 -and $LookIn -ne '') { $tops = $LookIn -split ';' }
	$all = @(Search-Folders $tops)
	$good = @($all | Where-Object { (Get-LastRun $_) -gt [datetime]::MinValue -or (Get-Runner $_) -ne '' })
	if ($good.Count -gt 0) { $good | Sort-Object { Get-LastRun $_ } -Descending } else { $all }
}
function Search-Folders([string[]]$tops) {
	$began = Get-Date
	$skip = '^(Windows|ProgramData|Recovery|System Volume Information|\$.*|AppData|node_modules|\..*)$'
	if ($tops.Count -eq 0) {
		$tops = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), (Join-Path $env:USERPROFILE 'Downloads'), $env:USERPROFILE)
		$tops += [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName }
	}
	$seen = @{}
	$found = @()
	$level = @($tops | Where-Object { $_ })
	for ($deep = 0; $deep -le 3; $deep++) {
		$next = New-Object System.Collections.Generic.List[string]
		foreach ($one in $level) {
			if (((Get-Date) - $began).TotalSeconds -gt 10) { return $found }
			$key = $one.TrimEnd('\').ToLowerInvariant()
			if ($seen.ContainsKey($key)) { continue }
			$seen[$key] = $true
			if (Test-Vise $one) { $found += $one.TrimEnd('\'); continue }
			try { foreach ($sub in [IO.Directory]::GetDirectories($one)) { if ((Split-Path -Leaf $sub) -notmatch $skip) { $next.Add($sub) } } } catch { }
		}
		$level = $next
	}
	$found
}

function Select-Folder {
	Add-Type -AssemblyName System.Windows.Forms
	$dialog = New-Object System.Windows.Forms.FolderBrowserDialog
	$dialog.Description = 'Pick your VISE folder: the one with vise_core.dll, "plugins" and "scripts" in it.'
	$dialog.ShowNewFolderButton = $false
	if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $dialog.SelectedPath } else { '' }
}

function Get-Vise([switch]$Other) {
	if ($Folder -ne '' -and -not $Other) {
		if (Test-Vise $Folder) { return (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\') }
		throw "This is not a VISE folder: $Folder. It has to have vise_core.dll, 'plugins' and 'scripts' in it."
	}
	# Started from the VISE folder itself: that one.
	if (-not $Other -and (Test-Vise $here)) { return $here.TrimEnd('\') }
	$known = @($here, (Split-Path -Parent $here))
	if (Test-Path -LiteralPath $remembered) { $known += (Get-Content -LiteralPath $remembered -TotalCount 1) }
	$known = @($known | Where-Object { Test-Vise $_ } | ForEach-Object { $_.TrimEnd('\') })
	if ($Yes -and $known.Count -gt 0) { return $known[0] }
	Write-Line 'Looking for your runners...'
	$found = @()
	foreach ($one in @(Search-Vise) + $known) { if ($one -and $found -notcontains $one) { $found += $one } }
	$script:runners = $found.Count
	if ($found.Count -eq 1 -and -not $Other -and ($known.Count -eq 1 -or (Confirm-That "Is it this one? $($found[0])"))) { return $found[0] }
	if ($found.Count -gt 1 -or ($Other -and $found.Count -gt 0)) {
		Write-Line 'These have VISE. The one you played with last comes first.'
		Write-Host ''
		for ($i = 0; $i -lt $found.Count; $i++) {
			$name = Get-Runner $found[$i]
			$has = Get-VersionIn (Join-Path $found[$i] 'scripts')
			$about = if ($null -eq $has) { 'no Patchbay yet' } else { "has Patchbay $has" }
			if ((Get-LastRun $found[$i]) -eq [datetime]::MinValue) { $about += ', not played with VISE yet' }
			Write-Line "$($i + 1)  $(if ($name -ne '') { $name } else { Split-Path -Leaf $found[$i] })  ($about)" 'White'
			Write-Line "   $($found[$i])"
		}
		Write-Line '0  Another folder' 'White'
		Write-Host ''
		do { $pick = Read-Answer 'Which one? Type its number and press Enter [1]' '1' } until ($pick -match '^\d{1,3}$' -and [int]$pick -le $found.Count)
		Write-Host ''
		if ([int]$pick -ge 1) { return $found[[int]$pick - 1] }
	}
	if ($Yes) { throw 'Your VISE folder was not found. Say where it is with -Folder "<path>".' }
	Write-Line 'Pick your VISE folder in the window that opens. It may be behind this one.'
	$picked = Select-Folder
	if (Test-Vise $picked) { return $picked.TrimEnd('\') }
	throw "That is not a VISE folder. It has to have vise_core.dll, 'plugins' and 'scripts' in it. If VISE is not installed there yet: https://github.com/letilav0/VISE"
}

# ---- what is there

function Get-VersionIn([string]$scripts) {
	$file = Join-Path $scripts 'patchbay.luau'
	if (-not (Test-Path -LiteralPath $file)) { return $null }
	if ((Get-Content -LiteralPath $file -TotalCount 1) -match 'PATCHBAY (\d+\.\d+\.\d+)') { return [version]$Matches[1] }
	[version]'0.0.0'
}

# The files of Patchbay below a folder, by their path in it.
function Get-Own([string]$root) {
	$all = @()
	foreach ($name in 'plugins\patchbay-panel.asi', 'plugins\patchbay-press.asi', 'scripts\patchbay.luau') { if (Test-Path -LiteralPath (Join-Path $root $name) -PathType Leaf) { $all += $name } }
	$lib = Join-Path $root 'scripts\lib'
	if (Test-Path -LiteralPath $lib) { $all += Get-ChildItem -LiteralPath $lib -File | Where-Object { $_.Name -match '^patchbay_[a-z_]+\.luau$' } | ForEach-Object { "scripts\lib\$($_.Name)" } }
	$sounds = Join-Path $root 'scripts\patchbay_sounds'
	if (Test-Path -LiteralPath $sounds) { $all += Get-ChildItem -LiteralPath $sounds -File | Where-Object { $_.Extension -eq '.wav' } | ForEach-Object { "scripts\patchbay_sounds\$($_.Name)" } }
	$all
}

# What is to be installed from a folder. Says what is wrong if it is not all there.
function Get-Pack([string]$root) {
	$files = @(Get-Own $root | Where-Object { $_ -ne 'plugins\patchbay-press.asi' })
	if ($files -notcontains 'scripts\patchbay.luau') { throw "The files of Patchbay are not next to this script. Right-click the zip file, choose 'Extract All...', and start SETUP from the folder that opens." }
	if ($files -notcontains 'plugins\patchbay-panel.asi') { throw "plugins\patchbay-panel.asi is missing. Some virus scanners take .asi files away: look into its quarantine, then extract the zip again." }
	if (@($files -like 'scripts\lib\*').Count -lt 16 -or @($files -like 'scripts\patchbay_sounds\*').Count -lt 1) { throw 'Some files are missing. Extract the whole zip again, into an empty folder.' }
	$files
}

# A plugin that is loaded cannot be written to.
function Test-Running([string]$vise) {
	foreach ($name in 'plugins\patchbay-panel.asi', 'vise_core.dll') {
		$file = Join-Path $vise $name
		if (-not (Test-Path -LiteralPath $file)) { continue }
		try { ([IO.File]::Open($file, 'Open', 'ReadWrite', 'None')).Dispose() }
		catch [IO.IOException] { return $true }
		catch { throw "Windows does not let this script write to $vise. Is the folder below 'Program Files', or are its files read-only?" }
	}
	$false
}
function Wait-Closed([string]$vise) {
	while (Test-Running $vise) {
		if ($Yes) { throw 'The game is running. Close it first.' }
		Write-Line 'The game is running. Close it, then press Enter here.' 'Yellow'
		$null = Read-Host '  '
	}
}

# The detailed models are made on this PC, so an update cannot bring them. Whoever only has the Kite's is told that there is one of the Spider too.
function Show-ModelNote([string]$vise) {
	$models = Join-Path $vise 'mods\stream\addon'
	if (-not (Test-Path -LiteralPath (Join-Path $models 'patchbay_kite_body.zdr')) -or (Test-Path -LiteralPath (Join-Path $models 'patchbay_spider_body.zdr'))) { return }
	Write-Line
	Write-Line 'You have the detailed Kite, but not the detailed Spider yet. It comes in the new download Patchbay-Drone-models:' 'Yellow'
	Write-Line "$page/releases/latest"
	Write-Line 'Unpack it over your old folder of the models and run drone\convert\MAKE_DRONE.cmd once more, as you did the first time.'
	Write-Line 'Without it the Spider is built from things of the game, and does just the same.'
}

# ---- the three things it does

function Install-Patchbay([string]$from, [string]$vise) {
	$files = @(Get-Pack $from)
	$new = Get-VersionIn (Join-Path $from 'scripts')
	$old = Get-VersionIn (Join-Path $vise 'scripts')
	$bundle = Join-Path $vise 'vise-bundle.json'
	if ((Test-Path -LiteralPath $bundle) -and (Get-Content -LiteralPath $bundle -Raw) -match '"version"\s*:\s*"(\d+\.\d+\.\d+)' -and [version]$Matches[1] -lt [version]'0.9.8') {
		Write-Line "Your VISE is $($Matches[1]). Patchbay needs 0.9.8 or later: https://github.com/letilav0/VISE" 'Yellow'
		if (-not (Confirm-That 'Install it all the same?' $false)) { return $false }
	}
	if ($null -ne $old -and $old -gt $new -and -not (Confirm-That "You have $old, which is newer than this one, $new. Go back to $new?" $false)) { return $false }
	if ((Get-LastRun $vise) -eq [datetime]::MinValue) {
		$runner = Get-Runner $vise
		if ($runner -ne '') { Write-Line "You have not played with VISE in $runner yet. If Patchbay does not show up there, see first that VISE does." 'Yellow' }
		else { Write-Line 'VISE has not run in this folder yet: there is no vise.log. If the mod does not show up, this is the wrong folder.' 'Yellow' }
	}
	Wait-Closed $vise
	# The old files wait in a folder of their own until all of the new ones are in place.
	$kept = Join-Path ([IO.Path]::GetTempPath()) ('patchbay-' + [guid]::NewGuid().ToString('N'))
	$before = @(Get-Own $vise)
	$done = @()
	try {
		foreach ($name in $before) {
			$null = New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $kept $name))
			Copy-Item -LiteralPath (Join-Path $vise $name) -Destination (Join-Path $kept $name)
		}
		foreach ($name in $files) {
			$to = Join-Path $vise $name
			$null = New-Item -ItemType Directory -Force (Split-Path -Parent $to)
			if (Test-Path -LiteralPath $to -PathType Container) { throw "there is a folder where the file $name belongs." }
			$done += $name
			Copy-Item -LiteralPath (Join-Path $from $name) -Destination $to -Force
			if ((Get-FileHash -LiteralPath $to).Hash -ne (Get-FileHash -LiteralPath (Join-Path $from $name)).Hash) { throw "$name did not arrive whole." }
		}
		$press = Join-Path $vise 'plugins\patchbay-press.asi' # of early versions, not used any more
		if (Test-Path -LiteralPath $press) { Remove-Item -LiteralPath $press -Force }
	} catch {
		$why = $_.Exception.Message
		foreach ($name in $done) { if ($before -notcontains $name) { Remove-Item -LiteralPath (Join-Path $vise $name) -Force -ErrorAction SilentlyContinue } }
		foreach ($name in $before) { Copy-Item -LiteralPath (Join-Path $kept $name) -Destination (Join-Path $vise $name) -Force -ErrorAction SilentlyContinue }
		throw "It did not work, and everything is as it was: $why"
	} finally {
		if (Test-Path -LiteralPath $kept) { Remove-Item -LiteralPath $kept -Recurse -Force -ErrorAction SilentlyContinue }
	}
	# This script goes along, for the next update.
	if ($from.TrimEnd('\') -ne $vise) { foreach ($name in $setup) { if (Test-Path -LiteralPath (Join-Path $from $name)) { Copy-Item -LiteralPath (Join-Path $from $name) -Destination (Join-Path $vise $name) -Force } } }
	try {
		$null = New-Item -ItemType Directory -Force (Split-Path -Parent $remembered)
		Set-Content -LiteralPath $remembered -Value $vise -Encoding UTF8
	} catch { } # then it looks for the folder again next time
	if ($null -eq $old) { Write-Line "Patchbay $new is installed." 'Green' } elseif ($old -eq $new) { Write-Line "Patchbay $new is installed again." 'Green' } else { Write-Line "Patchbay is $new now. It was $old. Your settings are still there." 'Green' }
	Write-Line 'Start the game and load your story. Then hold Z, or press LB + d-pad left (L1 on PlayStation).'
	Show-ModelNote $vise
	$true
}

function Get-Newest {
	[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
	$release = Invoke-RestMethod -Uri $newest -Headers @{ 'User-Agent' = 'Patchbay-setup' } -UseBasicParsing -TimeoutSec 20
	$zip = @($release.assets | Where-Object { $_.name -match '^Patchbay-(\d+\.\d+\.\d+)\.zip$' })[0]
	if ($null -eq $zip) { throw 'the newest release has no file for this.' }
	@{ Version = [version]($zip.name -replace '^Patchbay-|\.zip$', ''); Url = [string]$zip.browser_download_url; Sum = [string]$zip.digest }
}
function Save-Newest([string]$url, [string]$to) { Invoke-WebRequest -Uri $url -OutFile $to -Headers @{ 'User-Agent' = 'Patchbay-setup' } -UseBasicParsing -TimeoutSec 300 }

function Update-Patchbay([string]$vise) {
	$old = Get-VersionIn (Join-Path $vise 'scripts')
	Write-Line 'Asking GitHub for the newest version...'
	try { $there = Get-Newest } catch { throw "GitHub did not answer: $($_.Exception.Message) You can also get it by hand: $page/releases/latest" }
	if ($null -ne $old -and $there.Version -le $old) {
		Write-Line "You have $old, and that is the newest." 'Green'
		Show-ModelNote $vise
		return $true
	}
	$has = if ($null -eq $old) { 'Patchbay is not installed yet.' } else { "You have $old." }
	Write-Line "$has The newest is $($there.Version)."
	if (-not (Confirm-That 'Download and install it?')) { return $false }
	if (-not $there.Url.StartsWith("$page/releases/download/")) { throw 'The download is not where it should be, so nothing was installed.' }
	if ($there.Sum -notmatch '^sha256:([0-9a-fA-F]{64})$') { throw "GitHub gives no checksum for it, so nothing was installed. Get it by hand: $page/releases/latest" }
	$sum = $Matches[1]
	Wait-Closed $vise
	$work = Join-Path ([IO.Path]::GetTempPath()) ('patchbay-' + [guid]::NewGuid().ToString('N'))
	$null = New-Item -ItemType Directory $work
	try {
		$zip = Join-Path $work 'patchbay.zip'
		Save-Newest $there.Url $zip
		if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $sum) { throw 'The download is damaged (its checksum is another one), so nothing was installed. Try again.' }
		$new = Join-Path $work 'new'
		Expand-Archive -LiteralPath $zip -DestinationPath $new
		$its = Join-Path $new 'patchbay_setup.ps1'
		if (-not (Test-Path -LiteralPath $its)) { return (Install-Patchbay $new $vise) }
		# The new version knows best what belongs to it.
		& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $its -Do install -Folder $vise -Yes | Out-Host
		if ($LASTEXITCODE -ne 0) { throw 'The new version was not installed.' }
		$true
	} finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

function Uninstall-Patchbay([string]$vise) {
	$files = @(Get-Own $vise)
	if ($files.Count -eq 0) { Write-Line "There is no Patchbay in $vise."; return $true }
	Write-Line "This is deleted from $($vise):"
	foreach ($name in $files -notlike 'scripts\patchbay_sounds\*') { Write-Line "  $name" }
	Write-Line "  scripts\patchbay_sounds, $(@($files -like 'scripts\patchbay_sounds\*').Count) sounds"
	Write-Line 'Nothing of VISE, the game or other mods is touched.'
	if (-not (Confirm-That 'Delete them?')) { return $false }
	$settings = Join-Path $vise 'scripts\.data\patchbay.json'
	$drone = @()
	foreach ($place in 'mods\stream\addon', 'mods\textures\patchbay_kite') {
		$path = Join-Path $vise $place
		if (Test-Path -LiteralPath $path) { $drone += @(Get-ChildItem -LiteralPath $path -File | Where-Object { $_.Name -match '^patchbay_(kite|spider)_\w+\.(zdr|ztyp|dgtex)$' } | ForEach-Object { $_.FullName }) }
	}
	$also = @()
	if ((Test-Path -LiteralPath $settings) -and (Confirm-That 'Your settings as well (keys, buttons, switches)?' $false)) { $also += $settings }
	if ($drone.Count -gt 0 -and (Confirm-That 'The detailed models of the drones as well? To have them again you would have to make them again.' $false)) { $also += $drone }
	Wait-Closed $vise
	foreach ($name in $files) { Remove-Item -LiteralPath (Join-Path $vise $name) -Force }
	foreach ($file in $also) { Remove-Item -LiteralPath $file -Force }
	foreach ($place in 'scripts\patchbay_sounds', 'mods\textures\patchbay_kite') {
		$path = Join-Path $vise $place
		if ((Test-Path -LiteralPath $path) -and @(Get-ChildItem -LiteralPath $path -Force).Count -eq 0) { Remove-Item -LiteralPath $path -Force }
	}
	foreach ($name in $setup) { Remove-Item -LiteralPath (Join-Path $vise $name) -Force -ErrorAction SilentlyContinue }
	if ((Test-Path -LiteralPath $remembered) -and (Get-Content -LiteralPath $remembered -TotalCount 1) -eq $vise) {
		$place = Split-Path -Parent $remembered
		Remove-Item -LiteralPath $remembered -Force -ErrorAction SilentlyContinue
		if (@(Get-ChildItem -LiteralPath $place -Force).Count -eq 0) { Remove-Item -LiteralPath $place -Force -ErrorAction SilentlyContinue }
	}
	Write-Line 'Patchbay is gone.' 'Green'
	if ((Test-Path -LiteralPath $settings)) { Write-Line 'Your settings are still there, in case you come back.' }
	$true
}

# ---- the menu

function Show-Menu([switch]$Other) {
	$vise = Get-Vise -Other:$Other
	$runner = Get-Runner $vise
	$packed = if ($here -ne $vise -and (Test-Path -LiteralPath (Join-Path $here 'scripts\patchbay.luau'))) { Get-VersionIn (Join-Path $here 'scripts') } else { $null }
	$old = Get-VersionIn (Join-Path $vise 'scripts')
	if ($runner -ne '') { Write-Line "Runner:            $runner" 'White' }
	Write-Line "Your VISE folder:  $vise"
	Write-Line ('Installed:         ' + $(if ($null -eq $old) { 'not yet' } else { "Patchbay $old" }))
	Write-Host ''
	if ($null -ne $packed) { Write-Line ("1  " + $(if ($null -eq $old) { "Install Patchbay $packed" } elseif ($packed -gt $old) { "Update to Patchbay $packed, from this folder" } else { "Install Patchbay $packed again" })) 'White' }
	Write-Line '2  Look for a newer version on GitHub, and install it' 'White'
	if ($null -ne $old) { Write-Line '3  Uninstall' 'White' }
	Write-Line '4  Another runner' 'White'
	Write-Line '5  Close' 'White'
	Write-Host ''
	$suggested = if ($null -ne $packed) { '1' } else { '2' }
	$pick = Read-Answer "Type a number and press Enter [$suggested]" $suggested
	Write-Host ''
	if ($pick -eq '1' -and $null -ne $packed) { $null = Install-Patchbay $here $vise }
	elseif ($pick -eq '2') { $null = Update-Patchbay $vise }
	elseif ($pick -eq '3' -and $null -ne $old) { $null = Uninstall-Patchbay $vise }
	elseif ($pick -eq '4') { Show-Menu -Other }
	else { Write-Line 'Nothing was changed.' }
}

if ($Do -eq 'none') { return } # for the test, which only wants the functions
$code = 0
$runners = 0
$again = $false
if ($Do -eq 'menu') {
	Write-Host ''
	Write-Line 'PATCHBAY SETUP' 'Green'
	Write-Line 'by @abyssalcurse. Single player only.'
	Write-Host ''
}
do {
	try {
		if ($Do -eq 'menu') { Show-Menu -Other:$again }
		else {
			$vise = Get-Vise
			$good = if ($Do -eq 'install') { Install-Patchbay $here $vise } elseif ($Do -eq 'update') { Update-Patchbay $vise } else { Uninstall-Patchbay $vise }
			if (-not $good) { Write-Line 'Nothing was changed.'; $code = 1 }
		}
	} catch {
		Write-Host ''
		Write-Line $_.Exception.Message 'Red'
		$code = 1
	}
	$again = $false
	if ($Do -eq 'menu') {
		Write-Host ''
		if ($runners -gt 1) { $again = (Read-Host '  Press Enter to close, or type R for another runner') -match '^\s*r' } else { $null = Read-Host '  Press Enter to close' }
		Write-Host ''
	}
} while ($again)
exit $code
