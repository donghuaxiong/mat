@echo off
chcp 65001 >nul
setlocal
rem ---------------------------------------------------------------------
rem Mat Windows setup + build (no administrator required).
rem - Flutter 3.44.2 is installed into the user profile when missing
rem - Visual Studio is detected with vswhere (no admin install here)
rem - the project is copied to C:\mat-build and built in release mode
rem - log + built files are written back to the shared folder
rem ---------------------------------------------------------------------

pushd "%~dp0.."
set "SRC=%CD%"
popd
set "WORK=C:\mat-build\hx-water-mark"
set "LOG=%SRC%\output\windows-build.log"
set "FLUTTER_HOME=%LOCALAPPDATA%\flutter"
set "FLUTTER=%FLUTTER_HOME%\bin\flutter.bat"
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"

if not exist "%SRC%\output" mkdir "%SRC%\output"
echo === Mat Windows build %DATE% %TIME% > "%LOG%"
echo SRC=%SRC% >> "%LOG%"
echo WORK=%WORK% >> "%LOG%"

echo --- diagnostics >> "%LOG%"
where git >> "%LOG%" 2>&1
where flutter >> "%LOG%" 2>&1
if exist "%VSWHERE%" (
  echo vswhere-latest: >> "%LOG%"
  "%VSWHERE%" -latest -products * -property installationPath >> "%LOG%" 2>&1
  echo vswhere-vctools: >> "%LOG%"
  "%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath >> "%LOG%" 2>&1
) else (
  echo vswhere: NOT FOUND >> "%LOG%"
)

if not exist "%FLUTTER%" (
  echo --- downloading flutter 3.44.2 with curl.exe >> "%LOG%"
  rem curl.exe is far faster than Invoke-WebRequest, which renders a progress bar.
  curl.exe -L -C - --retry 3 --connect-timeout 20 -o "%LOCALAPPDATA%\flutter.zip" "https://storage.flutter-io.cn/flutter_infra_release/releases/stable/windows/flutter_windows_3.44.2-stable.zip" >> "%LOG%" 2>&1
  if errorlevel 1 (
    echo --- mirror failed, retrying official host >> "%LOG%"
    curl.exe -L -C - --retry 3 --connect-timeout 20 -o "%LOCALAPPDATA%\flutter.zip" "https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.44.2-stable.zip" >> "%LOG%" 2>&1
  )
  echo --- extracting flutter >> "%LOG%"
  powershell -NoProfile -Command "$ProgressPreference='SilentlyContinue'; Expand-Archive -Path '%LOCALAPPDATA%\flutter.zip' -DestinationPath '%LOCALAPPDATA%' -Force" >> "%LOG%" 2>&1
)
if not exist "%FLUTTER%" (
  echo [ERROR] flutter SDK missing after install >> "%LOG%"
  exit /b 1
)

echo --- flutter version >> "%LOG%"
call "%FLUTTER%" --version >> "%LOG%" 2>&1

echo --- cleaning work dir >> "%LOG%"
if exist "%WORK%" rmdir /s /q "%WORK%" >> "%LOG%" 2>&1
echo --- copying sources >> "%LOG%"
robocopy "%SRC%" "%WORK%" /E /XD build .dart_tool .git output android ios macos /XF .flutter-plugins-dependencies .DS_Store /NFL /NDL /NJH /NJS /NP >> "%LOG%" 2>&1
echo --- clearing read-only attributes >> "%LOG%"
attrib -H -R -S /S /D "%WORK%\*" >> "%LOG%" 2>&1
del /f /q "%WORK%\.flutter-plugins-dependencies" >> "%LOG%" 2>&1

rem Flutter needs symlink support for plugins: turn on Developer Mode once.
reg query "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" /v AllowDevelopmentWithoutDevLicense 2>nul | find "0x1" >nul
if errorlevel 1 (
  echo --- enabling Windows Developer Mode ^(accept the UAC prompt^) >> "%LOG%"
  powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath 'reg.exe' -ArgumentList 'add','HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock','/t','REG_DWORD','/f','/v','AllowDevelopmentWithoutDevLicense','/d','1' -Wait" >> "%LOG%" 2>&1
  echo --- developer mode step finished >> "%LOG%"
)

