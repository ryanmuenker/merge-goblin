#!/usr/bin/env bash

test_antigravity_reviews_confined_to_the_checkout() {
  review_env
  export AGY_FAKE_ARGS_OUT="$GOBLIN_HOME/agy.args" AGY_FAKE_STDIN_OUT="$GOBLIN_HOME/agy.stdin"
  "$G" review 2456 --repo acme/widgets --provider antigravity >/dev/null 2>&1; local rc=$?
  eq 0 "$rc" || return 1
  local id; id="$(review_job_id)"
  eq "ready" "$(jq -r .phase "$GOBLIN_HOME/jobs/$id/job.json")" || { cat "$GOBLIN_HOME/jobs/$id/job.json"; return 1; }
  eq "risk|Unchecked input|antigravity" \
     "$(jq -r '"\(.findings[0].severity)|\(.findings[0].title)|\(.provider)"' "$GOBLIN_HOME/jobs/$id/preview/review.json")" || return 1
  local settings; settings="$(grep -A1 -x -- '--settings' "$AGY_FAKE_ARGS_OUT" | tail -n 1)"
  eq "proceed-in-sandbox true" "$(printf '%s' "$settings" | jq -r '"\(.toolPermission) \(.enableTerminalSandbox)"')" || { echo "$settings"; return 1; }
  printf '%s' "$settings" | jq -e '.permissions.deny | index("write_file(*)") and index("read_url(*)") and index("mcp(*)")' >/dev/null \
    || { echo "writes, the network and MCP must be denied: $settings"; return 1; }
  printf '%s' "$settings" | jq -e '.permissions.allow | length <= 1 and all(.[]; startswith("read_file(") and contains("/repos/"))' >/dev/null \
    || { echo "only the checkout may be readable: $settings"; return 1; }
  grep -qx -- '--sandbox' "$AGY_FAKE_ARGS_OUT" || { echo "no --sandbox"; return 1; }
  grep -qE -- '^(--add-dir|--dangerously-skip-permissions)$' "$AGY_FAKE_ARGS_OUT" && { echo "the checkout became a workspace, or permissions were skipped"; return 1; }
  jq -e '.event == "user" and (.message.content | length > 100)' "$AGY_FAKE_STDIN_OUT" >/dev/null || { echo "the prompt did not arrive on stdin"; return 1; }
  unset AGY_FAKE_ARGS_OUT AGY_FAKE_STDIN_OUT
  review_env_done
}

test_antigravity_an_ended_run_is_a_failure_not_a_clean_review() {
  review_env
  export AGY_FAKE_DENIED=1
  "$G" review 2456 --repo acme/widgets --provider antigravity >/dev/null 2>&1
  local id; id="$(review_job_id)"
  eq "failed" "$(jq -r .phase "$GOBLIN_HOME/jobs/$id/job.json")" || { cat "$GOBLIN_HOME/jobs/$id/job.json"; return 1; }
  [ -s "$REVIEW_FAKE_POSTED" ] && { echo "an empty run posted a review"; return 1; }
  unset AGY_FAKE_DENIED
  review_env_done
}

test_antigravity_allows_reading_a_real_checkout_only() {
  review_env
  local got co="$GOBLIN_HOME/repos/acme_widgets" odd="$GOBLIN_HOME/repos/odd(name)"
  git init -q "$odd"
  got="$( for f in brand paths core config providers; do . "$ROOT/lib/$f.sh"; done
          providers_load
          printf '%s|%s|%s' "$(provider_antigravity_settings "$co" | jq -c '.permissions.allow')" \
            "$(provider_antigravity_settings "$GOBLIN_HOME/nothing-here" | jq -c '.permissions.allow')" \
            "$(provider_antigravity_settings "$odd" | jq -c '.permissions.allow')" )"
  eq "[\"read_file($co)\"]|[]|[]" "$got" || return 1
  review_env_done
}

test_antigravity_signed_out_is_not_ready() {
  review_env
  local got
  got="$( export AGY_FAKE_SIGNED_OUT=1
          for f in brand paths core config providers; do . "$ROOT/lib/$f.sh"; done
          providers_load
          provider_antigravity_probe | jq -r '"\(.available) \(.authed)"' )"
  eq "true false" "$got" || return 1
  review_env_done
}
