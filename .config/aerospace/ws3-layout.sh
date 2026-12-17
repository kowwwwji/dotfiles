#!/bin/sh

# WS3（縦置き PL2390）を既定配置に組み直す。配置は PC ごとに違う（下の ROWS が正）。
# Dayo は予定と Todo を 1 本の時間軸で見る自作アプリ（kowwwwji/dayo）。
# 予定は常時見えるよう tiles に置く。ドキュメント参照は WS3 全面で見るため段に組み込まない
# （WS3 へ送った窓は floating のまま残るので、fullscreen で全面にする）。
#
# aerospace のツリー構造は実行時状態で、窓の開き直しや再起動で崩れる。配置を設定で
# 宣言する手段が無いため、CLI で毎回同じ手順を踏んで組み直す。
#
# 手順の Why:
# - flatten 直後の root 内の並びは安定しない。先頭以外の窓を上→下・左→右の順に一度
#   別 WS へ出して戻し、root 末尾へ追加される性質で並びを確定させる（退避先は
#   名前付き WS。空になれば消える）。
# - 束（`+` でつないだ窓）を先に組む。2 窓目を join-with で「直上の窓」（= 束の 1 窓目）と
#   まとめる。束の向きは入れ子の正規化（opposite-orientation）に任せ、段に入れた後で
#   向きなしの accordion を当てる（先に向きを指定しても段に入れた時点で反転されるため）。
# - 段の 2 要素目は join-with で 1 要素目と同じコンテナにまとめる。join-with は窓から
#   しか打てず、束の中の窓から打つと束から抜けてしまうため、単独窓の側から束へ向けて打つ。
#   新しい入れ子コンテナが引くレイアウトは状況で変わるため、結合後に段の指定
#   （h_tiles / h_accordion）を明示的に当てる。
# - 幅は px の絶対指定（resize width N）。WS3 は PL2390 固定運用なので比率でなく px で足りる。
#   指定した窓以外は残り幅を分け合う（accordion の段では意味を持たない）。
# - 無い窓は読み飛ばす（残っている窓だけで同じ順に積む）。

WS=3
TMP_WS="ws${WS}-rebuild"
# 1 行 = 1 段。上から順に、同じ段は左から順に要素を並べる（1 段 2 要素まで想定）。
# 行頭に `accordion` を置くとその段を accordion にする（省略時は左右 tiles）。
# 要素は bundle id。`a+b` と書くとその位置に a / b の accordion を置く（束は 2 窓まで、
# 1 段に束は 1 つまで）。`bundle-id:幅px` で幅を固定できる（省略時は残り幅を均等に分け合う）。
# 幅は inner gap の半分（5px）を含めて数えられるため、実際の窓幅は指定より 5px 狭くなる。
# `bundle-id@タイトル` でタイトルが一致する窓に絞れる（同じアプリの複数窓から 1 つを選ぶとき用）。
# タイトルは拡張正規表現の部分一致で、表示言語で変わるため `|` で併記する（`:` `+` 空白は使えない）
#
# 配置は machine ラベル（DOTFILES_HOST。Brewfile の出し分けと同じもの）で選ぶ。
# aerospace は launchd から起動され zsh の設定を通らないため、環境変数には載っていない。
# 定義元の ~/.zsh/local.zsh から直接読む（手で実行したときは環境変数が先に効く）。
HOST=${DOTFILES_HOST:-$(sed -n 's/^[[:space:]]*export DOTFILES_HOST=["'\'']*\([A-Za-z0-9_-]*\).*/\1/p' "$HOME/.zsh/local.zsh" 2>/dev/null | tail -n 1)}
case $HOST in
  work)
    # 上段 Dayo ／ 下段 ミュージック（通常のウィンドウ。ミニプレーヤーも開いていると
    # 同じ bundle id で先に拾われうるため、タイトルの完全一致で絞る）
    ROWS='com.kowwwwji.Dayo
com.apple.Music@^(ミュージック|Music)$'
    ;;
  *)
    # 上段 Dayo ／ 下段 左 X・右 ミュージックのミニプレーヤー
    # （ミニプレーヤーは幅 320〜600px しか取れないため、その幅を固定して残りを X に渡す）
    # X は Chrome の PWA。bundle id 末尾の app id は起動 URL から決まるため、どの PC で入れても同じになる
    ROWS='com.kowwwwji.Dayo
com.google.Chrome.app.lodlkdfmihgonocnmddehnfgiljnadcf com.apple.Music@ミニプレーヤー|MiniPlayer:349'
    ;;
esac

