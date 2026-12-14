#!/usr/bin/env python3
"""Публикация наших скиллов Hermes в корпоративный GitLab r_keeper/r-keeper-skills.

Источник : D:/NEURO/Hermes/data/hermes/skills   (что читает Hermes)
Клон     : D:/.VS/Projects/r-keeper-skills       (рабочая копия git.gk-base.ru)
Признак  : файл-метка OURS в каталоге скилла или категории (как в skills_sync.py)

Команды:
  status  - что отличается (без записи)
  save    - копировать, закоммитить и запушить main (сверяет ls-remote)

Только https: http:// на этом хосте отдаёт 401 даже с верными кредами.
Креды берутся из ~/.git-credentials, пользователь rrkagarmanov (Owner);
store отдаёт первую строку для хоста, поэтому в URL подставляем явно.
"""
from __future__ import annotations

import re
import shutil
import subprocess
import sys
import urllib.parse
from pathlib import Path

HOME = Path("D:/NEURO/Hermes")
SKILLS = HOME / "data" / "hermes" / "skills"
REPO = Path("D:/.VS/Projects/r-keeper-skills")
CRED = Path("D:/NEURO/Hermes/data/home/.git-credentials")
HOST = "git.gk-base.ru"
REPO_PATH = "/r_keeper/r-keeper-skills.git"
MARKER = "OURS"
# Что вообще имеет право ехать в r_keeper/r-keeper-skills (решение владельца, 2026-12-02).
# Базовое = то, что ИЗДАТЕЛЬ выложил публично (UCS для r_keeper, ATOL для ККТ), ПЛЮС знания,
# добытые из официальных закрытых источников UCS (трекер Redmine, Service Desk) - rk7-helpers.
# Наши продукты о r_keeper, сделанные нами самими (rk7-sql-server, rk7-cashbox-api, киоск), сюда не едут.
# Всё остальное, даже с меткой OURS, не публикуется: репозиторий про r_keeper,
# а метка OURS означает лишь «наш каталог» для синка в SCM.
ALLOWED = ("fiscal-registers", "rk7-helpers", "rk7xml-interface", "rk7-scripts", "rk7-sql-append", "rk7-sql-ref",
           "rk7-order-notify")
# Рабочие артефакты, которые никогда не публикуются (захваты XML уведомлений).
SKIP = {".archive", ".git", "__pycache__", "_captures"}


def creds() -> tuple[str, str]:
    if not CRED.exists():
        raise SystemExit(f"нет файла кред: {CRED}")
    for line in CRED.read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.match(r"https?://([^:]+):([^@]+)@" + re.escape(HOST), line.strip())
        if m and m.group(1) == "rrkagarmanov":
            return m.group(1), m.group(2)
    raise SystemExit("в .git-credentials нет строки для rrkagarmanov")


def url() -> str:
    """URL для push. Строка из .git-credentials УЖЕ urlencoded, повторно не кодируем:
    двойное кодирование даёт `HTTP Basic: Access denied` при рабочем ls-remote."""
    user, pw = creds()
    return "https://%s:%s@%s%s" % (user, pw, HOST, REPO_PATH)


def our_roots() -> list[Path]:
    roots = []
    for marker in sorted(SKILLS.rglob(MARKER)):
        if marker.is_file():
            roots.append(marker.parent)
    # если метка стоит на категории, вложенные скиллы не нужны отдельно
    top = []
    for r in roots:
        if not any(r != o and o in r.parents for o in roots):
            top.append(r)
    return sorted(top)


def rel_roots() -> list[str]:
    out = []
    for r in our_roots():
        rel = r.relative_to(SKILLS)
        if any(part in SKIP for part in rel.parts):
            continue
        if rel.parts and rel.parts[0] not in ALLOWED:
            continue          # не r_keeper - в этот репозиторий не едет
        out.append(rel.as_posix())
    return out


def copy_tree(src: Path, dst: Path) -> int:
    n = 0
    for f in src.rglob("*"):
        if not f.is_file():
            continue
        rel = f.relative_to(src)
        if any(part in SKIP for part in rel.parts):
            continue
        target = dst / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists() and target.read_bytes() == f.read_bytes():
            continue
        shutil.copy2(f, target)
        n += 1
    return n


def git(*args: str, timeout: int = 300) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True,
                          encoding="utf-8", errors="replace", timeout=timeout,
                          env={**__import__("os").environ, "GIT_TERMINAL_PROMPT": "0"})


def main() -> int:
    args = [a for a in sys.argv[1:]]
    only: list[str] = []
    if "--roots" in args:
        i = args.index("--roots")
        only = [x for x in args[i + 1].split(",") if x]
        del args[i:i + 2]
    cmd = (args[0] if args else "status").lower()
    note = " ".join(args[1:]).strip() or "автосохранение скиллов"
    if not REPO.is_dir():
        raise SystemExit(f"нет клона: {REPO}")
    roots = only or rel_roots()
    print(f"наших каталогов: {len(roots)}")
    for r in roots:
        print("  ", r)

    copied = 0
    for rel in roots:
        copied += copy_tree(SKILLS / rel, REPO / rel)
    print("скопировано файлов:", copied)

    if cmd == "status":
        st = git("status", "--porcelain", "--", *roots)
        print(st.stdout.strip() or "изменений нет")
        return 0

    st = git("status", "--porcelain", "--", *roots)
    if not st.stdout.strip():
        print("изменений нет - коммит не нужен")
        return 0

    git("add", "--", *roots)
    c = git("-c", "user.name=Rafail Kagarmanov", "-c", "user.email=rafstudio@mail.ru",
            "commit", "-m", note)
    print((c.stdout or c.stderr).strip().splitlines()[-1] if (c.stdout or c.stderr) else "commit")
    head = git("rev-parse", "HEAD").stdout.strip()
    p = git("push", url(), "main", timeout=600)
    print("push rc:", p.returncode)
    if p.returncode != 0:
        print((p.stderr or p.stdout).replace(url(), "***")[-500:])
        return p.returncode
    r = git("ls-remote", url(), "refs/heads/main")
    remote = r.stdout.split()[0] if r.stdout.strip() else ""
    print("local :", head)
    print("remote:", remote)
    print("СВЕРКА:", "СОВПАЛО" if head == remote else "РАСХОЖДЕНИЕ")
    return 0 if head == remote else 1


if __name__ == "__main__":
    raise SystemExit(main())
