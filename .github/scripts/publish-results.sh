#!/bin/sh
# Copies results to a branch, replacing the last set. The branch is ci-results unless named.
set -eu

branch=${2:-ci-results}
out=$(mktemp -d)
cp -R results/. "$out/"
{
    echo "status: $1"
    echo "commit: $GITHUB_SHA"
    echo "run: $GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
} > "$out/STATUS.txt"

cd "$out"
git init -q
git checkout -q -b "$branch"
git add -A
git -c user.name="github-actions" -c user.email="github-actions@users.noreply.github.com" \
    commit -q -m "Results for $GITHUB_SHA"
auth=$(printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\n')
git -c "http.extraheader=AUTHORIZATION: basic $auth" \
    push -q -f "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" "$branch"
