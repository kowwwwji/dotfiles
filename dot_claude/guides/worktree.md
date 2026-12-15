# worktree 作成の手順（gwq を使う）

> 本体（~/.claude/CLAUDE.md）からポインタで参照。worktree を切って作業するときに読む。

- **worktree の作成は `gwq add -b <branch>`**。素の `git worktree add` や
  EnterWorktree での新規作成（`name` 指定）は使わない。
- **Why**: gwq の規約パス外に作った worktree は `gwq get` / `gwq-window`（fzf →
  tmux window 切替）の一覧に載らず、ghq → gwq → tmux window の統合ワークフローと
  可視性から外れる。
- **ブランチ名は `type/短い説明`**（type はコミット規約と同じ語彙: add / fix /
  refactor / docs / update / delete。例: `add/worktree-rule`）。対応するタスクが
  Linear にあれば ID を説明の前に入れる（例: `fix/MOV-677-settings-sync`）。
  Linear はブランチ名中の ID で issue へ自動リンクする。`gwq-window` が tmux の
  window 名にブランチ名をそのまま使うため、説明は短く保つ。
- **`gwq add -b <branch>` に起点（`origin/main` など）を渡さない**。2 つ目の引数は
  置き場所として解釈される。最新の main から始めるときは、作成後に worktree 内で
  `git reset --hard origin/main` する。
- パスは `gwq get <branch>` で解決する。
- Claude Code セッションを worktree へ移すときは EnterWorktree を `path` 指定
  （`gwq get` の結果）で使う。Bash の `cd` はハーネスが元のディレクトリへ戻すため
  セッションの cwd は変わらない。元の場所へ戻るのは ExitWorktree の
  `action: "keep"`（`path` で入った worktree は remove 対象にならない）。
- ブランチ作成〜push〜draft PR までまとめて始めるときは `git-start -w <branch>`。
  PR 作成という外向き操作を含むため、ユーザーがそう指示したときだけ使う。
- 片付けは ベースブランチへの取り込み後に `gwq remove <branch>` と不要ブランチの削除。
