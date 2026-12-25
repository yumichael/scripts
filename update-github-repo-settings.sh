#!/usr/bin/env bash
# Apply preferred pull request/merge settings and the "Protect main" ruleset
# to GitHub repositories.
set -euo pipefail

export GH_PAGER=cat

usage() {
  cat <<'EOF'
Usage: update-github-repo-settings.sh [OPTIONS] [REPO...]

Apply preferred pull request and merge settings and the "Protect main"
ruleset to the specified GitHub repositories.

When invoked without arguments, print this help text and do nothing.

Options:
  -a, --all      Update all owned, non-archived repositories
      --dry-run  Print planned changes without modifying any repositories
  -h, --help     Show this help text and exit

Arguments:
  REPO           Repository as owner/name, or bare name (defaults to your login)
EOF
}

if (( $# == 0 )); then
  usage
  exit 0
fi

run_all=false
dry_run=false
repos=()

while (( $# > 0 )); do
  case "$1" in
    -a|--all)
      run_all=true
      ;;
    --dry-run)
      dry_run=true
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while (( $# > 0 )); do
        repos+=("$1")
        shift
      done
      break
      ;;
    -*)
      echo "Error: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      repos+=("$1")
      ;;
  esac
  shift
done

if [[ "$run_all" == true ]] && (( ${#repos[@]} > 0 )); then
  echo "Error: Cannot combine --all with explicit repository arguments." >&2
  usage >&2
  exit 1
fi

if [[ "$run_all" == false ]] && (( ${#repos[@]} == 0 )); then
  echo "Error: Specify --all or at least one repository." >&2
  usage >&2
  exit 1
fi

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

if [[ "$run_all" == true ]]; then
  all_repos=$(
    gh api --paginate 'user/repos?affiliation=owner&per_page=100' \
      --jq '.[] | select(.archived == false) | .full_name'
  )
  while IFS= read -r repo; do
    [[ -n "$repo" ]] && repos+=("$repo")
  done <<< "$all_repos"
else
  owner=""
  resolved_repos=()
  for repo in "${repos[@]}"; do
    if [[ "$repo" == */* ]]; then
      resolved_repos+=("$repo")
    else
      if [[ -z "$owner" ]]; then
        owner=$(gh api user --jq '.login')
      fi
      resolved_repos+=("$owner/$repo")
    fi
  done
  repos=("${resolved_repos[@]}")
fi

if (( ${#repos[@]} == 0 )); then
  exit 0
fi

for repo in "${repos[@]}"; do
  repo_info=$(
    gh api "repos/$repo" \
      --jq '[.full_name, .private, .allow_squash_merge, .allow_merge_commit, .allow_update_branch, .delete_branch_on_merge, (.squash_merge_commit_title // "null"), (.squash_merge_commit_message // "null"), (.merge_commit_title // "null"), (.merge_commit_message // "null")] | map(tostring) | join("\t")'
  )
  IFS=$'\t' read -r full_name is_private allow_squash_merge allow_merge_commit allow_update_branch delete_branch_on_merge squash_merge_commit_title squash_merge_commit_message merge_commit_title merge_commit_message <<< "$repo_info"

  if [[ "$dry_run" == true ]]; then
    planned_changes=()
    if [[ "$allow_update_branch" != true ]]; then
      planned_changes+=("allow_update_branch: $allow_update_branch -> true")
    fi
    if [[ "$delete_branch_on_merge" != true ]]; then
      planned_changes+=("delete_branch_on_merge: $delete_branch_on_merge -> true")
    fi
    if [[ "$allow_squash_merge" == true ]]; then
      if [[ "$squash_merge_commit_title" != PR_TITLE ]]; then
        planned_changes+=("squash_merge_commit_title: $squash_merge_commit_title -> PR_TITLE")
      fi
      if [[ "$squash_merge_commit_message" != PR_BODY ]]; then
        planned_changes+=("squash_merge_commit_message: $squash_merge_commit_message -> PR_BODY")
      fi
    fi
    if [[ "$allow_merge_commit" == true ]]; then
      if [[ "$merge_commit_title" != PR_TITLE ]]; then
        planned_changes+=("merge_commit_title: $merge_commit_title -> PR_TITLE")
      fi
      if [[ "$merge_commit_message" != PR_BODY ]]; then
        planned_changes+=("merge_commit_message: $merge_commit_message -> PR_BODY")
      fi
    fi

    if (( ${#planned_changes[@]} == 0 )); then
      echo "$full_name: [dry-run] PR/merge settings already up to date"
    else
      changes_summary=$(printf '; %s' "${planned_changes[@]}")
      echo "$full_name: [dry-run] would update settings (${changes_summary#; })"
    fi
  else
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

    gh api --method PATCH "repos/$full_name" \
      "${patch_args[@]}" \
      --jq '"\(.full_name): squash merge = \(if .allow_squash_merge then "\(.squash_merge_commit_title), \(.squash_merge_commit_message)" else "disabled" end); merge commit = \(if .allow_merge_commit then "\(.merge_commit_title), \(.merge_commit_message)" else "disabled" end); allow_update_branch = \(.allow_update_branch); delete_branch_on_merge = \(.delete_branch_on_merge)"'
  fi

  if ! existing_ruleset_id=$(
    gh api --paginate "repos/$full_name/rulesets?per_page=100" \
      --jq '.[] | select(.name == "'"$protect_main_name"'") | .id' 2>"$err_file"
  ); then
    if is_plan_limited_rulesets_error "$is_private"; then
      echo "$full_name: skipping ruleset \"$protect_main_name\" (private repository rulesets unavailable on current plan)"
      continue
    fi
    cat "$err_file" >&2
    exit 1
  fi

  if [[ -n "$existing_ruleset_id" ]]; then
    echo "$full_name: ruleset \"$protect_main_name\" already exists (id $existing_ruleset_id); skipping"
  elif [[ "$dry_run" == true ]]; then
    echo "$full_name: [dry-run] would create ruleset \"$protect_main_name\""
  else
    if ! created_ruleset_id=$(
      gh api --method POST "repos/$full_name/rulesets" \
        --input - \
        --jq '.id' \
        <<< "$protect_main_ruleset" 2>"$err_file"
    ); then
      if is_plan_limited_rulesets_error "$is_private"; then
        echo "$full_name: skipping ruleset \"$protect_main_name\" (private repository rulesets unavailable on current plan)"
        continue
      fi
      cat "$err_file" >&2
      exit 1
    fi
    echo "$full_name: created ruleset \"$protect_main_name\" (id $created_ruleset_id)"
  fi
done
