#!/bin/bash
# bash で動かす前提（README の起動手順が `bash init.sh`）。zsh 専用構文（glob 修飾子 (N) 等）は使わない。

DOTFILES_ROOT=$(ghq root)/github.com/kowwwwji/dotfiles

# ドットファイルのシンボリックリンク作成
# 注: .gitignore はこのリポジトリ専用のため $HOME に張らない（global 用は .gitignore_global）。
for i in ./.* ; do
  [[ "$i" == "./." || "$i" == "./.." || "$i" == "./init.sh" || "$i" == "./.gitignore" ]] && continue
  [[ -f "$i" ]] && ln -nfs "${DOTFILES_ROOT}/${i##./}" "${HOME}/${i##./}"
done
# 旧構成（repo の .gitignore を global 兼用で ~/.gitignore に張っていた）の名残は
# 誤参照のもとになるため掃除する。
[[ -L "${HOME}/.gitignore" ]] && rm "${HOME}/.gitignore"

# vim
mkdir -p "${HOME}/.config/vim/"
ln -nfs "${DOTFILES_ROOT}/.config/vim/plugins" "${HOME}/.config/vim/"
ln -nfs "${DOTFILES_ROOT}/.config/vim/UltiSnips" "${HOME}/.config/vim/"
ln -nfs "${DOTFILES_ROOT}/.config/vim/coc-settings.json" "${HOME}/.config/vim/coc-settings.json"

# lazy
mkdir -p "${HOME}/.config/lazydocker"
mkdir -p "${HOME}/.config/lazygit"
ln -nfs "${DOTFILES_ROOT}/.config/lazydocker/config.yml" "${HOME}/.config/lazydocker/config.yml"
ln -nfs "${DOTFILES_ROOT}/.config/lazygit/config.yml" "${HOME}/.config/lazygit/config.yml"
ln -nfs "${DOTFILES_ROOT}/.config/lazygit/scripts" "${HOME}/.config/lazygit/"

# programing
ln -nfs "${DOTFILES_ROOT}/.config/nvim" "${HOME}/.config/"
ln -nfs "${DOTFILES_ROOT}/.config/sheldon" "${HOME}/.config/"
ln -nfs "${DOTFILES_ROOT}/.config/wezterm" "${HOME}/.config/"
ln -nfs "${DOTFILES_ROOT}/.config/ghostty" "${HOME}/.config/"
ln -nfs "${DOTFILES_ROOT}/.config/aerospace" "${HOME}/.config/"
ln -nfs "${DOTFILES_ROOT}/.config/borders" "${HOME}/.config/"
ln -nfs "${DOTFILES_ROOT}/.config/sketchybar" "${HOME}/.config/"
# memo: 旧構成の名残で ~/.config/memo がディレクトリごと repo への symlink だと、
# ln がリンクを貫通して repo 側の実ファイルを自己参照リンクに置き換えてしまう。
# 実ディレクトリに正してから file 単位でリンクする。
[[ -L "${HOME}/.config/memo" ]] && rm "${HOME}/.config/memo"
mkdir -p "${HOME}/.config/memo"
ln -nfs "${DOTFILES_ROOT}/.config/memo/config.toml" "${HOME}/.config/memo/config.toml"

# herdr: ~/.config/herdr にはログ・ソケットの実体が置かれるため、
# ディレクトリごとではなく config.toml だけを file 単位でリンクする
mkdir -p "${HOME}/.config/herdr"
ln -nfs "${DOTFILES_ROOT}/.config/herdr/config.toml" "${HOME}/.config/herdr/config.toml"

mkdir -p "${HOME}/.config/karabiner/assets"
# karabiner.json は symlink せず sync で配布（Karabiner が保存時にファイルを置き換えて
# symlink が切れるため。詳細は CLAUDE.md）。jq 未導入時の扱いは claude-settings-sync と同じ。
if command -v jq >/dev/null 2>&1; then
  sh "${DOTFILES_ROOT}/.scripts/karabiner-settings-sync"
else
  echo "jq が未インストールのため karabiner-settings-sync をスキップ（brew bundle 後に再実行してください）"
fi
ln -nfs "${DOTFILES_ROOT}/.config/karabiner/assets/complex_modifications" "${HOME}/.config/karabiner/assets/complex_modifications"

mkdir -p "${HOME}/.config/git/"
touch "${HOME}/.config/git/.gitconfig.local"
mkdir -p "${HOME}/.ssh"
touch "${HOME}/.ssh/config"

ln -nfs "${DOTFILES_ROOT}/.zsh" "$HOME"
ln -nfs "${DOTFILES_ROOT}/.scripts" "$HOME"

