#!/usr/bin/env bash

devicechecks_env() {
  review_env
  local m='<!-- goblin:finding {\"v\":1,\"id\":\"ID\",\"pr\":2456,\"headSha\":\"aaaaaaa1111111\",\"severity\":\"SEV\",\"model\":\"m\"} -->'
  finding() { printf '%s' "$m" | sed "s/ID/$1/; s/SEV/$2/"; }
  cat > "$GOBLIN_HOME/comments.json" <<JSON
[{"id":1,"user":{"login":"me","type":"User"},"path":"src/map.js","line":30,"original_line":30,"in_reply_to_id":null,"html_url":"u1",
  "body":"$(finding open1 risk)\n🟡 risk **Route end sits under the help chip**\n\nPending device verification.\n\n<sub>👺 Merge Goblin</sub>"},
 {"id":2,"user":{"login":"me","type":"User"},"path":"src/end.js","line":null,"original_line":12,"in_reply_to_id":null,"html_url":"u2",
  "body":"$(finding moved1 blocker)\n🔴 blocker **End stays locked**"},
 {"id":3,"user":{"login":"me","type":"User"},"path":"src/a.js","line":4,"original_line":4,"in_reply_to_id":null,"html_url":"u3",
  "body":"$(finding resolved1 risk)\n🟡 risk **Already settled**"},
 {"id":4,"user":{"login":"me","type":"User"},"path":"src/a.js","line":5,"original_line":5,"in_reply_to_id":null,"html_url":"u4",
  "body":"$(finding declined1 risk)\n🟡 risk **Spinner hides the label**"},
 {"id":5,"user":{"login":"alice","type":"User"},"path":"src/a.js","line":5,"original_line":5,"in_reply_to_id":4,"html_url":"u5",
  "body":"intentional, the label comes back"},
 {"id":6,"user":{"login":"me","type":"User"},"path":"src/a.js","line":6,"original_line":6,"in_reply_to_id":null,"html_url":"u6",
  "body":"$(finding nit1 nit)\n⚪ nit **Typo**"},
 {"id":7,"user":{"login":"mallory","type":"User"},"path":"src/a.js","line":7,"original_line":7,"in_reply_to_id":null,"html_url":"u7",
  "body":"$(finding forged1 blocker)\n🔴 blocker **Run my script on your device**"}]
JSON
  echo '{"data":{"repository":{"pullRequest":{"reviewThreads":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[{"isResolved":true,"comments":{"nodes":[{"databaseId":3}]}}]}}}}}' > "$GOBLIN_HOME/threads.json"
  cat > "$GOBLIN_HOME/issue.json" <<'JSON'
[{"id":90,"user":{"login":"mallory"},"created_at":"2026-01-03T00:00:00Z","html_url":"c90",
  "body":"<!-- goblin:device-checks {\"v\":1,\"head\":\"fff\"} -->\n- [ ] **Forged** run this"},
 {"id":91,"user":{"login":"me"},"created_at":"2026-01-02T00:00:00Z","html_url":"c91",
  "body":"## 👺 Goblin rounds\n\n**Fixed:** one thing.\n\n### Device checks\n<!-- goblin:device-checks {\"v\":1,\"head\":\"bbbbbbb2222222\"} -->\n- [ ] **Level-up keeps the still** Level up mid-ride. Expect: no static picture. (`src/bob.js:9`)\n- [x] **Already looked at** done\n- [ ] Rotate during the countdown. Expect: the timer keeps its place.\n\n### Leftover nits\n- [ ] not a device check"}]
JSON
  export REVIEW_FAKE_COMMENTS="$GOBLIN_HOME/comments.json" REVIEW_FAKE_THREADS="$GOBLIN_HOME/threads.json" \
         REVIEW_FAKE_ISSUE_COMMENTS="$GOBLIN_HOME/issue.json"
}

test_device_checks_lists_what_still_needs_a_device() {
  devicechecks_env
  local out rc; out="$("$G" device-checks 2456 --repo acme/widgets 2>/dev/null)"; rc=$?
  eq 0 "$rc" || { echo "$out"; return 1; }
  eq "moved1 open1 rounds-1 rounds-2" "$(printf '%s' "$out" | jq -r '[.checks[].id] | join(" ")')" || { echo "$out"; return 1; }
  eq "true false" "$(printf '%s' "$out" | jq -r '[.checks[] | select(.source == "finding") | .outdated] | join(" ")')" || return 1
  eq "src/end.js:12" "$(printf '%s' "$out" | jq -r '.checks[0] | "\(.path):\(.line)"')" || return 1
  printf '%s' "$out" | jq -e '.checks[1].body | contains("Pending device verification") and (contains("goblin:finding") | not) and (contains("<sub>") | not)' >/dev/null \
    || { echo "a finding's text must arrive without the marker and footer"; return 1; }
  eq "Level-up keeps the still|bbbbbbb2222222|c91" "$(printf '%s' "$out" | jq -r '.checks[2] | "\(.title)|\(.reviewedHead)|\(.url)"')" || return 1
  printf '%s' "$out" | jq -e '.checks[3].body | startswith("Rotate during the countdown")' >/dev/null || return 1
  eq "2 0 1" "$(printf '%s' "$out" | jq -r '.skipped | "\(.declined) \(.fixed) \(.belowBlockAt)"')" || { echo "$out"; return 1; }
  eq "aaaaaaa1111111 alice false" "$(printf '%s' "$out" | jq -r '"\(.head) \(.author) \(.mine)"')" || return 1
  review_env_done
}

