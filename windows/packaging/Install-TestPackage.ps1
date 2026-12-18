# Installs the self-signed test build of the Store package on this PC.
# Double-click Install.cmd next to it (it asks for admin once, to trust the test certificate).
$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
  exit
}
Import-Certificate -FilePath (Join-Path $here "DisplayToggle-test.cer") -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
$bundle = Get-ChildItem $here -Filter *.msixbundle | Select-Object -First 1
Add-AppxPackage -Path $bundle.FullName
Write-Host "Installed. Find Display Toggle in the Start menu. Remove it from Settings > Apps like any other app."
Read-Host "Press Enter to close"
