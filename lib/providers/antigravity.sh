#!/usr/bin/env bash

provider_antigravity_bin() {
  local b; b="$(cfg_get '.providers.antigravity.bin' '')"
  [ -n "$b" ] && [ -x "$b" ] && { printf '%s' "$b"; return 0; }
  b="$(command -v agy 2>/dev/null)"
  [ -n "$b" ] && { printf '%s' "$b"; return 0; }
  for b in "$HOME/.local/bin/agy" "/opt/homebrew/bin/agy"; do
    [ -x "$b" ] && { printf '%s' "$b"; return 0; }
  done
  return 1
}

provider_antigravity_probe() {
  local bin ver authed=false
  bin="$(provider_antigravity_bin || true)"
  if [ -z "$bin" ]; then
    jq -nc '{name:"antigravity",available:false,authed:false,
             note:"not installed — curl -fsSL https://antigravity.google/cli/install.sh | bash"}'
    return 0
  fi
  ver="$("$bin" --version 2>/dev/null | head -1)"
  "$bin" login --status >/dev/null 2>&1 && authed=true
  jq -nc --arg bin "$bin" --arg ver "$ver" --argjson authed "$authed" \
    '{name:"antigravity", available:true, authed:$authed, authMode:"google", version:$ver,
      costKnown:false, schemaMode:"native-file", bin:$bin,
      note:(if $authed then "" else "run: agy login" end)}'
}

provider_antigravity_settings() {
  local dir="$1" readable=false
  [ -d "$dir/.git" ] && readable=true
  case "$dir" in *[\(\),]*) readable=false ;; esac
  jq -nc --arg d "$dir" --argjson readable "$readable" '
    { agentMode: "", toolPermission: "proceed-in-sandbox", enableTerminalSandbox: true,
      permissions: {
        allow: (if $readable then ["read_file(" + $d + ")"] else [] end),
        deny: ["write_file(*)", "read_url(*)", "execute_url(*)", "download_url(*)", "mcp(*)"] } }'
}

provider_antigravity_review() {
  local pf="$1" dir="$2" schema="$3" out="$4" raw="$5"
  local bin model to t0 rc=0
  bin="$(provider_antigravity_bin)" || { GOBLIN_P_ERRKIND=other; GOBLIN_P_ERRMSG="agy not found"; return 1; }
  model="$(cfg_get '.providers.antigravity.model' 'gemini-4-neon-xhigh')"
  to="$(cfg_get '.timeoutSecs' 900)"
  t0="$(now_epoch)"

  local cwd="$raw/cwd"; mkdir -p "$cwd"
  set -- --input-format stream-json --output-format stream-json --json-schema "$schema" \
         --settings "$(provider_antigravity_settings "$dir")" --sandbox \
         --disable-slash-commands --no-server --print-timeout "${to}s"
  [ -n "$model" ] && set -- "$@" --model "$model"

  ( cd "$cwd" || exit 1
    jq -Rsc '{event:"user", message:{content:.}}' "$pf" \
      | run_with_timeout "$to" "$bin" "$@" > "$raw/stdout.jsonl" 2> "$raw/stderr.txt"
  ) || rc=$?
  jq -c 'select(.event == "result") | .result' "$raw/stdout.jsonl" 2>/dev/null | tail -n 1 > "$raw/stdout.json"

  GOBLIN_P_DURATION_MS=$(( ($(now_epoch) - t0) * 1000 ))
  GOBLIN_P_MODEL="$model"
  GOBLIN_P_EFFORT=""
  GOBLIN_P_COST_KNOWN=false; GOBLIN_P_COST_USD=0
  GOBLIN_P_TOKENS_IN="$(jq -r '.usage.input_tokens // 0'  "$raw/stdout.json" 2>/dev/null)"
  GOBLIN_P_TOKENS_OUT="$(jq -r '.usage.output_tokens // 0' "$raw/stdout.json" 2>/dev/null)"
  GOBLIN_P_TURNS="$(jq -r '.num_turns // 0' "$raw/stdout.json" 2>/dev/null)"
  [ -n "$GOBLIN_P_TOKENS_IN" ]  || GOBLIN_P_TOKENS_IN=0
  [ -n "$GOBLIN_P_TOKENS_OUT" ] || GOBLIN_P_TOKENS_OUT=0
  [ -n "$GOBLIN_P_TURNS" ]      || GOBLIN_P_TURNS=0

  if [ "$rc" = "124" ]; then GOBLIN_P_ERRKIND="timeout"; GOBLIN_P_ERRMSG="timed out after ${to}s"; return 124; fi
  if [ "$rc" != "0" ] || [ "$(jq -r '.status // ""' "$raw/stdout.json" 2>/dev/null)" != "SUCCESS" ]; then
    GOBLIN_P_ERRKIND="$(provider_classify_error "$(provider_error_text "$raw")")"
    GOBLIN_P_ERRMSG="$(provider_error_line "$raw")"
    return 1
  fi

  if jq -e '.structured_output | type == "object"' "$raw/stdout.json" >/dev/null 2>&1; then
    jq '.structured_output' "$raw/stdout.json" > "$out"
    return 0
  fi
  jq -r '.response // ""' "$raw/stdout.json" > "$raw/last.txt" 2>/dev/null
  findings_extract "$raw/last.txt" "$out" && return 0
  GOBLIN_P_ERRKIND=bad_output
  GOBLIN_P_ERRMSG="$(provider_error_line "$raw")"
  [ -n "$GOBLIN_P_ERRMSG" ] || GOBLIN_P_ERRMSG="no JSON in response"
  return 2
}

provider_antigravity_models() {
  local bin; bin="$(provider_antigravity_bin 2>/dev/null || true)"
  [ -n "$bin" ] || { echo '[]'; return 0; }
  "$bin" models 2>/dev/null | LC_ALL=C tr -cd '\11\12\15\40-\176' \
    | jq -Rnc '[inputs | split("\t") | select(length == 2 and (.[0] | test("^[a-z0-9][a-z0-9._-]*$"))) | {id: .[0], label: .[1]}]' 2>/dev/null \
    || echo '[]'
}