# VSCode
VSCODE_USER_DIR="${HOME}/Library/Application Support/Code/User"
if [[ -d "$VSCODE_USER_DIR" ]]; then
  for i in ./.vscode/*; do
    cp "${DOTFILES_ROOT}/${i#./}" "$VSCODE_USER_DIR${i##./.vscode}"
  done
fi

# claude
mkdir -p "${HOME}/.claude/hooks"
ln -nfs "${DOTFILES_ROOT}/dot_claude/skills" "${HOME}/.claude/skills"
# 旧構成（dot_claude/rules を ~/.claude/rules に張っていた）の名残は guides への
# 改名でダングリングリンクになるため掃除する。
[[ -L "${HOME}/.claude/rules" ]] && rm "${HOME}/.claude/rules"
ln -nfs "${DOTFILES_ROOT}/dot_claude/guides" "${HOME}/.claude/guides"
ln -nfs "${DOTFILES_ROOT}/dot_claude/CLAUDE.md" "${HOME}/.claude/CLAUDE.md"
# settings.json は symlink せずマージ生成（Claude Code が /model 等を書き込むため。詳細は CLAUDE.md）
# 注: jq は brew bundle で入るため、フレッシュPCでは init.sh 時点で未インストール。
#     その場合はスキップし、brew bundle 後に `.scripts/claude-settings-sync` を再実行すれば効く。
if command -v jq >/dev/null 2>&1; then
  sh "${DOTFILES_ROOT}/.scripts/claude-settings-sync"
else
  echo "jq が未インストールのため claude-settings-sync をスキップ（brew bundle 後に再実行してください）"
fi
# user スコープ MCP は ~/.claude.json が置き場所のため symlink 不可。claude CLI 経由で配布（詳細は CLAUDE.md）
if command -v claude >/dev/null 2>&1; then
  sh "${DOTFILES_ROOT}/.scripts/claude-mcp-sync"
else
  echo "claude が未インストールのため claude-mcp-sync をスキップ（Claude Code 導入後に再実行してください）"
fi
ln -nfs "${DOTFILES_ROOT}/dot_claude/statusline-command.sh" "${HOME}/.claude/statusline-command.sh"
# statusline から呼ぶモデル個別の週次上限の取得スクリプト
ln -nfs "${DOTFILES_ROOT}/dot_claude/usage-limits.sh" "${HOME}/.claude/usage-limits.sh"
# 旧構成（ローカル集計で按分する model-share.sh を張っていた）の名残はダングリング
# リンクになるため掃除する。キャッシュも残骸になるので併せて消す。
[[ -L "${HOME}/.claude/model-share.sh" ]] && rm "${HOME}/.claude/model-share.sh"
rm -f "${HOME}/.claude/cache/model-share.json"
# agents: 汎用 agent は ~/.claude/agents/ へ個別リンク（ローカル専用 agent も同居するため。
# 新規追加時はここに1行足す）。このリポジトリ専用 agent（dotfiles-reviewer 等）は
# .claude/agents/ に実体を置くのでリンク不要。
mkdir -p "${HOME}/.claude/agents"
ln -nfs "${DOTFILES_ROOT}/dot_claude/agents/code-reviewer.md" "${HOME}/.claude/agents/code-reviewer.md"
ln -nfs "${DOTFILES_ROOT}/dot_claude/agents/security-auditor.md" "${HOME}/.claude/agents/security-auditor.md"
# 旧構成（dotfiles-reviewer を ~/.claude/agents/ へ張っていた）のダングリングリンクを掃除する。
[[ -L "${HOME}/.claude/agents/dotfiles-reviewer.md" ]] && rm "${HOME}/.claude/agents/dotfiles-reviewer.md"
# hooks: dot_claude/hooks/ 配下は個別リンク（新規追加時はここに1行足す）
ln -nfs "${DOTFILES_ROOT}/dot_claude/hooks/notify.sh" "${HOME}/.claude/hooks/notify.sh"
ln -nfs "${DOTFILES_ROOT}/dot_claude/hooks/stop.sh" "${HOME}/.claude/hooks/stop.sh"
ln -nfs "${DOTFILES_ROOT}/dot_claude/hooks/session-start.sh" "${HOME}/.claude/hooks/session-start.sh"
ln -nfs "${DOTFILES_ROOT}/dot_claude/hooks/pane-state.sh" "${HOME}/.claude/hooks/pane-state.sh"
ln -nfs "${DOTFILES_ROOT}/dot_claude/hooks/pre-bash-guard.sh" "${HOME}/.claude/hooks/pre-bash-guard.sh"
ln -nfs "${DOTFILES_ROOT}/dot_claude/hooks/ask-notify.sh" "${HOME}/.claude/hooks/ask-notify.sh"
ln -nfs "${DOTFILES_ROOT}/dot_claude/hooks/revise-claude-md-gate.sh" "${HOME}/.claude/hooks/revise-claude-md-gate.sh"
# 旧構成（メイン作業ツリーの編集に確認を挟む require-worktree.sh を張っていた）の
# ダングリングリンクを掃除する。
[[ -L "${HOME}/.claude/hooks/require-worktree.sh" ]] && rm "${HOME}/.claude/hooks/require-worktree.sh"

# mise: .tool-versions と config.toml の言語ランタイム + Go/npm製CLIツールを導入
# config は mise 未導入でも先に配置する（brew bundle 後の mise がそのまま読めるように）
mkdir -p "${HOME}/.config/mise"
ln -nfs "${DOTFILES_ROOT}/.config/mise/config.toml" "${HOME}/.config/mise/config.toml"
# 注: mise は brew bundle で入るため、フレッシュPCでは init.sh 時点で未インストール。
#     その場合はスキップし、brew bundle 後に init.sh を再実行（または `mise install`）すれば効く。
if command -v mise >/dev/null 2>&1; then
  # mise は config を実体パスで信頼管理するため、symlink 先のリポジトリパスを明示的に trust する
  # （デフォルト信頼パスは ~/.config/mise 直下のみ。trust しないと mise install が失敗する）
  mise trust "${DOTFILES_ROOT}/.config/mise/config.toml"
  mise install
  # mermaid-cli: mise の npm バックエンドは依存の install スクリプトを実行しないため、
  # puppeteer が描画に使うブラウザ（~/.cache/puppeteer）が入らない。同梱 puppeteer の
  # postinstall を流して取得する（取得済みならダウンロードは起きない）。
  # 同梱 puppeteer は npm の global prefix 構成（lib/node_modules/<pkg>/node_modules/puppeteer）
  # に置かれるが、階層を固定せず find で探す（mise 側の配置変更に追従させるため）。
  mermaid_dir=$(mise where npm:@mermaid-js/mermaid-cli 2>/dev/null)
  puppeteer_dir=""
  if [[ -n "$mermaid_dir" ]]; then
    puppeteer_dir=$(find "$mermaid_dir" -maxdepth 8 -type d -path '*/node_modules/puppeteer' 2>/dev/null | head -n 1)
  fi
  if [[ -n "$puppeteer_dir" && -f "$puppeteer_dir/install.mjs" ]]; then
    (cd "$puppeteer_dir" && mise exec -- node install.mjs)
  else
    echo "mermaid-cli 同梱の puppeteer が見つからないためブラウザ取得をスキップ（mmdc が描画できなければここを確認）"
  fi
