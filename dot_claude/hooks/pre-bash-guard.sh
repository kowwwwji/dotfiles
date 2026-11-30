#!/bin/sh
# Claude Code の PreToolUse(Bash) hook。
# 破壊的・不可逆なコマンド（変更の破棄、force push、リモートの削除、デプロイ等）を
# 検知したら permissionDecision:"ask" を返し、settings.json の skipAutoPermissionPrompt を
# 上書きして必ずユーザー確認を挟む（原則7: 全自動より軽い確認）。該当しなければ何も
# 出さず通常フローに任せる。何を確認し何を通すかの方針は CLAUDE.md の Git / PR 節が正。
# 使い方: settings.json の hooks.PreToolUse(matcher "Bash") から呼ぶ。

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
[ -n "$cmd" ] || exit 0

# コマンドとして実行されない部分（クォートの中身・heredoc の本文・コメント）を落として
# から検査する。コミットメッセージや書き込むファイルの本文にある "git push" 等の語で
# 誤検知しないため。sed の行単位の置換では複数行のクォートや入れ子を追えないので、
# シェルの字句を 1 文字ずつ追う。
#   mode=scrub: クォートの中身を捨てる（正規表現での検査用）
#   mode=keep : クォートの中身は残し、その中の区切り文字（; & | 改行）だけ潰す
#               （引数の値まで見る rm / git push の解析用）
# 二重引用符の中の $(...) と `...` は実行されるのでコマンドとして残す。引用符なしの
# 区切り語の heredoc も、本文に $( か ` があれば実行されるので本文を残す。
# 字句を追い切れなかったとき（閉じないクォート等）は元のコマンドをそのまま返し、
# 検査する側に倒す（fail-closed）。
# heredoc をシェルに渡す形（bash <<EOF 等）も本文が実行されるので残す。
# トレードオフ: `sh -c "rm -rf ..."` のようにクォートの中身を実行する形は検知しない。
# python3 / node 等に渡す heredoc の本文も検査しない。本文の文字列に rm 等があるだけで
# 誤検知になる一方、shutil.rmtree のようなインタプリタ内の削除はどのみち検知できないため。
# LC_ALL=C: 見るのは ASCII の記号だけなのでバイト単位で足り、長いコマンドでも速い。
tokenize() {
  printf '%s' "$cmd" | LC_ALL=C awk -v mode="$1" '
    function emit(s) { part[++np] = s }
    function inq(s) { if (mode == "keep") { gsub(/[;&|\n]/, "_", s); emit(s) } }
    function push(k, c) { sp++; kind[sp] = k; closer[sp] = c; par[sp] = 0; top = k }
    function pop() { sp--; top = (sp > 0 ? kind[sp] : "c") }

    # i から始まる heredoc 本文（待ち行列の全件）を読み飛ばし、続きの位置を返す。
    # 本文がコマンドとして実行される形は読み飛ばさずに残す:
    #   - heredoc を書いた行にシェル等がある（bash <<EOF、cat <<EOF | sh、ssh h <<EOF）
    #   - 引用符なしの区切り語で、本文に $( か ` がある
    # 終端行が見つからなければ heredoc ではなかったとみなし、読み飛ばさない
    # （$((1 << 2)) のような << を heredoc と取り違えても検査対象が減らない）
    function heredocs(i,   k, start, e, line, found, np0, h, toshell, dl, bstart, body) {
      start = i; np0 = np
      h = i - 2
      while (h >= 1 && substr(buf, h, 1) != "\n") h--
      toshell = (substr(buf, h + 1, i - h - 2) ~ /(^|[^A-Za-z0-9_.-])(sh|bash|zsh|dash|ksh|ssh|eval|source)([^A-Za-z0-9_-]|$)/)
      for (k = 1; k <= nh; k++) {
        found = 0; bstart = i; dl = length(hd[k])
        if (!hdash[k]) {
          # buf は必ず改行で終わるので、終端行は「改行 + 区切り語 + 改行」で探せる
          if (substr(buf, i, dl + 1) == hd[k] "\n") { found = 1; i += dl + 1 }
          else {
            e = index(substr(buf, i), "\n" hd[k] "\n")
            if (e) { found = 1; i += e; body = substr(buf, bstart, i - bstart); i += dl + 1 }
          }
          if (found && bstart == i - dl - 1) body = ""
        } else {
          while (i <= n) {
            e = index(substr(buf, i), "\n")
            line = (e ? substr(buf, i, e - 1) : substr(buf, i))
            sub(/^\t+/, "", line)
            if (line == hd[k]) {
              body = substr(buf, bstart, i - bstart)
              i = (e ? i + e : n + 1)
              found = 1
              break
            }
            if (!e) break
            i += e
          }
        }
        if (!found) { nh = 0; np = np0; return start }
        if (toshell || (!hquoted[k] && body ~ /\$\(|`/)) emit(body)
      }
      nh = 0
      return i
    }

    BEGIN { SQ = sprintf("%c", 39) }
    { buf = buf $0 "\n" }
    END {
      n = length(buf); sp = 0; top = "c"; np = 0; nh = 0; par[0] = 0
      i = 1; ws = 1; fail = 0
      while (i <= n) {
        c = substr(buf, i, 1)

        # 二重引用符の中
        if (top == "d") {
          if (c == "\\") { inq(substr(buf, i, 2)); i += 2; continue }
          if (c == "\"") { if (mode == "keep") emit(c); pop(); i++; continue }
          if (c == "$" && substr(buf, i + 1, 1) == "(") { emit("$("); push("c", ")"); i += 2; ws = 1; continue }
          if (c == "`") { emit(c); push("c", "`"); i++; ws = 1; continue }
          # 次の特別な文字までをまとめて送る（長い本文を 1 文字ずつ回さない）
          j = match(substr(buf, i + 1), /[\\"$`]/)
          if (!j) j = n - i + 1
          inq(substr(buf, i, j)); i += j; continue
        }

        # コマンド文脈
        if (c == "\\") {
          d = substr(buf, i + 1, 1)
          emit(d == "\n" ? " " : c d)   # 行継続は 1 行につなぐ
          i += 2; ws = 0; continue
        }
        if (c == SQ) {
          j = index(substr(buf, i + 1), SQ)
          if (!j) { fail = 1; break }
          if (mode == "keep") { emit(SQ); inq(substr(buf, i + 1, j - 1)); emit(SQ) }
          i += j + 1; ws = 0; continue
        }
        if (c == "\"") { if (mode == "keep") emit(c); push("d", ""); i++; ws = 0; continue }
        # ANSI-C クォート（$ に一重引用符が続く形）は中に一重引用符を含められ、閉じ位置を追えないので諦める
        if (c == "$" && substr(buf, i + 1, 1) == SQ) { fail = 1; break }
        if (c == "`") {
          emit(c)
          if (sp > 0 && closer[sp] == "`") pop(); else push("c", "`")
          i++; ws = 1; continue
        }
        if (c == "$" && substr(buf, i + 1, 1) == "(") { emit("$("); push("c", ")"); i += 2; ws = 1; continue }
        if (c == "(") par[sp]++
        if (c == ")") {
          if (par[sp] > 0) par[sp]--
          else if (sp > 0 && closer[sp] == ")") { emit(c); pop(); i++; ws = 0; continue }
        }
        if (c == "#" && ws) {   # コメントは行末まで捨てる
          while (i <= n && substr(buf, i, 1) != "\n") i++
          continue
        }
        if (c == "<" && substr(buf, i, 3) == "<<<") { emit("<<<"); i += 3; ws = 1; continue }
        if (c == "<" && substr(buf, i, 2) == "<<") {
          j = i + 2; dash = 0; delim = ""; quoted = 0
          if (substr(buf, j, 1) == "-") { dash = 1; j++ }
          while (substr(buf, j, 1) ~ /[ \t]/) j++
          while (j <= n) {
            d = substr(buf, j, 1)
            if (d ~ /[ \t\n;&|<>()]/) break
            if (d == SQ || d == "\"" || d == "\\") quoted = 1; else delim = delim d
            j++
          }
          if (delim != "") {
            nh++; hd[nh] = delim; hdash[nh] = dash; hquoted[nh] = quoted
            emit("<<" delim); i = j; ws = 0; continue
          }
        }
        if (c == "\n" && nh > 0) { emit(c); i = heredocs(i + 1); ws = 1; continue }
        emit(c); ws = (c ~ /[ \t\n;&|]/); i++
      }
      if (fail || sp > 0) { printf "%s", buf; exit }
      for (k = 1; k <= np; k++) printf "%s", part[k]
    }
  '
}
scrubbed=$(tokenize scrub)

