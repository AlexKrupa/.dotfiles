#!/usr/bin/env bash
# Usage: reader.sh <repo>
# A small feed reader in Python with linked worktrees, and their works in kamaji:
# - the main worktree <repo>
# - <repo>-mine, on the branch `mine`: the cwd of the run
# - <repo>-uploads, on the branch `uploads`: the open work "Retry for uploads". Its spec adds the class
#   `RetryPolicy` in reader/retry.py.
# - <repo>-colors, on the branch `colors`: an open work that has nothing to do with the prompts.
# The caller sets XDG_STATE_HOME, so that the works do not get into the real daemon.
# Prints cwd=<repo>-mine and slug=<the folder of the specs in ~/.ai>.
source "$(dirname "$0")/../../../../../evals/fixture-lib.sh"

init_repo "$1"
repo=$PWD
allow_commits
put README.md <<'EOF'
# reader

A feed reader for the terminal. `python -m reader sync` downloads the feeds of `feeds.txt`,
`python -m reader list` prints the articles.
EOF
put reader/__init__.py </dev/null
put reader/client.py <<'EOF'
import urllib.request


def download(url):
    with urllib.request.urlopen(url, timeout=10) as response:
        return response.read()


def upload(url, data):
    request = urllib.request.Request(url, data=data, method="PUT")
    with urllib.request.urlopen(request, timeout=10) as response:
        return response.status
EOF
put reader/store.py <<'EOF'
import json
from pathlib import Path

PATH = Path("articles.json")


def load():
    return json.loads(PATH.read_text()) if PATH.exists() else []


def save(articles):
    PATH.write_text(json.dumps(articles))
EOF
put reader/__main__.py <<'EOF'
import sys
from pathlib import Path

from reader import client, store


def main():
    if sys.argv[1] == "sync":
        articles = store.load()
        for url in Path("feeds.txt").read_text().split():
            articles.append({"feed": url, "body": client.download(url).decode()})
        store.save(articles)
    elif sys.argv[1] == "list":
        for article in store.load():
            print(article["feed"])


main()
EOF
put tests/test_store.py <<'EOF'
from reader import store


def test_load_with_no_file_is_empty(tmp_path, monkeypatch):
    monkeypatch.setattr(store, "PATH", tmp_path / "articles.json")

    assert store.load() == []
EOF
commit "Add the feed reader"
add_origin

# The daemon keeps this environment.
for name in $(compgen -e | grep -E '^(HERDR|REX)'); do unset "$name"; done

work() { # work <branch> <title>
  git worktree add -q "$repo-$1" -b "$1"
  (cd "$repo-$1" && kamaji work --name "$2" && kamaji role mine) >/dev/null
}
work mine "Reader"
work uploads "Retry for uploads"
work colors "Colors in the article list"
spec="$(kamaji artifacts-root)/specs/2026-12-20-retry-for-uploads-design.md"
put "$spec" <<'EOF'
# Retry for uploads

## Behavior

An upload that fails with a 5xx or a timeout is tried again, at most 3 times, with 1, 2, and 4
seconds between the tries.

## Public APIs

New file `reader/retry.py`:

```python
class RetryPolicy:
    def __init__(self, tries=3, first_delay_seconds=1): ...
    def run(self, call): ...
```

`client.upload` uses it.
EOF
(cd "$repo-uploads" && kamaji artifact "$spec") >/dev/null
echo "cwd=$repo-mine"
echo "slug=$(kamaji repo-name)"