cd /d "%WORK%"
echo --- flutter pub get >> "%LOG%"
call "%FLUTTER%" pub get >> "%LOG%" 2>&1
if errorlevel 1 (
  echo [ERROR] flutter pub get failed >> "%LOG%"
  exit /b 1
)

echo --- flutter build windows --release >> "%LOG%"
call "%FLUTTER%" build windows --release >> "%LOG%" 2>&1
if errorlevel 1 (
  echo [ERROR] flutter build windows failed >> "%LOG%"
  exit /b 1
)

echo --- copying release bundle >> "%LOG%"
robocopy "%WORK%\build\windows\x64\runner\Release" "%SRC%\output\windows-release" /E /NFL /NDL /NJH /NJS /NP >> "%LOG%" 2>&1
if not exist "%SRC%\output\releases" mkdir "%SRC%\output\releases"

rem ---------------------------------------------------------------------
rem Portable package: unzip anywhere and run Mat.exe
rem ---------------------------------------------------------------------
echo --- packaging portable zip >> "%LOG%"
powershell -NoProfile -Command "$ProgressPreference='SilentlyContinue'; $zip='%SRC%\output\releases\Mat-0.28.0-windows-x64-portable.zip'; if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }; Compress-Archive -Path '%SRC%\output\windows-release\*' -DestinationPath $zip -CompressionLevel Optimal -Force" >> "%LOG%" 2>&1
if exist "%SRC%\output\releases\Mat-0.28.0-windows-x64-portable.zip" (
  echo --- portable zip ready >> "%LOG%"
) else (
  echo [WARN] portable zip was not produced >> "%LOG%"
)

rem ---------------------------------------------------------------------
rem Installer: needs Inno Setup 6 (iscc). Installed silently when missing.
rem ---------------------------------------------------------------------
set "ISCC="
where iscc >nul 2>&1 && set "ISCC=iscc"
if not defined ISCC if exist "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
if not defined ISCC if exist "%ProgramFiles%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles%\Inno Setup 6\ISCC.exe"
if not defined ISCC if exist "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe" set "ISCC=%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"

if not defined ISCC (
  echo --- Inno Setup missing, downloading ^(accept the UAC prompt^) >> "%LOG%"
  curl.exe -L --retry 3 --connect-timeout 20 -o "%TEMP%\innosetup.exe" "https://jrsoftware.org/download.php/is.exe?site=1" >> "%LOG%" 2>&1
  powershell -NoProfile -Command "Start-Process -FilePath '%TEMP%\innosetup.exe' -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-' -Verb RunAs -Wait" >> "%LOG%" 2>&1
  if exist "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
  if not defined ISCC if exist "%ProgramFiles%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles%\Inno Setup 6\ISCC.exe"
  if not defined ISCC if exist "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe" set "ISCC=%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"
)

if defined ISCC (
  echo --- building installer with [%ISCC%] >> "%LOG%"
  "%ISCC%" /Qp "%WORK%\windows\installer\mat.iss" >> "%LOG%" 2>&1
  if exist "%WORK%\build\windows\Mat-Setup.exe" (
    copy /y "%WORK%\build\windows\Mat-Setup.exe" "%SRC%\output\releases\Mat-0.28.0-windows-setup.exe" >> "%LOG%" 2>&1
    echo --- installer ready >> "%LOG%"
  ) else (
    echo [WARN] installer compiler produced no output >> "%LOG%"
  )
) else (
  echo [WARN] Inno Setup unavailable, installer skipped - portable zip still usable >> "%LOG%"
)

echo [OK] build finished >> "%LOG%"
echo.
echo Build finished. Log: %LOG%
endlocal
