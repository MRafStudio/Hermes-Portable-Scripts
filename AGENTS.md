# AGENTS.md — Hermes-Portable-Scripts (инструкции для агента)

Портативная установка Hermes Agent + вспомогательные службы (HeadRoom, Llama,
Messenger Gateway) через `.bat`-скрипты в `scripts\`.

## Критичные правила (наступали на грабли — НЕ повторять!)

### .bat и кодировки (Windows)
- Любой `.bat`/`.cmd`/`.iss` — СТРОГО CRLF. `write_file` пишет LF → после правки
  `.bat` ОБЯЗАТЕЛЬНО нормализовать CRLF (python: `d.replace(b'\r\n',b'\n').replace(b'\n',b'\r\n')`).
  Иначе cmd ломается ('... is not recognized').
- НЕ редактировать `.bat` через `patch`, если внутри строки есть Windows-пути с
  `\a`, `\r`, `\n` (в `\app`, `\release`, `\resources`): patch-механизм может
  интерпретировать их как управляющие символы и порвать путь на несколько строк.
  Для таких правок — переписывать блок целиком через отдельный python-скрипт
  (raw-строки) и проверять результат построчно.
- **НЕ править `.bat` через heredoc** (`python - <<'EOF'`): экранирование искажается
  (двойные бэкслеши становятся одинарными, а `\r`, `\v` внутри путей превращаются в
  управляющие символы CR/VT), пути рвутся, файл ломается — и это не видно до запуска.
  Единственно верный путь: создать фиксер отдельным файлом через `write_file`, затем
  запустить `python <файл>`. В фиксере: перевод строки — `NL = chr(13)+chr(10)`,
  бэкслеш — `BS = chr(92)`; после правки проверить «одиночные CR» и VT-символ.

### Скиллы: канон в scripts\skills, рабочая копия в data\hermes\skills
- Любой скилл проекта правится в **двух местах**: `scripts\skills\...` (канон, живёт на
  диске и в своём SCM — **в Git этой репы не идёт**, см. `.gitignore`) и
  `data\hermes\skills\...` (рабочая копия Hermes). Деплой идёт только в одну сторону:
  `InstallOrUpdate-Desktop.bat` / `InstallOrUpdate-Web.bat` (robocopy /E /XO) копируют
  `scripts\skills` → `data\hermes\skills`, обратно — никогда. Правишь только рабочую копию —
  после переустановки правка исчезнет.
- Скилл русификации: `scripts\skills\localization\hermes-portable-ru-locale\SKILL.md`.

### Обновление наших скриптов: fetch + reset, а НЕ pull
- `scripts\Update-Scripts.bat` - краткая синхронизация только наших скриптов: `git fetch origin main` →
  сравнить HEAD с `origin/main` → при расхождении сохранить локальные правки (патч в `data\backup\`
  + ветка `autostash-<дата>`) → `git reset --hard origin/main`.
- Коды выхода: `0` = уже актуально, `1` = ошибка (сеть/креды, идём дальше с текущими скриптами),
  `10` = обновились → **вызывающий скрипт обязан перезапуститься** (`start "" "%~f0" %*`), иначе
  дальше выполняется старый код из памяти.
- `InstallOrUpdate-Desktop.bat` и `InstallOrUpdate-Web.bat` вызывают его ШАГОМ 0 (до установки Hermes).
- **`git pull` для наших скриптов не используем:** после переписывания истории (вынос скиллов и личного
  из репы) pull даёт «ahead 523 / behind 531» и конфликты. Только `fetch` + `reset --hard origin/main`.

### Node.js / npm / pnpm: глобальный в приоритете, версия важнее происхождения
- `Find-Node-Toolchain.bat` - единая точка выбора. Node: **глобальный (если major >= 26)** →
  портативный `tools\node-*` (версия численно) → `<HERMES_HOME>\node` → глобальный устаревший
  с флагом `NODE_TOO_OLD=1`.
- pnpm: pnpm из PATH версии ровно `PNPM_EXPECTED` (12.15.0) → `tools\pnpm-<нужной>` → любой
  `tools\pnpm-*` → любой из PATH с флагом `PNPM_VER_MISMATCH=1`. Версия важнее происхождения:
  пин `pm/lock.json` ломает сборку при расхождении.
- `InstallOrUpdate-NodeJS.bat` проверяет ВЕРСИЮ глобального: устарел (< 26) → **громкое предупреждение**
  и предложение обновить глобальный (winget → MSI 26.12.1 через UAC), при отказе/неудаче - портативная.
  Тихих обновлений не делаем: пользователь должен видеть, что меняется на его машине.
- Портативные `tools\node-*` и `tools\pnpm-*` ставит родной `install.ps1` Hermes, НЕ наши скрипты.
- Подробности и грабли (поиск winget, экранирование в `for /f`) - `NODE-TOOLCHAIN.md`.
- **Русификация — схема A** (апстрим-база + наш слой `ru-layer.ts`): апстрим сам держит
  `ru` (регистрация, плюрализация, модули), мы держим только то, чего у него нет.
  Полный разбор и инструменты — `RU-WORKFLOW.md`; цикл — `python scripts\py\ru_workflow.py`.
  Эталоны `scripts\en-locale\` (en + модули) и `scripts\upstream-locale\` — генерируемые, вне Git.
  НЕ возвращать удалённое: `patch_types/languages/catalog.ps1`, `i18n_mirror*.py`,
  `compare_i18n_keys.py` (читал только `en.ts` и врал: ~500 ключей живут в модулях `en_*.ts`).

### Службы через NSSM (установка/удаление/запуск)
- **После `nssm install` ОБЯЗАТЕЛЬНО `nssm start "<имя>"`** — иначе служба стоит
  `Automatic`, но стартует ТОЛЬКО при загрузке Windows, а «сейчас» не поднимется.
  (Реальный косяк: HermesMessengerGateway установилась, но не запустилась сразу.)
- **При удалении: СНАЧАЛА `nssm stop "<имя>"`, ПОТОМ `nssm remove`**. Некорректно
  сносить работающую службу без остановки.
- **Имена служб с пробелами/скобками** (`HermesGateway (D:_NEURO_Hermes)`) могут
  падать в `nssm start` / `Start-Service` с «OpenService: 2 / не найдена», хотя
  `Get-Service` их видит. Надёжный пуск из не-админского контекста:
  `powershell -NoProfile -Command "Start-Process powershell -Verb RunAs ... Start-Service '<имя>'"`.
- Hermes-службы ставятся/снимаются/перезапускаются ПАРАМИ (один инстанс = 2 службы):
  - `HermesGateway (%ROOT_DIR:\=_%)` — dashboard (`hermes dashboard --host --port --skip-build`)
  - `HermesMessengerGateway (%ROOT_DIR:\=_%)` — единый шлюз ВСЕХ платформ-мессенджеров
    (`hermes gateway run --replace`). VK/Telegram/ntfy — это плагины, gateway видит их сам
    из конфига, НЕ «зашиваются» в службу. Обе `SERVICE_AUTO_START`, тот же изолированный env.
- Файлы, управляющие службами: `Install-Hermes-Service.bat`, `Remove-Hermes-Service.bat`,
  `Restart-Hermes-Service.bat`. Установка службы = `InstallOrUpdate.bat → [4]`.

### Изолированное окружение служб
Службам Hermes задаётся изолированный env (иначе не найдут свои данные):
`HERMES_HOME`, `HOME`, `USERPROFILE`, `APPDATA`, `LOCALAPPDATA`, `MEMOS_HOME`,
`TEMP`, `PYTHONIOENCODING=utf-8`. AppDirectory = `%HERMES_HOME%`.

### web_dist (dashboard-служба)
`hermes dashboard` ищет web UI ТОЛЬКО в `hermes-agent\hermes_cli\web_dist\index.html`.
При запущенной Desktop-сборке его нет → НЕ падать с ошибкой, а копировать готовый
dist из `apps\desktop\release\win-unpacked\resources\app.asar.unpacked\dist\`
в `hermes_cli\web_dist\`. Обе проверки (ранняя и в установке) должны это делать.

### VK WorkSpace плагин
- Репозиторий плагина: `MRafStudio/hermes-vk-workspace` (клон для разработки на диске E:,
  НО установка идёт С GitHub, не с E:!). Скрипт `InstallOrUpdate-VkWorkspace.bat` качает
  zip codeload (`/zip/refs/heads/main`), распаковывает `plugin\` (3 файла: adapter.py,
  plugin.yaml, __init__.py) в `data\hermes\plugins\vk_workspace\`, запрашивает и проверяет
  токен бота (через `self/get`), включает плагин, предлагает приватность (allowlist).
- Службу шлюза этот скрипт НЕ трогает — она живёт вместе со службой Hermes.

### Gortex — граф кода (MCP)
- Gortex (zzet/gortex) — локальный движок кодового интеллекта: индексирует репозитории
  в граф (SQLite), отдаёт через CLI / MCP. exe в `data\tools\gortex\`, индекс/конфиг —
  в `data\home\.gortex\` (изоляция через HOME/USERPROFILE). MCP-запись — `mcp_servers.gortex`
  в `config.yaml` (команда `gortex.exe mcp`, env задаёт HOME и USERPROFILE явно!).
- Инструменты gortex в тулсете модели — `mcp_gortex_*` (`query_symbol`, `query_callers`,
  `query_dependents`, `repos`, `status`, `analyze`, `track`). Для навигации по коду (где
  символ, кто вызывает, что сломается при изменении) — СНАЧАЛА `mcp_gortex_*`, а не grep.
- Список проиндексированных репо модель узнаёт сама вызовом `mcp_gortex_repos` — в графе
  сейчас RadNET (`E:\11.R-Keeper\3.RadNET`) и CashBOX (`E:\11.R-Keeper\1.CASHBOX`).
  Новый репо добавляет человек или агент: `gortex track <путь>` / плагины [5]→[2].
- Демон — ПО ТРЕБОВАНИЮ, не служба: после перезагрузки ПК не запущен, поднимается сам при
  первом обращении MCP. Установка/обновление — `InstallOrUpdate-Gortex.bat` (пункт [5]
  в «Расширения и плагины»); SHA256 сверяется с digest релиза через GitHub API.
- Скилл с полными командами и граблями: `gortex` (грузится по триггеру).

