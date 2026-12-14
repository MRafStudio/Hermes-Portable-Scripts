# desktop_auth_repair.py — восстановление авторизации Hermes Desktop у gateway.
#
# Зачем: с 1.0.3 gateway держит dashboard за auth-гейтом (auth_required=true)
# и WS-апгрейд с ?token= отвергает. Desktop в authMode=token падает на boot
# с "the app token is invalid ... sign out and sign in again".
# Штатный путь — authMode=oauth: bearer, по которому Desktop минтит
# одноразовый ws-ticket. Токены Desktop 1.0.4 читает из
# <HERMES_HOME>\gateway-connection-tokens.json под id записи реестра
# <HERMES_HOME>\gateway-connections.json (userData\native-oauth-tokens.json —
# legacy, импортируется один раз и здесь уже не читается).
#
# Этот скрипт добывает bearer без интерактива (native PKCE + password-провайдер
# из config.yaml) и кладёт его в актуальный стор, не меняя URL подключения.
#
# Аргументы:
#   sys.argv[1] — каталог userData Desktop (legacy-стор и диагностика)
#   sys.argv[2] — HERMES_HOME (корень стора; пусто — взять рядом с userData)
#   sys.argv[3] — базовый URL gateway (пусто — primary из реестра)
#
# Коды выхода: 0 — авторизация в порядке (или не требовалась),
#              2 — gateway недоступен, 3 — войти не удалось.
import base64
import hashlib
import http.cookiejar
import json
import os
import secrets
import shutil
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

DEFAULT_URL = "http://127.0.0.1:9119"
REGISTRY_NAME = "gateway-connections.json"
STORE_TOKENS_NAME = "gateway-connection-tokens.json"
LEGACY_TOKENS_NAME = "native-oauth-tokens.json"
FALLBACK_ID = "portable-gateway"
REFRESH_MARGIN_SECONDS = 120
LOG_NAME = "desktop-auth-repair.log"
WAIT_SECONDS = int(os.environ.get("HERMES_DESKTOP_AUTH_WAIT", "120"))
_log_path = None


def set_log_path(hermes_home):
    """Журнал репаира: без него не видно, достучался ли он до gateway после stop/start службы."""
    global _log_path
    _log_path = None
    if not hermes_home:
        return
    folder = os.path.join(hermes_home, "logs")
    try:
        os.makedirs(folder, exist_ok=True)
        _log_path = os.path.join(folder, LOG_NAME)
    except OSError:
        _log_path = None


def log(message):
    try:
        print(message)
    except UnicodeEncodeError:
        print(message.encode("utf-8", "replace").decode("ascii", "replace"))
    if _log_path:
        try:
            with open(_log_path, "a", encoding="utf-8") as handle:
                handle.write("%s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), message))
        except OSError:
            pass


def normalize_base_url(url):
    return str(url or "").strip().rstrip("/")


def _open_with_tls_fallback(request, timeout):
    """urllib с терпимостью к самоподписанному сертификату внутреннего gateway."""
    try:
        return urllib.request.urlopen(request, timeout=timeout)
    except urllib.error.URLError as error:
        reason = str(getattr(error, "reason", error)).upper()
        if "CERTIFICATE_VERIFY_FAILED" not in reason:
            raise
        context = ssl._create_unverified_context()
        return urllib.request.urlopen(request, timeout=timeout, context=context)


def http_json(url, payload=None, timeout=15.0, headers=None):
    """Запрос JSON. Возвращает (status, dict|None, headers)."""
    data = None
    request_headers = {"Accept": "application/json"}
    if headers:
        request_headers.update(headers)
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        request_headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=data, headers=request_headers)
    try:
        with _open_with_tls_fallback(request, timeout) as response:
            body = response.read().decode("utf-8", "replace")
            try:
                parsed = json.loads(body)
            except ValueError:
                parsed = None
            return response.status, parsed, dict(response.headers)
    except urllib.error.HTTPError as error:
        body = error.read().decode("utf-8", "replace")
        try:
            parsed = json.loads(body)
        except ValueError:
            parsed = {"detail": body[:300]}
        return error.code, parsed, dict(error.headers or {})
    except Exception as error:
        return 0, {"detail": str(error)}, {}


