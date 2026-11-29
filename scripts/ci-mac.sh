#!/usr/bin/env bash
# ci-mac.sh <branch> : pushes HEAD to origin/<branch>, runs the GitHub Actions build (Linux core tests + macOS
# swift test + release build of RoomcraftApp + .app packaging) on that branch, waits, prints compiler errors.
# Exit 0 only if every job succeeded. Run from inside the repository / worktree.
set -euo pipefail
BRANCH="${1:?usage: ci-mac.sh <branch>}"
GH="${GH:-$(command -v gh || echo "$HOME/.local/bin/gh")}"
git push -q -f origin "HEAD:refs/heads/$BRANCH"
SHA="$(git rev-parse HEAD)"
"$GH" workflow run build.yml --ref "$BRANCH" >/dev/null
RUN=""
for _ in $(seq 1 60); do
  RUN="$("$GH" run list --workflow build.yml --branch "$BRANCH" --event workflow_dispatch --limit 5 \
        --json databaseId,headSha --jq ".[] | select(.headSha==\"$SHA\") | .databaseId" | head -1)"
  [ -n "$RUN" ] && break
  sleep 5
done
[ -n "$RUN" ] || { echo "CI run not found"; exit 3; }
echo "CI run $RUN (https://github.com/ppocass/roomcraft/actions/runs/$RUN)"
if "$GH" run watch "$RUN" --exit-status >/dev/null 2>&1; then
  echo "CI OK ($SHA)"; echo "$RUN" > .ci-last-run 2>/dev/null || true; exit 0
fi
echo "CI FAILED"
"$GH" run view "$RUN" --json jobs --jq '.jobs[] | .name + " " + .conclusion'
"$GH" run view "$RUN" --log-failed 2>/dev/null | grep -E "error:|warning: .*will be an error|Test Case .* failed|fatal" | sed 's/^.*Z //' | head -60
exit 1
