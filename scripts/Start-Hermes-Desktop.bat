@REM scripts\Start-Hermes-Desktop.bat
@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

title Запуск Hermes

REM ============================================================================
REM   Определение путей
REM ============================================================================
set "SCRIPTS_DIR=%~dp0"
if "%SCRIPTS_DIR:~-1%"=="\" set "SCRIPTS_DIR=%SCRIPTS_DIR:~0,-1%"

for %%F in ("%SCRIPTS_DIR%\..") do set "ROOT_DIR=%%~fF"
set "HERMES_HOME=%ROOT_DIR%\data\hermes"
set "REPO_DIR=%HERMES_HOME%\hermes-agent"
set "NODE_DIR=%HERMES_HOME%\node"
set "DESKTOP_DIR=%REPO_DIR%\apps\desktop"
set "HERMES_EXE=%DESKTOP_DIR%\release\win-unpacked\Hermes.exe"

REM ============================================================================
REM   REAL_LOCALAPPDATA — захватить ДО изоляции!
REM   (нужен для поиска глобального Node.js в профиле пользователя)
REM ============================================================================
set "REAL_LOCALAPPDATA=%LOCALAPPDATA%"

REM ============================================================================
REM   Определение Node.js (глобальный -> локальный) — как во всех скриптах
REM ============================================================================
REM --- 1. Глобальный Node.js: стандартные пути (ПРИОРИТЕТ) ---
if exist "%ProgramFiles%\nodejs\node.exe" set "GLOBAL_NODE=%ProgramFiles%\nodejs"
if not defined GLOBAL_NODE if exist "%ProgramFiles(x86)%\nodejs\node.exe" set "GLOBAL_NODE=%ProgramFiles(x86)%\nodejs"
if not defined GLOBAL_NODE if exist "%REAL_LOCALAPPDATA%\Programs\nodejs\node.exe" set "GLOBAL_NODE=%REAL_LOCALAPPDATA%\Programs\nodejs"

REM --- 2. Глобальный Node.js: реестр (HKLM + WOW6432Node + HKCU) ---
if not defined GLOBAL_NODE (
    for /f "skip=2 tokens=1,2*" %%a in ('reg query "HKLM\SOFTWARE\Node.js" /v InstallPath 2^>nul') do (
        if "%%a"=="InstallPath" (
            if exist "%%c\node.exe" set "GLOBAL_NODE=%%c"
        )
    )
)
if not defined GLOBAL_NODE (
    for /f "skip=2 tokens=1,2*" %%a in ('reg query "HKLM\SOFTWARE\WOW6432Node\Node.js" /v InstallPath 2^>nul') do (
        if "%%a"=="InstallPath" (
            if exist "%%c\node.exe" set "GLOBAL_NODE=%%c"
        )
    )
)
if not defined GLOBAL_NODE (
    for /f "skip=2 tokens=1,2*" %%a in ('reg query "HKCU\SOFTWARE\Node.js" /v InstallPath 2^>nul') do (
        if "%%a"=="InstallPath" (
            if exist "%%c\node.exe" set "GLOBAL_NODE=%%c"
        )
    )
)

if defined GLOBAL_NODE (
    set "NODE_PATH=!GLOBAL_NODE!"
) else if exist "%NODE_DIR%\node.exe" (
    set "NODE_PATH=%NODE_DIR%"
)

REM ============================================================================
REM   ПОЛНАЯ ИЗОЛЯЦИЯ PATH — сразу, до любых операций!
REM   Node.js (если найден) — первым: глобальный в приоритете, иначе локальный
REM ============================================================================
if defined NODE_PATH (
    set "PATH=!NODE_PATH!;%HERMES_HOME%\bin;%ProgramFiles%\Git\cmd;%windir%\system32;%windir%;%windir%\System32\Wbem;%windir%\System32\WindowsPowerShell\v1.0"
) else (
    set "PATH=%HERMES_HOME%\bin;%ProgramFiles%\Git\cmd;%windir%\system32;%windir%;%windir%\System32\Wbem;%windir%\System32\WindowsPowerShell\v1.0"
)

