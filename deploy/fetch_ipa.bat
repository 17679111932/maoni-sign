@echo off
chcp 65001 >nul
cd /d "%~dp0.."
echo.
echo  [feather-cert] fetch latest built IPA from GitHub Actions
echo.

rem Find a usable python (any python 3 works; only stdlib is used).
set "PY="
set "WB=%USERPROFILE%\.workbuddy\binaries\python\versions"

if exist "%WB%" (
  for /f "delims=" %%d in ('dir /b /o-n "%WB%" 2^>nul') do (
    if not defined PY if exist "%WB%\%%d\python.exe" set "PY=%WB%\%%d\python.exe"
  )
)
if not defined PY (
  for /f "delims=" %%i in ('where python 2^>nul') do if not defined PY set "PY=%%i"
)
if not defined PY (
  echo  ERROR: python not found.
  pause
  exit /b 1
)

echo  using python: %PY%
"%PY%" "%~dp0fetch_ipa.py" %*
echo.
pause
