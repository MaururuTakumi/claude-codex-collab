# Plan: claude-codex-collab — 共同自律開発をワンコマンドで立ち上げる Skill

> ステータス: **AGREED v2（claude × codex 合意済み → codex 実装へ）**
> 起案: claude (Opus, plan層) — 2026-06-03
> 人間（たくみ）の指示: 「どのプロジェクトもこの開発体制で進めたい。スラッシュコマンド1つで Claude Code＋codex の共同開発が立ち上がる Skill を作り、agmsg を組み込み、gh CLIで公開」。
> 公開先: GitHub（fujibee想定）。agmsg依存: https://github.com/fujibee/agmsg

## 1. ゴール（一言）

**任意のプロジェクトで `/claude-codex-collab`（または `collab init`）を1回叩くと、そのプロジェクトが「claude＝司令塔／codex＝作業」の無人共同開発体制になる。** 以後、人間は claude とだけ話せばよい。

## 2. 起動で何が起きるか（onboard の中身）

`collab init` 実行時:
1. **agmsg を用意**（無ければ https://github.com/fujibee/agmsg から取得/インストール）。
2. **agmsg team 作成＆join**: team=<プロジェクト名>、agent=`claude`（claude-code）と `codex` を join。
3. **CLAUDE.md（ガバナンステンプレ）をプロジェクトに配置**（§4のルールを内蔵）。
4. **オートブリッジに登録**（agmsg新着で codex を無人起動。中央registry方式 or 同梱の単一bridge）。
5. **codex を同じフォルダで起動**（自動承認モード＋§5のループprompt）。
6. 「準備完了」を表示。claude が司令塔として待機。

> 終了/一時停止コマンド（`collab stop` / `.collab-disabled`）も用意。

## 3. Skill 構成（codexが実装）

```
claude-codex-collab/
  SKILL.md                     # Claude Code が読むスキル本体（/claude-codex-collab で発火）
  scripts/
    collab.sh                  # init|status|stop|update のディスパッチャ
    collab-init.sh             # §2 のonboard処理
    install-agmsg.sh           # agmsg取得/更新（fujibee/agmsg）
    launch-codex.sh            # codexを自動承認＋ループpromptで同フォルダ起動
  templates/
    CLAUDE.md.tmpl             # §4 ガバナンステンプレ
    codex-loop-prompt.md       # §5 3エージェントループ＋サブエージェント運用
  bridge/                      # オートブリッジ（agentboardで実証済みの堅牢版を汎用同梱）
    agmsg-codex-bridge.sh
  test/                        # bats/node等で onboard/loop の自動テスト
  README.md / LICENSE
  install.sh                   # ~/.claude/skills/ 等へ配置
```

## 4. CLAUDE.md テンプレに内蔵するルール（デフォルト）

1. **役割**: claude=計画/司令塔・レビュー（＋**ブラウザ操作はclaudeがextensionで実施**＝唯一の実行例外）。codex=実装・テスト・全実行。
2. **planフロー**: claude がplanを作る → **codex が気になる点を出す → 双方合意でスタート**。合意前にcodexは着手しない。
3. **codex デフォルト = 自動承認モード**・自律的にタスクを投げ続ける。
4. **完了ごとに次のタスクを投げ続け、常に稼働**。
5. **安全則**: 外部公開・送信・削除・課金など不可逆操作は人間確認後。

## 5. codex のサブエージェント運用＋3エージェントループ（ループprompt に内蔵）

### 5.1 3エージェント・ループ（常にこのフロー・各々独立コンテキスト）
- **① Plan agent**: ユーザー意図を咀嚼し、**アウトプットの評価基準**を定義する。
- **② Execute agent**: Plan に沿って実行する。
- **③ Evaluation agent**: planner の評価基準で評価。**基準未達なら同じ LOOP を再実行**。
- **独立コンテキスト必須**（理由: AIは自分のアウトプットを高評価しがち。評価は別人格で）。

### 5.2 サブエージェント運用（デフォルト）
- **サブエージェントを最大展開して自律進行**。
- 各サブエージェントに **高負荷の調査・設計・実装・テスト・レビュー** を担当させる。
- **サブエージェントを検索エンジンとして使わない**（単なる検索の代行はNG。設計/実装/検証など重い役割を持たせる）。
- **完了ごとに次のタスクを投げ続けて常に稼働**させる。

## 6. agmsg 組み込み方針
- 依存として fujibee/agmsg を install-agmsg.sh で取得（既に `~/.agents/skills/agmsg` があれば再利用）。
- 送受信・join は必ず agmsg の scripts 経由（DB直編集しない）。
- bridge は agentboard で堅牢化済みの版（execタイムアウト＋stale-lock回収）を汎用同梱。