def read_json_file(path, default_value):
    try:
        with open(path, "r", encoding="utf-8") as handle:
            parsed = json.load(handle)
        return parsed if isinstance(parsed, dict) else default_value
    except Exception:
        return default_value


def write_json_file(path, payload):
    folder = os.path.dirname(path)
    if folder and not os.path.isdir(folder):
        os.makedirs(folder, exist_ok=True)
    temporary = path + ".tmp"
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, indent=2)
    os.replace(temporary, path)


def read_basic_credentials(hermes_home):
    """Логин/пароль basic-провайдера: env -> config.yaml (dashboard.basic_auth)."""
    user = (os.environ.get("HERMES_DASHBOARD_BASIC_USER") or "").strip()
    password = os.environ.get("HERMES_DASHBOARD_BASIC_PASSWORD") or ""
    if user and password:
        return user, password

    config_path = os.path.join(hermes_home, "config.yaml") if hermes_home else ""
    if not config_path or not os.path.isfile(config_path):
        return user, password
    try:
        with open(config_path, "r", encoding="utf-8", errors="replace") as handle:
            lines = handle.read().splitlines()
    except OSError:
        return user, password

    in_dashboard = False
    in_basic = False
    found_user = ""
    found_password = ""
    for line in lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(line) - len(line.lstrip(" "))
        if indent == 0:
            in_dashboard = stripped == "dashboard:"
            in_basic = False
            continue
        if not in_dashboard:
            continue
        if indent == 2:
            in_basic = stripped == "basic_auth:"
            continue
        if not in_basic:
            continue
        if stripped.startswith("username:"):
            found_user = stripped.split(":", 1)[1].strip().strip("'\"")
        elif stripped.startswith("password:"):
            found_password = stripped.split(":", 1)[1].strip().strip("'\"")
    return found_user or user, found_password or password


def normalize_tokens(payload):
    """Ответ /auth/native/token (snake_case) или стор (camelCase) -> NativeTokenSet."""
    def pick(*names):
        for name in names:
            if name in payload and payload[name] not in (None, ""):
                return payload[name]
        return ""

    try:
        expires_at = int(pick("expiresAt", "expires_at") or 0)
    except (TypeError, ValueError):
        expires_at = 0
    return {
        "accessToken": str(pick("accessToken", "access_token")),
        "refreshToken": str(pick("refreshToken", "refresh_token")),
        "expiresAt": expires_at,
        "provider": str(pick("provider") or "basic"),
        "userId": str(pick("userId", "user_id")),
    }


def native_login(base_url, username, password):
    """RFC 8252 native login без браузера: authorize -> password-login -> token."""
    base = normalize_base_url(base_url)
    verifier = secrets.token_urlsafe(48)
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")
    state = secrets.token_urlsafe(12)
    query = urllib.parse.urlencode(
        {
            "provider": "basic",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "redirect_uri": "http://127.0.0.1:5199/callback",
            "state": state,
        }
    )

    jar = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    try:
        with opener.open(base + "/auth/native/authorize?" + query, timeout=15) as response:
            response.read()
    except urllib.error.HTTPError as error:
        log("authorize: HTTP %s %s" % (error.code, error.read().decode("utf-8", "replace")[:200]))
        return None
    except Exception as error:
        log("authorize: %s" % error)
        return None

    body = json.dumps(
        {"provider": "basic", "username": username, "password": password, "next": ""}
    ).encode("utf-8")
    request = urllib.request.Request(
        base + "/auth/password-login",
        data=body,
        headers={"Content-Type": "application/json", "Accept": "application/json"},
    )
    try:
        with opener.open(request, timeout=15) as response:
            login = json.loads(response.read().decode("utf-8", "replace"))
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", "replace")[:300]
        log("password-login: HTTP %s %s" % (error.code, detail))
        return None
    except Exception as error:
        log("password-login: %s" % error)
        return None

    next_url = str(login.get("next") or "")
    code = (urllib.parse.parse_qs(urllib.parse.urlparse(next_url).query).get("code") or [""])[0]
    if not code:
        log("password-login: сервер не вернул loopback-код (native-вход не сработал)")
        return None

    status, tokens, _ = http_json(base + "/auth/native/token", {"code": code, "code_verifier": verifier})
    if status != 200 or not isinstance(tokens, dict):
        log("native/token: HTTP %s %s" % (status, (tokens or {}).get("detail", "")))
        return None
    return normalize_tokens(tokens)


