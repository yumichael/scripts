#!/usr/bin/env bash
# Apply preferred pull request settings to all owned, non-archived GitHub repositories.
set -euo pipefail

export GH_PAGER=cat

gh api --paginate 'user/repos?affiliation=owner&per_page=100' \
  --jq '.[] | select(.archived == false) | .full_name' |
while IFS= read -r repo; do
  allow_squash_merge=$(gh api "repos/$repo" --jq '.allow_squash_merge')

  if [[ "$allow_squash_merge" == true ]]; then
    gh api --method PATCH "repos/$repo" \
      -f squash_merge_commit_title=PR_TITLE \
      -f squash_merge_commit_message=PR_BODY \
      -F allow_update_branch=true \
      --jq '"\(.full_name): squash merge = \(.squash_merge_commit_title), \(.squash_merge_commit_message); allow_update_branch = \(.allow_update_branch)"'
  else
    gh api --method PATCH "repos/$repo" \
      -F allow_update_branch=true \
      --jq '"\(.full_name): squash merge disabled; allow_update_branch = \(.allow_update_branch)"'
  fi
done
