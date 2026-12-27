#!/usr/bin/env bash

devicechecks_fail() {
  jq -nc --arg e "$1" --arg d "$2" '{ok:false, error:$e, detail:$d}'
}

cmd_device_checks() {
  local usage="usage: $GOBLIN_SLUG device-checks <ref> [--repo owner/name]"
  local ref="" repo=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo)    repo="${2:-}"; shift 2 ;;
      -h|--help) printf '%s\n' "$usage"; return 0 ;;
      -*)        devicechecks_fail bad_option "unknown option $1"; return 2 ;;
      *)         ref="$1"; shift ;;
    esac
  done
  [ -n "$ref" ] || { devicechecks_fail bad_option "$usage"; return 2; }
  ref_resolve_or_fail "$ref" "$repo" true >/dev/null \
    || { devicechecks_fail bad_ref "cannot tell which pull request $ref is; pass --repo"; return 2; }
  local slug="$REF_SLUG" pr="$REF_NUM"
  GOBLIN_LOGIN="$(goblin_login)"

  local tmp rc=0
  tmp="$(mktemp -d)" || { devicechecks_fail io "no temp directory"; return 2; }
  if ! gh api "repos/$slug/pulls/$pr" \
         --jq '{head: .head.sha, author: .user.login, url: .html_url, title, state}' > "$tmp/meta.json" 2>/dev/null \
     || ! jq -e '.head' "$tmp/meta.json" >/dev/null 2>&1; then
    devicechecks_fail github "GitHub did not return $slug#$pr"; rc=2
  elif ! gh_api_all "repos/$slug/pulls/$pr/comments?per_page=100" > "$tmp/comments.json" \
       || ! gh_prior_findings_in "$slug" "$pr" "$(cat "$tmp/comments.json")" > "$tmp/own.json" \
       || ! gh_prior_findings_in "$slug" "$pr" "$(cat "$tmp/comments.json")" sift sift > "$tmp/sift.json" \
       || ! jq -e -s '.[0] + (.[1] | map(. + {reviewer: "sift"}))' "$tmp/own.json" "$tmp/sift.json" > "$tmp/findings.json" 2>/dev/null \
       || ! gh_api_all "repos/$slug/issues/$pr/comments?per_page=100" > "$tmp/issue.json"; then
    devicechecks_fail github "GitHub did not return the comments of $slug#$pr"; rc=2
  else
    local out; out="$(cfg_get '.rounds.deviceChecks.outDir' "$HOME/goblins/device-checks")"
    case "$out" in "~/"*) out="$HOME/${out#\~/}" ;; esac
    jq -nc --slurpfile meta "$tmp/meta.json" --slurpfile comments "$tmp/comments.json" \
       --slurpfile findings "$tmp/findings.json" --slurpfile issue "$tmp/issue.json" \
       --argjson who "$(gh_marker_authors)" --arg ns "$GOBLIN_MARKER_NS" --arg legacy "$GOBLIN_MARKER_NS_LEGACY" \
       --arg block "$(cfg_get '.rounds.blockAt' risk)" --arg me "$GOBLIN_LOGIN" \
       --arg skill "$(cfg_get '.rounds.deviceChecks.skill' '')" \
       --arg post "$(cfg_get '.rounds.deviceChecks.post' false)" \
       --arg outDir "$out/${slug%%/*}__${slug#*/}-$pr" --arg slug "$slug" --arg pr "$pr" \
       -f "$SHARE_DIR/jq/device-checks.jq" \
      || { devicechecks_fail bad_output "the comments of $slug#$pr could not be read"; rc=2; }
  fi
  rm -rf "$tmp"
  return "$rc"
}