# 最初にマッチしたパターンの理由を採用する。パターンは拡張正規表現（grep -E）。
reason=""
check() {
  [ -z "$reason" ] || return 0
  printf '%s' "$scrubbed" | grep -Eq "$1" && reason="$2"
  return 0
}

# gh の動詞は語の終わりまで照合する（`gh repo set-default --view` は set ではない）。
# issue の作成・コメント・close・reopen・編集は後から直せるので通す。
gh_end='([[:space:];&|)]|$)'
check "gh[[:space:]]+(pr|release|repo|gist|label|secret|variable|workflow|run)[[:space:]]+(create|merge|close|reopen|comment|edit|ready|review|delete|archive|rename|fork|set|run|enable|disable|cancel|rerun|lock|unlock|transfer|pin|unpin|upload)${gh_end}" 'gh によるリモートへの書き込み'
check "gh[[:space:]]+issue[[:space:]]+(delete|lock|unlock|transfer|pin|unpin)${gh_end}" 'gh によるリモートへの書き込み'
# gh api はメソッド指定が無くてもフィールド（-f/-F/--field/--raw-field/--input）を渡すと
# 自動で POST になるため、-X だけ見ると書き込みを見逃す。メソッドを明示したら GET/HEAD
# 以外を、明示が無ければフィールドの有無を書き込みとみなす。graphql はクエリでも
# フィールドを使うので、本文（scrub 前の $cmd）に mutation があるか、クエリを
# ファイル（=@path）から読む（中身を検査できない）ときだけ書き込みとみなす。
if [ -z "$reason" ]; then
  gh_api_segs=$(printf '%s' "$scrubbed" | grep -Eo 'gh[[:space:]]+api([[:space:]][^|;&]*)?')
  while IFS= read -r s; do
    [ -n "$s" ] || continue
    # -X/--method は独立したオプションのときだけ数える（パス中の "foo-XGET" 等で
    # 判定を上書きされないように）。GET/HEAD 以外が 1 つでもあれば書き込み。
    # 値がリテラルの GET/HEAD と読めないもの（クォートで scrub された値・$VAR 等）は
    # 書き込みとみなす（fail-closed）。
    if printf '%s' "$s" | grep -Eq '[[:space:]](-[[:alpha:]]*X|--method)'; then
      ms=$(printf '%s' "$s" | grep -Eo '[[:space:]](-[[:alpha:]]*X[[:space:]]*|--method([[:space:]]+|=))[^[:space:]]*' | sed -E 's/^[[:space:]]*(-[[:alpha:]]*X[[:space:]]*|--method([[:space:]]+|=))//' | tr '[:lower:]' '[:upper:]')
      printf '%s\n' "$ms" | grep -Evq '^(GET|HEAD)$' && reason='gh api によるリモートへの書き込み'
    # 短いフラグはまとめて書ける（-iF a=b）ので、f/F を含む短いフラグ群も見る。
    elif printf '%s' "$s" | grep -Eq '[[:space:]](-[[:alpha:]]*[fF]|--field|--raw-field|--input)([[:space:]=]|[^[:space:]-]|$)'; then
      if printf '%s' "$s" | grep -Eq 'api[[:space:]]+graphql'; then
        # 中身を検査できるリテラルのクエリで mutation が無いときだけ通す。ファイル（@）・
        # 標準入力（--input）・変数やコマンド置換で渡すクエリは書き込みとみなす。
        { printf '%s' "$cmd" | grep -Eq 'mutation|@|\$|`' || printf '%s' "$s" | grep -Eq -- '--input'; } \
          && reason='gh api graphql による書き込み'
      else
        reason='gh api によるリモートへの書き込み（フィールド指定で自動的に POST）'
      fi
    fi
    [ -z "$reason" ] || break
  done <<EOF
