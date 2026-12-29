#!/usr/bin/env bash
#
# Says that a nightly is red, in an issue, because a red run by itself told
# nobody: four nights in December 2026 went unseen, and then eight more.
#
#   red,   no open issue   -> opens one
#   red,   an open issue   -> adds a comment, so that every red night notifies
#   green, an open issue   -> says so and closes it
#   green, no open issue   -> nothing
#
# There is one issue at a time, found by its title AND its author: anybody may
# open an issue with that title, and this must neither adopt nor close it.
#
# What is red is read from the run itself, not from the workflow's `needs`. A
# job somebody adds and forgets to list there would never be missed, so a job
# that is still running when this one starts is an error here, and turns the
# run red.
#
# Usage, in the workflow:   nightly-issue.sh
# By hand, writes nothing:  DRY_RUN=1 GITHUB_REPOSITORY=owner/repo \
#                           GITHUB_RUN_ID=123 .github/scripts/nightly-issue.sh

set -euo pipefail

: "${GITHUB_REPOSITORY:?}" "${GITHUB_RUN_ID:?}"

TITLE='The nightly is red'
SELF="${GITHUB_JOB:-report}"
URL="https://github.com/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"

write() {
    if [ "${DRY_RUN:-0}" = 1 ]; then
        printf 'would run: gh %s\n' "$*"
    else
        gh "$@"
    fi
}

# One line per job: status, conclusion, name, link, the steps that failed.
# The separator is not a tab: `read` takes several tabs in a row for one, and
# would move the columns up when a job has no conclusion.
jobs="$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/jobs?per_page=100" \
           --jq '.jobs[] | [.status, (.conclusion // "none"), .name, .html_url,
                            ([.steps[]? | select(.conclusion == "failure") | .name] | join(", "))]
                         | join("|")' \
         | tr -d '\r')"

total=0
red=''
unfinished=''

while IFS='|' read -r status conclusion name link steps; do
    [ -n "$status" ]      || continue
    [ "$name" != "$SELF" ] || continue
    total=$((total + 1))
    if [ "$status" != completed ]; then
        unfinished="$unfinished $name"
    elif [ "$conclusion" != success ]; then
        red="$red- [$name]($link): $conclusion${steps:+, in *$steps*}"$'\n'
    fi
done <<< "$jobs"

if [ "$total" = 0 ]; then
    echo "The run $GITHUB_RUN_ID has no jobs but this one: nothing was looked at." >&2
    exit 1
fi

if [ -n "$unfinished" ]; then
    echo "Still running, so missing from this job's 'needs':$unfinished" >&2
    exit 1
fi

# Not `gh issue list --author`: measured 2026-12-29, it finds no issue of the
# Actions bot, in either spelling, and every red night would open another one.
issue="$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues?state=open&creator=github-actions%5Bbot%5D&per_page=100" \
            --jq ".[] | select(.pull_request == null and .title == \"$TITLE\") | .number" \
          | tr -d '\r' | sort -n | sed -n 1p)"

if [ -n "$red" ]; then
    body="[This run]($URL) of $(date -u +%Y-%m-%d) is red:

$red
A green run closes this issue."
    if [ -n "$issue" ]; then
        write issue comment "$issue" -R "$GITHUB_REPOSITORY" --body "$body"
    else
        write issue create -R "$GITHUB_REPOSITORY" --title "$TITLE" --body "$body"
    fi
elif [ -n "$issue" ]; then
    write issue close "$issue" -R "$GITHUB_REPOSITORY" \
          --comment "[This run]($URL) of $(date -u +%Y-%m-%d) is green: all $total jobs."
else
    echo "Green: all $total jobs, and no open issue."
fi