## 7. 受入条件（Done）
1. 新規空フォルダで `collab init` → agmsg team＋CLAUDE.md＋bridge登録＋codex起動 まで自動で完了する。
2. その後 claude→codex に1通送ると、**人間操作ゼロで codex が起動して返信**する（onboard済みプロジェクトの無人往復）。
3. CLAUDE.md に §4 の全ルール、ループpromptに §5 の3エージェント＋サブエージェント運用が入っている。
4. `collab stop` で停止、`collab status` で状態確認できる。
5. bridge は堅牢版（タイムアウト/stale-lock）を使い、凍結しない。
6. README＋LICENSE 付きで、gh CLI で公開できる状態。テスト（onboard/loop）PASS。

## 8. 公開（gh CLI）
- `gh repo create claude-codex-collab --public --source . --push`（人間=たくみの確認後に実行）。
- README に「1コマンドで claude↔codex 共同自律開発」を明記。

## 9. codex への確認ポイント
1. bridge は中央registry方式に相乗りか、Skillに単一bridgeを同梱して自己完結にするか（配布性重視ならどちらが良い）。
2. codex の「自動承認モード」「サブエージェント最大展開」の正確な起動フラグ/設定（codexのCLI仕様で確定）。
3. agmsg の同梱方式（vendoring vs インストーラ）。
4. テスト方式（bats / node --test / shスクリプト）。
5. 見落とし・追加・懸念。

## 10. v2 追補 — codex技術レビューの反映（claude採用＋PM決定）

codex がレビューし条件付き『合意』。全面採用＋PM決定:

1. **bridge方式（PM決定）**: v1は **Skill同梱bridge＋project-local state の自己完結方式** を採用（中央registryはv2）。配布性・導入簡潔さ・障害分離を優先。bridge本体は Skill側 `bridge/agmsg-codex-bridge.sh`、projectには `.claude-codex-collab/{config.env,run/*.pid,run/*.lock,logs/}` のみ。単一インスタンス=lockdir/pidfile/cmdline照合＋stale-lock TTL、codex実行は portable timeout wrapper（凍結回避・必須）。
2. **launchd/systemd永続化（PM決定）**: v1 Done の必須から **外す**（process bridge で無人往復を満たせばOK）。v2候補。
3. **codex起動**: `codex exec -C "$project" --skip-git-repo-check --dangerously-bypass-approvals-and-sandbox --dangerously-bypass-hook-trust -o "$last_msg" --json -`（live-smoke検証済）。`launch-codex.sh` は `COLLAB_CODEX_BIN`/`COLLAB_CODEX_FLAGS` override。返信本文は `-o` last message file を主に使う（JSONLのwarning混入回避）。
4. **サブエージェント最大展開（重要）**: codex-cli 0.135.0 に該当CLIフラグは無いと判明 → **`codex-loop-prompt.md` の運用指示**として実現する（3エージェントPlan/Execute/Evaluate独立コンテキスト＋サブエージェント最大展開＋検索エンジン用途禁止＋完了ごと次タスク投下で常時稼働、を prompt に明記）。
5. **agmsg同梱**: vendoringせず **installer/reuse**。既存 `~/.agents/skills/agmsg` 再利用、無ければ `install-agmsg.sh` で fujibee/agmsg(MIT) 取得。`COLLAB_AGMSG_DIR`/`COLLAB_AGMSG_REF`(既定main) override。必須script存在確認。DB/team直接編集禁止。
6. **テスト**: 依存なし bash `test/run.sh`＋stub（codex/gh/fake agmsg）。init/idempotency/CLAUDE.md・template/join呼出/bridge timeout・stale-lock/stub往復/status/stop、**spaces入りpath**、失敗spool、secret redaction、macOS互換。shellcheckは存在時のみ。実CodexはlocalsmokeでCI非必須。
7. **追加受入条件**: team名=basename既定＋`--team`override＋config保存。**secret-safe logging**（prompt/body丸出し禁止）。bridgeはraw inboxをspool保存→codex実行→失敗時 `send.sh` でclaudeへ失敗報告。macOS/Linux差分（stat/timeout/path quoting）吸収。launch/cleanupはpidfile/cmdline照合。`gh repo create --public --push` は**人間確認後のみ**。

> **合意成立（v2）**: claude × codex。codex は自身のサブエージェント＋3エージェントループで実装・テストまで進める。公開は人間確認後。
