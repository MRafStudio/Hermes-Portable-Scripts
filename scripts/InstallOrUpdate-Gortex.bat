@REM scripts\InstallOrUpdate-Gortex.bat — Gortex: граф кода для AI-агента
@REM
@REM Gortex (zzet/gortex) — движок кодового интеллекта (single binary, Go).
@REM Индексирует репозитории в граф (SQLite), отдаёт через CLI / MCP / HTTP.
@REM Портативно: exe в data\tools\gortex\, конфиг и индекс — в data\home\.gortex\
@REM (изоляция бесплатна: HOME/USERPROFILE процесса уже указывают в data\home).
@REM
@REM Демон — ПО ТРЕБОВАНИЮ, не служба (в отличие от VK WorkSpace): поднимается
@REM здесь или авто-стартует из MCP-записи при первом обращении. После перезагрузки
@REM ПК gortex просто не запущен, пока агент впервые не спросит граф — это нормально.
@REM
@REM Источник — GitHub zzet/gortex (release asset gortex_windows_amd64.zip).
@REM SHA256 сверяется с официальным digest через GitHub API (release notes обрезаны).
@REM
@REM Меню:
@REM   [1] Установить/Обновить Gortex (скачать + SHA256 + распаковать + демон + MCP)
@REM   [2] Добавить репозиторий в граф (gortex track <путь>)
@REM   [3] Показать статус графа (демон, репозитории, узлы/рёбра)
@REM   [4] Перезапустить демон
@REM   [0] Назад
@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

title Gortex — граф кода

REM ============================================================================
REM   Корректное определение путей
REM ============================================================================
set "SCRIPTS_DIR=%~dp0"
if "%SCRIPTS_DIR:~-1%"=="\" set "SCRIPTS_DIR=%SCRIPTS_DIR:~0,-1%"

for %%F in ("%SCRIPTS_DIR%\..") do set "ROOT_DIR=%%~fF"

set "HERMES_HOME=%ROOT_DIR%\data\hermes"
set "DATA_DIR=%ROOT_DIR%\data"
set "GORTEX_DIR=%DATA_DIR%\tools\gortex"
set "GORTEX_EXE=%GORTEX_DIR%\gortex.exe"
set "CONFIG_YAML=%HERMES_HOME%\config.yaml"
set "HOME_DIR=%DATA_DIR%\home"
set "PY=%HERMES_HOME%\hermes-agent\venv\Scripts\python.exe"
set "PYHELPER=%SCRIPTS_DIR%\py\gortex_config.py"
set "GH_API=https://api.github.com/repos/zzet/gortex/releases/latest"
set "GH_ZIP_URL=https://github.com/zzet/gortex/releases/latest/download/gortex_windows_amd64.zip"

REM ============================================================================
REM   Изоляция данных
REM ============================================================================
set "TEMP=%DATA_DIR%\temp"
set "TMP=%DATA_DIR%\temp"
set "APPDATA=%DATA_DIR%\appdata"
set "LOCALAPPDATA=%DATA_DIR%\localappdata"
set "HOME=%DATA_DIR%\home"
set "USERPROFILE=%DATA_DIR%\home"

if not exist "%DATA_DIR%" mkdir "%DATA_DIR%" 2>nul
if not exist "%TEMP%" mkdir "%TEMP%" 2>nul
if not exist "%GORTEX_DIR%" mkdir "%GORTEX_DIR%" 2>nul

REM ============================================================================
REM   Получение ESC (стандартный трюк, без PowerShell)
REM ============================================================================
for /f "delims=#" %%a in ('"prompt #$E# & echo on & for %%_ in (1) do rem"') do set "ESC=%%a"

REM ============================================================================
REM   Статус Gortex
REM ============================================================================
:status
set "GORTEX_INSTALLED=0"
set "GORTEX_VER=?"
if exist "%GORTEX_EXE%" (
    set "GORTEX_INSTALLED=1"
    for /f "delims=" %%v in ('"%GORTEX_EXE%" version 2^>nul') do if "!GORTEX_VER!"=="?" set "GORTEX_VER=%%v"
)

set "GORTEX_DAEMON=0"
if exist "%GORTEX_EXE%" (
    "%GORTEX_EXE%" daemon status >nul 2>&1
    if !errorlevel! equ 0 set "GORTEX_DAEMON=1"
)

set "GORTEX_MCP=0"
if exist "%PY%" if exist "%PYHELPER%" (
    "%PY%" "%PYHELPER%" mcp-enabled "%CONFIG_YAML%" >nul 2>&1
    if !errorlevel! equ 0 set "GORTEX_MCP=1"
)

