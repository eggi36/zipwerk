#!/usr/bin/env bash
# ci-retry.sh -- start the jobs of a GitHub Actions run again that never got a runner.
#
# GitHub cancels a job that no hosted Mac takes within about 15 minutes, and the run turns red
# although nothing ran. This script stays with one run until it is green: it starts the failed jobs
# again, at once the first time, then after 10, 20 and 30 minutes, up to attempt 5. It ends without
# a retry when
#   - any job failed for another reason (a build or test that failed stays red),
#   - there is a newer run for the same branch or tag (a retry would cancel that one).
# retry.yml runs it on a Linux runner; it needs only bash and the GitHub CLI.
#
# Usage: Mac/scripts/ci-retry.sh <run id>
#        Mac/scripts/ci-retry.sh --check <run id> [attempt]   only say what an attempt failed for
# Environment: GH_TOKEN and GH_REPO for gh; CI_RETRY_MINUTE, the seconds a minute lasts (for tests).
# Exit: 0 green, given up or nothing to do; 1 GitHub did not answer or did not start the jobs; 2 bad usage.
set -euo pipefail

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"; }

MAX_ATTEMPT=5
MINUTE="${CI_RETRY_MINUTE:-60}"
NO_RUNNER='The job was not acquired by Runner'   # the start of GitHub's annotation

CHECK=0
case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --check) CHECK=1; shift ;;
esac
RUN="${1:-}"
[[ "$RUN" =~ ^[0-9]+$ && "${2:-1}" =~ ^[0-9]+$ ]] || { usage >&2; exit 2; }

minutes() { sleep $(($1 * MINUTE)); }

# A read, tried again when GitHub does not answer: this script runs for hours.
get() {
  local i out
  for i in 1 2 3 4 5; do
    # Printed only when it worked: gh writes the body of an error to stdout too.
    if out="$(gh api -X GET "$@")"; then printf '%s\n' "$out"; return 0; fi
    minutes 1
  done
  echo "ci-retry: no answer from GitHub: $1" >&2
  return 1
}

# Sets STATUS, CONCLUSION, ATTEMPT, WORKFLOW and BRANCH.
read_run() {
  local line
  line="$(get "repos/{owner}/{repo}/actions/runs/$RUN" \
    --jq '[.status, .conclusion // "none", .run_attempt, .workflow_id, .head_branch] | map(tostring) | join(" ")')"
  read -r STATUS CONCLUSION ATTEMPT WORKFLOW BRANCH <<<"$line"
}

# Succeeds when jobs of the attempt failed, and all of them for want of a runner.
only_runners_missing() {
  local jobs id name notes missing=0 other=0
  jobs="$(get "repos/{owner}/{repo}/actions/runs/$RUN/attempts/$1/jobs" -f per_page=100 \
    --jq '.jobs[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "timed_out") | "\(.id) \(.name)"')" || exit 1   # `set -e` is off in a condition
  while read -r id name; do
    [ -n "$id" ] || continue
    notes="$(get "repos/{owner}/{repo}/check-runs/$id/annotations" --jq '.[].message')" || exit 1
    if grep -qF "$NO_RUNNER" <<<"$notes"; then
      echo "attempt $1: no runner for: $name"
      missing=$((missing + 1))
    else
      echo "attempt $1: failed for another reason: $name"
      other=$((other + 1))
    fi
  done <<<"$jobs"
  [ "$missing" -gt 0 ] && [ "$other" = 0 ]
}

newer_run() {
  local newest
  newest="$(get "repos/{owner}/{repo}/actions/workflows/$WORKFLOW/runs" -f branch="$BRANCH" -f per_page=1 \
    --jq '.workflow_runs[0].id // 0')" || exit 1
  [ "$newest" -gt "$RUN" ]
}

if [ "$CHECK" = 1 ]; then
  read_run
  if only_runners_missing "${2:-$ATTEMPT}"; then echo "would be started again"; else echo "would be left as it is"; fi
  if newer_run; then echo "but there is a newer run for $BRANCH"; fi
  exit 0
fi

while :; do
  read_run
  while [ "$STATUS" != completed ]; do
    minutes 1
    read_run
  done
  if [ "$CONCLUSION" = success ]; then echo "attempt $ATTEMPT is green"; exit 0; fi
  if ! only_runners_missing "$ATTEMPT"; then echo "nothing to start again"; exit 0; fi
  if [ "$ATTEMPT" -ge "$MAX_ATTEMPT" ]; then
    echo "::warning::No runner in $ATTEMPT attempts. Start the failed jobs again by hand later."
    exit 0
  fi

  last=$ATTEMPT
  echo "waiting $(((last - 1) * 10)) minutes"
  minutes $(((last - 1) * 10))
  if newer_run; then echo "there is a newer run for $BRANCH, this one stays as it is"; exit 0; fi
  read_run
  if [ "$ATTEMPT" = "$last" ] && [ "$STATUS" = completed ]; then
    echo "starting the failed jobs again"
    gh api -X POST --silent "repos/{owner}/{repo}/actions/runs/$RUN/rerun-failed-jobs" || true
  fi
  # GitHub takes a moment to count the new attempt.
  for _ in 1 2 3 4 5; do
    read_run
    [ "$ATTEMPT" = "$last" ] || break
    minutes 1
  done
  if [ "$ATTEMPT" = "$last" ]; then echo "::error::GitHub did not start attempt $((last + 1))."; exit 1; fi
done