else
  echo "mise が未インストールのため mise install をスキップ（brew bundle 後に再実行してください）"
fi

# serena: serena_config.yml は symlink せずマージ生成（serena が projects を自動書き込みし、
# machine 固有・秘匿キーを含むため。詳細は CLAUDE.md）
# 注: yq は上の mise install で入る（.tool-versions の go バックエンド）。mise 未導入や
#     shim が PATH に乗る前（mise 導入直後の同じシェル）はスキップし、新しいシェルで
#     `.scripts/serena-settings-sync` を再実行すれば効く。
#     存在確認を command -v でなく実行で行う理由は serena-settings-sync 側のコメントが正
if yq --version >/dev/null 2>&1; then
  sh "${DOTFILES_ROOT}/.scripts/serena-settings-sync"
else
  echo "yq が使えないため serena-settings-sync をスキップ（mise install 後、新しいシェルで再実行してください）"
fi

# gh-dash の設定配置（本体は mise で入る → .config/mise/config.toml）
mkdir -p "${HOME}/.config/gh-dash"
ln -nfs "${DOTFILES_ROOT}/.config/gh-dash/config.yml" "${HOME}/.config/gh-dash/config.yml"

# brew autoupdate: brew update を毎日自動実行する launchd ジョブを登録（冪等）
# 注: homebrew/autoupdate tap は brew bundle で入る。フレッシュPCでは init.sh 時点で
#     未導入のためスキップし、brew bundle 後に init.sh を再実行すれば有効になる。
if command -v brew >/dev/null 2>&1 && autoupdate_status=$(brew autoupdate status 2>/dev/null); then
  echo "$autoupdate_status" | grep -q "running" || brew autoupdate start
else
  echo "brew または homebrew/autoupdate tap が未導入のため brew autoupdate start をスキップ（brew bundle 後に再実行してください）"
fi

