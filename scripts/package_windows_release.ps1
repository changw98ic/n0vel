$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $repoRoot

$flutterCmd = if ($env:FLUTTER_BIN) { $env:FLUTTER_BIN } else { "flutter" }
$rawVersion = $env:RELEASE_VERSION
if ([string]::IsNullOrWhiteSpace($rawVersion)) {
  $versionLine = Get-Content pubspec.yaml | Where-Object { $_ -match '^version:' } | Select-Object -First 1
  $rawVersion = ($versionLine -split '\s+')[1].Split('+')[0]
}
$version = $rawVersion.TrimStart('v')
$buildName = $version.Split('-')[0]

& $flutterCmd build windows --release --no-pub "--build-name=$buildName"
if ($LASTEXITCODE -ne 0) {
  throw "flutter build windows failed with exit code $LASTEXITCODE"
}

$releaseDir = Join-Path $repoRoot "build\windows\x64\runner\Release"
$exePath = Join-Path $releaseDir "novel_writer.exe"
if (-not (Test-Path $exePath)) {
  throw "Expected Windows executable not found: $exePath"
}

$bundledSqlite = Join-Path $releaseDir "sqlite3.dll"
if (-not (Test-Path $bundledSqlite)) {
  $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
  if ($pythonCmd) {
    $pythonDir = Split-Path $pythonCmd.Source -Parent
    $candidateDlls = @(
      (Join-Path $pythonDir "DLLs\sqlite3.dll"),
      (Join-Path $pythonDir "sqlite3.dll")
    )
    foreach ($candidate in $candidateDlls) {
      if (Test-Path $candidate) {
        Copy-Item $candidate $bundledSqlite -Force
        break
      }
    }
  }
}
if (-not (Test-Path $bundledSqlite)) {
  throw "64-bit sqlite3.dll was not found to bundle into $releaseDir"
}

$piSidecar = Join-Path $repoRoot "sidecar\pi-agent\dist\n0vel-pi-sidecar.exe"
if (-not (Test-Path $piSidecar)) {
  throw "Expected compiled Pi sidecar binary not found: $piSidecar"
}
Copy-Item $piSidecar (Join-Path $releaseDir "n0vel-pi-sidecar.exe") -Force

$distDir = Join-Path $repoRoot "dist"
New-Item -ItemType Directory -Force -Path $distDir | Out-Null

$portableBase = "n0vel-$version-windows-x64-portable"
$portableZip = Join-Path $distDir "$portableBase.zip"
$portableSha = "$portableZip.sha256"
Remove-Item -Force -ErrorAction SilentlyContinue $portableZip, $portableSha

$stagingDir = Join-Path ([System.IO.Path]::GetTempPath()) ("n0vel-win-stage-" + [System.Guid]::NewGuid().ToString("N"))
$portableRoot = Join-Path $stagingDir "n0vel-$version-windows-x64"
New-Item -ItemType Directory -Force -Path $portableRoot | Out-Null

try {
  Copy-Item -Path (Join-Path $releaseDir "*") -Destination $portableRoot -Recurse -Force
  Compress-Archive -Path $portableRoot -DestinationPath $portableZip -CompressionLevel Optimal
  $zipHash = (Get-FileHash -Path $portableZip -Algorithm SHA256).Hash.ToLowerInvariant()
  "$zipHash  $(Split-Path $portableZip -Leaf)" | Set-Content -Path $portableSha -Encoding ascii

  $isccCandidates = @(
    (Get-Command iscc -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
    "C:\Program Files\Inno Setup 6\ISCC.exe"
  ) | Where-Object { $_ -and (Test-Path $_) }

  $isccPath = $isccCandidates | Select-Object -First 1
  if (-not $isccPath) {
    throw "Inno Setup compiler (ISCC.exe) not found on runner"
  }

  $setupBase = "n0vel-$version-windows-x64-setup"
  $setupExe = Join-Path $distDir "$setupBase.exe"
  $setupSha = "$setupExe.sha256"
  Remove-Item -Force -ErrorAction SilentlyContinue $setupExe, $setupSha

  $iconPath = Join-Path $repoRoot "windows\runner\resources\app_icon.ico"
  $issPath = Join-Path $stagingDir "n0vel.iss"
  $issContent = @"
[Setup]
AppId={{8F9B3B91-3C44-4E5A-9B01-7F9A9D5A1C01}
AppName=n0vel
AppVersion=$version
AppVerName=n0vel $version
AppPublisher=n0vel
DefaultDirName={autopf}\n0vel
DefaultGroupName=n0vel
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=$distDir
OutputBaseFilename=$setupBase
SetupIconFile=$iconPath
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "$portableRoot\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\n0vel"; Filename: "{app}\novel_writer.exe"
Name: "{autodesktop}\n0vel"; Filename: "{app}\novel_writer.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\novel_writer.exe"; Description: "{cm:LaunchProgram,n0vel}"; Flags: nowait postinstall skipifsilent
"@
  Set-Content -Path $issPath -Value $issContent -Encoding utf8

  & $isccPath $issPath
  if ($LASTEXITCODE -ne 0) {
    throw "ISCC failed with exit code $LASTEXITCODE"
  }

  $setupHash = (Get-FileHash -Path $setupExe -Algorithm SHA256).Hash.ToLowerInvariant()
  "$setupHash  $(Split-Path $setupExe -Leaf)" | Set-Content -Path $setupSha -Encoding ascii

  Get-Content $portableSha, $setupSha
} finally {
  Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $stagingDir
}
