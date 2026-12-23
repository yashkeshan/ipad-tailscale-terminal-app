#!/usr/bin/env bash
# Publishes the results folder as the only commit on the `simulator-results` branch, or on
# `simulator-results-ssh` for the SSH job.
set -euo pipefail
# Screenshots from a personal machine can show other apps, so only CI may publish.
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "ci-publish.sh runs only in GitHub Actions" >&2; exit 1; }
branch=${2:-simulator-results}
case "$branch" in
simulator-results | simulator-results-ssh) ;;
*) echo "ci-publish.sh won't push to '$branch'" >&2; exit 1 ;;
esac
cd "${1:?usage: ci-publish.sh RESULTS_DIR [BRANCH]}"
rm -rf .git
git init -q
git checkout -q --orphan "$branch"
git add -A
git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit -qm "Simulator results for ${GITHUB_SHA:-local}"
git push -qf "https://x-access-token:${GITHUB_TOKEN:?}@github.com/${GITHUB_REPOSITORY:?}" "HEAD:$branch"