# $1 = bundle-id[@タイトル]
win_id() {
  app=${1%%@*}
  title=${1#"$app"}
  title=${title#@}
  aerospace list-windows --workspace "$WS" --app-bundle-id "$app" --format '%{window-id} %{window-title}' 2>/dev/null \
    | while read -r id t; do
        printf '%s\n' "$t" | grep -Eq -- "$title" && { echo "$id"; break; }
      done
}

# 「すでにその状態」でも exit 0 で告知が出るだけなので、告知は捨てる
quiet() { "$@" >/dev/null 2>&1; }

# 要素（id[:幅][+id[:幅]]）を空白区切りの window-id 列にする
ids_of() { printf '%s' "$1" | sed 's/:[0-9]*//g' | tr '+' ' '; }

# ROWS を「段のレイアウト 要素 ...（段ごとに改行区切り）」に解決する。要素は
# window-id[:幅] を + でつないだもの。開いていないアプリは落とす
ROW_IDS=$(printf '%s\n' "$ROWS" | while IFS= read -r row; do
  # NOTE: $( ) の中では case のパターン末尾 ')' が置換の閉じと誤解釈されるため if で判定する
  layout=h_tiles
  if [ "${row%% *}" = accordion ]; then
    layout=h_accordion
    row=${row#accordion }
  fi
  ids=''
  for entry in $row; do
    group=''
    for part in $(printf '%s' "$entry" | tr '+' ' '); do
      app=${part%%:*}
      width=${part#"$app"}
      id=$(win_id "$app")
      [ -n "$id" ] && group="${group:+$group+}$id$width"
    done
    [ -n "$group" ] && ids="$ids $group"
  done
  [ -n "$ids" ] && printf '%s%s\n' "$layout" "$ids"
done)

ALL_IDS=$(printf '%s\n' "$ROW_IDS" | sed 's/^[a-z_]* *//' | while IFS= read -r row; do ids_of "$row"; echo; done | tr '\n' ' ')
[ -z "$(printf '%s' "$ALL_IDS" | tr -d ' ')" ] && exit 0

for id in $ALL_IDS; do
  quiet aerospace layout tiling --window-id "$id"
done

# ROWS に無い窓が tiles に載っていると段の並びに割り込むため floating へ戻す
# （WS3 の tiles は段構成専用。参照用の窓は floating のまま fullscreen で全面にして使う）
aerospace list-windows --workspace "$WS" --format '%{window-id} %{window-layout}' | while read -r id layout; do
  case " $ALL_IDS " in
    *" $id "*) continue ;;
  esac
  case $layout in
    *_tiles | *_accordion) quiet aerospace layout floating --window-id "$id" ;;
  esac
done

aerospace flatten-workspace-tree --workspace "$WS"

# 先頭（最上段の 1 窓目）はそのまま、残りを順に入れ直して並びを固定する
first=1
for id in $ALL_IDS; do
  if [ "$first" = 1 ]; then
    first=0
    continue
  fi
  aerospace move-node-to-workspace --window-id "$id" "$TMP_WS" \
    && aerospace move-node-to-workspace --window-id "$id" "$WS"
done

quiet aerospace layout --workspace "$WS" --root v_tiles

# 段ごとに束を組む → 段の 2 要素をまとめて段のレイアウトを当てる → 束に accordion を当てる
# （既定 IFS の read で先頭語を layout、残りを row に分ける）
printf '%s\n' "$ROW_IDS" | while read -r layout row; do
  for entry in $row; do
    set -- $(ids_of "$entry")
    [ $# -ge 2 ] && aerospace join-with --window-id "$2" up
  done

  set -- $row
  if [ $# -ge 2 ]; then
    a=$(ids_of "$1")
    b=$(ids_of "$2")
    anchor=''
    if [ "$b" = "${b% *}" ]; then
      aerospace join-with --window-id "$b" up && anchor=$b
    elif [ "$a" = "${a% *}" ]; then
      aerospace join-with --window-id "$a" down && anchor=$a
    else
      echo "ws3-layout: 束どうしは同じ段に置けない: $row" >&2
    fi
    [ -n "$anchor" ] && quiet aerospace layout --window-id "$anchor" "$layout"
  fi

  for entry in $row; do
    set -- $(ids_of "$entry")
    [ $# -ge 2 ] && quiet aerospace layout --window-id "$2" accordion
  done
done

# 幅指定があれば最後に当てる（段・束を組み終えてからでないと効く対象が定まらない）。
# 要素が 1 つの段は全幅を使う（分け合う相手が無く、その窓への resize width も失敗する）
printf '%s\n' "$ROW_IDS" | while read -r layout row; do
  set -- $row
  [ $# -ge 2 ] || continue
  for part in $(printf '%s' "$row" | tr '+' ' '); do
    if [ "$part" != "${part#*:}" ]; then
      aerospace resize --window-id "${part%%:*}" width "${part#*:}"
    fi
  done
done