def refresh_native_token(base_url, refresh_token, provider):
    status, payload, _ = http_json(
        normalize_base_url(base_url) + "/auth/native/refresh",
        {"refresh_token": refresh_token, "provider": provider or "basic"},
    )
    if status != 200 or not isinstance(payload, dict):
        return None
    return normalize_tokens(payload)


def token_is_live(base_url, access_token):
    """Проверяет bearer у gateway. Срок годности ничего не значит: basic-провайдер
    подписывает сессии ключом от dashboard.basic_auth.secret, а без него —
    случайным на процесс, и после рестарта gateway старые токены мертвы."""
    if not access_token:
        return False
    status, _, _ = http_json(
        normalize_base_url(base_url) + "/api/status",
        timeout=8.0,
        headers={"Authorization": "Bearer " + access_token},
    )
    return status == 200


def ensure_signing_secret(hermes_home):
    """Постоянный dashboard.basic_auth.secret в config.yaml.

    Без него ключ подписи сессий генерится заново на каждый процесс gateway,
    поэтому любой перезапуск (в т.ч. внутри пересборки) убивает токены
    Desktop и тот чистит стор: "not signed in". Секрет применяется со
    следующего старта gateway.
    """
    config_path = os.path.join(hermes_home, "config.yaml") if hermes_home else ""
    if not config_path or not os.path.isfile(config_path):
        return None
    try:
        with open(config_path, "rb") as handle:
            raw = handle.read()
    except OSError:
        return None

    newline = "\r\n" if b"\r\n" in raw else "\n"
    lines = raw.decode("utf-8", "replace").splitlines()
    dashboard_at = None
    basic_at = None
    for index, line in enumerate(lines):
        stripped = line.strip()
        indent = len(line) - len(line.lstrip(" "))
        if indent == 0 and stripped == "dashboard:":
            dashboard_at = index
            basic_at = None
        elif dashboard_at is not None and indent == 2 and stripped == "basic_auth:":
            basic_at = index
        elif dashboard_at is not None and basic_at is not None and indent <= 2 and stripped:
            break
    if basic_at is None:
        return None

    last_child = basic_at
    for index in range(basic_at + 1, len(lines)):
        stripped = lines[index].strip()
        if not stripped:
            continue
        indent = len(lines[index]) - len(lines[index].lstrip(" "))
        if indent <= 2:
            break
        last_child = index
        if stripped.startswith("secret:"):
            return None

    secret = secrets.token_hex(32)
    lines.insert(last_child + 1, "    secret: %s" % secret)
    updated = newline.join(lines) + newline
    try:
        import yaml  # noqa: PLC0415 - необязательная зависимость, нужна только для проверки

        if not isinstance(yaml.safe_load(updated), dict):
            return None
    except Exception:
        pass

    backup = config_path + ".bak-authsecret"
    try:
        if not os.path.isfile(backup):
            shutil.copyfile(config_path, backup)
        with open(config_path, "wb") as handle:
            handle.write(updated.encode("utf-8"))
    except OSError:
        return None
    return secret


def resolve_store_root(hermes_home, user_data):
    """Корень стора Desktop = uiPreferencesRoot(HERMES_HOME), не userData."""
    if hermes_home and os.path.isdir(hermes_home):
        return os.path.realpath(hermes_home)
    return os.path.realpath(user_data)


def load_registry(root):
    return read_json_file(os.path.join(root, REGISTRY_NAME), {})


def remote_entries(registry):
    entries = registry.get("connections")
    if not isinstance(entries, list):
        return []
    return [entry for entry in entries if isinstance(entry, dict) and entry.get("kind") in ("remote", "cloud")]


def pick_connection(registry, base_url):
    """Запись реестра для URL: точное совпадение -> primary -> None."""
    entries = remote_entries(registry)
    key = normalize_base_url(base_url)
    if key:
        for entry in entries:
            if normalize_base_url(entry.get("url")) == key:
                return entry
    primary = registry.get("primary")
    for entry in entries:
        if entry.get("id") == primary:
            return entry
    return entries[0] if entries else None


