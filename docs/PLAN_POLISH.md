# Plan: 公開ポリッシュ（X/OSS向け第一印象の強化）

> ステータス: DRAFT（claude起案 / codex実装）。起案: claude — 2026-06-08。
> 目的: 中身は完成・E2E検証済み。**公開時の第一印象（README・前提・安全説明・デモ・doctor）**を強化して、Xで共有→他人がすぐ使える状態にする。機能の作り直しはしない。

## スコープ（codex実装。デモGIFは claude 担当）

1. **README刷新**（最重要）:
   - 冒頭に**タグライン/フック**（課題→このツールの魔法を1〜2行）。
   - **3ステップ Quickstart**: `git clone` → `bash install.sh` → 新Claude Codeセッションで `/claude-codex-collab`（or `scripts/collab.sh init <project>`）。
   - **Requirements** を上部に明記: **`codex` CLI（インストール＋ログイン必須）**／bash・sqlite3・git／**macOS検証済み・Linuxはbest-effort**。
   - **⚠️ Safety/Power を冒頭付近に**: これは `codex exec` を承認スキップ(`--dangerously-bypass-approvals-and-sandbox`)で起動し、**あなたのマシンで自律エージェントがファイル編集/コマンド実行する**道具であること、停止法（`<project>/.bridge-disabled` 作成 / `collab stop`）、スコープ限定を明示。
   - **Status を実態に修正**: 現在の「being implemented toward v2」を削除し「**v1 動作・E2E検証済み・`test/run.sh` 9 checks PASS**」に。
   - デモ asset への参照（GIF/asciinema/transcript のプレースホルダ）。

2. **`collab doctor` コマンド追加**（前提チェック）:
   - `scripts/collab.sh doctor` を追加。チェック項目: `codex` バイナリ存在（`COLLAB_CODEX_BIN`尊重）／agmsg必須scripts存在／bash・sqlite3・git／(任意)bridge state。
   - 各項目を OK / MISSING＋対処ヒントで表示。secretは出さない。`test/run.sh` に doctor のテスト追加。

3. **Linux portability 確認/明記**:
   - bridge/scripts の macOS依存（`stat`, `sed -i`, `timeout`/portable wrapper, `mktemp`）を点検。可能な範囲で portable 化、難しい所は README に「macOS tested / Linux best-effort」と明記。

4. **デモ素材の土台**（claudeと分担）:
   - `examples/demo.sh`: 再現可能なデモ（空フォルダに init → claude→codex送信 → codex自動返信を表示 → stop）。録画に使える形。可能なら asciinema cast も。**実際のGIF化は claude が担当**。

## 受入条件
1. README が Quickstart/Requirements/Safety/正しいStatus を含み、初見で「何で・どう使い・何が起きるか」が分かる。
2. `collab doctor` が前提の有無を正しく判定（codex欠如/agmsg欠如をMISSING表示）。`test/run.sh` PASS（doctor含む）。
3. 機能・既存テストの回帰なし。secret非露出維持。
4. `examples/demo.sh` がローカルで一連を再現できる。

## 安全
- 公開・push・タグ/リリースの**実行はしない**（人間確認後）。codexは作成/更新まで。`gh`/`git push`は claude/人間が確認後。
- 認証情報入力しない。secretをrepo/logに出さない。