REM ============================================================================
REM   Изоляция данных
REM ============================================================================
set "DATA_DIR=%ROOT_DIR%\data"
set "TEMP=%DATA_DIR%\temp"
set "TMP=%DATA_DIR%\temp"
set "APPDATA=%DATA_DIR%\appdata"
set "LOCALAPPDATA=%DATA_DIR%\localappdata"
set "HOME=%DATA_DIR%\home"
set "USERPROFILE=%DATA_DIR%\home"

if not exist "%DATA_DIR%" mkdir "%DATA_DIR%" 2>nul
if not exist "%TEMP%" mkdir "%TEMP%" 2>nul
if not exist "%APPDATA%" mkdir "%APPDATA%" 2>nul
if not exist "%LOCALAPPDATA%" mkdir "%LOCALAPPDATA%" 2>nul
if not exist "%HOME%" mkdir "%HOME%" 2>nul
if not exist "%USERPROFILE%" mkdir "%USERPROFILE%" 2>nul

REM ============================================================================
REM   Портативный userData Desktop (Electron)
REM   Electron на Windows берёт userData из %APPDATA%\Hermes через
REM   SHGetFolderPath, ИГНОРИРУЯ переменную APPDATA. Без явного оверрайда
REM   сборка пишет в реальный профиль (C:\Users\<user>\AppData\Roaming\Hermes)
REM   и перестаёт быть портативной. HERMES_DESKTOP_USER_DATA_DIR — штатный
REM   оверрайд Desktop (dist/electron-main.mjs: USER_DATA_OVERRIDE).
REM ============================================================================
if not defined HERMES_DESKTOP_USER_DATA_DIR set "HERMES_DESKTOP_USER_DATA_DIR=%HOME%\AppData\Roaming\Hermes"
if not exist "%HERMES_DESKTOP_USER_DATA_DIR%" mkdir "%HERMES_DESKTOP_USER_DATA_DIR%" 2>nul

REM ============================================================================
REM   Получение ESC
REM ============================================================================
for /f "delims=#" %%a in ('"prompt #$E# & echo on & for %%_ in (1) do rem"') do set "ESC=%%a"

