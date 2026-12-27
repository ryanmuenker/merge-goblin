($ARGS.named.meta[0] // {}) as $meta
| ($ARGS.named.comments[0] // []) as $comments
| ($ARGS.named.findings[0] // []) as $findings
| ($ARGS.named.issue[0] // []) as $issue
| ($ARGS.named.who // []) as $who
| ($ARGS.named.ns // "goblin") as $ns
| ($ARGS.named.legacy // "bob") as $legacy
| ($ARGS.named.block // "risk") as $block
| ($ARGS.named.me // "") as $me
| ($ARGS.named.skill // "") as $skill
| def rank: {"blocker":0,"risk":1,"convention":2,"question":3,"nit":4,"P0":0,"P1":1,"P2":4}[.] // 5;
  def prose: gsub("<!--.*?-->"; "") | gsub("<sub>.*?</sub>"; "") | gsub("^\\s+|\\s+$"; "");
  ($block | rank) as $b
| [ $findings[]
    | . as $f
    | ([ $comments[] | select(.id == $f.commentId) ] | first) as $c
    | select($c != null)
    | { id: $f.id, source: "finding", severity: $f.severity, title: $f.title,
        body: ($c.body | prose), path: $f.path, line: $f.line, outdated: ($c.line == null),
        reviewedHead: ($f.headSha // null), model: ($f.model // null), url: ($c.html_url // null),
        reviewer: ($f.reviewer // $ns), device: ($f.device == true),
        declined: ($f.declined == true), fixed: ($f.fixedReplied == true) } ] as $all
| ( [ $issue[]
      | . as $c
      | select(.body != null and ((.user.login // "") as $u | $who | index($u)))
      | (.body | capture("<!-- (?<ns>" + $ns + "|" + $legacy + "):device-checks (?<j>\\{.*?\\}) -->") // empty) as $mk
      | { c: $c, m: (try ($mk.j | fromjson) catch {}) } ]
    | sort_by(.c.created_at) | last ) as $rc
| ( if $rc == null then []
    else ($rc.c.body | split("\n")) as $lines
      | ($lines | map(test(":device-checks \\{")) | index(true)) as $start
      | ([ range($start + 1; $lines | length) | select($lines[.] | test("^#{1,6} ")) ] | first // ($lines | length)) as $stop
      | [ $lines[($start + 1):$stop][] | select(test("^\\s*[-*] \\[ \\] ")) | sub("^\\s*[-*] \\[ \\] "; "") ]
      | to_entries
      | map({ id: ("rounds-" + ((.key + 1) | tostring)), source: "rounds", severity: null,
              title: ((.value | capture("\\*\\*(?<t>[^*]{1,200})\\*\\*") | .t) // .value[0:80]),
              body: .value, path: null, line: null, outdated: false,
              reviewedHead: ($rc.m.head // null), model: null, url: ($rc.c.html_url // null),
              reviewer: $ns, device: true })
    end ) as $rounds
| { ok: true, repo: ($ARGS.named.slug // null), pr: (($ARGS.named.pr // "") | tonumber? // null),
    url: ($meta.url // null), title: ($meta.title // null), state: ($meta.state // null),
    head: ($meta.head // null), author: ($meta.author // null),
    mine: ($me != "" and ((($meta.author // "") | ascii_downcase) == ($me | ascii_downcase))),
    skill: (if $skill == "" then null else $skill end),
    post: (($ARGS.named.post // "") == "true"),
    outDir: ($ARGS.named.outDir // null),
    checks: (([ $all[] | select((.declined or .fixed) | not) | select((.severity | rank) <= $b) ]
              | sort_by([(.device | not), (.severity | rank)]) | map(del(.declined, .fixed))) + $rounds),
    skipped: { declined: ([ $all[] | select(.declined) ] | length),
               fixed: ([ $all[] | select(.declined | not) | select(.fixed) ] | length),
               belowBlockAt: ([ $all[] | select((.declined or .fixed) | not) | select((.severity | rank) > $b) ] | length) } }
