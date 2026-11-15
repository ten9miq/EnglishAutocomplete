# 検証記録 — 2026-11-08

## 2026-11-15: 応答停止時の自動診断

- 手動で気づく前に本体が終了するため、心拍を共有メモリへ1秒ごとに書き、別のWindows PowerShell/.NETプロセスから監視するようにした。既定は15秒停止で1回だけ取得を試みる。メニュー/移動中と監視側の長い停止後は猶予する。次回の通常起動から自動で有効になり、トレイの診断状態に接続済み/起動中/監視停止を表示する。
- Windows標準DbgHelpのMiniDumpWriteDumpをさらに別の取得ヘルパーから実行し、全スレッドのnativeスタック/コンテキスト・モジュール・スレッド情報を残す。[Microsoft公式](https://learn.microsoft.com/en-us/windows/win32/api/minidumpapiset/nf-minidumpapiset-minidumpwritedump)の別プロセス取得の方針に合わせた。対象ハンドルを保持し、監視側/取得側の両方でPIDと生成FILETIMEを検証する。診断用の数値トレースにはUIA段階/最後のproperty ID等を残し、入力本文やウィンドウタイトルは書き込まない。
- user/diagnosticsに固定2スロットの.dmpと.txt、約128KiB×2世代のwatchdog.logを保存する。各ダンプは32MiB以内をDbgHelpのIOコールバックで強制し、書込み中を含む最大約96MiBを上限とする。取得ヘルパーは15秒で打ち切り、監視側が消えたときもJob ObjectのKILL_ON_JOB_CLOSEで終了する。対象本体を自動終了/再起動しない。本体終了で監視も終了し、取得済みデータは残す。
- AHK 2.0.28 x64でtools/verify.ps1を実施。絶対Include構文4入口と回帰1429項目（従来1411＋hang_watch18）がすべて終了コード0。専用AHKで実際にOSスレッドをSleep停止し、心拍停止→自動保存、MDMPヘッダー/対象PID/スレッドスタック/レジスター/モジュールを解析して確認した。健康な心拍で取得しないこと、生成時刻不一致の拒否、実DbgHelpの小容量上限、1起動1回、連続3個体の2世代保持/置換、正常/強制終了後の監視終了、停止後も残る診断を検証した。実アプリの自然発生ハングの再現ではない。
- tests/hang-watch-failures.ps1の3項目もPASS。返らない取得ヘルパーを実際に15秒で打ち切り、残存しないことを確認。別の使い捨て監視プロセスを強制終了し、Job Objectがその取得ヘルパーを終了させ、対象を維持することも確認した。試験用プロセス・ディレクトリは後片付け済み。
- 実本体と監視で、完全CommandLine/対象一致・単一の本体・共有メモリへの監視接続・WM_NULL応答・3秒後の両者生存・健康時の非検出を確認。本体をMenu正常終了（exit 0）し、監視も終了、watchdog.logの終了記録を確認した。開始時の停止へ戻し、他AHKのPIDを維持した。実入力は生成していない。実機のPID等はGit除外のローカル診断だけに保持する。
- Pythonでportable ZIPを一時生成し、71ファイル内にhang_watch.ps1/HangObserver.csを含むこと、user/や.dmp等の診断を含まないことを確認して一時ZIPを削除した。完成ツールの実行時Python依存はない。git diff --checkはPASS、commit/pushなし。
- 保存ファイルへの個人情報混入はあり得るため、外部送信せずGit/配布対象から除外する。15秒未満での急なプロセス終了、電源断、監視自身の障害、実行権限/保存容量不足ではダンプが残らない可能性がある。接続後のプロセス終了は最終数値状態をログに残す。自然発生ハングの原因特定・根治、長期常駐、スリープ/メニュー猶予の実機操作確認は未完了。

## 2026-11-15: 本体の応答停止調査と例外・終了の記録

- 調査開始時に本体は停止中だった。Windows Application Hangイベント1002の対象PID/生成時刻と、Git除外の常駐測定にある本体の完全CommandLine/起動記録が一致し、その個体が応答停止して閉じられたことを確認した。終了した関数や直前の操作は記録されていない。WER保存先に残っているのはReport.werだけで、スレッドスタックのダンプはない。実機のPID/時刻/プロセス情報はGit除外のローカル診断だけに保持する。
- ソース上はUIA/COMの同期呼出しが本体のOSスレッド上にあり、HotIfからも到達する。独自200ms期限は呼出し前後に検査するため、返ってこないnative callを中断する仕組みではない。UIAは候補の一つだが今回の原因とは未確定。[MicrosoftのUIAスレッド説明](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-threading)もUIスレッド競合による無応答と別MTAスレッドを扱っている。ハング箇所を特定せず照合を省略したり、スレッド/別プロセス化の安全性が確認できていない変更を適用したりしていない。
- 別の確認済み問題として、Refreshの例外は詳細を捨て、Debug=0では記録せず補完を無期限停止していた。また未処理コールバック例外の共通処理がなかった。例外時は後片付けに先立ち補完・対象・保留操作・候補キー捕捉を無効化し、トレイ説明/通知で知らせる。OnErrorでは失敗した処理を継続せず、重大なExitAppモードは元の終了処理へ渡す。これは確認済みnative hang自体の根治ではない。
- Debugに依存しないuser/runtime.logを追加。開始/初期化完了/切替/例外の型とコード位置/停止/終了理由とPIDだけを記録し、本文や例外の値・スタックを記録しない。約128KiBで1世代ローテーションする。書込み失敗は本体へ伝播しない。
- `tools/verify.ps1 -Ahk <installed v2 x64 AutoHotkey64.exe>`をAHK 2.0.28 x64で実施し、絶対Include一時ラッパー4入口と回帰1411項目（既存1396、新規runtime15）がすべてexit 0。Refreshの故障、後片付けの追加故障、別プロセスの実タイマー未処理例外後の生存/正常終了記録、入力値の非記録、ログローテーション、書込み失敗を検証。GUI通知の外観/IME/実アプリの入力試験・長期常駐とは区別する。
- 本体を通常起動し、完全CommandLine・単一プロセス・WM_NULL応答・3秒後の生存を確認して、トレイ終了と同じMenu経路で正常終了（exit 0）。start/ready/exit reason=Menu code=0を実ログで照合し、開始時の停止状態へ戻した。他のAHKはPIDを維持。辞書/個人設定を変更していない。`git diff --check`はPASS。
- ハングの根治は未完了。再発時は終了/再読込前に該当PIDを確認し、タスクマネージャーの「詳細」でそのPIDのメモリダンプを作成すると、停止中のnativeスタックを調べられる。ダンプには入力等の個人情報が含まれる可能性があるためローカルで扱い、Git/配布物に入れない。runtime.logのPID/日時とWindowsイベントを一緒に照合する。

## 2026-11-12: 学習済み語の優先区分と3文字以降の維持

- DASANの利用者報告を受け、readonly接続でuses=4/manual=0/blocked=0を確認。3000点方式では`DA`で6位（3600点）、上位5件はday=5650点、damage/danger/dark/daughter=3650点だった。`DAS`では2文字限定の加点を失い上位9件外、`DASA`では1位だった。学習漏れではなく、加点不足と接頭辞長による順位低下と判明した。
- 3000点方式を置き換え、手動登録・昇格済み自動語・その他の順にソートする。個人語の区分内は回数/最近の使用、辞書合計点、単語順で比較する。入力長で優先区分を変更しない。1回だけの未知語、禁止、完全一致語の除外は維持した。
- 専用DBと実配布辞書でDASANのDA/DAS/DASAでの1位、強いIT/AI加点でも個人語が先になること、手動登録優先、学習済み語同士で回数が一般語の基礎点を上回ることを追加検証。構文4入口・回帰1396項目（core146、その他1250）がPASS。検索P95=3.252ms。`git diff --check`もPASS。
- 実際の個人DBのDASANはuses=4とlast_used等を変更せず、`DA`・`DAS`・`DASA`のすべてで1位になった。GUIへのキー送信は行っていない。診断はGit除外の`tests/results/learning-audit/ranking-dasan-before.txt` / `ranking-dasan-after.txt`に保存した。
- 稼働本体PID48548だけを`/restart`し、最終PID16152の対象CommandLine・単一プロセス・WM_NULL応答・3秒後生存、他のAHK10本のPID維持を確認。個人DB・設定・配布DBは変更せず、commit/pushも行っていない。

## 2026-11-12: 2文字入力時の学習済み個人語の優先（当初の加点方式）

- 2文字の検索接頭辞では、usesがPromotionCount以上かつ自動学習（manual=false）の個人語へ3000点を追加。手動登録・使用回数・最近の使用・IT/AI等の既存加点、禁止と完全一致語の除外、3文字以上の検索は維持する。1回だけの未知語に昇格用の加点を付けない。
- 専用の個人DBと実配布辞書で、MSANが1回では非候補、2回で`MS`の初期5件に入ること、大文字小文字、頻度順、手動登録優先、禁止、頻度初期化後の自動語/手動語を検証。AHK 2.0.28 x64で`tools/verify.ps1`の構文4入口と回帰1388項目（core138、その他1250）がPASS。検索P95は3.127ms。`git diff --check`もPASS。
- 実際の個人DBはreadonly接続でMSANだけの回数と候補順位を照合した。uses=3/manual=0/blocked=0/last_usedは変更前後で同じ。`MS`で11位→1位、`MSA`で1位、`MSAN`全文で完全一致語を除外する状態を確認。個人履歴・設定・配布DBは変更していない。これは検索エンジンの順位確認であり、今回GUIへのキー送信は行っていない。
- 稼働していた本体PID33168だけを`/restart`し、最終PID48548の対象CommandLine・単一プロセス・WM_NULL応答・3秒後生存、他のAHK10本のPID維持を確認。診断結果はGit除外の`tests/results/learning-audit/ranking-before.txt` / `ranking-after.txt`に保存。commit/pushは行っていない。

## 2026-11-12: 連続入力中の学習と句読点・CamelCase

- 旧実装では区切り後の本文がまだその単語で終わる場合だけ学習し、次語が既に入力されると取りこぼしていた。補完トークンとは独立した学習観測を追加し、語の位置から現在までの入力文字列を局所本文と照合する方式へ変更した。直近128文字・待ち最大128件で保持し、入力先・本文・選択・IMEの既存Snapshot検証を通る場合だけ加算する。編集/移動/貼付/resetではepochを変更し、古い観測を再利用しない。
- `.`/`,`/`-`を学習上の区切りへ追加。完成した識別子はlower→Upperとacronym→Titlecaseで分割し、元のCamelCase語と構成語を残す。連続大文字を恣意的に割らず、識別子内の同じ正規化語は1回だけ加算する。URL・メール・パス・数字混在・認証情報風・長い混合大小文字の区間から部分語を学習しない。補完確定も観測へ反映し、直後の空白・次語での取りこぼしと再帰的な二重加算を防ぐ。
- AHK v2.0.28 x64で`tools/verify.ps1`を実行し、構文4入口・既存回帰1329項目・新規学習50項目（計1379項目）がPASS。学習試験は専用の一時SQLiteと模擬入力欄で、実Application.OnChar/Refresh/個人DBを使用した。高速3回入力、次語入力後の検証、記号、case分割、密なcase入力、補完直後の次語、遅延した本文、古い観測の失効、DB書込み中の追加入力とresetでの欠落/二重加算防止を確認した。実アプリ入力試験とは区別する。
- 実InputHookを使う専用native Edit試験に、200ms debounceより速い複数語入力・句読点・CamelCase・実改行のケースを追加した。利用者が操作を止められる時間に本体PID32536だけを通常終了して実行し、複数語・句読点・CamelCaseの各ケースが通過した。改行ケースはInputHookのLFとnative EditのCRLFの差で失敗し、成功扱いにしていない。finallyで修正版本体をPID47992として復帰、単一プロセス・WM_NULL応答・遅延後生存・他のAHK10本の維持を確認した。その後、学習用の観測と本文の改行をLFに正規化し、分割CR/LF通知も含むモデル試験を追加して通過した。利用者が操作を止められる時間に`tests/integration.ahk --learning-boundaries-only`を再実行し、専用native Edit・実SendEvent/実InputHookの16項目がPASS。高速連続入力・記号・CamelCase・実改行がすべて通過した。最終本体PID33168の対象CommandLine・単一プロセス・WM_NULL応答・3秒後生存と、他のAHK10本のPID維持を確認した。試験は個人DBや配布辞書を直接変更していない。

## 2026-11-12: ブラウザー入力直後の選択更新待ち

- 専用Chrome 157のURL欄では、利用者の実キーによる候補表示・確定を変更前に確認。一方、通常BraveのURL欄では候補が出ず、数値診断で入力途中のUIA Stage 6失敗後に追跡文字が欠ける状態を確認した。追加の属性照会では、入力後の欄はEdit・enabled・password=false・空選択・readonly=falseであり、末尾の自動選択が残り続けている状態ではなかった。
- UIAの単一空選択を取得できない読み取りは引き続き拒否する。その拒否理由を`TextChanged`として既存の350msプレビュー再試行へ渡し、取得に成功するまで候補・確定を禁止する。選択が続く場合は期限切れで追跡を破棄する。型・本文・編集可能性・フォーカス・IMEの検証は省略しない。
- `tools/verify.ps1 -Ahk <installed v2 x64 AutoHotkey64.exe>`をAHK 2.0.28で実行。絶対Includeラッパー4入口と回帰1288項目（core129、IME69、navigation107、forget29、UIA677、サクラ27、管理43、転送56、IT38、mouse22、continuation91）が終了コード0。追加モデル試験は先頭文字保持、成功後の復帰、期限切れ、readonly、フォーカス変更、再試行中の候補キー非介入を確認。`git diff --check`も通過した。
- 稼働していた本体PID62900だけを`/restart`し、PID41084の対象CommandLine・単一プロセス・WM_NULL応答・3秒後生存、他のAHK10本のPID維持を確認。利用者の実キー再試験でBrave URL欄に候補が出るようになり、数値ログのVisible=1とも一致した。
- ChatGPTのチャット入力欄とGitHubのGo to fileは依然候補が出ない。前者の試験区間ではStage 3のウィンドウ祖先不一致、後者ではComboBoxとListItemのフォーカス切替を観測しており、別途調査中。DOM focusだけの検査やモデル試験を実キーの成功扱いにしない。診断ログはGit除外の`tests/results/browser-generic/`に保存する。
- 続く階層診断で、ChatGPTのEditから同じ前面ウィンドウまで34階層を実測した。祖先の探索上限だけを32から64要素へ変更し、200msと各RPC50msの期限を維持。深さ34/63の一致、上限外64・循環/別ルートの拒否、探索中の期限切れの5モデル試験を追加し、UIA682・全回帰1293項目と構文4入口がPASS。本体だけをPID41084から59512へ再反映し、単一プロセス・応答・3秒後生存・他のAHK10本の維持を確認した。修正後、利用者のChatGPT実入力で候補表示を確認できた。送信を避けるため同欄でのEnter確定は試験していない。
- GitHubのDOM検査ではGo to fileのinput/comboboxがactiveElementのまま`aria-activedescendant`で候補を参照していた。同じ利用者試験区間のUIAはListItemを返した。ListItemを無条件に入力欄として許可せず、実際の入力先とキャレットを証明する方法を調査中。
- Go to fileの追加数値診断で、可視・focus HWND所有のMSAAキャレットの点がComboBoxを指し、ValueIsReadOnly=falseであることを確認。専用Chromeの当該ウィンドウだけを読み取る背景診断で、typed CurrentControllerForは1件の候補Dialogを返した（汎用VARIANT getterはNotSupported）。同じ前面ウィンドウへの所属と、この関連先に現在focusのListItemが含まれることを要求して入力先を解決する経路を追加した。本文・空選択・readonly・IMEの検証は省略しない。
- 反映後、利用者の手入力でGo to fileの候補表示を確認。ただし初回のTab試験は青選択せずフォーカス移動となり、診断値LastTabDecision=6 / FocusStage=2 / MsaaStage=3でキー判定中のキャレット再照会失敗を確認した。この試験は成功扱いにしない。
- 候補移動は650ms以内の入力先検証を前提に、現在のnative/UIA focus、ComboBoxの編集可否と候補Dialog/ListBoxとのControllerFor関係を再照合し、キー判定内ではMSAAを呼ばない。400ms定期検証とEnter確定は引き続きキャレットを含む完全検証を行う。readonly・期限切れ・無関係な候補・キャレット移動/消失・別ウィンドウ・フォーカス変更・選択範囲などの拒否を追加検証した。最終`tools/verify.ps1`はUIA718を含む回帰1329項目と構文4入口がPASS、`git diff --check`もPASS。
- 最終本体PID32536について対象CommandLine・単一プロセス・WM_NULL応答・3秒後生存・他のAHK10本のPID維持を確認。最終再試験で利用者がGo to fileの候補表示・Tab青選択・Enter確定に成功した。数値ログでもSelected=1の後、CommitCountが0→1→2と増え、2回の確定と一致した。`github-navigation-cached.tsv`を含む診断はGit除外領域だけに保存し、最後の記録用プロセスは停止フラグで終了した。commit/pushは行っていない。

## 2026-11-11: 説明128語・JSONL・区切り後補完・Tab再選択

- 説明を64→128語へ拡充し`data/it-descriptions.jsonl`を唯一の正本とした。既存64語の全メタデータを維持。固定CSpell語彙のみを追加対象とし、公式資料で用途を照合した独自MIT短文と確認日を記録。空行/不正JSON/重複キー/必須項目/正規化重複を行番号付きで検証する。JSONLのファイル名・全バイトSHA256・採用件数をmanifestへ記録。Python16試験と再生成バイト一致がPASS。語彙・表記・点数・prefix索引・AI補助は変更前と一致。
- `it-des`の語全体で候補がない場合、記号`-`/`.`/`_`後のprefixを検索。候補は元の入力prefixを保持し、Commitで一致を確認して前半を残し語尾のみ追加する。whole候補優先、ブロック語、メール/URL/パス/認証情報風prefix、stale ticketと途中位置の拒否を一時DBで確認。
- 選択中の追加入力でVisibleを無効にしても旧GUIが残る経路を修正し、入力直後にHide。350ms以内・同じ対象/focus/IMEのTab予約を最新世代の候補へ適用する。外部送信の実試験で、予約選択を作った後Gui.Show完了前のVisible=false区間にEnterがnativeへ漏れるraceを確認。新しい論理状態を描画前に短いCritical区間で公開し、再入時の所有権/世代確認も追加した。
- 最終コードはAHK v2.0.28 x64、構文4入口と既存の全回帰、IT38・continuation84項目を通過。専用native Editで実InputHook/実ホットキーによる反復5回、外部送信の高速Tab→Enter3回、未選択Enterのnative改行、`it-des`→`it-description`を含む28項目がPASS。最後の利用者協調試験後、本体PID 62900が単一プロセス・応答で復帰。他のAHK/IMEは終了・再起動していない。
- 自分自身のメインスレッドから同一SendEventでTab/Enterを送ると、posted Tab ActionよりEnter HotIf判定が先行する人工的な順序も観測した。HotIfの任意評価だけを押下証明としてEnterを奪う実装は採らず、実利用に近い独立送信プロセスで確認した。長時間滞留下の極短間隔まで保証するものではない。
- 利用者はCodexで「候補表示→Tab選択→追加入力→再Tab」を試し、「今のところ再発しない」と回答。Codexへの自動入力は行っていない。最終試験の一度は入力欄の状態変化で中断し、残った専用fixtureだけを通常終了。その後、利用者が操作を止められるタイミングで28項目を再実行し成功した。

## IT用語64語の独自日本語説明

- `data/it-descriptions.json`へ説明・参考URL・MIT・確認日・original・レビュー状態を保存。公式資料で用途を照合し、長さ最大32文字の短文を独自に作成した。文書本文・定義文の転載や翻訳の取り込みは行わない。64件のreviewed説明と出典を生成DBへ反映。
- 説明追加前後で`words`全行、`prefix_top`全行、IT語のID/ソース/表記/点数のハッシュが一致。語彙116,945語と候補索引・順位を保持し、変更は説明と出典データのみ。IT説明JSONのSHA256と採用件数をmanifestに保存。
- AHK v2.0.28 x64で`tools/verify.ps1`を通過。IT37項目（説明・表示優先・OFF時の復帰・フォールバック・管理画面日本語検索を含む）と既存の全試験がexit 0。Python 3.10.11で16試験PASS。メタデータ全件一致、不正データ拒否、draft除外、通常語彙の不変、再生成バイト一致を確認。検索P95=3.780ms（1000回、SQLite+個人候補+順位付け）。
- 一時出力でAHK32項目を先に確認後、対象本体PID 59044だけを停止して配布DBを差し替え、`/restart`でPID 60072へ復帰。対象CommandLine・単一プロセス・応答・2秒後生存を確認。他の既存AHK10本は同じPIDで維持。個人DB/設定は移行していない。実入力・候補GUIの目視試験は未実施。

## 2026-11-10: ホットキー発火過多の警告

- 利用者の画像で`EnglishAutocomplete.ahk`が1437msに71回のホットキーを受けた警告を確認。AutoHotkey公式仕様の既定値は2秒間70回。画像だけでは発火元のキーを特定できない。コードでは全アプリのクリック/ホイールを無条件に登録しており、通常の高速スクロールでもカウントが増える構造だった。
- マウス監視を、追跡中の語・blocked状態・候補表示・未処理学習・Excel引継ぎのいずれかがある間だけのHotIfへ変更。ハンドラー内の早期returnではなく発火条件を限定し、最初のReset後は監視を非活性化する。条件内ではアプリ本文・IME・SQLを照会しない。Stop時のマウス登録解除も追加。
- 本体は`A_HotkeyInterval=2000`・`A_MaxHotkeysPerInterval=300`とし、通常の候補キー連打に余裕を持たせつつ有限の警告上限を保持。`$`による候補キーの自己再発火防止、SendLevel 0、既存の入力安全判定は維持。
- AHK v2.0.28 x64で`tools/verify.ps1`を通過。マウス監視22項目、構文4入口、既存1167項目がPASS。キー/マウス入力を生成しない条件分岐・登録・解除の試験であり、利用者の実マウスでの再発なしを証明するものではない。長押し・高速スクロールの実機確認は手動試験表に記録。
- 対象本体だけを`/restart`し、PID 19872→59044、対象CommandLine・単一プロセス・応答・2秒後生存を確認。他の既存AHK10本は同じPIDで維持。

## 2026-11-10: CSpell IT追加辞書とAI補助

- CSpell固定コミット`db01cf70052ad247fa7d8ea94a9d8e87af6e358a`の選定8ファイルと原MITライセンスを使用。CSpell3,966語・独自AI補助16語を収録し、重複整理後116,945語・13,102フレーズ。配布DBはversion 2、個人DBはversion 1を維持。
- Python 3.10.11の`python -m unittest discover -s tests -p 'test_*.py' -v`で14試験PASS。通常113,438語の表記・点数・訳・従来sourceの正規化ハッシュが追加前と一致。追加語の出典/表記、固定ソースSHA256、AIリストのmanifestハッシュ、prefix最大12件、配布DBの再生成バイト一致を確認。
- AHK v2.0.28 x64の`tools/verify.ps1`で構文4入口、core129・IME69・navigation107・forget29・UIA677・サクラ27・management43・transfer56・IT30を全てexit 0。IT/AIの独立切替、OFF時の通常表記復帰、加点変更、手動登録・禁止との統合、管理画面のIT検索と出典を一時DBで確認。検索P95=2.996ms（1000回、SQLite+個人候補+順位付け）、テストプロセスのWorking Set=22.55MiB。
- 一時出力で先にIT試験27項目を確認してから、本体PID 61872だけを停止して配布DBを差し替えた。`/restart`でPID 19872へ復帰し、対象CommandLine・単一プロセス・応答・2秒後生存を確認。他の既存AHK10本を同じPIDで維持。個人DB/設定を書き換える移行は行っていない。
- 実アプリでIT語を入力・選択して語尾を確定する試験と、利用者操作によるINI再読込後の比較は未実施。入力欄・IMEの安全制限は変更していない。

## 2026-11-10: Excel / VS Codeの実入力

### 通常プロファイルのVim初回語とExcel直接入力の再検証

- 利用者の追加指示に従い、通常VS Codeの`[plaintext]`と既存`[markdown]`へ`editor.suggest.selectionMode=never`だけを追加。既存Markdownの他項目、JavaScript言語ブロック、全言語共通の候補選択設定（未指定）、suggestSelection、承認済みaccessibilitySupport=onを保持した。JSONCの他内容を文字列編集で残し、解析後の全設定がこの2項目以外で一致すること、書込み前の同時変更なし、raw bytesバックアップ・SHA256・readbackを確認。診断証拠は`tests/results/excel-vscode-language-settings-proof.json`。
- 通常プロファイル・拡張有効・VimのNORMALモードで、専用`firstword.txt`と`firstword.md`の空3行目へ`i,c,o,n,f,i`を個別実キー入力。挿入モードへ入った後にクリック・語境界による追跡リセットは行わず、両方で初期5候補→Tab青1番→Enterで`confidence`、行3/列11・AfterLength=0を確認した。txtは標準IntelliSense候補を同時表示したまま成功。mdは既定Previewを変更せず、その使い捨てファイルだけテキストエディター表示を選択した。
- 本体CommitCountは0→1→2。実本文と一致する末尾だけへ追跡を戻す処理の数値ReconcileCountも0→1→2で、Vimの非本文`i`を各1回除いて復帰したことを確認した。coreの追加14項目は、この条件と、任意の不一致・大文字小文字の変更・UIA更新の前後ずれ・URL/email/数字境界・単語途中を拒否する条件を検証する。証拠は`resume-txt-firstword-*`、`resume-md-firstword-*`。
- 試験開始時と終了時はいずれも補完本体が停止していた。試験用に起動した本体だけを停止し、他のAHK 10本が同じPIDで残ったことを確認した。証拠は `tests/results/astra-excel-final-runtime.json`。
- **Excelの「セル上」を新たに再現**：空のBook1/A1をクリックしてF2を使わず`c`を入力すると実文字は入るが補完は停止した。native focusはEXCEL6、UIA GetFocusedElementはPane=50033。一方の実focused Edit=50004の親はDataItem=50029→DataGrid=50028→Pane×2→Custom=50025/native EXCEL7→Pane/native XLDESK→XLMAIN。数式バー直下Editはfocus=falseで、以前のF2用経路では到達できなかった。初回入力時にUnknownIME timeoutとTracker=0も記録したが、停止原因をIMEだけに帰属させない。
- 調査時にはGrid親のSelectionPatternは0件、SelectionPattern2の現在セルはnull、MSAAのaccFocus照会は診断用8秒の上限で終了した。本体では編集矩形の外側から取得した行・列でGrid.GetItemを1度呼び、対象セル直下のフォーカス済みEditを特定した。本体のRPC 50ms、UIA操作200ms、IME照会20msの期限を維持した。
- D4の先頭 `c` はキー押下とOnCharの両方がEXCEL7で届き、250ms後にはEXCEL6へ移っていた。引継ぎ修正後、空のF6への直接入力、G7のF2編集、I9のダブルクリック編集で `confi` →5候補→Tabで先頭を青選択→Enterで `confidence` を確認した。どれもセル移動と改行はなく、セルの編集が続いた。F6・I9では確定後の独立読み取りでも `Before == "confidence"` と空の `After`、UIACaretを確認した。証拠は `excel-first-key-d4.txt`、`astra-f6-enter-*`、`astra-i9-enter-*`。

- I9の独立診断では、実Editはフォーカスあり、親はDataItem（50029）。TextPatternの文書範囲と選択範囲は両方とも同じEditに属し、書込み可能。選択は文書内の1点に畳まれていた。証拠は `astra-cell-ownership.txt`。

既存の文書・コードを編集せず、Excelの新しいBook1とVS CodeのGit対象外テキストを使い、computer-useの個別実キーで確認した。貼付やDOM操作による代用ではない。

| 対象 | 確認した原因 | 実測結果と対応 |
|---|---|---|
| Excel 16.0.19127.20860 セル内編集 | native focus EXCEL6のUIA Pane=50033はTextPattern非対応。一方、同じXLMAIN内のEXCEL<のRaw直接子はfocused Edit=50004、writable TextPattern・空選択・実語を公開 | 同じウィンドウの一意な可視数式バー直下を最大8要素だけ調べ、実Editの親・旧Pane・native focusを再照合する経路を追加。空の列のD1でconfi→5候補→Tab青選択→Enterでconfidence、D1編集維持・改行/セル移動なし。独立readでExpectedConfidence=1、語長10、AfterLength=0、本体CommitCount=0→1を照合 |
| Excel 数式バー | focused Editの安全情報を従来経路で取得可能 | 空ブックのA1でconfi→5候補→Tab青選択→Enterでconfidence、同じセルの編集状態を維持。実語・語長10・AfterLength=0を独立readで確認 |
| Excel IME OFFのキー判定 | default IME窓は存在し、focus/rootで同じHWND・同じExcel UI thread。IMC_GETOPENSTATUSがERROR_TIMEOUT=1460を返し候補選択/確定を安全停止した | 独立診断では20ms照会5/5成功、50msでも1/5回が63msでtimeout、100msは5/5成功。成功時Open=0。期限延長は採用せず、同じcontext/layout/IME HWND/threadを再確認して20msの新しい照会を1回だけ再実行する修正後、上記セル内Tab→Enterが成功。二重失敗・対象変更・IME ONは拒否 |
| VS Code 1.143.1 既定auto/通常off | autoでは画面にconfiがあってもUIA BeforeLength=0。通常設定にはaccessibilitySupport=offが明示されていた | 隔離profileだけonにするとBeforeLength=5・ExpectedConfi=1となり、空の専用本文で5候補→Tab青選択→Enterでconfidence、行1/列11・余計な改行なし。利用者の明示承認後、通常設定のoffだけをonへ置換。元JSONCのraw bytesをGit対象外へ保存し、単一値以外の一致・書込み前後SHA256・readbackを確認 |
| VS Code 標準IntelliSense | 自動選択中の候補行がGroup=50026、focus=true / focusable=falseとして返り、本文のEditと異なるため停止。拡張無効の隔離profileでも再現 | selectionMode=neverで標準候補を未選択表示にするとfocused Edit=50004を維持。設定反映後の新しい語で標準候補と英文5候補を同時表示し、Tab青選択→Enterでconfidence、行1維持・AfterLength=0・CommitCount=0→1を確認 |

セルだけを選択した状態や、Excel標準オートコンプリートの語尾選択中は補完対象にしない。数式・保護されたシート・複雑なセル・任意の拡張機能や言語での全操作は未検証。VS Codeの必要設定と標準補完への影響は[公式アクセシビリティ説明](https://code.visualstudio.com/docs/configure/accessibility/accessibility)、[候補選択設定](https://code.visualstudio.com/updates/v1_75#_suggest-selection-mode)を参照。

- AHK v2.0.28 x64で`tools/verify.ps1`を実行。絶対Include一時ラッパーによる構文4入口と、core129 / IME69 / navigation107 / forget29 / UIA677 / サクラ27 = 1038 checksがexit 0。一時ラッパー削除も確認。UIA追加31項目は他アプリ/通常Editの非迂回、unsafe root、raw子の一意性/上限、親・UIA/native focus変化、RPC失敗、同一シート・グリッドの単一セル取得、セル直下の一意性と編集欄の入替拒否を検証。IME追加13項目は単発timeoutのみ再照会、IME ON・対象変化・非timeout・二重失敗の拒否を検証する。
- Git対象外の証拠は`tests/results/excel-cell-before.txt`、`excel-formula-after.txt`、`excel-cell-raw-child.txt`、`excel-ime-query-timings.txt`、`excel-cell-retry-enter-main.txt`、`excel-cell-retry-enter-proof.txt`、`vscode-auto-before.txt`、`vscode-on-before.txt`、`vscode-enter-excel-vscode-probe.txt`、`vscode-isolated-suggest-always-field.txt`、`vscode-never-enter-proof.txt`、`excel-vscode-verify.txt`。本文・URL・既存ユーザーファイルの内容は診断ログに出力せず、人工語の期待一致フラグと文字数・数値安全属性で記録した。通常VS Code設定のバックアップは個人データとしてGit対象外に保持する。

## 2026-11-09: Word / Googleスプレッドシート / Googleドキュメント

3アプリの「候補が出ない」を、利用者の使い捨てテスト文書・セルと本文を記録しない数値診断で調査し、入力欄の能力に基づく共通経路を拡張した。以下は先行節のEdit/ComboBox限定より後の実装。

| 対象 | 実測した停止原因 | 対応と実入力の確認 |
|---|---|---|
| Wordデスクトップ | focused Document=50030を旧版がStage2で拒否。TextPattern、空選択、readonly=false、範囲内、caret矩形は取得可能 | Documentの文書/局所rangeの包含と編集可能性を検証。computer-useで本文を観測して個別の実キーを送り、confi→5候補→Tabで1番青選択→Enterでconfidence（改行なし）を実画面確認。独立した局所readで期待語との一致=true、末尾語長10、After長0も確認 |
| Googleスプレッドシート / Brave | セル編集中のComboBox=50003で文字・空選択・readonly=falseは取得可、空rangeの矩形は無し。Stage10/UIACaretUnavailable | 同一endpointのactive TextPattern2 caret、それも無い場合は可視入力欄の矩形下端へ表示。利用者から「候補が出て、セル編集中のまま確定できた」と回答。本体Reason=OK、Selected=1、CommitCount増加と照合 |
| Googleドキュメント / Brave | 通常時のGroup=50026等は情報不足。スクリーンリーダー/点字ONの確認時は画面外Edit=50004が本文/空選択を公開するが、UIA位置はY約-10000。MSAAは実文書内のsystem caretを公開 | UIAの本文/選択/readonlyと、同じfocus HWND所有・role7・安全なstate・client内のMSAA矩形を二重検証。利用者の最新試験で候補表示→Tab青選択→Enterで改行せず確定を確認。本体TabDecision=7、Selected=1、CommitCount=0→1（続く操作で2）を照合 |

- Docsの前段では、設定ON後の入力・待機が確実に行われたか曖昧な回答もあった。スクリーンリーダーだけでは動かない等の単独の因果は確定していない。今回の成功環境はスクリーンリーダーと点字サポートの両方ON。設定をスクリプトから変更せず、片方だけONや別ブラウザーの結果は未検証とする。[Googleの設定説明](https://support.google.com/docs/answer/6282736?hl=ja)に従い利用者が操作した。
- Docsの中間版では候補表示後のTabが本文へ入った。選択/idle keepaliveのMSAA再取得を除き、UIAの同一identity/focus・編集可能性・IMEの照合に戻した。MSAAの物理caret証明は表示Snapshotと実際のCommitで維持する。診断自身の負荷を減らすため、最終試験はUIA属性プローバーを停止し、本体のcached numericだけ100ms間隔で取得した。この2変更後に成功しており、どちらか一方だけを独立した根因として断定しない。Stage10/Reason=Fieldは読み取り途中の中間状態でもあり、その値だけでは失敗を意味しない。
- TextPattern2のactive/collapsed/同一endpoint、Documentの保護・選択・包含・大文書、field矩形の画面外/不正値、proxyのwritable Value/readonly/password/selection、MSAAのowner/role/state/矩形、失敗時のCOM解放とVARIANT/SAFEARRAY ABIを模擬API・COMスタブで検証。native password/readonly拒否をUIAで迂回しない条件、従来のUIA Edit/ComboBoxも維持する。MSAAは名前・値・本文を取得しない。
- AHK v2.0.28 x64、`tools/verify.ps1 -Ahk "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe"`：絶対Include一時ラッパーによる構文4入口、core115 / IME56 / navigation107 / forget29 / UIA646 / サクラ27 = 980 checksを全てexit 0。一時ラッパーはfinallyで削除。`git diff --check`もPASS。個別アプリの全機能・実IMEの全モードを試したことは意味しない。
- 稼働中だった本体だけへ変更を反映。最終PID14896、対象CommandLine・単一プロセス・WM_NULL診断応答・InputHook=1・3秒後生存を確認し、開始時から他のAHK10本を維持。作業専用のUIA/MSAA属性プローバーとcached numeric monitorは終了し、本体・ブラウザー・Word・IMEは維持した。個人DBを手動変更せず、commit/pushは行っていない。
- Git対象外の証拠：`tests/results/office-verify.txt`、`office-field-metadata.tsv`、`docs-msaa-proof.txt`、`word-proof.txt`、`office-numeric.tsv`、`office-restart-proxy-nav.json`、`office-final-state.json`。Wordはエージェント自身の実画面/実キー検証、Sheets/Docsは利用者の実キーと数値診断の照合であり、同じ検証方法とは扱わない。Excel/VS Code/Slides、Docsの片方だけの設定、複雑な保護文書・共同編集・他ブラウザーは今回未検証。

## 2026-11-09: Google検索欄・アプリ名に依らない補完

Brave URL欄では候補が出るがGoogle検索欄では出ないという利用者の報告を調査した。利用者がIME OFFで人工入力`confi`を手入力する間、本体のcached numeric diagnosticと、フォーカス要素の数値UIA属性だけを監視した。エージェントからの前面化・フォーカス変更・キー注入は行わず、URL・タイトル・本文・Valueの診断記録は採取していない。

- 修正前は本体がStage=2、Reason=UIAUnsafeField、Property=30003で停止。利用者がGoogle検索欄の末尾をクリックしたタイミングでControlType=50003（ComboBox）、HasKeyboardFocus/IsKeyboardFocusable/IsEnabled=true、IsPassword/IsOffscreen=false、TextPattern/ValuePattern対応、ValueIsReadOnly=false、単一の空選択、rangeのreadonly=falseを確認した。従来のEdit=50004限定が原因。別タイミングで観測したDocument=50030は許可対象にしていない。
- 編集可能ComboBox対応後、利用者から「候補が表示され、Tabで選択できた」と回答。本体もChrome/Brave前面の数値フラグ、ControlType=50003、Stage=14、Reason=OK、Visible=true、続いてNavigating=true/Selected=1を記録し一致した。Google検索欄でのEnter/数字確定・Chromeの同じ検索欄・Edgeは今回未検証。確定回数の増加も監視されたが、別途依頼していない操作の内容は断定しない。
- UIA経路のウィンドウクラス制限をChromium専用から汎用へ広げ、未登録アプリもDefaultEnabled=1にした。Excel/VS Codeの標準プロファイルもアプリ単位ではEnabled/Keys=1にし、手元の`user/settings.ini`へ同じ変更を反映した。Excludedと明示OFFは優先する。安全なEdit/編集可能ComboBoxだけを対象にし、Document、リスト専用ComboBox、password、readonly、選択あり、欄外range、キャレット/IME/focus不明は拒否する。native Edit/RichEditの拒否をUIAへ迂回しない。
- AHK v2 x64 2.0.28。`tools/verify.ps1 -Ahk "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe"`で構文4入口・core115・IME56・navigation107・forget29・UIA425・サクラ27項目をすべてexit 0。一時絶対Includeラッパーも削除した。UIA追加試験は編集可能ComboBox、EOF、ページ相対範囲の包含、password/list-only/readonly/selection/属性不明/途中の型変更の拒否、非Chromiumの実HWNDクラスから模擬UIAへの入口、native password/readonly拒否の維持を確認。実アプリ全部のUIA実装を試験したことは意味しない。検索P95=2.750ms（1000回、非専有環境）。
- 開始時に実行中だった本体58912だけを`/restart /ErrorStdOut`し、PID58624の対象CommandLine・単一プロセス・WM_NULL応答・Hook稼働・3秒後生存を確認。他のAHK10本のPIDを維持。作業専用のUIA helperと数値監視は終了した。証拠はGit除外の`tests/results/chrome-devtools/google-monitor.jsonl`、`focused-type.txt`、`restart-universal.json`。README・手動試験表・設計書・TODOを更新。個人DBを手動変更せず、commit/pushは行っていない。

## 2026-11-09: 選択した学習候補の削除

選択した自動学習候補をCtrl+Deleteまたは行右端の×で削除できるようにした。個人DBの`manual=0/blocked=0/uses>0`だけをトランザクションで削除する。配布辞書は変更せず、その語の使用履歴だけ消す。手動登録・禁止を保護し、未知語は後で再学習できる。削除後は未選択に戻し、保留観測を消して即時の再学習を防ぐ。

- AHK v2 x64 2.0.28。最終版の`tools/verify.ps1 -Dpi`：構文4入口、core102・IME56・navigation107・forget29・UIA372・Sakura27・DPI455をすべて終了コード0。DB永続化、後からの再学習、通常辞書の残存/加点リセット、手動登録/禁止の保護、DBロック失敗時の表示維持、未選択/IME/入力世代/キャレット/フォーカス/行差替えの拒否を確認。検索P95は1.644ms（1000件、非専有環境）。
- `tests/forget-integration.ahk --wait-foreground`：使い捨てWin32 Editに実InputHook/実ホットキー/実マウスクリックで20項目PASS。未知語のCtrl+Delete・長押し抑制・×クリック、本文不変、フォーカス維持、配布語履歴削除後の候補保持、手動語の×非表示を確認。自動起動では前面取得できず、最初の試行は入力前に中止。利用者が試験窓の一番上の入力欄をクリックした後だけ入力試験を開始した。待機込み45.3秒、実操作は数秒。試験用DBと窓を後始末し、実ユーザーDBは試験データで変更していない。
- 先行の`-SelectionIntegration`も前面取得ガードで入力前に中止。選択/Enter等の既存実操作の成功記録は以前の節、今回追加した削除の実操作20項目と状態遷移107項目とは区別する。Chrome/Codex等における削除の実入力確認は未実施。
- DPIは100～300%の計算、実4モニター（150%）のGUIジオメトリを検証。×の表示対象、行位置、文字との非重複、NoActivate、未選択時の消去を追加確認。描画中は×の削除対象を無効にし、配置終了後に新しい対象を公開する。
- 本体のみPID55736→27032、最終の描画保護追加後27032→59340へ`/restart`。各回で正しいCommandLine・単一プロセス・WM_NULL応答・3秒後生存を確認。最終診断Status=9（有効、InputHook動作中）。他のAHK10プロセスは同じPIDを維持。個人データや診断JSONのcommit/pushは行っていない。
- `git diff --check`成功。README、手動試験表、設計メモ、TODOを更新した。

動作するネイティブ入力欄向けMVPを検証した記録。先行版の測定結果と、末尾のIME安全判定追加の検証を区別する。Google/MSの実IME入力、ブラウザ等の独自欄への対応をこの記録で確認済みとは扱わない。

## 2026-11-09: 試験fixtureのENG後始末

設定された入力言語は日本語/MS-IMEのみだったが、読み込み済み配列には日本語`0x04110411`と英語US`0x04090409`が存在した。常駐本体はレイアウトを読み込み・切替しない。2種類のfixtureには英語USを読み込む処理があり、解除処理がなかったため残留の原因候補と判断した。元の発生操作を直接観測したものではない。

`tests/FixtureKeyboardLayout.ahk`で開始前の配列を記録し、通常終了時に元の配列へ戻した後、そのfixtureが追加した英語USだけを解除するよう修正。強制終了時のOnExit実行は保証しない。

- `tools/verify.ps1`はAHK v2 x64 2.0.28で4入口の構文検証、core 80 / IME 56 / navigation 60 / UIA 369 / Sakura 27 checksがすべて終了コード0。
- 一時ドライバーから両fixtureを開閉し、開始前にENGなしの場合は終了後に消え、ENGありの場合は保持される4通りを実OSで確認。文字入力は行っておらず、IME変換の実入力試験ではない。一時ファイルはfinallyで削除。
- 登録されていなかった英語USを解除し、最終的な読み込み一覧は日本語のみ。元のAHK 11プロセスと日本語/MS-IME設定を維持。本体の変更・再起動は不要。
- `git diff --check`成功。

## 環境・コマンド

- Windows 11 x64、OSの報告値 `10.0.26300.0`。
- AutoHotkey `%LOCALAPPDATA%/Programs/AutoHotkey/v2/AutoHotkey64.exe`、v2.0.28。
- OSの `C:/Windows/System32/winsqlite3.dll`、ファイルversion 3.53.4。追加SQLite DLLは配布しない。
- Python `%LOCALAPPDATA%/Programs/Thonny/python.exe`、3.14.4。生成とPython試験でのみ使用。
- 既存GoogleIME風入力モード表示PID 4060と他のAHKスクリプトが稼働したまま測定した。ユーザーの他アプリも動いている通常セッション。専有ベンチマーク環境ではない。

```powershell
& "$env:LOCALAPPDATA/Programs/Thonny/python.exe" tools/build_dictionary.py
& "$env:LOCALAPPDATA/Programs/Thonny/python.exe" -m unittest discover -s tests -p 'test_*.py' -v
./tools/verify.ps1 -Integration
./tools/measure_resident.ps1
git diff --check
```

サンドボックス内のAHK起動はシステムDLL再配置エラーになったため、AHKの実機試験は通常のWindowsセッションで実施した。構文試験ではGUI実行ファイルを `Start-Process -PassThru` で待ち、終了コードを採取した。PowerShellの単なる`&`はGUIプロセスの終了を待たないことがあるため、早く一時ラッパーを削除しない。

## 結果

| 試験 | 結果 | 対象 |
|---|---|---|
| 構文 | 両入口の一時Include wrapperが終了コード0、finallyで削除 | `EnglishAutocomplete.ahk`, `ManageDictionary.ahk` とそこから読む全Lib |
| Python | 9 tests PASS | 実辞書の抽出・重複・大小文字・頻度・活用形・訳・phrase分離・prefix索引上限/検索計画・速度・再生成のbyte一致 |
| AHK core (最終版) | 75 checks PASS / exit 0 | 本物のSQLite、Unicodeパス、昇格、未知語、手動技術語、CamelCase、回数、重複、永続化、禁止、削除、頻度初期化、DB破損/ロック/未来schema、入力状態、境界、順位、検索P95。文字列比較は厳密比較 |
| AHK基本integration | 63 checks PASS / exit 0 (表記比較強化前) | 別プロセスの実Edit欄、実InputHook、NoActivate、語尾だけの挿入、直後の入力、実確定/移動/番号/Escキー、BS、Delete、移動、フォーカス、アプリ側変更、ショートカット、通常Tab、パスワード/readonly拒否、学習、メール拒否、全体OFF/ON、高速合成入力、候補表示 |
| AHK短時間integration (最終版) | 18 checks PASS / exit 0 | `--case-only`。実OSのENG判定とnative安全判定、小文字・全部大文字・先頭大文字・混在・CamelCaseを実際の入力欄で厳密比較。学習後も元表記が維持されること |
| 常駐 | PASS | `/restart`した新規本体が1個、正しいコマンドライン、WM_NULLの200ms応答、遅延後生存 |
| 既存プロセス維持 | PASS | 測定前の無関係AHK PID 10個が測定後も存在。既存IMEを含め停止・再起動していない |

実入力試験は作成した専用fixtureだけにSendLevel 1の合成イベントを送った。本体のSendLevel 0がInputHookへ戻らないことを検証した。対象欄は別プロセスであり、各文字送信前に試験窓のフォーカスを確認する。実ユーザーの文書・認証情報には入力していない。試験用ウィンドウとDBは終了時に削除し、元のフォーカスへ戻した。

最終のキーボード/GUI試験では無関係な物理ホイール操作を分離するため、製品のマウス監視を試験インスタンスだけで無効にした。製品入口は常に通常のマウス監視を有効にする。マウス競合を含む完全な物理入力試験としては扱わない。途中の試験では実際のLButton/WheelDown割込みを検出して候補を破棄・安全中断したが、これは体系的なマウス試験の代用ではない。

大小文字の最終修正後は、通常の`=`比較が表記の差を見落とすため`==`へ変更し、自動学習が元表記を上書きしないよう修正した。ユーザーの作業と長時間競合しないよう、必要なcoreと短い表記試験に絞って再検証した。全項目を含む長いintegrationは最終修正後には完走確認していない。途中の中断・タイムアウトを合格件数へ含めていない。

## 性能

AHKの細粒度測定はQueryPerformanceCounterを使用。SQLite辞書は113,438語、17,707,008 bytes、prefix行271,819。Pythonの再ビルド結果は配布物とbyte一致。

| 指標 | 最終測定値 | 条件・範囲 |
|---|---:|---|
| 辞書open / schema照会 | 0.400ms | 最終版AHK core。全辞書をRAMにロードする方式ではない |
| 検索P95 | 2.826ms | 最終版AHK 1000検索。静的索引+SQLite個人辞書+順位付け。短/長/未知prefixを混在 |
| 検索P95 (参考) | 0.6173ms | Python 3000検索、3文字prefix、静的索引のみ。AHKの値とは別 |
| 本体初期化 (参考) | 29.781ms | 基本統合版のDB/GUI/Hook等。プロセス生成時間は含まない |
| プロセス生成→応答窓 | 306.28ms | 最終版の実常駐入口、PowerShellから起動しhidden AutoHotkey窓のWM_NULL応答まで |
| 確定処理 (参考) | 13.454ms | 基本統合版の1回。入力欄/IME照合と語尾送信。P95とは主張しない |
| Win32キャレット取得P95 (参考) | 0.039ms | 基本統合版100回、キャッシュを強制回避。GetGUIThreadInfo+ClientToScreen |
| GUI更新P95 (参考) | 14.355ms | 基本統合版100回、選択表示を更新する専用fixture |
| 候補表示P95 (参考) | 82.780ms | 基本統合版30回。最後の合成キー送信開始→候補GUI表示。キー送信の待ち時間も含む |
| core試験後Working Set | 21.63MiB | 最終版テストプロセス。1000検索後 |
| 常駐本体Working Set / Private | 19.22 / 4.73MiB | 最終版の起動直後の3秒待機測定。プロセス単位 |
| 補完の待機CPU | 1.0375% | 最終版、1論理CPU基準、3秒。全CPU平均値ではなく短時間の粗いサンプル |
| 既存IME CPU (共存中) | 1.0375% | 最終版との共存中、同じ3秒・1論理CPU基準 |
| 既存IME CPU (補完起動前→共存、参考) | 1.0354%→1.0370% | 初期の基本統合版、各3秒。短いサンプルなので統計的な負荷差の証明ではない |

検索P95 10ms以内の目標は最終版で満たした。通常表示P95 100ms以内は基本統合版の専用fixture測定で満たしたが、大小文字の最終修正後には表示P95を再採取していない。すべてのアプリ・IME・DPIや長時間負荷での達成は未確認。高速入力は基本統合版の合成イベントの連続入力で欠落がないことを確認したが、物理キーボードの極端な連打・アプリ固有の入力遅延測定は未実施。

常駐計測の詳細は `resident-metrics.json`、比較用の初期計測は `resident-metrics-initial.json`。最終修正版の新規本体PIDは **45356**、1個、対象コマンドラインは `/restart .../EnglishAutocomplete/EnglishAutocomplete.ahk`、WM_NULL応答と約3秒後の生存を確認。修正前の本体PID52496だけを置き換え、既存IMEはPID **4060**のまま。PIDは再起動で変わるため、将来の現状確認には再計測する。

## 未検証・残課題

- Google日本語入力/MS-IMEをそれぞれ使った実入力。開いた半角英数の条件付き許可は末尾の追加検証を参照。実IME変換中のUIA範囲判定は未検証。
- 実際のWindowsメモ帳・サクラ・Excel・Chrome・Brave・VS Code・Electron・Google各Webアプリ。現版で独自コントロールは未対応。
- 物理キーボード、全マウス操作、IME表示GUIとの視覚的重なり、混在DPI・複数モニター、スリープ復帰、長時間常駐。
- 補完だけの環境での比較。既存IMEを停止しない条件のため採取していない。共存中の各プロセス値だけを記録。
- 既存IMEのUIA/IA2呼出し回数の厳密な動的計測。先行版では補完側に呼出しがなかったが、末尾の変更で開いた半角英数の安全確認用UIA照会を追加した。
- Ahk2Exeビルド、AHK Portableランタイムそのものを含む配布物の生成、SCOWL size70生成物の配布・実行性能。size70の生成オプションは実装済み。

手動試験は [MANUAL_TESTS.md](MANUAL_TESTS.md) を使用する。

実機診断JSONは利用者のローカル環境にだけ保存し、GitHubとPortable ZIPには含めない。上記は分離前の測定記録であり、PIDや当時のプロセス構成を現状とは扱わない。

## 2026-11-08: IME ON・半角英数の条件付き許可

`ImeStateProvider`を変更し、mode 0/16のみ、フォーカスHWNDのTextEditPattern.GetActiveCompositionがS_OKかつ範囲nullのとき許可する。UIA前後のIME一致、HWND/PID/フォーカス、本文/選択位置を照合する。候補キーの条件判定とCommitでも再照会し、開閉/変換モードを含む状態識別子が変われば古い候補を拒否する。未確定範囲が非null、パターン非対応、取得失敗、タイムアウトは候補/学習/確定を止める。接続/取引タイムアウトはそれぞれ50ms。このWindowsでは20ms設定がE_INVALIDARGとなることを確認した。ツリー探索や他プロセスのHIMC照会は行わない。

AHK v2.0.28 x64、Windows 10.0.26300。実行した検証:

```powershell
./tools/verify.ps1 -Ahk "$env:USERPROFILE/AppData/Local/Programs/AutoHotkey/v2/AutoHotkey64.exe" -CaseOnly
./tools/verify.ps1 -Ahk "$env:USERPROFILE/AppData/Local/Programs/AutoHotkey/v2/AutoHotkey64.exe" -ImeIntegration
git diff --check
```

| 対象 | 結果と範囲 |
|---|---|
| 両入口の構文 | 一時絶対Includeラッパー、短いExitAppタイマー、/ErrorStdOutでexit 0。finallyで削除 |
| 既存core | 75 checks PASS |
| 既存短時間integration | 初回18 checks PASS。ENGで実InputHook、語尾追加、大小文字を確認。その後の再実行では物理入力の混入で失敗したため、最終一括検証の合格項目には含めない |
| IME安全条件 | `tests/ime.ahk` 48 checks PASS。IME状態と未確定範囲の判定結果を模擬し、0/16許可、他モード/未知/変換中の拒否、照会中の状態変更、候補識別子を確認 |
| 外部RichEdit/UIA統合 | `tests/ime-integration.ahk` 22 checks PASS。実UIAで未確定範囲null、フォーカス変更の拒否、標準Editの非対応を確認。IME状態と文字通知は模擬、専用欄の本文設定と実SendTextで語尾追加・モード変更/変換中/未知状態の拒否・学習停止を確認 |
| 常駐状態 | 開始時は本体停止。他のAHK/IMEを終了・再起動せず、本体は停止状態を維持 |

実MS IMEを専用fixtureスレッド内で選択してONの半角英数を設定する試験も試みたが、照会結果はIMEClosedとなり、実ON状態を再現できなかった。この試行は対応確認の合格に含めない。実IMEの変換範囲・物理入力・既存アプリでの確認は手動試験表に残す。途中で利用者の操作によりfixtureがフォーカスを失った試験は安全中断し、文字通知を模擬する短い試験へ変更した。既存のキーボード試験の再実行でも予定外の文字とキー通知が混入したため、操作と競合する再試験を止めた。最終の`verify.ps1 -ImeIntegration`は構文・core 75・IME条件48・UIA統合22がexit 0。自動試験で実IMEの動作を確認したとは扱わない。

この環境では`RICHEDIT50W`で照会可能、標準`Edit`ではTextEditPattern非対応だった。したがって標準EditのIME ON・半角英数は引き続き停止する。UIA対応状況は入力欄ごとに異なる。外部照会と送信の間の状態を原子的に固定する保証はなく、実IME・アプリ別の試験と区別する。

### 同日: 常駐本体と実MS IMEの画面操作試験

利用者の依頼により実際の`EnglishAutocomplete.ahk`を起動し、別プロセスの使い捨てRichEditで試験した。試験中だけAHKプロセスの入力欄を許可し、当該欄のLearningは0にした。終了時に設定をbyte一致で復元し、元の設定で本体を起動状態にした。他のAHKやIMEは終了・再起動していない。

- 試験窓内でアクティブなTSFサービスのCLSIDを読み、Microsoft Japanese IME (`{03B5835F-F03C-411B-9CE2-AA23E1171E36}`)、HKL `0x4110411`であることを確認した。
- 実際のMS IMEが半角英数の状態で、キー入力により`compu`を作ると常駐本体の候補が表示され、Ctrl+Alt+Spaceで`compulsion`に補完された。既存の先頭文字は保持された。ただしこのときの実測値はIMMとWM_IME_CONTROLの両方で`open=0 / mode=0`であり、IME ONの新規分岐の合格には含めない。
- Alt+Backquoteで実際に`open=1 / mode=9`へ切り替わった。`c`キーで全角の未確定文字が生じ、自己プロセスのIMM照会でcompositionBytes=2となり、MS IME自身の候補が表示された。この間、英文補完の候補は表示されなかった。
- ONのひらがな状態から試験窓の自己HIMCに対して半角英数へ切り替えたところ、直後は`open=1 / mode=0`、次の定期照会では`open=0 / mode=0`となった。両照会方式で一致。この試験欄ではONの半角英数を持続させて入力する条件を確立できなかったため、**実MS IME ON・半角英数での補完は依然として未確認**とする。

入力と確定はComputer Useによる合成キーであり、物理キーボードの試験ではない。文字列一括入力では候補が出なかったため、成功判定には1文字ずつのキー入力と実確定キーを使用した。状態表示とログの一時AHKは`tests/results/`内だけに置き、配布・Git管理の対象外とする。使い捨て試験窓は終了した。

## 2026-11-08: サクラエディタ本文への対応

原因はIMEではなく、FieldGuardがサクラの独自本文`SakuraView182`を対象外としていたこと。Sakura 32bit 2.4.3.7173で確認した。専用プロバイダーを追加し、版と実行ファイルの一致、編集可能・選択なし、実カーソルと行近傍の二重照合を必須にした。共有データ版182以外は拒否する。設計根拠と固定リビジョンはARCHITECTURE.mdを参照。

| 検証 | 結果 |
|---|---|
| 両入口の一時Include構文検証 | AHK v2.0.28 x64、/ErrorStdOut、両方exit 0、finally削除 |
| 既存core / IME条件 | 75 / 48 checks PASS |
| サクラ用非表示プロトコル試験 | 27 checks PASS。無応答のno-op拒否、選択/編集不可の拒否、遅延結果の拒否と完了後解放、timeout引渡し境界の再現、受信側終了時の回収、再解放の冪等性 |
| 既存RichEdit/UIA統合 | 22 checks PASS。実UIAと模擬IME状態による既存安全条件の回帰 |
| 実サクラでの本文照会 | 空の専用文書と`confi`を照会。論理位置0:5、Before=confiと実画面が一致 |
| 実サクラでの候補・確定 | 使い捨て文書に半角英数で1文字ずつ`compu`を入力し候補を表示。Ctrl+Alt+Spaceで`compulsion`へ語尾だけ追加。保存後の内容も`confi compulsion`と一致 |
| 実サクラでの停止条件 | Ctrl+Aによる選択中とビューモードでRead=false、SakuraSelectionOrReadOnly。試験後ビューモードは解除 |
| 実IME状態 | サクラの対象スレッドでHKL=0x04110411、IMEClosed/open=0を確認。IME ONの半角英数を確認したとは扱わない |

GUI試験はComputer Useの合成キーと専用ファイル`tests/results/sakura-live-test.txt`だけを使用し、既存の未保存文書を変更していない。物理キーボード試験、64bit Sakura、他の共有データ版、矩形選択・分割・長い行などの組合せは未実施。自動試験では150ms遅延の照会に対して約23～30msで呼出元が拒否し、受信完了後にリソースが回収された。実アプリ全体の候補表示P95を再測定した結果ではない。

変更前に補完本体は稼働中だったため、本体だけを/restartして反映した。無関係なAHKとIMEは終了・再起動していない。`git diff --check`を実施し、取得元と試験データはGit/配布対象外のまま保持する。

## 2026-11-08: 候補の文字切れとモニター別DPI

原因は`SetFont`へのポイント数にモニター倍率を掛けたうえで、AHK内部でもシステムDPIによるポイント→ピクセル換算が行われること。固定計算の行高から拡大文字がはみ出していた。入力先の主HWNDからのDPI取得も、モニターを跨ぐ入力先では不適切だった。

`Lib/Dpi.ahk`を追加し、GUI作成・表示をPMv2コンテキスト内で行って呼出元を復元する。キャレットHWNDの論理座標を物理ピクセルへ変換し、その点のモニターを選ぶ。モニター内に非表示PMv2プローブHWNDを新規作成して実効DPIを取得する。フォントは`-MulDiv(FontSize,DPI,72)`の高さで明示生成し、計測・描画で同じHFONTを使用。行高と幅を実測し、単行・末尾省略・作業領域内への補正を行う。旧フォントをコントロールから外してから破棄し、古い位置の30msキャッシュは使用しない。

| 検証 | 結果と範囲 |
|---|---|
| 必須検証 | AHK v2.0.28 x64、両入口の一時Include構文検証exit 0、core 75・IME条件48・サクラprotocol 27 checks PASS |
| DPI/配置 | `tools/verify.ps1 -Dpi`、243 checks PASS。96/120/144/168/192/216/240/288DPIのnative font高さ、負座標/画面端/狭い作業領域での配置、選択行の表示を検証 |
| 実モニター | 4台すべて144DPI（150%）。作業領域は(0,0)-(3840,2112)、(-3840,1089)-(0,3201)、(3840,1067)-(7680,3179)、(0,2160)-(3840,4272)。右下端への候補780×207px配置、子ラベルの収まり、フォント一致、末尾省略スタイル、NoActivateを確認 |
| 入力先のDPI認識方式 | 非表示のunaware/system aware/PMv2テストHWNDで、変換結果が物理ウィンドウ矩形と一致することを確認 |
| 目視 | 専用プレビューで日本語・英字・太字の上下が欠けず、長い訳文が末尾省略されることを確認。ユーザー文書や表示設定は変更していない |

異なる実モニター倍率の組合せ、表示中の倍率変更やモニター着脱、物理キーボード、長時間負荷は未検証。100～300%は実フォント・計算配置の試験であり、Windowsの表示設定を切り替えて確認したものではない。一時プレビューとインベントリは`tests/results/`内だけに置き、Git/配布対象外とする。

## 2026-11-08: 9候補・IME優先・標準キーによる選択

候補数の既定を9件、次候補をTabに変更。Ctrl+Alt+Tabは登録しない。IME OFFで候補があるとき、Spaceで先頭の選択を開始し、Space/Tab/↓で次、Shift+Space/Shift+Tab/↑で前へ移動する。選択モード中のEnterで確定、選択前は入力先へ渡す。IME ONは半角英数を含め常駐本体の処理を停止し、ネイティブIMEへ任せる。

`tests/navigation.ahk`はホットキー登録も文字送信もしない状態遷移試験。9候補間の循環、最初のSpace、Enterの条件、通知の順序、Esc、アプリ無効・IME等の安全判定失敗、アプリ別ImeStyle無効を52項目で確認した。構文は両入口exit 0、core 80・IME条件56・navigation 52・サクラprotocol 27 checks PASS。既存の長いGUI integrationは期待値を更新したが、この変更後の実入力試験は未実施。

Chrome/Codex等へ一般化するため、UIAのfocused要素・編集可否・collapsed選択・限定した近傍・祖先とHWNDの照合方式を調査した。専用ローカルフォームをChromeに開いたが、画面操作ツールが現在のブラウザーURLを十分に確定できず、Computer Useが停止した。その後は画面操作を再開していない。汎用UIA入力プロバイダーは未実装で、Chrome/Codexのプロファイルや安全制限は緩和していない。これらのアプリへの対応は未完了。

## 追加: Chrome/CodexのUIA入力欄

上の未実装状態から、`Lib/UiaFieldProvider.ahk`を実装した。安全なfocused Edit、前面ウィンドウの祖先との一致、runtime identity、編集可否、空選択、入力欄内の直前128/直後1文字、UIAキャレット矩形を必須にする。別欄・別位置・本文変更・IME変更・入力割込みを確定前に再確認する。既定プロファイルをChrome/Brave/Edge/ChatGPT.exe/Codex.exeで有効にし、これらのLearningは0にする。IME ON優先と9候補・標準キー操作は維持する。

専用プロファイルのChrome156をlocalhost:9222だけでデバッグ接続し、localhost:8327の専用フォームURLをブラウザープラグインで照合した。実APIの能力照会では通常inputのControlType=50004、focus/focusable/enabled=true、password/offscreen/ValueReadonly=false（正しいVT_BOOL）、TextPattern、Readonly属性false、単一collapsed選択、矩形4要素、TextEditPatternが取得できた。Chromeでの完全なField.Readと実入力は、前面フォーカスを確保できず未確認。

Windows画面操作ツールは、今回も現在URLを安全に確定できず停止した。その後、同ツールの操作や別手段でのキー送信は行っていない。既存Codex入力内容の読取り・操作も行っていない。Codex等の実入力互換性は利用者環境での確認を要する。

`tests/uia.ahk`は既存アプリに接続しないヘッドレス試験。安全属性、password/readonly/Documentの拒否、選択/境界/長過ぎる文字単位、再照会中の変化、同じHWNDの別欄、caret欠落、再入/RPC失敗を範囲モデルで確認し、VARIANT/BSTR/SAFEARRAY/Interface/deadlineは所有するCOMスタブ経由で検証した。210 checks PASS、exit 0。両入口の構文、core 80・IME56・navigation52・サクラprotocol27もPASS。

## 2026-11-09: Codex実入力での修正と確認

利用者の明示的な実入力試験依頼と画面操作ツールのアプリ承認後、Codexの空の入力欄を使った。元からあった下書きはなく、入力した試験文字だけを終了後に消した。メッセージ送信は行っていない。

最初はIME ONで停止。その後IME OFFにしても、TextPatternの選択位置がDocumentRangeより後と比較されて停止していた。数値はstart=1/end=1、DocumentRangeは非空。GetEnclosingElementからの祖先確認では、選択・DocumentRangeの両方が同じfocused Edit内に属した（診断Flags=24）。この端点比較を無条件許可せず、読む各範囲全体の要素包含を証明する経路を追加した。

- 移動範囲が入力欄外なら、本文を読まずに二分探索し、入力欄内に含まれる最大の近傍だけを採用する。文字数上限とreadonly確認を維持。
- 右範囲が空の場合、文中の誤判定を避けるため、そのEdit自身のValueだけを上限32767文字で一時取得する。包含を証明したcaret左全体と完全一致し、再照会時にもValueが同じ場合だけEOFとする。ページ全体の本文は取得しない。返却・保持するのは近傍とEOF長であり、Value全文をログ・辞書へ保存しない。
- 同じ入力欄の証明済みEOFなら、その長さで位置を比較する。rich fieldの古いrange anchor表現だけに依存しない。
- UIAの一時的な更新ずれ/IME照会タイムアウトは最大350msだけ再照会。実際のIME ONは停止を維持。
- 表示後の定期更新と非破壊の候補移動はfocus/IME等の軽量確認を使用。確定時は本文・位置・focus・IME・入力世代をすべて再検証する。
- 変換中のEnterは検証失敗でもチャット送信へ流さず、候補操作を取り消す。既知のIME ONではMS IMEへ返す。

**Codexの実画面で確認:** 1文字ずつ`confi`を入力→9候補表示→Spaceで選択開始→Tabで2番目`confident`へ移動→Enterで入力欄が`confident`になること。画面とUIAの入力欄Valueを照合し、本体のCommitCount=1、Navigating=0、Hook=1を診断で確認。試験文字を消しEscで候補を閉じた。通常のメッセージは増えていない。Computer Useの合成OSキーによる試験であり、物理キーボードではない。

追加試験はUIA 369・navigation55 checks PASS。EOF誤判定、範囲外trialの本文非取得、readonly/Value変更/不明属性/RPC失敗を含む。診断は候補数・選択位置・確定回数・安全判定・COM段階などの数値だけを公開し、入力文・候補語・URL・タイトルを記録しない。

Chromeの実キー試験も専用プロファイルとlocalhostフォームで準備し、ブラウザープラグインではURL `http://127.0.0.1:8327/uia-fixture.html`を確認した。Windows画面操作ツールは、get_windowとactivate_windowまでは成功したが、get_window_stateで「現在のブラウザーURLを安全に確定できない」として当該ターンを停止した。以後Chromeへのキー送信は行っていない。Chromeの候補表示・選択・Enter確定の実入力確認は残課題。専用Chromeと試験HTTPサーバーだけを終了し、通常のChromeや無関係なAHKを維持する。

## 2026-11-09: Spaceの候補操作を廃止

利用者の指定により、Space/Shift+Spaceの候補操作エイリアスとconvertアクションを削除した。InputHookのSpace通知も無視せず通常の単語区切りとして処理し、選択中でも空白入力で候補を終了する。Tab/↑↓による選択、選択モードEnter、Ctrl+Alt+Spaceの明示確定は維持する。navigation試験はSpaceが未登録であること、実際の区切り通知がprefixを終えること、選択中のSpaceが確定しないことを検証する。GUIへの入力を伴う再試験は実施しない。

## 2026-11-09: 初期未選択・初回Tab・Enter押下の所有

Selected=1で初期表示していたため、未選択の予測表示とEnter確定可能な選択モードが見た目で区別できなかった。Selected=0を未選択とし、生成・通常入力・Hide/Resetで必ず未選択に戻す。初回Tab/↓は1件目を選択、初回Shift+Tab/↑は最後を選択。選択前Enterは通常入力のみ。Ctrl+Alt+Spaceと番号キーは明示的な確定操作として維持する。

別の問題経路として、確定でHideした直後にCanInterceptがfalseとなり、同じEnter押下の後続リピートが通常改行/送信へ流れることを確認した。抑止済みキーはInputHook通知を通らない場合があるため、InputHookだけで解放を追跡しない。受理時にrelease serialをarmし、Enter actionは1回だけ実行する。専用Enter-upと通常upのpassive listenerで解放を追跡し、消費済みpressのrepeatだけを解放まで抑止する。keyupがhandlerより先でもserial差でラッチを残さない。Commit中の再入を防ぎ、既知IME ONでの新しいEnter押下はnative IMEへ渡す。

- ヘッドレスnavigation: 60 checks PASS。初期未選択・初回Tab1・2回目Tab2・循環・確定後未選択・同押下repeat・解放後通常Enter・早いkeyup・IME ON新押下・Space非確定等。
- `tests/selection-integration.ahk`: fresh別プロセスの専用native multiline Editに、実InputHook/ホットキーを通るSendLevel1のキーだけを送った。24 checks PASS、約2079ms、AHK v2.0.28、exit0。
- 実入力結果: 初期9候補/Selected0/マーカーなし、未選択Enterは補完0回で改行のみ、Tabで1件目、Enter downは確定1回/改行0、repeat down3回でも内容不変、keyup後の別Enterは通常改行のみ、選択中Spaceは空白だけ。
- sandbox内のworker起動はDLL再配置エラーで未実行となったため、Rootが通常Windowsセッションで同じ試験を実行した。利用者文書への入力や無関係AHK/IMEの停止・再起動はない。これは専用Editでの合成OSキー試験であり、Chrome/Codexや物理キーボードによる長押しの確認とは区別する。

`tools/verify.ps1 -SelectionIntegration`で短時間試験を再現できる。構文と既存core/IME/UIA/サクラ回帰も通過。稼働中だった補完本体だけを/restartして反映する。

## 2026-11-09: 接続済みChrome DevToolsでの入力経路の実測

利用者の指定に従い、`mcp__chrome_devtools`だけで隔離Chromeの専用ページ`http://127.0.0.1:8765/uia-fixture.html`を操作した。`list_pages`/`take_snapshot`で対象を確認し、`select_page(bringToFront=true)`、`click`、`fill`/`fill_form`、`type_text`、`press_key`を使用した。Computer UseとOSキー注入は使用していない。試験後に専用ページの文字列を初期値へ戻し、フォーム送信回数は0のまま。

DOMのkeydown/keyup/beforeinput/input/focusinを記録し、別の短時間AHK監視でOS InputHookの通知件数だけを同時測定した。監視は文字内容を保存せず、本体の既存読み取り専用診断から候補数・選択位置・確定回数・Hook状態を取得した。AHK v2.0.28 x64を確認。sandbox内のAHK起動はDLL再配置エラーとなったため、診断だけを通常Windowsセッションで実行した。

| 試験 | DevToolsでの観測結果 | 補完機能の判定 |
|---|---|---|
| inputへ`type_text("confi")` | value=`confi`、DOMの5文字分のkeydown/input/keyupを確認 | 候補表示は不成立。本体Visible=0、Count=0 |
| inputの`confi`からTab→3 | Tabでtextareaへ移動、空textareaのvalue=`3` | 数字候補確定は不成立。Selected=0、Commits=0 |
| `confi`入力→Tab→Enter | input=`confi`、移動先の空textarea=`\n` | 選択後Enter確定は不成立。Commits=0 |
| textareaへ`confi`入力→未選択Enter | textarea=`confi\n`、insertLineBreak | 通常改行はDOM上でPASS。OSキー試験とは別 |
| textareaへ`fill("fill-route")` | valueを確認、DOMの10文字分のkeydown/input/keyup | OS通知なし。`fill`も本体入力の代替にはならない |
| 5件→9件展開・9番確定 | 候補が出ないため選択状態に到達できない | NOT_RUN |

DOMキーの`isTrusted=true`は確認したが、OS InputHook通知はkeydown=0、keyup=0、OnChar文字数=0だった。監視側HookInProgress=1、本体Hook=1、本体PID=59300を確認した。ページ内の`document.hasFocus()`はtrueでも、読み取り専用のWin32前面照会は`ShellExperienceHost.exe`であり、Chromeではなかった。`select_page(bringToFront=true)`とページ内clickを行っても、この測定結果だった。

本体はOS InputHookの`OnChar`から入力trackerを更新し、Win32前面・focus・IME・UIAを確認する。この試験経路はDOMに入力できてもOS通知とChromeのWin32前面条件を満たしていない。したがって、今回の候補不表示をChrome互換性の製品障害やUIA/IMEの不具合とは判定できない。本体診断のReasonCode=14（NativeIMEPriority）はキャッシュ値であり、今回Chromeの現在IME状態を表す証拠には使わない。UIAStage=0のままで、当該入力で本体のUIA検証まで進んだ証拠もない。

製品コードや安全条件を変更せず、CDP専用動作も追加していない。ChromeのOSキーによる候補表示・Tab後数字・Enter確定は残課題。以前のnative Edit試験の成功をChrome成功へ読み替えない。Git除外の証拠は`tests/results/chrome-devtools/cdp-events.json`、`candidate-observer.json`、`tab3-observer.json`、`tab-enter-observer.json`、`unselected-enter-observer.json`、`final-observer.json`。製品AHKの変更がないため、成功済みの製品回帰試験は再実行していない。

## 2026-11-09: Chromeへの手入力と読み取り専用診断の照合

上記DevTools入力とは別に、利用者が隔離Chromeの同じ専用localhostフォームを手動で前面にし、IME OFFで入力した。エージェントはChromeの前面化・フォーカス変更・キー送信を行わず、本体の既存数値診断と専用フォームの値・イベントだけを読んだ。Computer Useで停止された操作を別AHKからの送信で迂回していない。これは**手入力による実動作確認**であり、Chromeへの合成OSキー自動試験ではない。

AHK v2.0.28 x64、本体PID 59300、単一本体・応答・Hook=1を確認。本体の停止・再起動や製品コード・設定・安全条件の変更はない。200ms間隔の監視は候補数・選択位置・確定回数・安全判定とChrome前面の真偽だけを記録し、入力文・URL・タイトルを取得しない。フォームの読み取り対象は使い捨て試験欄に限定した。

| 試験 | 利用者の確認 | 診断・フォームでの照合 |
|---|---|---|
| `confi`入力で候補表示 | 候補が表示された | 13:53:13 JSTにChrome前面、Visible=1、Selected=0、Reason=OK、Commits=0。最初の確認はplain欄 |
| Textareaで`confi`→Tab→3 | 3番の候補で確定した | Selected=0→1、Navigating=1、Commits=0→1。欄は`confidence`、末尾位置10、数字3・改行の残留なし |
| Textareaで`confi`→Tab→Enter | 1番で確定し、改行も入らなかった | 13:57:45にSelected=1、13:57:47にCommits=1→2。置換後10文字、確定時のinsertLineBreakなし。後の利用者による再試行でもCommits=2→3 |
| Textareaで`confi`→未選択Enter | 確定せず通常どおり改行された | 13:58:18にVisible=1、Selected=0、Navigating=0。13:58:19にinsertLineBreak、欄は`confi\n`で改行1個。Commits=3のまま |

以上4項目はこの専用フォームの手入力試験でPASS。Tab/数字/確定Enterは本体に抑止されるためDOMのkeydownがない場合もある。利用者の操作報告・本体の状態遷移・置換入力を合わせて判定した。DOMの`isTrusted`だけをOS入力の証明にはしていない。

診断Count=9は`Items.Length`（候補総数）であり、実可視行数ではない。初期5行→9行展開、他のWebアプリ・contenteditable・パスワード/readonly等の実入力互換性、Chromeへの合成OSキー自動試験は今回未検証。確定後に1候補で再表示される状態も観測したが、今回の確定・改行試験は成立した。

Git除外の証拠は`tests/results/chrome-devtools/manual-monitor.jsonl`、`manual-tab3-snapshot.json`、`manual-tab-enter-snapshot.json`、`manual-enter-events.json`、`manual-run.md`。今回作成した読み取り監視だけを停止ファイルで終了し、exit 0を確認。本体・Chrome・HTTPサーバー・他のAHK/IMEは操作していない。製品AHKを変更していないため回帰試験は再実行せず、`git diff --check`で文書差分を確認した。

## 2026-11-09: 候補の上下配置とキャレットからの距離

利用者から「Chrome・サクラでは離れすぎ、Codexの上側表示は近すぎ」と実観測の報告があった。コードを確認すると、下置きは`OffsetY=96`を使う一方、下に収まらない場合の上置きは設定を無視した固定12px相当で、さらにキャレットの下端を基準にしていた。上側で実際に入力行から空く距離は`12px相当−キャレット高`となり、行高によっては重なる非対称な処理だった。

Win32のGUIThreadInfo、既存UIAのキャレット矩形とも、物理ピクセルの上端・下端を保持するよう変更。下置きはキャレット下端から候補上端、上置きはキャレット上端から候補下端へ同じ`OffsetY`を取る。既定値・手元設定を`OffsetX=0, OffsetY=24`へ変更した。150%では上下とも36物理px相当で、下側の旧144物理pxから108px近づく。画面が狭く余白を確保できない場合は、従来どおり作業領域への収まりを優先する。座標だけのアンカーもYを基準に同じ余白で扱う。アプリ名に応じた位置の特例や、新たなUIA探索は追加していない。

- AHK v2.0.28 x64を確認。`tools/verify.ps1 -Ahk "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe" -Dpi`を実行し、構文4入口・core 87・IME 56・navigation 92・UIA 372・サクラ27・DPI 391 checksがすべてexit 0。一時構文ラッパーの削除も確認した。
- DPI試験では100～300%の各倍率で、0/16/40px相当のキャレット高、上下両方向の余白、上下端のないアンカー、5→9行展開時の上側余白維持、負座標・狭い作業領域への収まりを検証した。Win32のunaware/system/per-monitor各入力先の上下端変換と、COMスタブのUIA矩形から上下端を保持する経路も確認した。
- 4台の実モニター（全144DPI=150%）で非アクティブGUIの位置・文字寸法・画面内への収まりを確認。入力・フォーカス変更は行っていない。Chrome・サクラ・Codexの修正後の距離を実際に見比べる試験、実混在倍率のモニター移動は未実施で、利用者の目視確認待ち。
- 開始時の本体PID 59300を識別したうえで、その本体だけを`/restart`。新PID 59216の対象CommandLine、単一プロセス、WM_NULL応答、InputHook=1、2秒後生存を確認した。他のAHK 10プロセスのPIDも維持。証拠はGit除外の`tests/results/candidate-spacing/restart.json`。Chrome・HTTPサーバー・他のAHK・IMEは操作していない。
- README、手動試験表、TODOを更新。個人設定はOffsetYだけ96→24へ変更し、個人DB・学習条件は手動変更していない。既存未コミット差分を保持し、commit/pushは行っていない。`git diff --check`はPASS。

## 2026-11-09: 番号欄を含む候補枠の横位置

上記反映後、利用者から縦位置は「おおむねちょうどいい」、横はIME候補と比べて右へ寄って見えるとの回答があった。従来の配置は候補枠の左端をキャレットXへ合わせており、実際の候補文字開始は左余白6px＋番号欄22px相当だけ右だった。候補文字開始を`キャレットX＋OffsetX`へ合わせるよう、枠のXからその分を差し引いた。150%では42物理px左へ移る。設定は`OffsetX=0, OffsetY=24`のままで、縦計算は変更していない。画面端では枠全体を画面内へ収めるため文字開始位置がずれる場合がある。

- `tools/verify.ps1 -Ahk "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe" -Dpi`を実行し、AHK v2.0.28 x64、構文4入口・core 87・IME 56・navigation 92・UIA 372・サクラ27・DPI 439がすべてexit 0。一時構文ラッパーは削除済み。
- 各100～300%で、OffsetX=-20/0/20の一度だけのDPI換算、候補文字開始とキャレットの一致、5/9行での横位置維持を追加検証。既存の上下余白・キャレット高・負座標・画面端・狭い作業領域の試験、実4モニター全150%の非アクティブ配置も通過した。Chromeへの前面化・キー送信・フォーカス変更は行っていない。
- 開始時に稼働していた本体PID 59216だけを`/restart`し、新PID 16500の対象CommandLine、単一プロセス、WM_NULL応答、InputHook=1、2秒後生存、他AHK 10プロセスの維持を確認。Git除外の`tests/results/candidate-spacing/restart-horizontal.json`に記録した。
- README・手動試験表・TODOを更新し、`git diff --check`はPASS。横位置修正後も利用者から「おおむねちょうどよい」と回答があり、縦・横とも実際の距離感の調整を完了した。この確認は利用者による目視評価であり、エージェントの画面取得やキー送信は行っていない。アプリ別のIME候補との厳密な座標比較や実混在DPIのモニター移動は未実施。

## アプリ名に依らない自動学習・未知語2回（2026-11-09）

利用者の追加依頼により、候補表示の`Enabled`と自動学習の`Learning`を分離した。既定は`DefaultEnabled=0`、`DefaultLearning=1`。Chrome/Brave/Edge/ChatGPT.exe/Codex.exeを含む全標準プロファイルのLearningを1とし、補完無効・未登録アプリも安全な対応欄なら学習だけ行う。Snapshotは両方OFFのとき停止し、学習だけの場合は実テキスト検証後に観測を記録して候補検索・表示を行わず戻る。候補キーとCommitにはEnabledを必須にした。Excludedは両方OFFを優先する。

`PromotionCount`とINI欠落時・個人辞書コンストラクターの既定値を2へ統一。`user/settings.ini`にもLearning設定と2回閾値を反映した。個人DBの削除・再生成・手動編集は行わず、既存の2回以上の未知語履歴は設定反映後に候補へ昇格する。

`tools/verify.ps1 -Ahk "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe" -LearningOnly`を実行し、AHK v2.0.28 x64で以下をすべてPASS、終了コード0と確認した。

- 絶対パス一時Include構文4入口。短時間ExitApp、`/ErrorStdOut`、finallyでラッパー削除。
- core 102項目：1回では非候補・2回で候補、旧3回閾値のDBを2回既定で開き直した際の昇格、既知語の順位加点、各標準アプリ・未登録アプリの学習既定、除外・明示opt-out・全体Learning OFF・INI欠落時fallbackなど。
- IME 56・navigation 92・UIA 372・サクラprotocol 27項目の既存回帰。
- 学習専用integration 55項目：別プロセスの使い捨てWin32 Editへ実SendLevel 1キーを送信し、実InputHookと本体Snapshot/Refreshを使用。未登録アプリで語境界1回/2回の記録と候補化、候補非表示・全候補キーの非介入・Commit拒否、通常Tabによるフォーカス移動と未検証語の非学習、パスワード拒否・readonly拒否・アプリ学習OFF・全体無効の学習停止、補完を有効に戻した後の候補確定と使用回数更新、メール拒否を確認。個人DBとは別のfixture DBを使い、終了時に削除した。

実入力試験で個人DBに試験語が入らないよう、開始時に稼働中だったEnglishAutocomplete本体PID 16500だけを一時停止。試験後に`/restart /ErrorStdOut`でPID 55736として復帰し、対象CommandLine・単一プロセス・WM_NULL応答・InputHook稼働・2秒後生存を確認した。他の10本のAHKのPIDを維持し、IMEを終了・再起動していない。証拠はGit除外の`tests/results/learning-change/verify.txt`、`restart.json`。

今回の新しい学習設定についてChrome/Codexの実入力・実DB書込みは再試験していない。自動試験の入力欄は専用Win32 Editであり、UIA安全条件は既存のheadless回帰で検証した。未対応の独自入力欄、パスワード、readonly、選択範囲、IME ON/状態不明、フォーカス不一致・実テキスト不一致は引き続き対象外。README・手動試験表・設計書を更新した。commit/pushは行っていない。
