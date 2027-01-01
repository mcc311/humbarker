# HumBarker

macOS menubar 上的輕量 Spotify 播放器。AppKit 播放面板（macOS 26 以上是 Liquid Glass）、SwiftUI 設定面板，沒有第三方套件；聲音由 Spotify 官方的 [Soloist](https://developer.spotify.com/documentation/soloist) 播放。非官方專案，與 Spotify 無關，僅供個人非商業使用。

需要 Apple Silicon Mac、macOS 14 以上和 Spotify Premium。

## 安裝

從 [Releases](https://github.com/mcc311/humbarker/releases/latest) 下載 DMG，把 HumBarker 拖到「應用程式」，或用 Homebrew：

    brew install --cask mcc311/tap/humbarker

## 編譯

    scripts/build-app.sh        # 產生 dist/HumBarker.app
    scripts/make-icon.sh        # 改了 Dog.swift 的狗之後，重畫 app 圖示
    swift test --parallel       # 用假的 Soloist 測試，不需要帳號

檢查畫面和記憶體（在背景進行，不會顯示視窗）：先 `scripts/build-app.sh --mock`，再 `[APP_LANG=de] scripts/scenes.sh 輸出資料夾 [--dark | --memory]`。

介面有 11 種語言，跟著系統走，也可以在設定裡選；系統語言沒有翻譯時用英文。要加一種：複製 `lang/en.lproj` 翻譯（key 是繁體中文原文），再把它加進 `Localization.names`，`swift test` 會檢查有沒有漏。

## 第一次使用

第一次打開會先請你看過並同意[使用條款](https://humbarker.mcc311.me/terms.html)和[隱私權政策](https://humbarker.mcc311.me/privacy.html)，同意前不會連網。接著一次只顯示一步，共三步：

1. **下載播放引擎**：按「下載」，直接從 Spotify 取得 Soloist。
2. **取得你的 key**：按「打開網頁」登入 Spotify，按「Generate API Key」並複製，回來按「貼上並繼續」。不用建立 app，也不用填 redirect URI。
3. **在手機選這台 Mac**：手機連同一個 Wi-Fi，在 Spotify 的裝置清單選這台 Mac。

menubar 的小狗叫小汪，牠在播放時會滑到左邊並開始吠，歌名出現在右邊；暫停時先變灰再收回去（系統設定開了「減少動態效果」就不會動），太長的歌名在換歌時捲一次，滑鼠移上去再捲一次。之後點小汪會出現一條小膠囊：封面、歌名、播放、下一首和進度。按放大鏡（或 ⌘F）往下展開：最上面是搜尋和歌單（第一個是喜歡的歌曲），播放移到下面，多出上一首、愛心、隨機、循環、播放裝置和音量（點喇叭圖示）；滑鼠移到進度條會顯示時間；設定在展開後右下角的「⋯」，或在膠囊、小汪上按右鍵（也可以從這裡結束）。還沒連結搜尋時，放大鏡會是向下箭頭，展開後的「加上搜尋和歌單…」按 × 就不再顯示。

### 搜尋和歌單（選用）

key 只負責讓這台 Mac 出聲。Soloist 不能搜尋，所以要另外用 Client ID 連結 Spotify 的 Web API。在設定面板的「搜尋和歌單」按「設定」：

1. 按「打開網頁」建立自己的 app，把設定面板列出的三格複製過去（Redirect URI 是 `humbarker://callback`），存檔後按「建好了，下一步」。
2. 複製 Client ID，回來按「貼上並連結」，在瀏覽器登入並允許。不需要 Client secret。

搜尋框空著時，會列出最近搜尋後點過的 3 個（只存在這台 Mac，可以清除）、最近播放的 3 首，然後是歌單。

搜尋結果最上面是 Spotify 挑的最佳結果，接著是歌曲、專輯、藝人、歌單各 5 個。用搜尋框右邊的選單只看一類，往下捲會繼續載入。

鍵盤：直接打字搜尋，↑↓ 選擇，Return 播放或打開，Esc 返回、清空、收起。

## 運作方式

- 沒在播放 10 分鐘後會關掉 Soloist（可調整）。關掉時手機看不到這台 Mac，按播放就會重新啟動。
- Soloist 每個版本 90 天後失效。最後 14 天會每天嘗試下載新版，通過 Spotify 簽章檢查才會換上，不打斷播放。
- 搜尋和歌單的登入存在 `account.json`（只有自己的帳號能讀），180 天後要重新連結。Spotify 官方編輯的歌單看不到曲目，但可以整張播放。
- key 直接交給 Soloist 保存，資料在 `~/Library/Application Support/io.github.mcc311.humbarker`。
- 每天向 GitHub 查一次有沒有新版，有的話在設定和右鍵選單顯示下載按鈕，不會自己安裝。
- Spotify 禁止轉發 Soloist，所以 app 裡沒有附，由每個人自己從 Spotify 下載。

## 發佈

第一次先執行 `xcrun notarytool store-credentials notary` 登入 Apple。做 DMG 的安裝畫面需要 [uv](https://docs.astral.sh/uv/)。之後每次執行 `scripts/release.sh`，就會簽章、送公證，做出 `dist/release/HumBarker-<版本>.dmg`。GitHub 的發佈標籤要寫成 `v<版本>`，app 靠它判斷有沒有新版。發佈後再把 `site/src/release.js` 的版本（網站的下載按鈕）和 `homebrew-tap` 的 `Casks/humbarker.rb`（版本和 sha256）改成新的。

## 網站

[humbarker.mcc311.me](https://humbarker.mcc311.me/) 在 `site/`，用 Astro 寫成，隱私權政策和使用條款也在裡面。

    cd site && npm install
    npx astro dev               # 邊改邊看

## 授權

程式碼採用 [MIT 授權](LICENSE)。Soloist 和 Spotify 的內容屬於 Spotify，不在授權範圍內。