# window management: borders / sketchybar は brew services (launchd) で常駐管理。
# 一度 start すれば LaunchAgent が登録され、以降はログイン毎に自動起動する。
# aerospace 自身は start-at-login = true でログイン項目を管理するためここでは扱わない。
for svc in borders sketchybar; do
  if brew list "$svc" >/dev/null 2>&1; then
    # ${svc} のブレースは意図的: zsh で流用したときクォート内でも $svc[ が添字と解釈されるため（bash では不要だが害も無い）
    brew services list | grep -qE "^${svc}[[:space:]]+started" || brew services start "$svc"
  else
    echo "$svc が未インストールのため brew services start をスキップ（brew bundle 後に再実行してください）"
  fi
done

# macOS: システム設定の GUI で手動設定していた項目を defaults で再現する（冪等）
sh "${DOTFILES_ROOT}/.scripts/macos-defaults"

# terminal-browser: ターミナル内で Web を表示するブラウザ（https://terminal-browser.com/）
# 注: brew 未提供・GitHub releases にバイナリ添付も無いため、公式インストーラ
#     （sha256 検証付きで ~/.local/share/terminal-browser へ展開、~/.local/bin にラッパー配置）
#     が唯一の導入経路。導入済みなら更新はツール側に任せてスキップする。
if [[ ! -x "${HOME}/.local/bin/terminal-browser" ]]; then
  curl -fsSL https://terminal-browser.sh/install | bash
fi

# iOS シミュレータ: Xcode 本体（Brewfile の mas）にはランタイムが付かないので別に入れる。
# 無いと iOS 向けのビルドは通っても、シミュレータで起動して確かめられない。
# 注: 8GB 前後のダウンロード。入っていれば何もしない（更新は Xcode 側に任せる）。
#     Xcode が未導入・ライセンス未同意のうちは xcodebuild が失敗するのでスキップし、
#     Xcode を一度開いて同意したあとに init.sh を再実行すれば入る。
if xcodebuild -version >/dev/null 2>&1; then
  if ! xcrun simctl list runtimes 2>/dev/null | grep -q '^iOS '; then
    xcodebuild -downloadPlatform iOS
  fi
else
  echo "Xcode が使えないため iOS シミュレータの導入をスキップ（Xcode を開いてライセンスに同意したあと再実行してください）"
fi

# archify: アーキテクチャ図を生成する Claude Code の skill（https://github.com/tt-a1i/archify）
# 注: ~/.claude/skills は dot_claude/skills への symlink のため実体がリポジトリ内に落ちるが、
#     追跡しない（理由は .gitignore 参照）。各PCでここから導入し、更新はツール側に任せる
#     （`npx skills update -g`）。npx は mise の node で入るため、フレッシュPCでは
#     mise install 後に init.sh を再実行すれば入る。
if command -v npx >/dev/null 2>&1; then
  if [[ ! -d "${HOME}/.claude/skills/archify" ]]; then
    npx -y skills add tt-a1i/archify -g -a claude-code -s archify -y
  fi
else
  echo "npx が未インストールのため archify skill の導入をスキップ（mise install 後に再実行してください）"
fi

# tmux
TPM_ROOT="${HOME}/.tmux/plugins/tpm"
[[ ! -e "$TPM_ROOT" ]] && git clone https://github.com/tmux-plugins/tpm "$TPM_ROOT"
mkdir -p "${HOME}/.tmux"
ln -nfs "${DOTFILES_ROOT}/.tmux/.tmux.dev.conf" "${HOME}/.tmux/.tmux.dev.conf"
ln -nfs "${DOTFILES_ROOT}/.tmux/git-status.sh" "${HOME}/.tmux/git-status.sh"
ln -nfs "${DOTFILES_ROOT}/.tmux/session-alerts.sh" "${HOME}/.tmux/session-alerts.sh"
ln -nfs "${DOTFILES_ROOT}/.tmux/loadavg.sh" "${HOME}/.tmux/loadavg.sh"
ln -nfs "${DOTFILES_ROOT}/.tmux/reload.sh" "${HOME}/.tmux/reload.sh"

# tmux-which-key: メニュー定義をリポジトリ管理の実体へ向ける
# 注: plugin ディレクトリ内の config.yaml は plugin 側で gitignore された
#     カスタマイズ用パス。plugin 本体は tmux 内で prefix+I (TPM) で入るため、
#     フレッシュPCではプラグインインストール後に init.sh を再実行すれば張られる。
WHICH_KEY_ROOT="${HOME}/.tmux/plugins/tmux-which-key"
if [[ -d "$WHICH_KEY_ROOT" ]]; then
  ln -nfs "${DOTFILES_ROOT}/.tmux/which-key.yaml" "${WHICH_KEY_ROOT}/config.yaml"
else
  echo "tmux-which-key が未インストールのため config.yaml の symlink をスキップ（tmux で prefix+I 後に再実行してください）"
fi