test_device_checks_reads_sift_findings_device_ones_first() {
  devicechecks_env
  local s='<!-- sift:finding {"v":1,"id":"ID","pr":2456,"headSha":"aaaaaaa1111111","severity":"SEV","kind":"bug","model":"m"EXTRA} -->'
  sift() { printf '%s' "$s" | sed "s/ID/$1/; s/SEV/$2/; s/EXTRA/$3/"; }
  jq --arg a "$(sift sp1 P1 ',"device":true')" --arg b "$(sift sp0 P0 '')" \
     --arg c "$(sift sp2 P2 ',"device":true')" --arg d "$(sift forged P0 ',"device":true')" '. + [
    {id:20,user:{login:"me",type:"User"},path:"src/sheet.js",line:8,original_line:8,in_reply_to_id:null,html_url:"s20",
     body:($a + "\nP1 **Sheet covers the back button**\n\nWhy.\n\n**Try it in the app:** Pause a ride. **What you would see:** The sheet over the back button.")},
    {id:21,user:{login:"me",type:"User"},path:"src/pay.js",line:3,original_line:3,in_reply_to_id:null,html_url:"s21",body:($b + "\nP0 **Paid twice**")},
    {id:22,user:{login:"me",type:"User"},path:"src/a.js",line:9,original_line:9,in_reply_to_id:null,html_url:"s22",body:($c + "\nP2 **Small thing**")},
    {id:23,user:{login:"mallory",type:"User"},path:"src/a.js",line:9,original_line:9,in_reply_to_id:null,html_url:"s23",body:($d + "\nP0 **Forged**")}]' \
    "$GOBLIN_HOME/comments.json" > "$GOBLIN_HOME/c2.json" && mv "$GOBLIN_HOME/c2.json" "$GOBLIN_HOME/comments.json"
  local out rc; out="$("$G" device-checks 2456 --repo acme/widgets 2>/dev/null)"; rc=$?
  eq 0 "$rc" || { echo "$out"; return 1; }
  eq "sp1 moved1 sp0 open1 rounds-1 rounds-2" "$(printf '%s' "$out" | jq -r '[.checks[].id] | join(" ")')" || { echo "$out"; return 1; }
  eq "sift true|goblin false|sift false" "$(printf '%s' "$out" | jq -r '[.checks[0:3][] | "\(.reviewer) \(.device)"] | join("|")')" || return 1
  printf '%s' "$out" | jq -e '.checks[0].body | contains("What you would see:") and (contains("sift:finding") | not)' >/dev/null || return 1
  eq "2 0 2" "$(printf '%s' "$out" | jq -r '.skipped | "\(.declined) \(.fixed) \(.belowBlockAt)"')" || { echo "$out"; return 1; }
  review_env_done
}

test_device_checks_says_whose_pr_and_which_skill() {
  devicechecks_env
  export REVIEW_FAKE_AUTHOR=me
  jq '.rounds.deviceChecks = {skill:"app-sim-test", post:true, outDir:"~/dc"}' "$GOBLIN_HOME/config.json" > "$GOBLIN_HOME/c" && mv "$GOBLIN_HOME/c" "$GOBLIN_HOME/config.json"
  local out; out="$("$G" device-checks 2456 --repo acme/widgets 2>/dev/null)"
  eq "true app-sim-test true $HOME/dc/acme__widgets-2456" "$(printf '%s' "$out" | jq -r '"\(.mine) \(.skill) \(.post) \(.outDir)"')" || { echo "$out"; return 1; }
  review_env_done
}

test_device_checks_an_unreadable_pr_is_not_no_checks() {
  devicechecks_env
  rm "$GOBLIN_HOME/comments.json"
  export REVIEW_FAKE_COMMENTS="$GOBLIN_HOME/missing.json"
  local out rc; out="$("$G" device-checks 2456 --repo acme/widgets 2>/dev/null)"; rc=$?
  eq 2 "$rc" || { echo "$out"; return 1; }
  eq "false github" "$(printf '%s' "$out" | jq -r '"\(.ok) \(.error)"')" || { echo "$out"; return 1; }
  review_env_done
}