:menu
cls
echo.
echo  %ESC%[1;36m################################################################################%ESC%[0m
echo  %ESC%[1;36m##                                                                            ##%ESC%[0m
echo  %ESC%[1;36m##%ESC%[0m %ESC%[1;37m                       Gortex%ESC%[0m — %ESC%[1;33mграф кода для AI-агента%ESC%[0m                   %ESC%[1;36m##%ESC%[0m
echo  %ESC%[1;36m##                                                                            ##%ESC%[0m
echo  %ESC%[1;36m################################################################################%ESC%[0m
echo.
if !GORTEX_INSTALLED! equ 1 (
    echo   %ESC%[1;32m+ %ESC%[0m Gortex %ESC%[2m^(!GORTEX_VER!^)%ESC%[0m — установлен в %GORTEX_DIR%
) else (
    echo   %ESC%[1;33m. %ESC%[0m Gortex — не установлен
)
if !GORTEX_DAEMON! equ 1 (
    echo   %ESC%[1;32m+ %ESC%[0m Демон — запущен ^(индекс в %HOME_DIR%\.gortex^)
) else (
    echo   %ESC%[1;33m. %ESC%[0m Демон — не запущен
)
if !GORTEX_MCP! equ 1 (
    echo   %ESC%[1;32m+ %ESC%[0m MCP — прописан в config.yaml ^(mcp_servers.gortex^)
) else (
    echo   %ESC%[1;33m. %ESC%[0m MCP — не прописан в config.yaml
)
echo.
echo   %ESC%[2mИсточник: GitHub zzet/gortex ^(release asset gortex_windows_amd64.zip^)%ESC%[0m
echo   %ESC%[2mДемон — по требованию, не служба: после перезагрузки ПК просто не запущен%ESC%[0m
echo.
echo   %ESC%[1;37m[1]%ESC%[0m %ESC%[1mУстановить/Обновить Gortex%ESC%[0m
echo       %ESC%[2mСкачать + SHA256 + распаковать + поднять демон + прописать MCP%ESC%[0m
echo.
echo   %ESC%[1;37m[2]%ESC%[0m %ESC%[1mДобавить репозиторий в граф%ESC%[0m
echo       %ESC%[2mgortex track ^<путь^> ^(например E:\11.R-Keeper\3.RadNET^)%ESC%[0m
echo.
echo   %ESC%[1;37m[3]%ESC%[0m %ESC%[1mПоказать статус графа%ESC%[0m
echo       %ESC%[2mДемон, отслеживаемые репозитории, узлы/рёбра%ESC%[0m
echo.
echo   %ESC%[1;37m[4]%ESC%[0m %ESC%[1mПерезапустить демон%ESC%[0m
echo       %ESC%[2mstop + start —detach ^(репозитории сохраняются^)%ESC%[0m
echo.
echo   %ESC%[1;37m[0]%ESC%[0m %ESC%[1mНазад в меню плагинов%ESC%[0m
echo.
set "choice="
set /p "choice=%ESC%[33mВыберите действие (0-4): %ESC%[0m"
set "choice=%choice: =%"

if "%choice%"=="0" exit /b 0
if "%choice%"=="1" goto do_install
if "%choice%"=="2" goto do_track
if "%choice%"=="3" goto do_status
if "%choice%"=="4" goto do_restart
goto menu

REM ============================================================================
REM   [1] Установка / обновление Gortex
REM ============================================================================
:do_install
if not exist "%PY%" (
    echo   %ESC%[1;31m[ОШИБКА] Python не найден: %PY%%ESC%[0m
    pause
    goto status
)
if not exist "%PYHELPER%" (
    echo   %ESC%[1;31m[ОШИБКА] Хелпер не найден: %PYHELPER%%ESC%[0m
    pause
    goto status
)

echo.
echo   %ESC%[1;33m-%ESC%[0m Скачиваю gortex_windows_amd64.zip с GitHub...
set "GORTEX_ZIP=%TEMP%\gortex_windows_amd64.zip"
set "GORTEX_REL=%TEMP%\gortex_release.json"
if exist "%GORTEX_ZIP%" del "%GORTEX_ZIP%" 2>nul
if exist "%GORTEX_REL%" del "%GORTEX_REL%" 2>nul
call :download "%GH_ZIP_URL%" "%GORTEX_ZIP%" "gortex_windows_amd64.zip"
if errorlevel 1 goto install_fail
call :download "%GH_API%" "%GORTEX_REL%" "release.json (для SHA256)"
if errorlevel 1 goto install_fail

echo   %ESC%[1;33m-%ESC%[0m Сверяю SHA256 с официальным digest релиза...
"%PY%" "%PYHELPER%" verify-sha "%GORTEX_ZIP%" "%GORTEX_REL%"
if errorlevel 1 (
    echo   %ESC%[1;31m[ОШИБКА] SHA256 не совпал. Загрузка отменена.%ESC%[0m
    goto install_fail
)

echo   %ESC%[1;33m-%ESC%[0m Распаковка в %GORTEX_DIR% ...
if not exist "%GORTEX_DIR%" mkdir "%GORTEX_DIR%" 2>nul
call :unzip "%GORTEX_ZIP%" "%GORTEX_DIR%"
if errorlevel 1 goto install_fail
if not exist "%GORTEX_EXE%" (
    echo   %ESC%[1;31m[ОШИБКА] gortex.exe не найден после распаковки.%ESC%[0m
    goto install_fail
)

echo   %ESC%[1;33m-%ESC%[0m Поднимаю демон...
"%GORTEX_EXE%" daemon status >nul 2>&1
if !errorlevel! equ 0 (
    echo   %ESC%[1;32m+%ESC%[0m Демон уже запущен.
) else (
    "%GORTEX_EXE%" daemon start --detach >nul 2>&1
    if !errorlevel! equ 0 (
        echo   %ESC%[1;32m+%ESC%[0m Демон запущен.
    ) else (
        echo   %ESC%[1;33m. %ESC%[0m Демон не запустился — стартует сам при первом обращении MCP.
    )
)

echo   %ESC%[1;33m-%ESC%[0m Прописываю MCP в config.yaml...
"%PY%" "%PYHELPER%" ensure-mcp "%CONFIG_YAML%" "%GORTEX_EXE%" "%HOME_DIR%"
if !errorlevel! equ 0 (
    echo   %ESC%[1;32m+%ESC%[0m MCP-запись mcp_servers.gortex добавлена/обновлена.
) else (
    echo   %ESC%[1;31m[ОШИБКА] Не удалось прописать MCP.%ESC%[0m
)

if exist "%GORTEX_ZIP%" del "%GORTEX_ZIP%" 2>nul
if exist "%GORTEX_REL%" del "%GORTEX_REL%" 2>nul

echo.
echo   %ESC%[1;32m+%ESC%[0m Gortex установлен и подключён.
echo.
echo   %ESC%[1;33mДалее:%ESC%[0m
echo     - MCP-инструменты gortex появятся в НОВОЙ сессии Hermes
echo       ^(открытая сессия их не увидит — это штатно^).
echo     - Добавьте репозитории в граф: [2] Добавить репозиторий.
echo     - Проверить: [3] Показать статус графа.
echo.
pause
goto status

:install_fail
echo   %ESC%[1;31m[ОШИБКА] Установка Gortex прервана.%ESC%[0m
if exist "%GORTEX_ZIP%" del "%GORTEX_ZIP%" 2>nul
if exist "%GORTEX_REL%" del "%GORTEX_REL%" 2>nul
pause
goto status

REM ============================================================================
REM   [2] Добавить репозиторий в граф
REM ============================================================================
:do_track
if not exist "%GORTEX_EXE%" (
    echo   %ESC%[1;31m[ОШИБКА] Gortex не установлен. Сначала [1] Установить/Обновить.%ESC%[0m
    pause
    goto status
)
"%GORTEX_EXE%" daemon status >nul 2>&1
if not !errorlevel! equ 0 (
    echo   %ESC%[1;33m-%ESC%[0m Демон не запущен — поднимаю...
    "%GORTEX_EXE%" daemon start --detach >nul 2>&1
)
echo.
echo   %ESC%[1;33mВведите полный путь к репозиторию:%ESC%[0m
echo   %ESC%[2mНапример: E:\11.R-Keeper\3.RadNET  или  E:\11.R-Keeper\1.CASHBOX%ESC%[0m
set "REPO_PATH="
set /p "REPO_PATH=%ESC%[1mПуть: %ESC%[0m"
set "REPO_PATH=!REPO_PATH: =!"
if "!REPO_PATH!"=="" (
    echo   %ESC%[1;31m[ОШИБКА] Путь не введён.%ESC%[0m
    pause
    goto status
)
echo.
"%GORTEX_EXE%" track "!REPO_PATH!"
echo.
echo   %ESC%[1;33m-%ESC%[0m Текущие репозитории:
"%GORTEX_EXE%" repos
echo.
pause
goto status

REM ============================================================================
REM   [3] Показать статус графа
REM ============================================================================
:do_status
if not exist "%GORTEX_EXE%" (
    echo   %ESC%[1;31m[ОШИБКА] Gortex не установлен. Сначала [1] Установить/Обновить.%ESC%[0m
    pause
    goto status
)
echo.
echo   %ESC%[1;36m────────────────────────────────────────────────────────────────────────%ESC%[0m
echo   %ESC%[1;33mДемон:%ESC%[0m
"%GORTEX_EXE%" daemon status 2>&1 | findstr /c:"pid" /c:"uptime" /c:"state" /c:"memory"
echo.
echo   %ESC%[1;33mРепозитории и объём графа:%ESC%[0m
"%GORTEX_EXE%" status 2>&1
echo.
echo   %ESC%[1;33mТаблица репозиториев:%ESC%[0m
"%GORTEX_EXE%" repos 2>&1
echo   %ESC%[1;36m────────────────────────────────────────────────────────────────────────%ESC%[0m
echo.
pause
goto status

REM ============================================================================
REM   [4] Перезапустить демон
REM ============================================================================
:do_restart
if not exist "%GORTEX_EXE%" (
    echo   %ESC%[1;31m[ОШИБКА] Gortex не установлен. Сначала [1] Установить/Обновить.%ESC%[0m
    pause
    goto status
)
echo.
echo   %ESC%[1;33m-%ESC%[0m Останавливаю демон...
"%GORTEX_EXE%" daemon stop >nul 2>&1
echo   %ESC%[1;33m-%ESC%[0m Запускаю заново...
"%GORTEX_EXE%" daemon start --detach 2>&1
echo   %ESC%[1;32m+%ESC%[0m Готово. Репозитории сохранены.
echo.
pause
goto status

REM ============================================================================
REM   :download URL FILE NAME — скачивание: напрямую -> прокси 10809 -> PowerShell
REM ============================================================================
:download
set "DL_URL=%~1"
set "DL_FILE=%~2"
set "DL_NAME=%~3"
if exist "%DL_FILE%" del "%DL_FILE%" 2>nul
set "CURL="
if exist "%SYSTEMROOT%\System32\curl.exe" set "CURL=%SYSTEMROOT%\System32\curl.exe"
if not defined CURL for /f "delims=" %%c in ('where curl 2^>nul') do if not defined CURL set "CURL=%%c"
echo   %ESC%[2m  Загрузка %DL_NAME% ...%ESC%[0m
"%CURL%" -L --fail --ssl-no-revoke --noproxy "*" -C - -o "%DL_FILE%" "%DL_URL%"
if not exist "%DL_FILE%" (
    echo   %ESC%[1;33m  Напрямую не вышло - пробуем через прокси 10809...%ESC%[0m
    "%CURL%" -L --fail --ssl-no-revoke -x "http://127.0.0.1:10809" -C - --retry 8 --retry-delay 3 --retry-all-errors -o "%DL_FILE%" "%DL_URL%"
)
if not exist "%DL_FILE%" (
    echo   %ESC%[1;33m  Прокси не помог - переключение на PowerShell...%ESC%[0m
    powershell -NoProfile -NonInteractive -Command "[Net.ServicePointManager]::SecurityProtocol = 'Tls12'; try { Invoke-WebRequest -Uri '%DL_URL%' -OutFile '%DL_FILE%' -UseBasicParsing -TimeoutSec 600 } catch { exit 1 }"
)
if not exist "%DL_FILE%" (
    echo   %ESC%[1;31m[ОШИБКА] Загрузка не удалась: %DL_NAME%%ESC%[0m
    echo   %ESC%[33mURL: %DL_URL%%ESC%[0m
    exit /b 1
)
echo   %ESC%[1;32m  OK: %DL_NAME%%ESC%[0m
exit /b 0

REM ============================================================================
REM   :unzip FILE DIR — 7z (если найден) -> иначе PowerShell Expand-Archive
REM ============================================================================
:unzip
set "SEVENZIP="
if exist "%ProgramFiles%\7-Zip\7z.exe" set "SEVENZIP=%ProgramFiles%\7-Zip\7z.exe"
if not defined SEVENZIP if exist "%ProgramFiles(x86)%\7-Zip\7z.exe" set "SEVENZIP=%ProgramFiles(x86)%\7-Zip\7z.exe"
if defined SEVENZIP (
    "%SEVENZIP%" x -y -o"%~2" "%~1" >nul 2>&1
    if not errorlevel 1 exit /b 0
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "Expand-Archive -LiteralPath '%~1' -DestinationPath '%~2' -Force"
exit /b 0
