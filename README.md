# EnglishAutocomplete (AutoHotkey v2)

ローカル辞書とSQLite学習による英文単語補完。**アプリ名に依らず、Win32 Edit/RichEdit、共有データ版182のサクラ本文、UI Automationで安全な入力情報を取得できる入力欄に対応するMVP**。すべてのアプリやWebエディターへの対応を保証するものではない。既存IMEインジケーターのソース・プロセス・設定は変更しない。

専用リポジトリ: [ten9miq/EnglishAutocomplete](https://github.com/ten9miq/EnglishAutocomplete)。元のAutoHotkeyリポジトリから分離した独立プロジェクトで、外部のAHKライブラリを要求しない。cloneまたはZIP展開したこのディレクトリだけで利用できる。

**Windows 11で通常利用するために追加で用意する実行環境は、AutoHotkey v2 x64だけです。PythonやSQLiteの追加インストール、辞書の再生成は不要です。** 初めて使う場合は[Windows 11での導入と起動](#windows-11での導入と起動)を参照してください。

## 現時点でできること

- 既定2文字から初期5件の候補。5番目を選択した瞬間に最大9件へ展開。大小文字を無視した検索、入力済み大文字の保持、訳の表示切替。
- 入力を奪わないNoActivate GUI。白地・細い枠・番号列・淡い選択背景でIMEの候補欄に寄せた表示。候補がある間だけ確定・候補移動・番号選択・Escを有効化。
- キャレット側モニターのDPIで文字と行高を実測。長い訳文は単行の省略表示にし、候補全体をそのモニターの作業領域へ収める。
- 入力欄の実テキスト、選択状態、フォーカス、IMEを確定前に照合。既存文字を消さず**残りの文字だけ**送信。クリップボードを使用しない。
- SCOWL size 60 US + EJDict + IT追加辞書、116,945語（重複整理後）。CSpell由来3,966語とAI補助16語を含む。13,102フレーズは別テーブルへ分離して保存し、現版の候補には出さない。
- SQLite個人辞書、使用回数・最終日時・手動登録・禁止・削除・頻度初期化。未知語は既定2回で昇格。アプリ名に依らず安全な対応欄で学習する。
- 学習した候補を選択してCtrl+Delete、またはその行の右端の「×」をクリックすると学習履歴を削除。手動登録した単語は保護する。
- Backspace後の実テキスト再検証。通常のDelete、移動、削除用×以外のクリック、ショートカット、IME切替、フォーカス変更で古い候補を破棄。
- 本体の実行時にPython、Webサーバー、クラウドAPI、追加SQLite DLL、管理者権限は不要。

## 明確な制限

ENGと日本語IMEを閉じた直接入力で動作する。**IME ONでは変換とキー操作をMS IME等へ任せ、スクリプトの候補・選択・確定は停止する**。ONの半角英数も同じ。モード不明・照会失敗時も停止する。IME OFFの半角英数で、対応入力欄の英文を補完する。

ENGの追加は不要。本体はキーボードレイアウトを追加・切替しない。自動試験の専用fixtureは一時的に英語US配列を読み込むが、終了時に元の配列へ戻し、そのfixtureが追加した配列だけを解除する。既に登録・読み込み済みの配列は削除しない。

候補キーの判定と確定直前にも本文・フォーカス・IMEを再照合し、表示後のモード変更や変換開始時には古い候補を確定しない。開いたIMEの未確定入力照会はライブラリ試験として残しているが、常駐本体はIME ONの候補を許可しない。

IME開閉の照会は1回20ms。Excelで単発の応答遅延を実測したため、WindowsのERROR_TIMEOUT（1460）の場合だけ、同じフォーカス・レイアウト・IME窓・所有スレッドを再確認して1回再照会する。過去のIME状態は使わず、再失敗・対象変更・IME ONは停止する。

通常欄で安全判定できるクラスは `Edit`、`RichEdit`、`RichEdit20A/W`、`RichEdit50A/W`、`RichEditD2DPT`。ES_PASSWORD/EM_GETPASSWORDCHAR、読み取り専用、選択範囲、32767文字を超える欄、タイムアウトは拒否する。それ以外のクラスはアプリ名を制限せずUIAで判定する。カスタム入力欄への強制有効化設定はない。Word本文・Googleスプレッドシートのセル編集中、Excelのセル編集・数式バー、下記設定のVS Code本文で実入力を確認した。Scintilla、Google Slides等は個別の動作を保証していない。必要な安全情報を公開しない欄では停止する。

Chrome/Brave/Edge、Codex等に加え、他のアプリやUIフレームワークでも同じUIAプロバイダーを使用する。**フォーカス中のEdit・編集可能なComboBox・編集可能なDocumentで、パスワードでないこと、編集可能、単一の空選択、入力欄内の本文近傍、前面ウィンドウの祖先との一致を確認できた欄だけ**が対象。textareaやcontenteditableも同じ情報を公開すれば扱う。通常の読み取りは直前128文字・直後1文字。下記のEOF確認を除きValue全文は読まず、SetValue・クリップボード操作は行わない。同じウィンドウ内の別欄への移動もruntime identityで区別し、確定前に再照会する。読み取り専用のDocument、リスト専用ComboBox、情報が不足する独自Webエディターは停止する。

**Excel** 16.0.19127.20860の空ブックで、空セルへの直接入力、F2編集、ダブルクリック編集、数式バーでの補完を確認した。いずれも `confi` で5候補が表示され、Tabで先頭を選び、Enterで `confidence` を挿入した。そのセルの編集は続き、改行やセル移動は起きなかった。セル編集では数式バーか対象セルの直下にあるフォーカス済みの編集欄を特定する。IME OFF・書込み可能・選択範囲なしを確認できた場合に補完する。Excel標準補完が語尾を選択中の欄は対象外。数式・保護シート・結合セルは実機未検証。

**VS Code**は1.143.1の通常プロファイル・Vim拡張有効の環境で、プレーンテキストとMarkdownそれぞれのNORMAL→`i`直後の最初の`confi`から、5候補→Tab青選択→Enterで`confidence`確定・余計な改行なしを確認した。プレーンテキストでは標準IntelliSense候補との同時表示でも成功。次の設定を2言語だけに適用し、他言語と既存の言語別設定は保持した。`accessibilitySupport`は実本文をUIAへ公開するために必要。`suggest.selectionMode`は標準IntelliSenseの自動選択がUIAフォーカスを候補行へ移す競合を避けるために必要で、標準候補の表示自体は残る。

```json
"editor.accessibilitySupport": "on",
"[plaintext]": { "editor.suggest.selectionMode": "never" },
"[markdown]": { "editor.suggest.selectionMode": "never" }
```

既存の言語ブロックがある場合はその中へ1項目だけ追加する。Vimの`i`等、本文に入らないキーが追跡の先頭へ混ざった場合は、安全な実入力欄で確認した完全な単語が追跡文字列の末尾と厳密一致するときだけ余分な観測を除く。任意の不一致・単語途中・URL等を許可せず、確定時にも実本文・位置・IMEを再検証する。

画面読み上げモードではminimapやfolding等の動作も変わる（[VS Code公式説明](https://code.visualstudio.com/docs/configure/accessibility/accessibility)）。`never`では標準の自動候補を未選択で表示し、Ctrl+Spaceでの明示起動や矢印による選択は維持される（[公式設定説明](https://code.visualstudio.com/updates/v1_75#_suggest-selection-mode)）。明示的に標準候補を選んだ場面は、その候補へキー操作を任せる。設定を補完本体から自動変更することはない。

Google検索欄はBrave実機でUIAのComboBox（50003）、編集可能・空選択として公開されることを確認した。以前はEdit（50004）だけを許可していたため停止していた。ComboBoxではValueIsReadOnly=falseを必須とし、選択・左右近傍の範囲がその入力欄内に含まれることも確認する。[MicrosoftのComboBox仕様](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-supportcomboboxcontroltype)のとおり、選択だけのComboBoxは入力欄として扱わない。

Word等のDocument（50030）はTextPatternの文書範囲・空選択・左右近傍の包含とreadonly=falseを確認する。文書全体やValue全文は取得せず、大きな文書でも局所範囲だけ読む。端点が不整合なDocumentをEdit向けのValue全文照合で再許可することはない。[MicrosoftのDocument仕様](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-supportdocumentcontroltype)も参照。Wordデスクトップの実画面で`confi`の5候補表示、Tab選択、Enterで`confidence`への確定と改行なしを確認済み。

表示位置はUIAの空選択矩形を優先し、取得できなければ同じ論理位置のアクティブなTextPattern2キャレットを使う。それも取得できない可視Edit/ComboBoxでは、前面クライアント内に収まる入力欄の矩形下端へ表示する。この最後の経路は厳密なキャレット位置ではなく入力欄基準。BraveのGoogleスプレッドシートではこの経路で、利用者の手入力による候補表示・Tab→Enter確定・セル編集の維持を確認済み。セルを選択しただけの状態は対象外。

Googleドキュメント等のアクセシビリティ用Editが画面外にある場合は、さらにValueIsReadOnly=falseと、**同じnativeフォーカスHWNDが所有する、可視かつ保護されていないMSAAのシステムキャレット**を必須とする。ROLE_SYSTEM_CARET・state・所有HWND・前面クライアント内の矩形を本文取得前後に照合する。MSAAの本文・名前・値は取得せず、UIA側の実テキスト・空選択・readonly・identity照合も維持する。Braveでスクリーンリーダー/点字サポートをONにした環境で、利用者の実キーによる候補表示・Tab青選択→Enter確定（余計な改行なし）と、本体の確定回数増加を照合済み。設定は［ツール→ユーザー補助設定］にある。別のスクリーンリーダーのインストールは不要。片方だけの設定で動作するかは未検証で、設定を自動変更しない。設定手順と動作の変化は[Google公式ヘルプ](https://support.google.com/docs/answer/6282736?hl=ja)を参照。

Chrome/Brave/EdgeとCodexのプロファイルを既定有効・自動学習ONにしている。Codexデスクトップの`ChatGPT.exe`と`Codex.exe`の両プロセス名を用意する。IME ONはネイティブIMEへ任せる。2026-11-09、Codex実画面で9候補表示・候補選択・Enterでのconfi→confident確定（送信なし）を確認した。その後Spaceの候補操作は廃止し、現在はTab/↑↓で選択する。Chrome156では専用フォームのUIA公開属性を確認済み。後続の利用者による手入力で、Chrome専用localhostフォームの候補表示・Tab後数字・Enter確定・未選択Enterの通常改行を確認した。初期5行→9行の実表示、任意のWebアプリ、合成OSキー自動試験は未確認。対応範囲と残る7項目の進捗は[TODO](docs/TODO.md)に記録する。

rich fieldのDocumentRangeが実際のcaret端点と整合しない場合は、読む範囲がfocused Edit内に構造的に含まれることを検証する。EOFの追加確認で、そのEdit自身のValueだけを上限32767文字で一時参照することがある。ページ全文を読まず、Value全文をログや学習DBには保持しない。

**サクラエディタ本文は専用プロバイダーで対応**する。共有データ版182の`SakuraView182`と正規の`sakura.exe`/親クラス/共有領域/実行ファイル版の一致を必須とする。サクラ32bit 2.4.3.7173でIME OFFの半角英数による候補表示・確定を確認した。64bitは同版の形式を実装しているが実機未検証。未知の共有データ版は停止する。独立した非表示メニューへの状態照会で「選択なし・編集可能」を確認し、排他した共有領域を読み取り専用で参照して行近傍とカーソルを二度照合する。本文・クリップボード・マクロ設定には手を加えない。IME ONのままの半角英数は、従来どおり未確定入力を照会できなければ停止する。

Windows 11の新しいメモ帳の内部コントロールが対応クラスかどうかは環境依存。専用のネイティブEdit試験窓では動作確認済みだが、インストールされているメモ帳アプリ自体は未検証。一般アプリを無条件に保証しない。

UIAが文字の置換直後に古い選択や空の選択一覧を返す場合、その読み取りを拒否し、プレビューだけ既存の350ms以内の再試行を使う。入力追跡を直ちに消さず、新しい空選択・本文・編集可能性・フォーカス・IMEの検証にすべて成功してから候補へ戻る。選択中や状態不明のまま候補キー・確定を許可せず、選択が続く場合は期限で追跡を破棄する。

Web入力欄が深いUIA階層にある場合も、最大64要素・全体200ms以内で前面ウィンドウまでの祖先一致を確認する。ChatGPTの入力欄では34階層を実測し、旧32要素の上限では同じウィンドウでも停止していた。別ウィンドウや上限・期限を超える階層は許可しない。

GitHubのGo to fileなど、DOMでは入力欄がフォーカスされたまま、UIAが候補のListItemを返す欄にも対応する。フォーカスHWND所有の可視・非保護MSAAキャレット位置をUIAで照会し、同じ前面ウィンドウの編集可能・可視・非パスワードのComboBoxであること、その`ControllerFor`のListBox/候補Dialog内にフォーカス項目があることを必須とする。本文は従来どおりその入力欄内の近傍だけを読み、空選択・readonly・本文とフォーカスの再検証も行う。表示中の定期検証と確定前にはキャレットを再照会する。候補移動キーは650ms以内の入力先検証を必須とし、現在のフォーカス・編集可否・ControllerFor関係を再照合する。キー判定内でMSAAを再照会して通常Tabへ抜ける問題を避け、文字の挿入時は完全検証を省略しない。ListItem自体や関係不明の別欄は入力欄として扱わない。[Microsoftの自動候補の関連仕様](https://learn.microsoft.com/en-us/windows/apps/design/accessibility/accessible-text-requirements#auto-suggest-accessibility)を参照。

## Windows 11での導入と起動

リポジトリには生成済みの配布辞書`data/dictionary.db`が含まれるため、cloneした別のPCでも、そのまま使い始められます。SQLiteの処理にはWindows 11標準の`%WINDIR%\System32\winsqlite3.dll`を使用します。SQLite本体・コマンドラインツール・追加DLLをインストールする必要はありません。

| 用途 | 必要なもの |
|---|---|
| 通常の英文補完・辞書管理画面・個人辞書のCSV入出力 | Windows 11とAutoHotkey v2 x64。Python・追加SQLiteは不要 |
| `git clone`による取得 | Git（取得時だけ必要。ZIP展開で取得する場合は不要） |
| 配布辞書の再生成 | Python 3.8以降と標準ライブラリ。通常利用や初回起動では不要 |

1. [AutoHotkey公式サイト](https://www.autohotkey.com/)から**AutoHotkey v2 x64**を用意する。v1では動かない。
2. ユーザーが書込み可能な保存先の親フォルダでPowerShellを開き、次を実行する。Gitを使わない場合はリポジトリのZIPを展開し、そのフォルダを開く。

   ```powershell
   git clone https://github.com/ten9miq/EnglishAutocomplete.git
   Set-Location .\EnglishAutocomplete
   ```

3. **辞書を再生成せずに**本体を起動する。次はユーザー単位の標準インストール先の例。配置先が異なる場合は、実際の`AutoHotkey64.exe`のパスへ置き換える。AHK v2との関連付けが済んでいれば、`EnglishAutocomplete.ahk`のダブルクリックでも起動できる。

   ```powershell
   $ahk = "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe"
   & $ahk '.\EnglishAutocomplete.ahk'
   ```

4. 初回起動時に`user/settings.ini`と`user/user.db`が自動作成される。ENGまたは日本語IME OFFの半角英数で、対応する入力欄に`confi`などを入力し、候補をTabで選択してEnterで確定する。IME ONでは候補を停止する。

`data/`や`Lib/`などのフォルダ構成は保持する。通常利用では、以下の「辞書の再生成」のコマンドを実行する必要はない。

| 既定キー | 動作 |
|---|---|
| Ctrl+Alt+Space | 選択候補を確定 |
| Space / Shift+Space | 通常の空白入力。候補操作には使わない |
| Tab / ↓ | 未選択なら1件目を選択。その後は次候補 |
| Shift+Tab / ↑ | 未選択なら最後を選択。その後は前候補 |
| Enter | 選択モード中だけ確定。選択開始前は入力先へ渡す |
| 1～9 / テンキー1～9 | Tab/矢印等で選択を始めた後、表示中の対応番号を確定 |
| Ctrl+Delete / 選択行右端の× | 選択中の自動学習候補の履歴を削除。入力文字は変更しない |
| Ctrl+Alt+1～9 | 選択開始前でも最大9件の対応番号を直接確定 |
| Esc | 現在の候補をキャンセル |

候補が出ただけのときは**初期5件・未選択（ハイライトなし）**。5番目へ到達した時点で9件へ展開し、その語の選択中は展開を維持する。最初のShift+Tab/↑は最後の候補を選び、同時に展開する。通常文字・取消・次の語では初期表示へ戻る。候補が少ないときは実件数まで。最初のTab/↓で1件目を選んでからEnterで語尾だけを挿入する。未選択のEnterは補完せず、入力先の通常動作になる。確定したEnterを押し続けても、キーを離すまではリピートを入力先へ流さない。離してからの別のEnterは通常の改行/送信へ戻る。

候補がない場合・対象外欄・アプリ無効時・IME ONでは新しいキー押下を横取りしない。数字単独は選択開始前と非表示番号では通常入力へ渡す。SpaceとShift+Spaceは候補表示中・選択中も空白入力へ渡し、単語区切りとして選択を終了する。左右移動・通常文字入力・削除用×以外のクリック・Escでも選択を終了する。Ctrl+Alt+Tabは登録しない。Ctrl+Alt+Spaceは未選択でも明示的に1件目を確定するショートカットとして残す。状態が変わった直後の確定は再検証で中止される。`ImeStyle=0`で標準キーによる操作をアプリ別にも無効化できる。

選択後に文字を追加すると古い候補はすぐ隠し、最新の文字列で候補を更新する。直前に候補を表示していた同じ入力欄では、更新待ちのTab/Shift+Tabを最大350msの範囲で新しい候補の選択へ引き継ぐ。この間もフォーカス・IME・アプリ設定を確認し、不明な状態や別欄ではキーを横取りしない。新しい候補が得られなければ選択を取り消す。続けてEnterを押した場合も、更新後の候補と本文を再検証してから確定する。

`it-des`のような入力は、全体に一致する候補がなければ最後の`-`/`.`/`_`の後の部分を検索する。`it-`を残して`des`を補完できる。まず語全体を検索するため、手動登録した`config.toml`などの補完は維持する。後半も既定2文字以上が必要で、既存文字は削除・置換しない。メール、URL、パス、認証情報を示す接頭辞にはこの後半検索を使わず、カーソルの右に語が続く途中位置の保護も維持する。

トレイから全体ON/OFF、単語登録、設定ファイル表示、設定再読込、状態表示、終了を操作できる。全体OFFでは学習も停止する。スタートアップ登録は自動で行わない。

学習候補の削除はTab/矢印で選んだ行だけに対して行う。「×」は選択中の自動学習候補だけに表示し、クリックしても入力先のフォーカスを維持する。削除後は候補を更新して未選択に戻す。未知語は候補から消え、再び2回学習すると戻る。配布辞書にもある語は使用回数・最終日時による加点だけ消え、通常候補に残る。手動登録語と禁止設定はこの操作では削除しない。未選択・未学習・対象外欄・IME ONの新しいCtrl+Delete押下は入力先へ渡す。削除に使った押下のリピートはキーを離すまで抑止する。アプリの`Keys=0`ではクリック削除も無効。明示的なカスタムキーがCtrl+Deleteを使う場合はその設定を優先する。

## 設定

正本の例は `settings.default.ini`。変更対象は `user/settings.ini`。トレイの「設定を再読込」で反映する。

| セクション / キー | 用途 |
|---|---|
| General / Enabled | 全体ON/OFF |
| MinLength / MaxCandidates / InitialCandidates | 2～32文字 / 最大1～9件 / 初期1～9件（最大件数以下、既定5） |
| FontSize / OffsetX / OffsetY | FontSizeはポイント数（既定11pt）。オフセットは96DPI基準、既定0,24。横は候補文字の開始位置をキャレットに合わせ、番号欄・左余白はその左へ配置。OffsetXで文字開始位置を左右調整する。縦はキャレットの端から候補まで24px相当の余白。下置きはキャレット下端、上置きは上端から離す（負値は入力行へ寄せる）。キャレット側モニターのDPIで一度だけ換算 |
| ShowTranslation / SCOWL / EJDict | 訳、各辞書ソースの有効化 |
| IT / ITScoreBoost | IT追加辞書のON/OFF（既定1）と点数加算（既定1200、-5000～5000） |
| AISupplement / AIScoreBoost | AI補助語彙のON/OFF（既定1、IT=1も必要）と追加加点（既定300、-5000～5000） |
| Learning / PromotionCount | 自動学習（既定ON）、未知語昇格（既定2回、2～100回） |
| DebounceMs | 入力後の更新待ち(既定30ms) |
| CaretMode | `Win32` または `Off`。Offは候補表示を停止する診断用 |
| DataDirectory | 個人DBの場所。既定`user`。絶対パス指定も可。設定ファイルの場所は変わらない |
| Debug | 例外時の日時と固定診断文だけを`status.log`へ記録。入力・単語・文章は記録しない |
| Keys / Accept, Next, Previous, Cancel | 例: `^!Space`。`^` Ctrl、`!` Alt、`+` Shift、`#` Win。1キーと単純な修飾だけ対応 |
| Keys / ImeStyle | 既定1。Tab/↑↓から選択モードへ入りEnterまたは表示中の番号で確定。Spaceは空白入力。アプリ別の同名設定でも無効化可能 |
| DirectModifier / Tab / Enter | 番号キーの修飾(既定`^!`)と個別キー許可。Enter=1でも未選択候補は自動確定しない |
| Applications / DefaultEnabled, DefaultLearning | 未登録アプリの既定値。候補表示・学習とも1。安全な対応欄だけで動作する |
| Applications / Excluded | カンマ区切りの除外exe名。明示許可より優先 |
| app:実行ファイル名 / Enabled, Learning, Keys | アプリ別の補完・学習・候補キーON/OFF |
| app:実行ファイル名 / Tab, Enter | アプリ別のTab/Enter確定ON/OFF |

プロファイル許可は、そのアプリの独自コントロールすべてに対応したことを意味しない。上記の安全判定を通る通常欄、対応版のサクラ本文、UIAのEdit/編集可能ComboBox/編集可能Documentと検証済みアクセシビリティ用Editが対象。未登録アプリやExcel/VS Codeもアプリ単位では候補表示を許可するが、本文等の個別欄が安全判定を通るかは別に確認する。候補表示の`Enabled`と学習の`Learning`は独立し、`Enabled=0`でも`Learning=1`なら安全な対応欄で学習する。`Excluded`とアプリ別の明示OFFを優先する。未対応の独自欄は学習しない。新しいアプリを試す際は必要に応じて`Learning=0`にし、`docs/MANUAL_TESTS.md`を確認する。既存の設定ファイルは自動移行しないため、旧版から候補表示を広げる場合は`DefaultEnabled=1`と対象アプリの`Enabled=1, Keys=1`を指定する（今回の手元設定は反映済み）。

## IT追加辞書とAI補助語彙

[CSpell software-terms](https://github.com/streetsidesoftware/cspell-dicts/tree/db01cf70052ad247fa7d8ea94a9d8e87af6e358a/dictionaries/software-terms)の開発用語・ソフトウェア用語・ツール名・略語・ネットワーク・セキュリティ用語を追加。`Kubernetes`、`Terraform`、`kubectl`、`pnpm`、`ripgrep`などを含む。採用した8ファイルと原MITライセンスを固定コミットから取得し、ファイルごとのSHA256を照合する。コメント・不許可記号・複数語の行は除外し、語の断片やコードを実行・取り込みしない。

AI製品名は [data/ai-supplement.json](data/ai-supplement.json) の小さな補助リストでも補う。`OpenAI`、`ChatGPT`、`Codex`、`Claude`、`Ollama`、`Cursor`、`LangChain`など16語を2026-11-10に公式サイト/公式リポジトリで確認した。各語に確認元URLを保持し、短い説明文は本プロジェクトで作成。自動更新ではないため、新製品や改名はこのリストを更新して辞書を再生成する。複数語・空白を含む製品名全体の補完は行わない。

### IT用語の日本語説明を管理する

[data/it-descriptions.jsonl](data/it-descriptions.jsonl)を説明の正本としてGit管理する。現在はCSpell由来の128語に独自の短い日本語説明を用意している。例: Kubernetes「コンテナ化したアプリの配置や運用をまとめて制御する基盤」、Docker「アプリと実行に必要なものをコンテナにまとめて動かす基盤」。AI補助16語の説明は従来のJSONで管理する。JSONLは1語を1行のJSONオブジェクトで記録する形式で、JSON配列より件数上限が増えるものではないが、追加・差分確認を行いやすい。[形式と更新方針](docs/IT_DESCRIPTIONS.md)も参照。

各行に`word`（大小文字を区別しない照合キー）、`description`（100文字以内の1行）、`reference_url`（確認に用いたHTTPS URL）、`license`（MIT）、`verified_on`（YYYY-MM-DD）、`origin`（original）、`review_status`（draft/reviewed）を保存する。空行・コメント・外側の配列・重複キーは認めず、不正な行は行番号付きで生成エラーにする。参考URLは技術的事実の確認元で、説明文の転載元・翻訳元を意味しない。説明は本プロジェクトで独自に作成し、プロジェクトのMITで提供する。外部の説明文や別ライセンスの文章は、この形式でMITと記載して取り込まない。

説明を追加・修正するときは、対象語がCSpellにあることを確認し、公式資料で事実を照合して短文を作成する。確認前は`draft`、確認済みなら`reviewed`とし、確認日とURLを更新する。生成時は全レコードの形式・出典・ライセンス・日付・重複・既存語との一致を検証し、`reviewed`だけをDBへ反映する。新しい説明のために語彙・表記・点数・prefix索引を変えない。

更新は本体と管理画面を終了して`python tools/build_dictionary.py`を実行し、検証後に本体を起動する。JSONL、生成済み`data/dictionary.db`とmanifestを一緒に管理する。DBでは説明を`it_entries.translation`へ、参考URL・ライセンス・確認日等を`it_description_provenance`へ保持し、正本ファイル名・SHA256・採用件数をmanifestへ記録する。取得したWebページの本文は同梱せず、起動時や入力時にWebへ照会しない。

### 有効化と候補順位

`user/settings.ini`の`[General]`へ以下を設定し、トレイから「設定を再読込」する。既存INIにキーがなければ、書き換えずにこの既定値を使う。

```ini
[General]
IT=1
ITScoreBoost=1200
AISupplement=1
AIScoreBoost=300
```

`IT=0`でCSpellとAI補助の両方をOFFにできる。`AISupplement=0`はAI補助だけをOFFにする（CSpellや通常英語にも収録されている同名語は残る）。IT語の基本点は1000で、`ITScoreBoost`を加算する。AI補助はさらに`AIScoreBoost`を加算し、既定ではIT語2200点・AI補助2500点。大きくすると候補の前方へ、小さく/負にすると後方へ移る。例えば`ITScoreBoost=0`で控えめ、`ITScoreBoost=2500`で強めに優先する。表示件数の上限で候補から外れることもある。

同じ語が複数の有効なソースにある場合は点数を足さず最高点を採用する。IT/AI用の表記を別テーブルへ保存し、OFF時には通常英語の表記・訳・点数へ戻る。候補の説明は有効なAI補助を優先し、続いて確認済みのIT説明、通常辞書の訳を利用する。説明・訳のないIT語は`[IT]`と表示する。個人辞書の手動登録・学習加点・禁止は従来どおり適用する。ITをOFFにしても、明示的に登録/学習した個人語は残る。

管理画面では「IT追加辞書（閲覧専用）」に切り替えて語や日本語説明で検索でき、出典欄に`CSpell`/`AI補助`を表示する。管理画面でもAI補助・IT説明・通常の訳の順で説明を表示する。個人辞書CSVにはIT追加辞書を含めない。

## 個人辞書とデータ管理

トレイの手動登録は即座に有効。CamelCaseは保存する。自動学習は空白・改行・実際に挿入されたTabに加え、`.`・`,`・`-`を区切りとして扱う。区切り後に次の文字を入力しても、観測した位置とその後の文字列を入力欄の実文字と照合してから加算する。本文近傍128文字・学習待ち最大128件に限定し、照会が追いつかない間は観測を保持する。フォーカス移動・削除・カーソル移動・貼付等で観測を無効化し、実文字と一致しない語や範囲外の過去の語を推測登録しない。補完用の入力トークンは別に保持するため、`it-des`などの補完は継続できる。補完確定後も挿入した語を再検証し、直後に空白や次語を入力しても一度だけ使用回数を更新する。

キャメルケースは区切りで識別子が完成した時点で、元の語と構成語を学習する。`getUserInfo`は`getUserInfo` / `get` / `User` / `Info`、`HTTPServer`は`HTTPServer` / `HTTP` / `Server`となる。連続大文字の`MSAN`は分割しない。1つの識別子内で大文字小文字だけが違う同じ部分語が繰り返されても、その部分語は1回だけ数える。未知語の昇格回数は既定2回。

候補は「手動登録 → 昇格条件（既定2回）を満たした自動学習語 → その他」の順に並べる。`MSAN`や`DASAN`のような個人語が2文字の段階から一般語・IT語に埋もれにくくなり、3文字以上にしてもこの優先区分は維持する。手動登録・学習済みの各区分内では、使用回数と最近の使用による加点を先に比較し、同点なら辞書スコア・単語順で決める。IT/AIの加点は優先区分を越えて個人語を追い越さない。1回だけの未知語は候補へ昇格させず、禁止語も表示しない。同じ接頭辞の個人語が多い場合は、表示件数の上限で外れることもある。

選択候補の優先表示と未知語の自動登録は実装済み。標準候補にも使用回数1回につき100点（上限5000点）と直近使用の加点を付け、標準辞書の点数と合算する。未知語は`PromotionCount=2`回の確認後に候補へ加える。既存DBに2回以上の履歴がある未知語も、設定再読込後から候補になる。DBの再生成・削除は不要。アプリ別の`Learning=0`では選択時の回数更新も未知語の登録も行わない。Chrome/Brave/Edge/Codex、サクラ/メモ帳、未登録アプリを含め学習は既定ON。アプリ別に止める場合は`[app:実行ファイル名] Learning=0`、全体を止める場合は`[General] Learning=0`へ変更して再読込する。`Applications/Excluded`は補完・学習の両方を停止する。

自動学習する各語は2～32文字の保守的な単語に限定する。観測した区間にURL・メール・パス・数字混在・認証情報を示す接頭辞・長い混合大小文字などがある場合は、分割後の部分語も除外する。`.`/`-`入りの語全体は自動登録せず、`config.toml`なら`config`と`toml`を、`php-fpm`なら`php`と`fpm`を学習する。語全体や数字入り技術語は手動登録を使う。機密トークンを文字列の形だけで完全識別することはできないため、機密アプリは除外し、不適切な文章を学習しうるアプリではLearning=0を使う。

管理コマンドは本体と別の `ManageDictionary.ahk`。常駐本体のSingleInstance処理を発生させずにDBを操作する。

常駐本体のトレイメニュー「辞書管理画面を開く」から管理画面を別プロセスで開ける。`ManageDictionary.ahk`をダブルクリック（引数なし）すると、エラーではなく使い方を表示する。「辞書管理画面を開く」ボタン、または`--gui`でも管理画面を開ける。使い方の表示だけでは設定・個人DBを作成しない。

管理画面では個人辞書を検索し、手動登録・自動学習・禁止で絞り込める。行を選ぶと「操作する単語」へ入り、登録/表記更新、禁止、禁止解除、個人データ削除を行える。全単語の頻度初期化と個人辞書の全消去も可能。禁止・削除・初期化は確認ダイアログを表示する。禁止するとその語の使用回数と手動登録状態も消えるため、解除後に必要なら再登録する。

配布辞書は閲覧専用で、単語または日本語訳の部分一致検索ができる。両辞書とも100件ずつ表示し、前後のページへ移動できる。配布辞書の語も選んで個人辞書へ登録・禁止できるが、配布辞書自体は書き換えない。「個人データ削除」では配布辞書の語は残る。常駐本体は再起動不要で、管理操作後の新しい候補検索からDBの変更を参照する。本体が増やした学習履歴を管理画面で見る場合は「再読込」を押す。

「エクスポート（CSV）」は個人辞書全件（手動登録・学習履歴・禁止・使用回数・最終使用日時）をUTF-8 BOM付きCSVへ保存する。検索条件や表示ページに関係なく全件を保存し、配布辞書・設定は含めない。保存先は`.csv`に限定し、既存ファイルの上書きは保存ダイアログで確認する。

「インポート（CSV）」はエクスポートしたCSVを読み込み、確認後に個人辞書へ統合する。既定では同じ単語の既存データを保持して新しい語だけ追加する。「同じ単語があれば取込値で上書き」を選ぶと、表記・回数・日時・手動登録・禁止をCSVの値で置き換える（回数は加算しない）。CSVにない既存語は削除しない。全行を事前検証し、不正な行・重複語・DBロック・書込失敗があれば全体を取り消し、一部だけを反映しない。取込後10000語まで、CSVは8MiB以下・データ10000行まで。

CSVの列は固定で、先頭行は`word,uses,last_used,manual,blocked`。`word`は手動登録と同じ2～64文字の英単語、`uses`は0～2147483647、`last_used`はUnix秒（UTC、0は未使用）、`manual`/`blocked`は0か1。重複判定は大文字・小文字を区別しない。改行はCRLF/LF、引用符付きフィールドにも対応する。取り込みたい語を新規登録する例は`MyInternalTool,0,0,1,0`。Excel等で編集する場合はUTF-8 CSVとして保存する。個人データを含むため、CSVはGit管理や配布ZIPへ含めない。

```powershell
$ahk = "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe"
& $ahk '.\ManageDictionary.ahk' '--help'
& $ahk '.\ManageDictionary.ahk' '--gui'
& $ahk '.\ManageDictionary.ahk' '--add' 'MyInternalTool'
& $ahk '.\ManageDictionary.ahk' '--add' 'config.toml'
& $ahk '.\ManageDictionary.ahk' '--block' 'unwantedWord'
& $ahk '.\ManageDictionary.ahk' '--unblock' 'unwantedWord'
& $ahk '.\ManageDictionary.ahk' '--delete' 'unwantedWord'
& $ahk '.\ManageDictionary.ahk' '--reset-frequency'
& $ahk '.\ManageDictionary.ahk' '--reset-user'
```

`--block`は標準候補からも除外。`--delete`は履歴と禁止状態を削除するため再学習できる。頻度初期化は手動登録・禁止を保持する。`--reset-user`は全単語・禁止・頻度を削除する明示的な初期化。個人DBは外部送信せずGit対象にも含めない。DB破損・ロック・将来スキーマでは学習を停止し、エラーで本体を落とさない。DBを読み出せない間は個人順位や禁止情報も利用できない。

## 構成と既存IME表示との関係

`Lib/All.ahk`から、Config、SQLite、Dpi、FieldGuard、UiaFieldProvider、SakuraFieldProvider、ImeStateProvider、CaretProvider、SuggestionEngine、UserDictionary、InputTracker、SuggestionGui、Applicationを読む。`EnglishAutocomplete.ahk`が常駐入口、`ManageDictionary.ahk`が管理入口。

候補生成はInputHookコールバックから30msのタイマーへ集約する。InputHookコールバック内で辞書SQL・IMEメッセージ・UIA・ファイルI/Oを行わない。開いた半角英数に限り、入力欄のHWND・PID・フォーカス一致とTextEditPatternの未確定範囲をUIAで照会する。接続/取引のタイムアウトは各50ms、IMEメッセージは20ms。UIAのツリー探索・本文取得・イベント購読・他プロセスのHIMC参照・IMEモード書換えは行わない。IMEモードはUIA照会の前後で照合し、本文と選択位置も再確認する。許可結果をキャッシュせず、候補キーの条件判定と確定前に再照会する。外部照会から送信までを原子的に固定する方式ではない。

確定前には実テキストとの一致を必須にする。非同期通知より先にアプリのテキストが変わった場合は候補を隠して短時間再検証する。通知と一致しないテキストを無条件に置換しない。未確定範囲の判定仕様は[MicrosoftのTextEdit仕様](https://learn.microsoft.com/en-us/windows/win32/winauto/textedit-control-pattern)と[GetActiveComposition](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomationtexteditpattern-getactivecomposition)に従う。

既存の `GoogleIME風入力モード表示.ahk` と `IME入力モード表示.ahk` を実際に調査した。現に稼働していた前者はCaretGetPos→GUIThreadInfo→MSAA→フォーカスUIAを利用し、180/350msでIME監視、モード変化時に60ms集約して座標を解決する。後者には75/100/150/400msの可変監視、1000msの入力コンテキストキャッシュ、UIA/MSAAの失敗時待機、手動IA2診断等がある。

これは分離前の設計調査であり、これらのスクリプトは本リポジトリの依存ファイルではない。設計上の注意点は [ARCHITECTURE.md](docs/ARCHITECTURE.md) にまとめた。

| 統合案 | 利点 | 欠点 / 判断 |
|---|---|---|
| A: 1プロセスへ統合 | 高コスト探索とキャッシュを完全共有できる | 既存ホットキー・常駐ライフサイクルへの影響が大きい。今回不採用 |
| B: IME表示がIPCで配信 | プロセス分離とキャッシュ共有を両立 | 既存側への変更と世代/フォーカス/鮮度管理が必要。将来候補 |
| C: 既存無変更・候補時に取得 | 既存環境への影響が最小 | **採用**。native欄の座標はWin32。非native欄はUIA、画面外のアクセシビリティ用Editには限定したMSAA照合を追加 |

CaretProvider.GetPosition(context)はFound/X/Y/Top/Bottom/Method/Hwnd/Focus/Tick/Ageを返す（Yは下端）。GUIThreadInfoのキャレット上下端を、そのHWND自身のDPI認識方式で画面座標へ変換し、物理ピクセルへ正規化する。UIA入力欄では既存のUIAキャレット矩形から同じ上下端を保持する。入力先移動時に古い位置を使わないよう毎回確認する。候補がない待機中には位置を取得しない。Win32経路の位置取得にUIA/IA2は使用せず、マウス位置へ推測表示しない。

候補GUIはキャレットの物理点があるモニターを選び、入力先の主ウィンドウのDPIに依存せず対象モニターの実効DPIを取得する。候補文字開始位置をキャレットX＋OffsetXへ合わせ、枠の左端は番号列と余白の分だけ左へ出す。下側に収まらなければ上側へ表示し、どちら側もキャレットの近い端からOffsetYの余白を取る。画面が狭い場合は位置合わせ・余白より作業領域内への収まりを優先する。計測と描画で同じフォントを使用し、DPIを二重換算しない。行高は日本語・太字を含む実測値＋余白、幅は内容に応じて180～520px相当（96DPI基準、作業領域が上限）。長い訳文は改行せず末尾を省略する。高さが足りない場合も選択行が見える範囲を表示する。

実環境の4モニター（全150%、負座標・上下配置を含む）で配置と文字の収まりを確認済み。100～300%のフォント寸法・配置、入力先のDPI認識方式別の座標変換も自動試験済み。異なる実モニター倍率間の移動や表示設定の動的変更は未検証。

## 辞書の再生成

通常の接頭辞候補では、ベース語が存在し訳のない「単語+'s」を除外する。辞書の語データは保持し、`teacher'`まで入力した場合は`teacher's`を補完できる。`it's`等の短縮形と訳のある語は残す。個人辞書へ明示的に登録・学習した形は個人候補として扱う。

**通常利用や、cloneした別PCでの使い始めに、Pythonと辞書の再生成は不要。** 収録語・説明データの変更などを配布DBへ反映する場合だけ、Python **3.8以降**の標準ライブラリを使って再生成する。「3.8」は最低対応バージョンを示し、3.8ちょうどのインストールを要求するものではない。

再生成前に本体をトレイから終了し、辞書ファイルを閉じる。生成後に本体を起動する。個人DBは辞書再生成で変更しない。

```powershell
python tools/build_dictionary.py --fetch
python -m unittest discover -s tests -p 'test_*.py' -v
# 拡張語彙は同じ固定ソースから別のsizeで生成する
python tools/build_dictionary.py --size 70
```

`python`は利用可能なPython 3の実行ファイルに置き換える。IT辞書追加時はPython 3.10.11で検証。ネットワークが必要なのは`--fetch`でソースZIPとCSpellの選定テキストを取得するときだけ。固定コミットとSHA256を照合し、上流のコードは実行しない。取得元は`tools/sources/`へキャッシュする(Git対象外)。AI補助リストはGit管理し、そのSHA256を生成manifestへ記録する。

正規化・カンマ区切り見出し分離・元表記保持・小文字優先による重複整理・文字検証・頻度階層統合・フレーズ分離・prefix上位索引を生成する。出力は`data/dictionary.db`とmanifest、ライセンス全文。配布DBのスキーマversion=2（個人DBは従来のversion=1）。IT表記・点数は`it_entries`でソース別に保持。更新時は本体コードと配布DBをセットで入れ替える。語のsourceビットは1=SCOWL、2=EJDict、4=CSpell、8=AI補助。

| 検索方式 | 評価 |
|---|---|
| ソート配列+二分探索 | 起点は高速だが短prefixの大量一致を順位付けするコストが残る |
| 範囲prefix index | SQLの範囲を狭められるが、短prefixの全候補走査が残る |
| 全prefixの上位リスト | ビルド時の容量が増える。実行時の仕事量が語彙全体に依存しないため採用 |

各prefix(2文字以上)・ソースごとに上位12語を事前保存し、4ソース全てONでは最大48語と個人候補を統合する。標準辞書全体をAHKのMap/Objectに展開しない。禁止語などで減った場合に12位より後の静的候補を再取得する仕組みは未実装。個人辞書は新規自動登録を10000語に制限し、prefix範囲の上位64語を取得する。非常に大きい個人辞書での追加順位最適化は今後の課題。

## 自動試験・性能・未検証

### 気づくと補完が止まっている場合

トレイに本体が残っていれば「診断状態」で有効/無効とエラー停止を確認する。実行時エラーでは古い候補と候補キーの捕捉を破棄して補完を無効にし、トレイの説明と通知で停止を知らせる。「設定を再読込」で本体を再起動できる。壊れた処理をそのまま再開したり、他のAHKやIMEを再起動したりしない。

`user/runtime.log`には、Debug設定に関係なく開始（start）、初期化完了（ready）、有効切替（toggle）、例外（error）、補完停止（suspended）、通常の終了（exit）を記録する。日時・PID・起動後の経過時間・AHK版・終了理由・コードのファイル名/行番号だけを扱い、入力本文、単語、ウィンドウ名、例外メッセージ/引数/スタックは記録しない。約128KiBでローテーションし、直前の1世代を`runtime.log.1`へ残す。ログが書けなくても本体を終了させない。

同じPIDの`exit`があれば、`Reload`/`Single`等の再読込・置換や`Exit`等の通常終了を区別できる。`start`/`ready`だけで`exit`がなければ、強制終了、ネイティブクラッシュ、電源断等の可能性があるが、ログ単独では断定できない。最後の日時・PIDをWindowsのアプリケーションイベントと照合する。記録を追加する前の過去の停止原因は遡って特定できない。ネイティブクラッシュやOSによる終了を、この例外処理で防げるとは保証しない。

通常の検証には、Refreshの故障注入、GUI後片付けの失敗、別AHKプロセスでの未処理タイマー例外後の生存・終了記録、ログへの入力値混入防止とローテーションを含む。実入力は生成しない。

マウスのクリック/ホイール監視は、入力追跡・候補表示・未処理学習・Excel編集欄への引継ぎがある間だけ有効にする。通常のスクロールを常時ホットキー発火として数えず、最初の操作で状態を破棄した後は監視を止める。イベントは元のアプリへそのまま渡す。補完キーの連打/リピートには、本体の発火上限を2秒間300回として余裕を持たせる。AutoHotkeyの発火過多警告は無効化していない。警告が再発する場合は、直前の操作（スクロール、長押し、キー連打等）を確認する。

削除のDB・状態ガードは通常の検証にも含む。`-ForgetIntegration`は使い捨てEditに実キー・クリックを送り、削除と入力/フォーカス維持を確認する。自動で前面にならない環境では`AutoHotkey64.exe /ErrorStdOut tests/forget-integration.ahk --wait-foreground`を使い、開いた試験窓の一番上の入力欄をクリックする（120秒待機）。その後数秒は操作しない。前面・入力欄・物理操作のガードを満たさなければ入力せず中止する。

```powershell
./tools/verify.ps1
# 専用の破棄可能なGUIにだけ自動入力する。試験中はキーボード/マウスを操作しない
./tools/verify.ps1 -Integration
# 大小文字だけを短時間で実入力確認する
./tools/verify.ps1 -CaseOnly
# 表示設定を変更せずDPI別フォント・配置と接続中モニターを検証する
./tools/verify.ps1 -Dpi
# 未選択→初回Tab→Enterと長押しを専用Editで約2秒確認する
./tools/verify.ps1 -SelectionIntegration
# 追加入力→Tab再選択と、独立送信プロセスによるTab→Enterを専用Editで確認する
./tools/verify.ps1 -ContinuationIntegration
# 選択した学習候補のCtrl+Delete・右端×を専用Editで確認する
./tools/verify.ps1 -ForgetIntegration
```

AHK構文検証は100msで終了する一時絶対Includeラッパーと`/ErrorStdOut`を使用し、終了コード0を要求する。ラッパーと一時出力はfinallyで削除する。テストは個人DBではなく専用の一時DBを使う。入力試験は新しいネイティブEdit窓だけに合成イベントを送り、終了時に窓とDBを削除し、元のフォーカスとテストスレッドのHKLを戻す。

現機の結果・測定条件は [検証記録](docs/VALIDATION.md)、アプリ別とIME別の未実施手順は [手動テスト](docs/MANUAL_TESTS.md)。構文検証と実入力試験は別々に記録している。検索P95の自動試験は実際の116,945語の配布辞書を対象にする。

## Portable / EXE化

このフォルダ全体を保持し、AHK v2 x64 Portableランタイムから入口スクリプトを指定する。Ahk2Exeでは`EnglishAutocomplete.ahk`を同じフォルダのEXEへ変換し、`data/`・`settings.default.ini`・`licenses/`・`LICENSES.md`を隣接配置する。個人データを含む`user/`は配布しない。Python・ソースZIP・tests/は実行時に不要。ランタイム自体の再配布条件は [LICENSES.md](LICENSES.md) を参照。Ahk2Exeによるビルドそのものは未実施。

`python tools/package_portable.py`で`dist/EnglishAutocomplete-portable.zip`を生成できる。辞書、ライセンス、コード、再生成/テスト手順を含み、個人設定/DB・ソースZIP・試験結果を除外する。AutoHotkey実行ファイルは含まない。

実機のプロセス情報を含む`docs/resident-metrics*.json`もGitHubと配布ZIPから除外する。共存負荷を計測する場合は、独立プロジェクト側から `./tools/measure_resident.ps1 -IndicatorScript '既存IMEスクリプトの絶対パス'` と指定する。未指定なら補完本体だけを計測する。

## 次の改善

1. Google/MS-IMEそれぞれで、開いた半角英数・未確定入力・再変換・モード切替の実入力を検証する。標準Edit等のTextEditPattern非対応欄を許可するには、別の信頼できる未確定入力判定が必要。
2. IPC(B案)で既存インジケーターの座標を共有し、UIA/IA2を重複させずカスタム欄へ広げる。同時に入力欄の安全性とテキスト照合プロバイダーを追加する。
3. Excelの数式・保護された文書、Scintilla、未検証のChromium/Electron入力欄について、安全な挿入とフィールド識別を実アプリ別に検証する。
4. 異なるDPI/複数モニター、長時間常駐、複数IME、物理キーボードでの高負荷入力を確認する。

本体は既存IME表示を自動変更せず、無関係なAHKの終了・再起動やスタートアップ登録も行わない。