def ensure_entry(root, base_url):
    """Возвращает id записи для URL и ставит ей authMode=oauth (bearer + ws-ticket)."""
    path = os.path.join(root, REGISTRY_NAME)
    registry = read_json_file(path, {})
    entries = registry.get("connections")
    if not isinstance(entries, list):
        entries = []
    target = None
    for entry in entries:
        if isinstance(entry, dict) and "url" in entry and normalize_base_url(entry.get("url")) == normalize_base_url(base_url):
            target = entry
            break
    if target is None:
        for entry in entries:
            if isinstance(entry, dict) and entry.get("id") == registry.get("primary") and entry.get("kind") in ("remote", "cloud"):
                target = entry
                break
    if target is None:
        target = {"id": FALLBACK_ID, "kind": "remote", "label": "Hermes Gateway (portable)"}
        entries.insert(0, target)

    target["kind"] = "remote" if target.get("kind") != "cloud" else "cloud"
    target["authMode"] = "oauth"
    # URL обязан совпадать с тем, под которым лежит токен: иначе Desktop
    # отбрасывает набор (boundSet сверяет baseUrl с адресом записи).
    target["url"] = normalize_base_url(base_url)
    if not target.get("id"):
        target["id"] = FALLBACK_ID
    registry["connections"] = entries
    registry["version"] = registry.get("version") or 2
    registry["primary"] = target["id"]
    registry["lastUsed"] = target["id"]
    try:
        registry["revision"] = int(registry.get("revision") or 0) + 1
    except (TypeError, ValueError):
        registry["revision"] = 1
    write_json_file(path, registry)
    return target["id"]


def load_stored_tokens(root, entry_id, base_url):
    doc = read_json_file(os.path.join(root, STORE_TOKENS_NAME), {})
    key = normalize_base_url(base_url)
    for section in ("tokens", "unbound"):
        bucket = doc.get(section)
        if not isinstance(bucket, dict):
            continue
        candidate = bucket.get(entry_id) if section == "tokens" else bucket.get(key)
        if not isinstance(candidate, dict) or not candidate.get("accessToken"):
            continue
        if section == "tokens" and normalize_base_url(candidate.get("baseUrl")) != key:
            continue
        return normalize_tokens(candidate)
    return None


def save_tokens(root, entry_id, base_url, tokens):
    """Кладёт набор в tokens[<id>] с baseUrl: без него Desktop его не выдаёт."""
    path = os.path.join(root, STORE_TOKENS_NAME)
    doc = read_json_file(path, {})
    for name in ("tokens", "unbound", "undecrypted"):
        if not isinstance(doc.get(name), dict):
            doc[name] = {}
    key = normalize_base_url(base_url)
    bound = dict(tokens)
    bound["baseUrl"] = key
    doc["tokens"][entry_id] = bound
    doc["unbound"].pop(key, None)
    doc["version"] = doc.get("version") or 1
    try:
        doc["revision"] = int(doc.get("revision") or 0) + 1
    except (TypeError, ValueError):
        doc["revision"] = 1
    write_json_file(path, doc)
    return path


def sync_legacy_store(user_data, base_url, tokens):
    """Legacy userData\native-oauth-tokens.json — только если запись там уже была."""
    path = os.path.join(user_data, LEGACY_TOKENS_NAME)
    if not os.path.isfile(path):
        return None
    legacy = read_json_file(path, {})
    key = normalize_base_url(base_url)
    if key not in legacy:
        return None
    legacy[key] = {"encoding": "plain", "value": json.dumps(tokens, ensure_ascii=False, separators=(",", ":"))}
    write_json_file(path, legacy)
    return path


def ensure_default_route(user_data, entry_id):
    """Маршрут окна по умолчанию — на запись реестра, а не на This device.

    defaultRoute = null или local заставляет Desktop поднимать локальный
    backend в своей сессии; служба уже владеет профилем, отсюда бесконечные
    "Gateway inaccessible (gateway_other_session)" и пустые списки проектов.
    """
    path = os.path.join(user_data, "active-profile.json")
    preferences = read_json_file(path, {})
    current = preferences.get("defaultRoute")
    connection_id = str((current or {}).get("connectionId") or "") if isinstance(current, dict) else ""
    if connection_id and connection_id not in ("local", "this-device"):
        return None
    preferences["defaultRoute"] = {"connectionId": entry_id, "profile": "default"}
    write_json_file(path, preferences)
    return path