$gh_api_segs
EOF
fi
check 'git[[:space:]]+reset[[:space:]]+--hard'                'git reset --hard（変更の破棄）'
check 'git[[:space:]]+clean[[:space:]]+-'                     'git clean（未追跡ファイルの削除）'
check 'git[[:space:]]+branch[[:space:]]+(-[[:alnum:]]*D|--delete[[:space:]]+--force)' 'git branch -D（マージ確認なしのブランチ削除）'
check 'git[[:space:]]+checkout[[:space:]]+(-[[:alnum:]]*f|--force)' 'git checkout --force（変更の破棄）'
check 'git[[:space:]]+restore'                                'git restore（作業ツリーの変更の破棄）'
check '(^|[[:space:];&|(`])sudo[[:space:]]'                   'sudo（管理者権限での実行）'
check '(^|[[:space:];&|(`])dd[[:space:]][^|;&]*of='           'dd（デバイス/ファイルへの直接書き込み）'
check '(^|[[:space:];&|(`])mkfs'                              'mkfs（ファイルシステム作成＝既存データ消去）'
check 'diskutil[[:space:]]+([[:alnum:]]*[Ee]rase[[:alnum:]]*|partitionDisk|reformat)' 'diskutil によるディスク消去/再フォーマット'
check '(curl|wget)[^|;&]*\|[[:space:]]*(sudo[[:space:]]+)?(ba|z|da)?sh([[:space:]]|;|&|$)' 'リモートスクリプトのパイプ実行（curl | sh）'
check 'ch(mod|own)[[:space:]]+(-[[:alnum:]]*R|--recursive)'   'chmod/chown -R（再帰的な権限変更）'
check '(tofu|terraform)[[:space:]]+(apply|destroy)'          'IaC の apply/destroy（インフラ変更）'
check 'kubectl[[:space:]]+(delete|apply)'                     'kubectl によるクラスタ変更'

