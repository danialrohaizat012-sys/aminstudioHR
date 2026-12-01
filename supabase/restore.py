#!/usr/bin/env python3
"""Restore Amin Studio HR from a nightly backup file.

    python3 supabase/restore.py <project-ref> <YYYY-MM-DD.json.gz> [--replace]

Download the file first (app: Profil > Sandaran & eksport data, or Supabase
Storage > backups). Without --replace, rows in the backup are written over
the current ones with the same id and newer rows are kept; with --replace,
each table is emptied first so the data matches the backup exactly.
PINs are not in backups: after a full restore, staff whose accounts were
removed create a new PIN at sign-in (a manager can also reset PINs).

Needs a Supabase personal access token in SUPABASE_ACCESS_TOKEN (not needed
where a proxy injects it).
"""
import gzip
import json
import os
import sys
import urllib.request

ORDER = ["settings", "employees", "payruns", "payslips", "requests", "attendance", "announcements",
         "adjustments", "roster", "jobs", "audit"]
KEYS = {"payruns": "month"}


def run(ref, query):
    req = urllib.request.Request(
        f"https://api.supabase.com/v1/projects/{ref}/database/query",
        data=json.dumps({"query": query}).encode(), method="POST",
        headers={"Content-Type": "application/json",
                 **({"Authorization": "Bearer " + os.environ["SUPABASE_ACCESS_TOKEN"]}
                    if os.environ.get("SUPABASE_ACCESS_TOKEN") else {})})
    with urllib.request.urlopen(req, timeout=300) as r:
        return json.loads(r.read() or b"[]")


def lit(value):
    """A JSON value as a SQL string literal (dollar quoting, safe for any text)."""
    tag = "$hrjson$"
    text = json.dumps(value, ensure_ascii=False)
    assert tag not in text
    return f"{tag}{text}{tag}"


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 2:
        sys.exit(__doc__)
    ref, path = args
    replace = "--replace" in sys.argv
    with gzip.open(path, "rt", encoding="utf-8") as f:
        backup = json.load(f)
    if backup.get("app") != "amin-studio-hr":
        sys.exit("Bukan fail sandaran Amin Studio HR.")
    print(f"Sandaran {backup['createdAt']}: {backup['counts']}")
    if replace:
        # Children before parents.
        run(ref, "".join(f"delete from public.{t};" for t in reversed(ORDER)))
    for t in ORDER:
        rows = backup["tables"].get(t, [])
        if not rows:
            continue
        key = KEYS.get(t, "id")
        cols = [c for c in rows[0].keys()]
        sets = ", ".join(f"{c} = excluded.{c}" for c in cols if c != key)
        # Into a different project (or after users were removed) the login
        # accounts do not exist: drop the link, staff then create a new PIN.
        exprs = [("case when exists (select 1 from auth.users u where u.id = x.auth_user_id) then x.auth_user_id end"
                  if c == "auth_user_id" else f"x.{c}") for c in cols]
        for i in range(0, len(rows), 500):
            chunk = rows[i:i + 500]
            run(ref, f"insert into public.{t} ({', '.join(cols)}) "
                     f"select {', '.join(exprs)} from jsonb_populate_recordset(null::public.{t}, {lit(chunk)}::jsonb) x "
                     f"on conflict ({key}) do update set {sets};")
        print(f"  {t}: {len(rows)}")
    print("Selesai.")


if __name__ == "__main__":
    main()
