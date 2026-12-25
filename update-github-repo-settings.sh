#!/usr/bin/env bash
# Apply preferred pull request settings and the "Protect main" ruleset to all
# owned, non-archived GitHub repositories.
set -euo pipefail

export GH_PAGER=cat

protect_main_name="Protect main"
protect_main_ruleset='{
  "name": "Protect main",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": {
      "exclude": [],
      "include": [
        "~DEFAULT_BRANCH"
      ]
    }
  },
  "rules": [
    {
      "type": "deletion"
    },
    {
      "type": "non_fast_forward"
    }
  ],
  "bypass_actors": []
}'

err_file=$(mktemp)
trap 'rm -f "$err_file"' EXIT

is_plan_limited_rulesets_error() {
  local is_private=$1
  [[ "$is_private" == true ]] && grep -qiE 'Upgrade to GitHub Pro|make this repository public' "$err_file"
}

gh api --paginate 'user/repos?affiliation=owner&per_page=100' \
  --jq '.[] | select(.archived == false) | "\(.full_name)\t\(.private)"' |
while IFS=$'\t' read -r repo is_private; do
  repo_merge_flags=$(
    gh api "repos/$repo" --jq '"\(.allow_squash_merge)\t\(.allow_merge_commit)"'
  )
  IFS=$'\t' read -r allow_squash_merge allow_merge_commit <<< "$repo_merge_flags"

  patch_args=(
    -F allow_update_branch=true
    -F delete_branch_on_merge=true
  )
  if [[ "$allow_squash_merge" == true ]]; then
    patch_args+=(
      -f squash_merge_commit_title=PR_TITLE
      -f squash_merge_commit_message=PR_BODY
    )
  fi
  if [[ "$allow_merge_commit" == true ]]; then
    patch_args+=(
      -f merge_commit_title=PR_TITLE
      -f merge_commit_message=PR_BODY
    )
  fi

  gh api --method PATCH "repos/$repo" \
    "${patch_args[@]}" \
    --jq '"\(.full_name): squash merge = \(if .allow_squash_merge then "\(.squash_merge_commit_title), \(.squash_merge_commit_message)" else "disabled" end); merge commit = \(if .allow_merge_commit then "\(.merge_commit_title), \(.merge_commit_message)" else "disabled" end); allow_update_branch = \(.allow_update_branch); delete_branch_on_merge = \(.delete_branch_on_merge)"'

  if ! existing_ruleset_id=$(
    gh api --paginate "repos/$repo/rulesets?per_page=100" \
      --jq '.[] | select(.name == "'"$protect_main_name"'") | .id' 2>"$err_file"
  ); then
    if is_plan_limited_rulesets_error "$is_private"; then
      echo "$repo: skipping ruleset \"$protect_main_name\" (private repository rulesets unavailable on current plan)"
      continue
    fi
    cat "$err_file" >&2
    exit 1
  fi

  if [[ -n "$existing_ruleset_id" ]]; then
    echo "$repo: ruleset \"$protect_main_name\" already exists (id $existing_ruleset_id); skipping"
  else
    if ! created_ruleset_id=$(
      gh api --method POST "repos/$repo/rulesets" \
        --input - \
        --jq '.id' \
        <<< "$protect_main_ruleset" 2>"$err_file"
    ); then
      if is_plan_limited_rulesets_error "$is_private"; then
        echo "$repo: skipping ruleset \"$protect_main_name\" (private repository rulesets unavailable on current plan)"
        continue
      fi
      cat "$err_file" >&2
      exit 1
    fi
    echo "$repo: created ruleset \"$protect_main_name\" (id $created_ruleset_id)"
  fi
done
