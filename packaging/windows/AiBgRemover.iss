; SPDX-License-Identifier: MIT
#ifndef BundleDir
  #define BundleDir "..\..\build\bundle\AiBgRemover.ofx.bundle"
#endif
#ifndef ToolsDir
  #define ToolsDir "..\..\tools"
#endif
#ifndef Version
  #define Version "1.0.0"
#endif

[Setup]
AppId=AiBgRemover-OFX-Plugin
AppName=AI Background Remover for DaVinci Resolve
AppVersion={#Version}
AppPublisher=Barry
DefaultDirName={commoncf}\OFX\Plugins\AiBgRemover.ofx.bundle
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
LicenseFile=..\..\LICENSE
InfoAfterFile=README.txt
OutputDir=..\..\build\installer
OutputBaseFilename=AiBgRemover-Setup-Windows-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=AI Background Remover OFX Plugin

[Files]
Source: "{#BundleDir}\Contents\Win64\*"; DestDir: "{commoncf}\OFX\Plugins\AiBgRemover.ofx.bundle\Contents\Win64"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#ToolsDir}\setup-assets.ps1"; DestDir: "{commonappdata}\AiBgRemover\Setup"; Flags: ignoreversion
Source: "{#ToolsDir}\setup-runtime.ps1"; DestDir: "{commonappdata}\AiBgRemover\Setup"; Flags: ignoreversion
Source: "{#ToolsDir}\setup-selection.ps1"; DestDir: "{commonappdata}\AiBgRemover\Setup"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\AI Background Remover\Download AI assets"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -NoExit -ExecutionPolicy Bypass -File ""{commonappdata}\AiBgRemover\Setup\setup-assets.ps1"""
Name: "{autoprograms}\AI Background Remover\Setup folder"; Filename: "{commonappdata}\AiBgRemover\Setup"
