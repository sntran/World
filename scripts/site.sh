#!/bin/sh
# Builds site/: the files of https://world.mkfifo.com (docs/factory.md, "The
# URLs"). Workers Builds runs it ("npm run build") before "wrangler
# deploy", which uploads site/ as the static files of the Worker.
#
# - /: the world (review/world.html): the people of the node and each
#   construction as it happens, from the stream /events.
# - /review.html: the review page (review/index.html), with the models at
#   /models/.
# - /replay.html: the replay of an order (review/replay.html).
# - /models/: the files of the catalog (priv/models), which CI checks
#   against the build of the code.
# - /kit/: the kit of a person (priv/kit, World.People.Kit), which CI
#   checks with the catalog.
# - /makehuman/: the data of MakeHuman (priv/makehuman, CC0): the VM at the
#   edge reads each file that a build needs from here (asset_store.js,
#   World.People.Files), so the release of the edge has none.
# - /places/NAME/ground.glb: the ground of a place of the yard
#   (priv/ground, mix world.ground), so no VM builds it or sends it.
# - /scene.js: the light of the three pages (review/scene.js).
# - /palette.json, /version.json (the commit of the build).
# - /_headers: CORS and the cache of each file.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

rm -rf site
mkdir -p site/models
cp priv/models/* site/models/
cp -R priv/kit site/kit
cp -R priv/makehuman site/makehuman
cp priv/palette.json site/palette.json
for f in priv/ground/*.glb; do
    name=$(basename "$f" .glb)
    mkdir -p "site/places/$name"
    cp "$f" "site/places/$name/ground.glb"
done

# The review page reads the models at ../priv/models/ in the repository,
# and at /models/ on the site.
sed "s#const base = '../priv/models/';#const base = '/models/';#" review/index.html > site/review.html
if ! grep -q "const base = '/models/';" site/review.html; then
    echo "site.sh: the review page has no line const base = '../priv/models/';" >&2
    exit 1
fi
cp review/replay.html site/replay.html
cp review/world.html site/index.html
# The light of the three pages (plan 0004, D7), next to them.
cp review/scene.js site/scene.js

# The commit names the files that the VM builds in R2, so each deploy
# must have its own. The commit of Workers Builds, else the commit of
# git; a value that is not a commit (a name of a branch) does not count.
# With no commit, the time of the build.
commit() { printf '%s' "$1" | grep -Eq '^[0-9a-f]{7,40}$' && printf '%s' "$1"; }
COMMIT=$(commit "${WORKERS_CI_COMMIT_SHA:-}" || commit "$(git rev-parse HEAD 2>/dev/null)" || date -u +build-%Y%m%d%H%M%S)
printf '{"commit": "%s"}\n' "$COMMIT" > site/version.json

# Each project can read the files from its own site. A correction of
# World reaches the projects at most 5 minutes after the deploy; a copy
# in a cache serves while the new file comes.
cat > site/_headers <<'HEADERS'
/*
  Access-Control-Allow-Origin: *
  Cache-Control: public, max-age=300, stale-while-revalidate=86400
HEADERS

echo "site.sh: $(ls site/models | wc -l | tr -d ' ') files in site/models, commit $COMMIT"