def wait_for_gateway(base_url, timeout_seconds=None, interval=2.0):
    """Ждёт готовности gateway после стопа/старта службы.

    Пересборка делает stop → сборка → start, и окно стартует сразу после start:
    порт ещё не слушает, репаир молча выходил, а Desktop с пустым стом падал
    с "not signed in".
    """
    deadline = time.time() + (timeout_seconds or WAIT_SECONDS)
    attempt = 0
    status_code = 0
    while True:
        attempt += 1
        status_code, status, _ = http_json(base_url + "/api/status", timeout=5.0)
        if status_code == 200 and isinstance(status, dict):
            if attempt > 1:
                log("gateway ответил с попытки %d" % attempt)
            return status
        if time.time() >= deadline:
            log("gateway не ответил за %d с (HTTP %s) — авторизацию не трогаю"
                % (timeout_seconds or WAIT_SECONDS, status_code))
            return None
        time.sleep(interval)


def main():
    if len(sys.argv) < 2:
        log("usage: desktop_auth_repair.py <userDataDir> [hermesHome] [baseUrl]")
        return 2

    user_data = sys.argv[1]
    hermes_home = sys.argv[2] if len(sys.argv) > 2 else ""
    set_log_path(hermes_home)
    requested_url = normalize_base_url(sys.argv[3] if len(sys.argv) > 3 else "")
    root = resolve_store_root(hermes_home, user_data)
    registry = load_registry(root)
    connection = pick_connection(registry, requested_url)
    # Реестр — истина: Desktop после одноразового импорта читает только его.
    # URL из ini берём только когда реестр пуст (свежая установка).
    registry_url = normalize_base_url((connection or {}).get("url"))
    base_url = registry_url or requested_url or DEFAULT_URL
    status = wait_for_gateway(base_url)
    if status is None:
        return 2

    # Гейт выключен (обычная локальная установка без службы) — Desktop сам поднимет
    # backend, реестр и defaultRoute не трогаем: remote-запись здесь только сломает boot.
    if not status.get("auth_required"):
        log("gateway без auth-гейта — Desktop работает по токену, правки не нужны")
        return 0

    entry_id = ensure_entry(root, base_url)
    ensure_default_route(user_data, entry_id)
    if ensure_signing_secret(hermes_home):
        log("config.yaml: добавлен dashboard.basic_auth.secret — сессии переживут перезапуск gateway "
            "(действует со следующего старта)")

    stored = load_stored_tokens(root, entry_id, base_url)
    tokens = None
    source = ""
    # Срок годности ничего не значит: после рестарта gateway старые bearer мертвы.
    if stored and token_is_live(base_url, stored.get("accessToken")):
        tokens = stored
        source = "сохранённый bearer принят gateway"
    elif stored and stored.get("refreshToken"):
        renewed = refresh_native_token(base_url, stored["refreshToken"], stored.get("provider"))
        if renewed and token_is_live(base_url, renewed.get("accessToken")):
            tokens = renewed
            source = "refresh token"

    if tokens is None:
        # Автовход возможен только если у гейта есть password-провайдер.
        providers = [str(item) for item in (status.get("auth_providers") or [])]
        if "basic" not in providers:
            log("автовход невозможен: gateway принимает только %s — войдите в Desktop вручную "
                "(Settings -> Gateway -> Sign in)" % (", ".join(providers) or "неизвестный провайдер"))
            return 3
        username, password = read_basic_credentials(hermes_home)
        if not username or not password:
            log("нет кредов basic-провайдера (env HERMES_DASHBOARD_BASIC_USER/_PASSWORD или dashboard.basic_auth в config.yaml)")
            return 3
        tokens = native_login(base_url, username, password)
        source = "native login (%s)" % username
        if tokens is None:
            return 3
        if not token_is_live(base_url, tokens.get("accessToken")):
            log("native login: gateway не принял свежий bearer")
            return 3

    tokens_path = save_tokens(root, entry_id, base_url, tokens)
    sync_legacy_store(user_data, base_url, tokens)
    log("bearer: %s, пользователь %s" % (source, tokens.get("userId") or "?"))
    log("записано: %s (id=%s, url=%s)" % (tokens_path, entry_id, base_url))
    return 0


if __name__ == "__main__":
    sys.exit(main())