REM ============================================================================
REM   Проверка Hermes.exe
REM ============================================================================
if not exist "%HERMES_EXE%" (
    echo   %ESC%[1;31m[ОШИБКА] Hermes.exe не найден...%ESC%[0m
    echo   %ESC%[33m       Ожидалось: %HERMES_EXE%%ESC%[0m
    echo   %ESC%[33m       Сначала запустите InstallOrUpdate-Desktop.bat%ESC%[0m
    pause
    exit /b 1
)

cls
echo.
echo  %ESC%[1;36m################################################################################%ESC%[0m
echo  %ESC%[1;36m##                                                                            ##%ESC%[0m
echo  %ESC%[1;36m##%ESC%[0m                 %ESC%[1;37mHermes Portable%ESC%[0m   —   %ESC%[1;33mDesktop App%ESC%[0m                          %ESC%[1;36m##%ESC%[0m
echo  %ESC%[1;36m##                                                                            ##%ESC%[0m
echo  %ESC%[1;36m################################################################################%ESC%[0m
echo.
echo   %ESC%[1;33mEXE:%ESC%[0m    %ESC%[2m%HERMES_EXE%%ESC%[0m
echo   %ESC%[1;33mDATA:%ESC%[0m   %ESC%[2m%DATA_DIR%%ESC%[0m
echo   %ESC%[1;33mTEMP:%ESC%[0m   %ESC%[2m%TEMP%%ESC%[0m
echo   %ESC%[1;33mAPP:%ESC%[0m    %ESC%[2m%APPDATA%%ESC%[0m
if defined GLOBAL_NODE (
    echo   %ESC%[1;33mNODE:%ESC%[0m   %ESC%[2m!GLOBAL_NODE! ^(глобальный^)%ESC%[0m
) else if defined NODE_PATH (
    echo   %ESC%[1;33mNODE:%ESC%[0m   %ESC%[2m!NODE_PATH! ^(локальный^)%ESC%[0m
) else (
    echo   %ESC%[1;33mNODE:%ESC%[0m   %ESC%[2mне найден ^(для запуска не требуется^)%ESC%[0m
)
echo.

echo  %ESC%[36m────────────────────────────────────────────────────────────────────────────────%ESC%[0m
echo   %ESC%[1;32mЗапуск Hermes Desktop...%ESC%[0m
echo  %ESC%[36m────────────────────────────────────────────────────────────────────────────────%ESC%[0m
echo.

REM ============================================================================
REM   Запуск Hermes с изолированным окружением
REM   CONSOLE=1 — через Start-Hermes-Desktop-Console.bat (логи при падении)
REM   CONSOLE=0 — прямой запуск без консоли (portable_start.ini)
REM ============================================================================
set "CONSOLE=0"
set "START_INI=%HERMES_HOME%\portable_start.ini"
if exist "%START_INI%" for /f "usebackq tokens=1,* delims==" %%a in ("%START_INI%") do (
    if /i "%%a"=="CONSOLE" set "CONSOLE=%%b"
)
set "REMOTE_HOST=127.0.0.1"
set "REMOTE_URL=http://127.0.0.1:9119"
set "REMOTE_TOKEN="
set "START_INI=%HERMES_HOME%\portable_start.ini"
if exist "%START_INI%" for /f "usebackq tokens=1,* delims==" %%a in ("%START_INI%") do (
    if /i "%%a"=="REMOTE_HOST" set "REMOTE_HOST=%%b"
    if /i "%%a"=="REMOTE_URL" set "REMOTE_URL=%%b"
    if /i "%%a"=="REMOTE_TOKEN" set "REMOTE_TOKEN=%%b"
)

REM ============================================================================
REM   Fallback токена для старых установок
REM   В portable_start.ini у них REMOTE_TOKEN пуст, но токен уже прописан
REM   окружению службы. Читаем его из Parameters\AppEnvironmentExtra (доступно
REM   без прав администратора). В ini не пишем — тогда смена токена в службе
REM   подхватится при следующем запуске без рассинхронизации.
REM ============================================================================
if not defined REMOTE_TOKEN (
    set "SERVICE_NAME="
    call "%SCRIPTS_DIR%\Find-Hermes-Service.bat" "%ROOT_DIR%" <nul
    if defined SERVICE_NAME (
        for /f "usebackq delims=" %%t in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\ps1\get-service-token.ps1" -ServiceName "!SERVICE_NAME!" 2^>nul`) do set "REMOTE_TOKEN=%%t"
        if defined REMOTE_TOKEN echo %ESC%[1;32m+%ESC%[0m Токен взят из окружения службы
    )
)
if /i not "!REMOTE_HOST!"=="127.0.0.1" (
    echo %ESC%[1;33m. %ESC%[0m Remote-режим: подключение через Settings -^> Gateway -^> Remote -^> Sign in.
    echo %ESC%[2m       Адрес: !REMOTE_HOST!%ESC%[0m
)

REM ============================================================================
REM   Авторизация Desktop у gateway (authMode)
REM   HERMES_DESKTOP_REMOTE_URL/_TOKEN больше НЕ выставляем: эта пара —
REM   env-маршрут resolveDesktopRemoteRoute, и он жёстко даёт authMode=token.
REM   С 1.0.3 gateway держит loopback за auth-гейтом (auth_required=true) и
REM   WS-апгрейд с ?token= отвергает — Desktop падал на boot с
REM   "the app token is invalid ... sign out and sign in again".
REM   Штатный режим — authMode=oauth: bearer из native-oauth-tokens.json,
REM   по нему Desktop минтит одноразовый ws-ticket. Bearer кладёт
REM   scripts\py\desktop_auth_repair.py (native PKCE + basic-провайдер).
REM ============================================================================
set "HERMES_DESKTOP_REMOTE_URL="
set "HERMES_DESKTOP_REMOTE_TOKEN="

REM ============================================================================
REM   Синхронизация connection.json (Desktop) с portable_start.ini
REM   URL не локальный → mode=remote (Desktop подключается к REMOTE_URL, Sign in)
REM   URL локальный   → mode=local (локальный backend)
REM   ВАЖНО: Electron/Chromium на Windows вычисляет userData как
REM   %USERPROFILE%\AppData\Roaming\<app>, ИГНОРИРУЯ переменную APPDATA.
REM   Поэтому основной путь — %USERPROFILE%\AppData\Roaming\Hermes,
REM   а %APPDATA%\Hermes передаём скрипту как дополнительный (страховка).
REM ============================================================================
set "PYTHON_EXE=%REPO_DIR%\venv\Scripts\python.exe"
set "PYTHONIOENCODING=utf-8"
set "UD_DIR=%USERPROFILE%\AppData\Roaming\Hermes"
if defined HERMES_DESKTOP_USER_DATA_DIR set "UD_DIR=%HERMES_DESKTOP_USER_DATA_DIR%"
if exist "%PYTHON_EXE%" (
    "%PYTHON_EXE%" "%SCRIPTS_DIR%\py\set_desktop_connection.py" "%UD_DIR%" "!REMOTE_URL!" "!REMOTE_HOST!" "%APPDATA%\Hermes" >nul 2>&1
)

REM ============================================================================
REM   Восстановление авторизации Desktop (bearer + authMode=oauth)
REM   Идемпотентно: живой сохранённый bearer не трогается, просроченный
REM   обновляется refresh-токеном, без токена выполняется native-вход
REM   (логин/пароль basic-провайдера из config.yaml). Gateway недоступен —
REM   тихо пропускаем: Desktop сам покажет ошибку подключения.
REM ============================================================================
if exist "%PYTHON_EXE%" if exist "%SCRIPTS_DIR%\py\desktop_auth_repair.py" (
    "%PYTHON_EXE%" "%SCRIPTS_DIR%\py\desktop_auth_repair.py" "!UD_DIR!" "%HERMES_HOME%" "!REMOTE_URL!"
    if errorlevel 3 (
        echo   %ESC%[1;33m!%ESC%[0m Авторизация Desktop не восстановлена: нет кредов basic-провайдера.
        echo   %ESC%[2m  Задайте dashboard.basic_auth в config.yaml или env HERMES_DASHBOARD_BASIC_USER/_PASSWORD.%ESC%[0m
    )
)

REM ============================================================================
REM   ПРЕДОХРАНИТЕЛЬ: пустышки + маркер песочницы Chromium
REM   Пустышка — процесс Hermes.exe НАШЕГО профиля, живущий БЕЗ окна: он держит
REM   single-instance lock, поэтому новый старт молча умирает, а два таких
REM   старта подряд приложение читает как boot-loop и залипает в режиме
REM   --no-sandbox (окно после этого не появляется вообще). Гвард снимает
REM   пустышки, сбрасывает отравленный маркер, а при живом окне поднимает его
REM   и отменяет лишний запуск (exit 10). Файл: scripts\ps1\guard-hermes-desktop.ps1
REM ============================================================================
if not exist "%SCRIPTS_DIR%\ps1\guard-hermes-desktop.ps1" goto :guard_done
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\ps1\guard-hermes-desktop.ps1" -RootDir "%ROOT_DIR%" -UserDataDir "!UD_DIR!"
if errorlevel 10 (
    echo.
    echo   %ESC%[1;33m! Hermes уже запущен — второе окно не появится ^(single-instance^).%ESC%[0m
    echo   %ESC%[2m  Окно поднято на передний план. Закройте текущий Hermes и запустите снова.%ESC%[0m
    echo.
    REM Пауза 5 с без timeout — timeout падает при перенаправленном вводе
    ping -n 6 127.0.0.1 >nul 2>&1
    exit /b 0
)
:guard_done

if "!CONSOLE!"=="1" (
    start /min "Hermes Desktop Console" cmd /c "%SCRIPTS_DIR%\Start-Hermes-Desktop-Console.bat"
) else (
    cd /d "%HOME%"
    powershell -NoProfile -Command "Start-Process -FilePath '%HERMES_EXE%' -WorkingDirectory '%HOME%'"
)

echo   %ESC%[1;32mHermes Desktop запущен%ESC%[0m
echo   %ESC%[1;32mОкно закроется через 3 секунды...%ESC%[0m
timeout /t 3 /nobreak >nul
exit /b 0