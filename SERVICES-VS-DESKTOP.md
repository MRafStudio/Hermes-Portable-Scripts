# Службы Hermes под LocalSystem отбирают профиль у Desktop

## Симптом

После перезапуска службы шлюза Hermes Desktop перестаёт видеть проекты (и вообще почти
все данные): сайдбар пуст, «групп проектов нет». Чат при этом может работать.

## Что реально происходит

1. Службы NSSM `HermesGateway (D:_NEURO_Hermes)` (dashboard) и
   `HermesMessengerGateway (D:_NEURO_Hermes)` (`hermes gateway run --replace`)
   ставятся с учёткой **LocalSystem** — `Install-Hermes-Service.bat` не задаёт
   `nssm set <svc> ObjectName`, значит nssm берёт LocalSystem по умолчанию.
2. Процессы служб живут в **session 0**, Desktop — в интерактивной сессии пользователя (session 1).
3. Шлюз-служба становится **владельцем профиля** `default` и держит private control pipe,
   созданный от LocalSystem.
4. Desktop при старте пытается поднять свой локальный бэкенд («This device» = forced-local
   дочерний процесс). Discovery находит владельца профиля, идёт в control pipe за
   session-ticket и получает отказ по правам → `Gateway inaccessible (authorization)`.
5. Следствие: КАЖДЫЙ запрос renderer'а падает — `GET /api/skills`, `/api/tools/toolsets`,
   `/api/hermes/update/check`, проекты и т.д. В `data\hermes\logs\desktop.log` —
   тысячи повторов «Hermes backend for profile "default" (forced-local) failed to start».

Данные при этом целы: `data\hermes\projects.db` содержит все проекты, `state.db` — сессии.

## Как проверить (быстро, без правок)

```bash
# из интерактивной сессии пользователя
cd D:/NEURO/Hermes/data/hermes/hermes-agent
HERMES_HOME=D:/NEURO/Hermes/data/hermes ./venv/Scripts/python.exe -c "
import os; os.environ['HERMES_HOME']=r'D:\NEURO\Hermes\data\hermes'
from hermes_constants import get_hermes_home
from hermes_cli import gateway_runtime as rt
r=rt.discover_gateway_endpoint(get_hermes_home(), timeout=5)
print(r.state, r.reason_code, r.endpoint)"
```

- от пользователя: `inaccessible authorization endpoint=None` ← сломано;
- из-под владельца (LocalSystem, session 0): `ready ... endpoint=GatewayEndpoint(...)`
  ← шлюз живой, дело только в правах/учётке.

Дополнительно: `powershell -c "Get-CimInstance Win32_Process -Filter 'ProcessId=<pid шлюза>' | select SessionId"`
даёт 0, а у `Hermes.exe` — 1.

## Крах варианта «просто сменить учётку» (проверено 14.12.2026)

Перевод обеих служб на `.\rafst` (`nssm set <svc> ObjectName ".\rafst" "<пароль>"`) прошёл
успешно — службы поднялись и работали под rafst, но Desktop НЕ ожил. Ошибка сменилась:

```
Gateway inaccessible (gateway_other_session). The running gateway (PID 8180) runs in
another Windows logon session (session 0), which the interactive Desktop cannot reach.
```

Вывод: дело не в SID пользователя, а в **сессии Windows**. Служба (NSSM, LocalSystem или
пользовательская) всегда живёт в session 0, а Desktop — в интерактивной session 1, и Hermes
намеренно отказывает в подключении между сессиями. Значит шлюз для Desktop ОБЯЗАН работать
в сессии пользователя, а не службой.

## Правильный путь

1. Снять/отключить NSSM-службу шлюза (`HermesMessengerGateway`), чтобы она не владела профилем.
2. Поднять шлюз в сессии пользователя: либо Desktop сам (он это умеет — «forced-local»),
   либо штатная задача `hermes gateway install` (Scheduled Task «at log on», /it, учётка rafst).
3. Проверить: `discover_gateway_endpoint` из сессии пользователя → `ready`.

## Что было на самом деле (итог 14.12.2026)

Раф прав: Hermes задуман как сервер-демон + Desktop-клиент. Сломались не «сессии», а два
конкретных факта:

1. **Служба `HermesMessengerGateway` (NSSM, session 0) владела профилем.** Desktop в
   интерактивной session 1 приходил в control pipe и получал отказ — сначала
   `authorization`, после перевода службы на `.\rafst` — `gateway_other_session`.
   Локальный режим Desktop («This device») требует шлюз В СВОЕЙ сессии; служба так не может.
   Для серверной схемы Desktop обязан подключаться к службе как к **remote-соединению по URL**,
   а не как «This device».
2. **Застрявший `gateway.lock`.** Остановленный шлюз ушёл в `draining` (держала cron-задача),
   умер, но `gateway.lock`/`gateway_state.json` остались с его PID. Новые шлюзы падали:
   `A gateway is already running (PID 8180)` → Desktop писал `Gateway inaccessible (runtime_exited)`.

