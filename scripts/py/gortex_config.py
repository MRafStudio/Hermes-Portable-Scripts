# scripts\py\gortex_config.py — MCP-запись gortex + сверка SHA256 релиза
# Команды:
#   python gortex_config.py ensure-mcp <config.yaml> <gortex_exe> <home_dir>
#                                                    # прописать mcp_servers.gortex (stdio)
#   python gortex_config.py remove-mcp <config.yaml>  # убрать mcp_servers.gortex
#   python gortex_config.py mcp-enabled <config.yaml> # exit 0 если прописан, 1 если нет
#   python gortex_config.py verify-sha <zip> <release.json>
#                                                    # сверить sha256 zip с digest релиза (exit 0 = ок)
#
# Правит ТОЛЬКО mcp_servers.gortex в config.yaml. Остальные секции не трогает.
# MCP-запись задаёт явный HOME и USERPROFILE: Hermes фильтрует env stdio-подпроцесса,
# USERPROFILE туда не попадает, а Go-бинарь gortex на Windows ищет home именно в нём —
# без этого индекс уехал бы в C:\Users вместо data\home\.gortex.
import hashlib
import json
import re
import sys

ASSET_NAME = "gortex_windows_amd64.zip"

BLOCK_RE = re.compile(r"  gortex:\n(?:    [^\n]*\n|      [^\n]*\n)*")


def read_text(path: str) -> str:
    with open(path, "r", encoding="utf-8") as f:
        return f.read()


def write_text(path: str, text: str) -> None:
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def release_digest(release_json_path: str) -> str:
    with open(release_json_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    for a in data.get("assets", []):
        if a.get("name") == ASSET_NAME:
            d = a.get("digest", "") or ""
            return d.split(":", 1)[1] if d.startswith("sha256:") else d
    raise RuntimeError("asset not found in release.json: " + ASSET_NAME)


def gortex_block(exe: str, home: str) -> str:
    exe = exe.replace("\\", "/")
    home = home.replace("\\", "/")
    return (
        "  gortex:\n"
        f"    command: {exe}\n"
        "    args:\n"
        "      - mcp\n"
        "    env:\n"
        f"      USERPROFILE: {home}\n"
        f"      HOME: {home}\n"
        "    connect_timeout: 60.0\n"
        "    enabled: true\n"
    )


def ensure_mcp(config_yaml: str, exe: str, home: str) -> bool:
    """Вставить/обновить mcp_servers.gortex. True = добавлен заново, False = обновлён."""
    text = read_text(config_yaml)
    had = "  gortex:\n" in text
    text = BLOCK_RE.sub("", text)
    block = gortex_block(exe, home)
    if "mcp_servers:" not in text:
        if text and not text.endswith("\n"):
            text += "\n"
        text += "mcp_servers:\n" + block
    else:
        m = re.search(r"mcp_servers:[^\n]*\n", text)
        if not m:
            raise RuntimeError("config.yaml: не найден маркер mcp_servers:")
        pos = m.end()
        text = text[:pos] + block + text[pos:]
    write_text(config_yaml, text)
    return not had


def remove_mcp(config_yaml: str) -> bool:
    text = read_text(config_yaml)
    if "  gortex:\n" not in text:
        return False
    text = BLOCK_RE.sub("", text)
    write_text(config_yaml, text)
    return True


def is_enabled(config_yaml: str) -> bool:
    return "  gortex:\n" in read_text(config_yaml)


def verify_sha(zip_path: str, release_json_path: str) -> bool:
    expect = release_digest(release_json_path).lower()
    actual = sha256_file(zip_path).lower()
    if expect and expect == actual:
        print("SHA256 OK " + actual)
        return True
    print("SHA256 MISMATCH", file=sys.stderr)
    print("  expected: " + (expect or "(нет digest в release.json)"), file=sys.stderr)
    print("  actual:   " + actual, file=sys.stderr)
    return False


def main() -> int:
    args = sys.argv[1:]
    if not args:
        print("usage: gortex_config.py ensure-mcp|remove-mcp|mcp-enabled|verify-sha ...", file=sys.stderr)
        return 2
    action = args[0]
    try:
        if action == "ensure-mcp":
            config_yaml, exe, home = args[1], args[2], args[3]
            added = ensure_mcp(config_yaml, exe, home)
            print("mcp-added" if added else "mcp-updated")
            return 0
        if action == "remove-mcp":
            print("mcp-removed" if remove_mcp(args[1]) else "already-absent")
            return 0
        if action == "mcp-enabled":
            return 0 if is_enabled(args[1]) else 1
        if action == "verify-sha":
            return 0 if verify_sha(args[1], args[2]) else 1
        print("unknown action: " + action, file=sys.stderr)
        return 2
    except FileNotFoundError:
        print("file not found", file=sys.stderr)
        return 1
    except RuntimeError as e:
        print(str(e), file=sys.stderr)
        return 1
    except Exception as e:
        print("error: " + str(e), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
