@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0\.."

REM -----------------------------------------------------------------------------
REM Script: build_packages.cmd
REM Description: Restores the NuGet packages listed in packages.config (Windows SDK
REM              and WDK) into packages\, the same way the CI workflows do.
REM              Directory.Build.props imports these packages; without them the
REM              build silently falls back to the installed Windows SDK.
REM -----------------------------------------------------------------------------

REM Initialize script state and nuget.exe locations.
set "ExitCode=0"
set "IsCI=false"
set "SuppressPause=false"
set "NuGetExe="
set "NuGetLocalExe=packages\nuget.exe"
set "NuGetUrl=https://dist.nuget.org/win-x86-commandline/latest/nuget.exe"

if /i "%~1"=="INIT" set "SuppressPause=true"

REM Run the main script flow and capture the final exit code.
call :DetectCi
call :Main
if errorlevel 1 set "ExitCode=%errorlevel%"

:end
REM Pause only for interactive, non-CI, non-nested invocations before returning.
if /i "%SuppressPause%"=="false" if /i "%IsCI%"=="false" call :PauseIfInteractive
endlocal & exit /b %ExitCode%

REM -----------------------------------------------------------------------------
REM Function: Main
REM Description: Locates (or downloads) nuget.exe and restores packages.config.
REM -----------------------------------------------------------------------------
:Main
call :FindNuGet
if errorlevel 1 exit /b %errorlevel%

echo:
echo Restoring packages.config into packages\
"%NuGetExe%" restore packages.config -PackagesDirectory packages -NonInteractive
if errorlevel 1 (
    echo:
    echo NuGet package restore failed.
    echo:
    exit /b 1
)

exit /b 0

REM -----------------------------------------------------------------------------
REM Function: FindNuGet
REM Description: Uses nuget.exe from PATH, then a cached copy in packages\, and
REM              otherwise downloads it and verifies its Microsoft signature.
REM -----------------------------------------------------------------------------
:FindNuGet
for /f "usebackq tokens=*" %%a in (`where nuget.exe 2^>nul`) do (
    if not defined NuGetExe set "NuGetExe=%%a"
)
if defined NuGetExe exit /b 0

if exist "%NuGetLocalExe%" (
    set "NuGetExe=%NuGetLocalExe%"
    exit /b 0
)

echo Downloading nuget.exe from %NuGetUrl%
if not exist "packages" mkdir "packages"
REM Clear PSModulePath so Windows PowerShell does not try to load PowerShell 7
REM modules inherited from a pwsh parent (breaks Get-AuthenticodeSignature).
set "PSModulePath="
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
    "$ErrorActionPreference = 'Stop';" ^
    "$tmp = '%NuGetLocalExe%.tmp';" ^
    "try {" ^
    "  Invoke-WebRequest -UseBasicParsing -Uri '%NuGetUrl%' -OutFile $tmp;" ^
    "  $sig = Get-AuthenticodeSignature $tmp;" ^
    "  if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw 'nuget.exe signature check failed.' }" ^
    "  Move-Item -Force $tmp '%NuGetLocalExe%'" ^
    "} finally { if (Test-Path $tmp) { Remove-Item -Force $tmp } }"
if errorlevel 1 (
    echo Unable to obtain nuget.exe. Install NuGet or place nuget.exe on PATH.
    exit /b 1
)

set "NuGetExe=%NuGetLocalExe%"
exit /b 0

REM -----------------------------------------------------------------------------
REM Function: DetectCi
REM Description: Detects whether the script is running under CI.
REM -----------------------------------------------------------------------------
:DetectCi
if /i "%GITHUB_ACTIONS%"=="true" set "IsCI=true"
if /i "%TF_BUILD%"=="true" set "IsCI=true"
if /i "%GITLAB_CI%"=="true" set "IsCI=true"
exit /b 0

REM -----------------------------------------------------------------------------
REM Function: PauseIfInteractive
REM Description: Pauses only when stdin is attached to an interactive console.
REM -----------------------------------------------------------------------------
:PauseIfInteractive
set "STDIN_REDIRECTED=False"
for /f %%i in ('powershell -NoProfile -Command "[Console]::IsInputRedirected"') do set "STDIN_REDIRECTED=%%i"
if /i not "%STDIN_REDIRECTED%"=="True" pause
exit /b 0
