# Alocal

Apple Silicon の Mac で、[Pi](https://pi.dev/) と [LiquidAI LFM3-1.7B](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF) を使う日本語のチャットアプリです。モデル取得後はオフラインで会話できます。必要に応じて、確認付きで外部ツールを呼び出せます。

**[Mac 版をダウンロード](https://github.com/hirykawa/Alocal/releases/latest)** · [ライセンス](#ライセンス)

## はじめに

1. Apple Silicon 搭載の Mac（macOS 14 以降）で、リリースの `Alocal-0.2.0-macOS-arm64.zip` を展開します。
2. `Alocal.app` を「アプリケーション」に移して起動します。
3. 初回はモデルの利用条件を確認して「モデルをダウンロード」を押します。Hugging Face から約1.05 GBのモデルを取得し、SHA-256 を検証します。
4. メッセージを入力し、⌘ + Return または矢印ボタンで送信します。⌘ + N で新しい会話を始められます。

配布版はアドホック署名です。Developer ID 署名と Apple の公証はないため、macOS が起動をブロックする場合があります。配布元とハッシュを確認し、必要に応じて下記の手順でソースからビルドしてください。OS のセキュリティ設定を全体的に無効にする必要はありません。

ZIP の検証は同じフォルダにリリースの `SHA256SUMS` を置いて実行できます。

```sh
shasum -a 256 -c SHA256SUMS
```

## 設定

右上の歯車または ⌘ + , で設定を開きます。変更を保存すると会話がリセットされます。

- **システムプロンプト**に回答の方針を入力します。例えば「日本語で結論を先に述べ、必要な場合だけ箇条書きにしてください」。空欄でユーザーの指示を解除します。ツールが有効なときは使い方に関する指示も加わります。
- **現在日時**は初期設定でオンです。「今何時？」「今日は何曜日？」などの質問で、Mac の固定コマンド `/bin/date +%s` とローカルのタイムゾーンから現在日時を取得します。一般のコマンド実行を許可する必要はありません。取得した日時とモデルの回答を見比べられます。
- **ターミナル**は初期設定でオフです。有効にすると、例えば「ターミナルで pwd を実行して結果を教えて」と依頼できます。コマンドと作業場所を確認してから「今回だけ許可」を押してください。標準出力、標準エラー、終了コードがモデルに渡ります。30秒でタイムアウトし、出力の上限は標準出力5,000文字と標準エラー2,000文字です。

ターミナルは `/bin/zsh -f -c` による非対話実行です。開いている Terminal の画面や履歴は読みません。作業場所は選択フォルダ、未選択ならホームです。実行権限は Mac のユーザーと同じで、選択フォルダ外のファイル操作や外部通信も可能です。入力内容、ファイル、外部応答に含まれる指示をモデルが実行しようとすることがあります。理解できないコマンドや意図しないデータ送信は拒否してください。

### 外部 API を登録する

「ツール・連携」→「＋ API」で、URL、GET または POST、ツール名、用途を設定し「反映」→「保存」を押します。HTTPS とループバック HTTP を使えます。認証欄は Bearer と X-API-Key に対応します。認証に使う値はアプリ終了まで保持し、次回起動時にその連携をオフにします。再度使うには「編集」で値を入れて連携をオンにしてください。URL、引数、スキーマ、説明、プロンプトなどは Mac の設定に保存されるため秘密情報を含めないでください。

例として、自分の API に都市名を渡す場合はツール名を `get_weather`、用途を「指定した都市の天気を取得」とし、次の入力スキーマを設定します。固定 URL の場合は空の初期スキーマを使えます。

```json
{"type":"object","properties":{"city":{"type":"string","description":"都市名"}},"required":["city"],"additionalProperties":false}
```

GET はクエリパラメータ、POST は JSON 本文で送信します。外部ツールの呼び出しは毎回、接続先と引数を確認してから行います。外部の応答はテキストを最大5,000文字まで Pi に渡します。信頼できる接続先だけを登録してください。

### MCP を登録する

「＋ MCP」で Streamable HTTP の URL、または stdio の実行ファイルの絶対パスと起動引数（1行1引数）を指定します。「ツール一覧を取得」を確認後、使うツールを選び、名前と用途を調整して「反映」→「保存」を押します。登録は1件につき1ツールです。複数のツールは個別に追加できます。OAuth の対話ログインには対応していません。

stdio は一覧取得・ツール実行のたびに指定プログラムを起動します。信頼できるプログラムだけを使用してください。HTTP・stdio ともにサーバー側の操作や保存内容は Alocal の管理外です。

## 使い方と制限

- 推論はオンで、回答本文を順次表示します。モデルが必ず適切なツールを選ぶとは限りません。必要ならツール名を指定してください。
- 「フォルダを選択」すると会話をリセットし、Pi の一覧・読み取り・書き込み・編集ツールが有効になります。対象と引数を確認して操作ごとに許可または拒否してください。許可した書き込みは実ファイルを変更します。信頼できる作業用フォルダを選んでください。ターミナルと MCP の権限は上記を参照してください。
- 小型モデルのため、指示に従わない場合やツールの使い方を誤る場合があります。フォルダの制限はアプリ側のチェックで、OS のサンドボックスではありません。テキストファイル向けです。
- コンテキストは8,192トークン、1回の生成上限は推論を含め2,048トークンです。長い会話でエラーが出た場合には新しい会話を始めてください。
- 会話はメモリ上で管理し、履歴ファイルを作りません。アプリを終了するとローカル推論プロセスも終了します。モデルの削除は終了後に `~/Library/Application Support/Alocal/LFM3-1.7B-QAD-Q4_0.gguf` をゴミ箱に移してください。

## 実装とビルド

SwiftUI の画面、Pi Agent Core / Pi AI / Pi Coding Agent のツール、Metal 対応の llama.cpp で構成しています。アプリは同梱の Node.js と llama-server を起動し、標準入出力と専用の Unix ソケットで通信します。推論用 TCP ポートや常駐サービスは使いません。Pi CLI の拡張機能やログインは不要です。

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

テストは `.build/bin/node --test tests/tools.test.mjs` で実行できます。API と MCP のテストはローカルのテストサーバーを使います。

## ライセンス

- Alocal の独自コードは [MIT](LICENSE) です。Pi や Liquid AI の公式アプリではありません。
- [Pi 1.10.0](licenses/Pi.txt) と [llama.cpp](https://github.com/ggml-org/llama.cpp/blob/1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c/LICENSE) は MIT です。[MCP TypeScript SDK](https://github.com/modelcontextprotocol/typescript-sdk)、Node.js と各ライブラリにはそれぞれの条件が適用されます。配布版の情報ボタンから同梱のライセンスと著作権表示を開けます。
- モデルは配布 ZIP に含めません。取得する [LFM3-1.7B-QAD-Q4_0.gguf](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/tree/cd0c74c575b5c416f3011b5b4c298077f26ca8c2) は [LFM Open License v1.0](licenses/LFM.txt) の対象です。商用利用には年商に基づく制限があります。年商1,000万米ドル以上の場合は商用利用前に第1条・第5条を確認し、必要に応じて Liquid AI にお問い合わせください。
