<#
.SYNOPSIS
  Builds the Microsoft Store package: one .msix per architecture, bundled into DisplayToggle.msixbundle.

.DESCRIPTION
  Run on Windows with the Windows 10/11 SDK installed (GitHub's windows-latest runner has it).
  For a Store upload, pass the three identity values from Partner Center > your app > Product identity.
  The Store signs the package itself, so an upload needs no certificate.
  With -TestCertificate, the bundle is also signed with a new self-signed certificate (exported
  next to it as DisplayToggle-test.cer) so it can be installed on a test PC.

.EXAMPLE
  ./packaging/build-msix.ps1 -TestCertificate
#>
param(
  [string]$Version = "",   # default: <Version> in Directory.Build.props
  [string]$IdentityName = "DisplayToggle.Preview",
  [string]$Publisher = "CN=DisplayToggle Test",
  [string]$PublisherDisplayName = "Junsung Lim",
  [string[]]$Architectures = @("x64", "arm64"),
  [string]$OutDir = "out/msix",
  [switch]$TestCertificate
)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)   # windows/

if (-not $Version) { $Version = ([xml](Get-Content Directory.Build.props -Raw)).SelectSingleNode("//Version").InnerText.Trim() }

# Store versions are a.b.c.0: the last part is reserved for the Store.
$v = [Version]$Version
$pkgVersion = "{0}.{1}.{2}.0" -f $v.Major, $v.Minor, [Math]::Max($v.Build, 0)

$sdkBin = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64" -Directory |
  Where-Object { Test-Path (Join-Path $_.FullName "makeappx.exe") } |
  Sort-Object { [Version]$_.Parent.Name } | Select-Object -Last 1
if (-not $sdkBin) { throw "Windows SDK (makeappx.exe) not found" }
$makeappx = Join-Path $sdkBin.FullName "makeappx.exe"
$makepri  = Join-Path $sdkBin.FullName "makepri.exe"
$signtool = Join-Path $sdkBin.FullName "signtool.exe"
Write-Host "Windows SDK tools: $($sdkBin.FullName)"

function Invoke-Tool { & $args[0] $args[1..($args.Length - 1)]; if ($LASTEXITCODE -ne 0) { throw "$($args[0]) failed ($LASTEXITCODE)" } }

Remove-Item $OutDir -Recurse -Force -ErrorAction SilentlyContinue
$packages = New-Item "$OutDir/packages" -ItemType Directory -Force

foreach ($arch in $Architectures) {
  $layout = "$OutDir/layout-$arch"
  # A regular self-contained folder (not single-file): starts faster, and the package compresses it anyway.
  dotnet publish src/DisplayToggle -c Release -r "win-$arch" --self-contained `
    -p:PublishSingleFile=false -p:DebugType=none -p:Version=$Version -o $layout
  if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed for $arch" }

  Copy-Item packaging/Assets "$layout/Assets" -Recurse
  (Get-Content packaging/AppxManifest.xml -Raw).
    Replace('$IDENTITY_NAME$', $IdentityName).
    Replace('$PUBLISHER$', [Security.SecurityElement]::Escape($Publisher)).
    Replace('$PUBLISHER_DISPLAY_NAME$', [Security.SecurityElement]::Escape($PublisherDisplayName)).
    Replace('$VERSION$', $pkgVersion).
    Replace('$ARCH$', $arch) | Set-Content "$layout/AppxManifest.xml" -Encoding utf8

  # resources.pri lets Windows pick the right icon size and scale (Assets\*.scale-200.png and so on).
  Push-Location $layout
  Invoke-Tool $makepri createconfig /cf priconfig.xml /dq en-US /o
  Invoke-Tool $makepri new /pr . /cf priconfig.xml /of resources.pri /o
  Remove-Item priconfig.xml
  Pop-Location

  Invoke-Tool $makeappx pack /d $layout /p "$packages/DisplayToggle_$($pkgVersion)_$arch.msix" /o
}

$bundle = "$OutDir/DisplayToggle_$pkgVersion.msixbundle"
Invoke-Tool $makeappx bundle /d $packages /p $bundle /bv $pkgVersion /o

if ($TestCertificate) {
  $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $Publisher `
    -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddYears(1) `
    -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.3", "2.5.29.19={text}")
  Export-Certificate -Cert $cert -FilePath "$OutDir/DisplayToggle-test.cer" | Out-Null
  Invoke-Tool $signtool sign /fd SHA256 /sha1 $cert.Thumbprint /s My $bundle
  Remove-Item "Cert:\CurrentUser\My\$($cert.Thumbprint)"
}

Write-Host "Built $bundle"