# rm は正規表現でなく解析で判定する。検知対象は再帰削除のみ（-f 単体は素の rm と
# 危険度が同じ）とし、全ターゲットが一時領域配下と証明できれば素通しする。
# 同一コマンド内の変数代入と cd を追跡し、安全と証明できないもの（未知変数・
# 相対パスで現在位置不明・xargs 等のラッパー経由）は ask に倒す（fail-closed）。
# 一時領域の外でも、名前から作り直せると分かるビルド成果物・キャッシュは素通しする。
# 入口は scrubbed で判定し、コミットメッセージ内の "rm -rf" 誤検知を防ぐ。
if [ -z "$reason" ] && printf '%s' "$scrubbed" | grep -Eq '(^|[[:space:];&|(`])rm[[:space:]]'; then
  cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
  kept=$(tokenize keep)
  unsafe=$(printf '%s' "$kept" | awk -v cwd="$cwd" -v home="$HOME" '
    # 安全と証明できない再帰 rm を見つけたら "unsafe" を出力する。
    # セグメント（; & | 改行区切り）単位で変数代入と cd を追跡し、rm のターゲットを
    # 一時領域プレフィックスと突き合わせる。

    # クォート文字の除去（空白入りパスは分割で崩れるが ask 側に倒れるため許容）
    function unq(s) { gsub(/["'\'']/, "", s); return s }

    # 先頭の ~ / $VAR / ${VAR} を解決してパスを返す。解決不能は ""。
    # ターゲット文脈（tmpok=1）では $TMPDIR 先頭を展開せず一時領域確定 "@SAFE" とする
    function resolve(t, tmpok,   name, rest) {
      t = unq(t)
      if (tmpok && (index(t, "$TMPDIR") == 1 || index(t, "${TMPDIR") == 1)) return "@SAFE"
      if (t == "~") t = home
      else if (index(t, "~/") == 1) t = home substr(t, 2)
      else if (substr(t, 1, 1) == "~") return ""
      if (substr(t, 1, 1) == "$") {
        if (match(t, /^\$\{[A-Za-z_][A-Za-z0-9_]*\}/)) { name = substr(t, 3, RLENGTH - 3); rest = substr(t, RLENGTH + 1) }
        else if (match(t, /^\$[A-Za-z_][A-Za-z0-9_]*/)) { name = substr(t, 2, RLENGTH - 1); rest = substr(t, RLENGTH + 1) }
        else return ""
        if (name == "HOME") t = home rest
        else if (name in vars) t = vars[name] rest
        else return ""
      }
      if (index(t, "$")) return ""   # 途中の $ は .. への展開があり得るため解決不能扱い
      return t
    }

    # 一時領域プレフィックスより深い階層を指すか（/tmp/ そのもの等は不可）
    function is_safe(t) {
      sub(/\/+$/, "", t)
      if (index(t, "/tmp/") == 1) return 1
      if (index(t, "/private/tmp/") == 1) return 1
      if (index(t, "/var/folders/") == 1) return 1
      if (index(t, "/private/var/folders/") == 1) return 1
      if (home != "" && index(t, home "/.cache/") == 1) return 1
      return 0
    }

    # 末尾の要素が、作り直せるビルド成果物・キャッシュの名前か。/ と ~ の直下は
    # 対象外（そこにあるものは成果物とは限らない）。`build` `dist` のような汎用名は
    # 成果物でないものを置くリポジトリがあるため入れない
    function is_regen(t,   base, parent) {
      sub(/\/+$/, "", t)
      base = t
      sub(/.*\//, "", base)
      parent = substr(t, 1, length(t) - length(base) - 1)
      if (parent == "" || parent == home) return 0
      if (index(t, "{")) return 0   # ブレース展開は別のパスに化ける（src{,/node_modules} → src）
      return base ~ /^(DerivedData.*|\.build|\.playwright-mcp|node_modules|__pycache__|\.pytest_cache)$/
    }

    function check_rm(tok, m,   j, t, rec, dd, skipnext, nt, targets, k) {
      rec = 0; dd = 0; skipnext = 0; nt = 0
      for (j = 2; j <= m; j++) {
        t = tok[j]
        if (skipnext) { skipnext = 0; continue }
        # リダイレクトはターゲットでない。演算子単体なら直後のパスも読み飛ばす
        if (t ~ /^[0-9]*(>>?|<)/) { if (t ~ /^[0-9]*(>>?|<)$/) skipnext = 1; continue }
        if (!dd && t == "--") { dd = 1; continue }
        if (!dd && substr(t, 1, 1) == "-") {
          if (t ~ /^-[A-Za-z]*[rR]/ || t == "--recursive") rec = 1
          continue
        }
        targets[++nt] = t
      }
      if (!rec) return
      for (k = 1; k <= nt; k++) {
        t = resolve(targets[k], 1)
        if (t == "@SAFE") continue
        if (t == "") { bad = 1; return }
        if (substr(t, 1, 1) != "/") {
          if (cur == "") { bad = 1; return }
          t = cur "/" t
        }
        if (index(t, "..")) { bad = 1; return }
        if (!is_safe(t) && !is_regen(t)) { bad = 1; return }
      }
    }

    function do_cd(tok, m,   t) {
      if (m == 1) { cur = home; return }
      if (m > 2 || tok[2] == "-") { cur = ""; return }
      t = resolve(tok[2], 0)
      if (t == "" || index(t, "..")) { cur = ""; return }
      if (substr(t, 1, 1) == "/") cur = t
      else if (cur != "") cur = cur "/" t
    }

    BEGIN { cur = cwd }
    { buf = buf $0 "\n" }
    END {
      # サブシェル/コマンド置換内の cd は後続セグメントへ波及しないため追跡できない。
      # ( と cd が共存するコマンドは現在位置を不明化する（fail-closed）
      if (index(buf, "(") && buf ~ /(^|[ \t;&|(\n])cd([ \t;&|\n]|$)/) cur = ""
      n = split(buf, segs, /[;&|\n]+/)
      for (i = 1; i <= n; i++) {
        seg = segs[i]
        sub(/^[ \t]+/, "", seg)
        sub(/[ \t]+$/, "", seg)
        if (seg == "") continue
        m = split(seg, tok, /[ \t]+/)
        head = tok[1]
        if (head == "rm" || head ~ /\/rm$/) { check_rm(tok, m); continue }
        # ラッパー検知: rm 以外のコマンドの引数に rm が語として現れる（xargs rm、
        # find -exec rm 等）とターゲットを検証できないため unsafe
        # クォートの中の語は数えない。ただしコマンド置換（$( や `）を含むセグメントは
        # クォートの中でも実行されるので、クォートを外して全体を見る
        s = seg
        if (s ~ /\$\(|`/) s = unq(s)
        else {
          gsub(/"[^"]*"/, "", s)
          gsub(/'\''[^'\'']*'\''/, "", s)
        }
        # git rm は rm ではない（追跡ファイルの削除で、git から戻せる）
        gsub(/(^|[ \t(`])git[ \t]+rm([ \t]|$)/, " ", s)
        if (s ~ /(^|[ \t(`])rm([ \t)`]|$)/) { bad = 1; continue }
        if (head == "cd") { do_cd(tok, m); continue }
        # 単独の変数代入セグメントを記録（値を解決できるものだけ）
        if (m == 1 && head ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
          eq = index(head, "=")
          t = resolve(substr(head, eq + 1), 0)
          if (t != "") vars[substr(head, 1, eq - 1)] = t
        }
      }
      if (bad) print "unsafe"
    }
  ')
  [ -n "$unsafe" ] && reason='rm による再帰削除（一時領域外）'
fi

# 通常の git push は通し、取り消せないもの（履歴の上書き・リモートの削除）だけ確認する。
# 引数の値（クォートされた "+main" 等）まで見るため keep 形をセグメント単位で解析する。
# トレードオフ: 変数に入った refspec / オプション（$REF が +main 等）は検知しない。
if [ -z "$reason" ]; then
  case $cmd in *push*)
    [ -n "$kept" ] || kept=$(tokenize keep)
    forced=$(printf '%s' "$kept" | awk '
      function unq(s) { gsub(/["'\'']/, "", s); return s }
      BEGIN { SQ = sprintf("%c", 39) }
      { buf = buf $0 "\n" }
      END {
        n = split(buf, segs, /[;&|\n]+/)
        for (i = 1; i <= n; i++) {
          m = split(segs[i], tok, /[ \t]+/)
          g = 0   # 0: git を探す / 1: サブコマンドを探す / 2: push の引数
          sawopt = 0; skipq = ""
          for (j = 1; j <= m; j++) {
            t = unq(tok[j])
            gsub(/[`)}]+$/, "", t)
            # x=$(git push ...) や (git push ...) のように記号の直後に来る git も拾う
            if (g == 0) { if (t ~ /(^|[`(=\/])git$/) g = 1; continue }
            if (g == 1) {
              # push の前のオプション（-C path、--git-dir path 等）は値ごと読み飛ばす。
              # 値が空白入りのクォートなら、閉じクォートのトークンまでが値
              raw = tok[j]
              if (skipq != "") { if (substr(raw, length(raw)) == skipq) skipq = ""; continue }
              if (substr(t, 1, 1) == "-") { sawopt = 1; continue }
              if (t == "push") { g = 2; continue }
              if (!sawopt) break
              sawopt = 0
              q = substr(raw, 1, 1)
              if ((q == "\"" || q == SQ) && (length(raw) == 1 || substr(raw, length(raw)) != q)) skipq = q
              continue
            }
            if (t ~ /^--(force|delete|mirror|prune)/ || t ~ /^-[A-Za-z]*[fd]/ || t ~ /^[+:]/) { print "forced"; exit }
          }
        }
      }
    ')
    [ -n "$forced" ] && reason='git push による上書き・削除（force / +refspec / --delete / :branch）'
    ;;
  esac
fi

if [ -n "$reason" ]; then
  # PreToolUse の ask 起因の許可プロンプトでは Notification イベントが発火せず
  # notify.sh が呼ばれないため、ここで直接通知する（原則4: awareness）。
  tmux_info=$(tmux display-message -p -t "$TMUX_PANE" '#S:#W' 2>/dev/null)
  terminal-notifier -title "Claude Code: ${tmux_info}" -message "確認が必要: ${reason}" -sound default >/dev/null 2>&1
  jq -n --arg r "$reason" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: ("確認が必要: " + $r)}}'
fi
exit 0
