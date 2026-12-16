# Alocal

Apple Silicon の Mac で、[Pi](https://pi.dev/) と [LiquidAI LFM3-1.7B](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF) を使う日本語のチャットアプリです。モデル取得後はインターネット接続や API キーなしで動きます。

**[Mac 版をダウンロード](https://github.com/hirykawa/Alocal/releases/latest)** · [ライセンス](#ライセンス)

## はじめに

1. Apple Silicon 搭載の Mac（macOS 14 以降）で、リリースの `Alocal-0.1.0-macOS-arm64.zip` を展開します。
2. `Alocal.app` を「アプリケーション」に移して起動します。
3. 初回はモデルの利用条件を確認して「モデルをダウンロード」を押します。Hugging Face から約1.05 GBのモデルを取得し、SHA-256 を検証します。
4. メッセージを入力し、⌘ + Return または矢印ボタンで送信します。⌘ + N で新しい会話を始められます。

配布版はアドホック署名です。Developer ID 署名と Apple の公証はないため、macOS が起動をブロックする場合があります。配布元とハッシュを確認し、必要に応じて下記の手順でソースからビルドしてください。OS のセキュリティ設定を全体的に無効にする必要はありません。

ZIP の検証は同じフォルダにリリースの `SHA256SUMS` を置いて実行できます。

```sh
shasum -a 256 -c SHA256SUMS
```

## 使い方と制限

- 通常は独自のシステムプロンプトを追加せず、ツールを無効にして会話します。推論はオンで、回答本文を順次表示します。
- 「フォルダを選択」すると会話をリセットし、Pi の一覧・読み取り・書き込み・編集ツールが有効になります。対象と引数を確認して操作ごとに許可または拒否してください。許可した書き込みは実ファイルを変更します。信頼できる作業用フォルダを選んでください。シェル実行機能はありません。
- 小型モデルのため、指示に従わない場合やツールの使い方を誤る場合があります。フォルダの制限はアプリ側のチェックで、OS のサンドボックスではありません。テキストファイル向けです。
- コンテキストは8,192トークン、1回の生成上限は推論を含め2,048トークンです。長い会話でエラーが出た場合には新しい会話を始めてください。
- 会話はメモリ上で管理し、履歴ファイルを作りません。アプリを終了するとローカル推論プロセスも終了します。モデルの削除は終了後に `~/Library/Application Support/Alocal/LFM3-1.7B-QAD-Q4_0.gguf` をゴミ箱に移してください。

## 実装とビルド

SwiftUI の画面、Pi Agent Core / Pi AI / Pi Coding Agent のツール、Metal 対応の llama.cpp で構成しています。アプリは同梱の Node.js と llama-server を起動し、標準入出力と専用の Unix ソケットで通信します。TCP ポートや常駐サービスは使いません。Pi CLI の拡張機能やログインは不要です。

ビルドには Apple Silicon Mac、Xcode Command Line Tools、CMake、Python 3、Bun が必要です。開発時は Bun 1.4.5 を使用しました。初回のビルド時に依存パッケージとハッシュを固定した Node.js・llama.cpp を取得します。

```sh
git clone https://github.com/hirykawa/Alocal.git
cd Alocal
./build.sh
open .build/Alocal.app
```

取得済みのモデルで2往復の会話をテストできます。

```sh
app=.build/Alocal.app/Contents
python3 smoke.py "$app/MacOS/node" "$app/Resources/agent.mjs" "$app/MacOS/llama-server" \
  "$HOME/Library/Application Support/Alocal/LFM3-1.7B-QAD-Q4_0.gguf"
```

## ライセンス

- Alocal の独自コードは [MIT](LICENSE) です。Pi や Liquid AI の公式アプリではありません。
- [Pi 1.10.0](licenses/Pi.txt) と [llama.cpp](https://github.com/ggml-org/llama.cpp/blob/1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c/LICENSE) は MIT です。Node.js と各ライブラリにはそれぞれの条件が適用されます。配布版の情報ボタンから同梱のライセンスと著作権表示を開けます。
- モデルは配布 ZIP に含めません。取得する [LFM3-1.7B-QAD-Q4_0.gguf](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/tree/cd0c74c575b5c416f3011b5b4c298077f26ca8c2) は [LFM Open License v1.0](licenses/LFM.txt) の対象です。商用利用には年商に基づく制限があります。年商1,000万米ドル以上の場合は商用利用前に第1条・第5条を確認し、必要に応じて Liquid AI にお問い合わせください。
