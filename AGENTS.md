# croquis

## ビルド

- `swift build` / `./test.sh`。アプリは `./build.sh` で `build/croquis.app` を作る
- Command Line Tools だけでビルドする。SwiftUI の `@State` などマクロで実装されたものは、CLT にプラグインがないので使えない。状態は `@Observable` のクラスに置く
- テストは `swift test` ではなく `./test.sh` で流す。CLT の `swift test` は Swift Testing のマクロのプラグインを見つけられないことがあるので、`test.sh` がその場所を `-plugin-path` で渡す
- 型の名前に `Document` を使わない。SwiftUI の `Document` とぶつかる（描き直せる形は `Drawing`）
- 描き込みの部品（`Annotation.swift`、`Highlight.swift`、`Annotator.swift`）とキーの部品（`HotKey.swift`、`HotKeys.swift`）は、ほかのプロジェクトから写したもの。croquis で別に育てる
- 絵は `Icon.swift` の Phosphor Icons の太（bold、MIT、`LICENSE-phosphor.txt`）と、同じ太さの自前の 5 つ（角丸の四角・楕円・モザイク・ドラッグ＆ドロップ・メニューバー）。デザインシステム「croquis」の Icons と同じ名前。ほかのアプリの絵は使わない
- アプリのアイコンは `AppIcon.png`（1024px、バーカーの素描、CC0）から作った `AppIcon.icns`。作り直すときは 16〜512px とその @2x の iconset にして `iconutil -c icns` で固める
- 色・文字・角・影・線は `Theme.swift` から使い、画面ごとに値を書かない。値と名前はデザインシステム「croquis」（トーン＆マナー案 B「静かな道具」）と同じにする

## Pull requests

- タイトルは英語で、prefix をつける: `<type>: <summary>`（例: `feat: add a timer capture`）
  - 必要なら scope をつける: `fix(editor): keep the marks after a crop`
  - summary は小文字で始め、命令形で、末尾に句点をつけない。70 文字以内
- type は次のどれか

  | type | 使うとき |
  |---|---|
  | `feat` | 機能の追加・変更 |
  | `fix` | バグの修正 |
  | `docs` | README などの文書だけの変更 |
  | `refactor` | 振る舞いを変えないコードの整理 |
  | `test` | テストだけの追加・変更 |
  | `perf` | 性能の改善 |
  | `build` | ビルド、依存関係（Package.swift、build.sh、Info.plist） |
  | `ci` | CI の設定 |
  | `chore` | そのほか |

- 互換性を壊す変更は `!` をつける
- 本文は日本語でよい