Починка, которая сработала: снять NSSM-службу шлюза (`sc config ... start= disabled` + `nssm stop`),
удалить `gateway.lock` и `gateway_state.json` (бэкап в `cache/scratch/lock-bak/`). Desktop сам
поднял шлюз в своей сессии: `[fleet-roster] local: connection recovered`, `discover_gateway_endpoint`
из сессии пользователя → `ready`, `hermes project list` отдаёт проекты, платформы
`vk_workspace` и `gatherthread` поднялись в этом же шлюзе.

⚠️ Осиротевшая агентская сессия живёт и работает даже после смерти своего шлюза — «я работаю,
значит шлюз есть» неверно. Проверять надо `gateway.pid`/`gateway_state.json` и порт api_origin.

## Как вернуть службу 24/7 без конфликта

Служба держит шлюз 24/7 (мессенджеры, cron), Desktop подключается к ней **как клиент по URL**
(remote connection, вход по `/auth/password-login`), а НЕ локальным «This device».
Порядок: включить службу (`sc config ... start= auto`, `nssm start`), затем в Desktop добавить
remote-соединение на её адрес и выбрать его основным. Проверка: `hermes project list` должен
работать при закрытом Desktop.

## Как чинить (устаревшая таблица, оставлена для истории)


| Вариант | Что делаем | Плюсы / минусы |
|---|---|---|
| A (правильный) | `nssm set "<svc>" ObjectName ".\rafst" "<пароль Windows>"` для ОБЕИХ служб, затем `nssm restart` | pipe создаётся от rafst → Desktop подключается к службе; мессенджеры живут 24/7. Нужен пароль учётки |
| B (быстрый) | `nssm stop "HermesMessengerGateway (D:_NEURO_Hermes)"` | Desktop сразу поднимает свой шлюз и оживает; VK/Telegram/gatherthread спят, пока служба стоит |
| C (штатный) | снять NSSM-службу шлюза и `hermes gateway install` (Scheduled Task от rafst при входе) | мессенджеры живы, пока пользователь залогинен; до входа — нет |

⚠️ Остановка/перезапуск `HermesMessengerGateway` убивает и агентские сессии, которые идут
через этот шлюз (в том числе текущий чат в Desktop). Делать из отдельного процесса/скрипта
или руками Рафа.

## Чем НЕ чинится

- `hermes gateway status` — врёт «всё ок»: он читает только pid-файл, а не подключается.
- remote-подключение Desktop к `http://127.0.0.1:59467` (api_origin шлюза) — `/api/*` отдаёт
  401, токен выдаётся только через тот же недоступный control pipe.
- basic_auth из `dashboard.basic_auth` на `:9119` в лоб (curl с паролем на `/api/*`) — 401: dashboard ждёт cookie или bearer. Штатный путь —
  native-вход: `GET /auth/native/authorize` → `POST /auth/password-login` → `POST /auth/native/token`.
  Именно это делает `scripts\py\desktop_auth_repair.py`.

## Актуальная авторизация Desktop (с gateway 1.0.3, проверено 14.12.2026)

Gateway держит dashboard за auth-гейтом (`auth_required=true`, провайдеры `basic` +
`session-token`). Из-за этого `authMode=token` в Desktop больше не работает: REST ещё
принимает `Authorization: Bearer <REMOTE_TOKEN>`, но WS-апгрейд `?token=` гейт отвергает —
boot падает с «the app token is invalid … sign out and sign in again».

Рабочая схема — `authMode=oauth`: Desktop держит bearer и по нему минтит одноразовый ws-ticket.

- Токены Desktop 1.0.4 читает из **`<HERMES_HOME>\gateway-connection-tokens.json`**:
  `tokens: {<id записи реестра>: {accessToken, refreshToken, expiresAt, provider, userId, baseUrl}}`.
  `userData\native-oauth-tokens.json` — legacy: импортируется один раз на каталог, дальше не читается.
- Реестр подключений — `<HERMES_HOME>\gateway-connections.json` (`primary`, `connections[]`).
  `userData\connection.json` и `connections.json` после импорта игнорируются.
- `userData\active-profile.json` → `defaultRoute.connectionId` должен указывать на remote-запись
  службы. Пустой или `local` маршрут заставляет Desktop поднимать свой backend — отсюда
  `gateway_other_session` и пустые проекты/навыки.
- Всё это идемпотентно чинит `scripts\py\desktop_auth_repair.py`; его вызывают
  `Start-Hermes-Desktop.bat` и `Start.bat` (пункт [6]) перед запуском окна.
  Без `dashboard.basic_auth` (или env `HERMES_DASHBOARD_BASIC_USER/_PASSWORD`) автовход
  невозможен — нужен один ручной Sign in.
- Гейт включается не-локальным биндом или `dashboard.public_url`. На чисто локальной установке
  (`127.0.0.1`, службы нет) `auth_required=false` и скрипт ничего не меняет.

## Правило на будущее

Hermes Desktop и служба-шлюз должны работать под ОДНОЙ учёткой Windows; иначе control pipe
недоступен и Desktop деградирует до «нет проектов / нет навыков / нет инструментов».
После любого перезапуска служб проверять, что `discover_gateway_endpoint` из сессии
пользователя возвращает `ready`.
