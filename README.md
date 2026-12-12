# Clap Arcade 拍手甩鞭

macOS 浮動桌寵。拍一下手，右邊的橘白像素人物就會甩鞭，鞭梢碰到左邊的所選的桌寵時，會出現漫畫特效和吉祥物的吐槽。

![Clap Arcade 命中畫面](assets/preview.png)

1. 打開 **Clap Arcade.app**。選擇 **Codex**、**Claude** 或 **Antigravity**，按 **Test whip** 可立即預覽。角色選擇會自動記住。
2. 按 **Enable mic**，在 macOS 的提示選 **允許**，再拍手。可用 **Sensitivity** 調整靈敏度，並用下方音量條確認麥克風有收音。
3. 用選單列的拍手圖示重開控制面板。可以暫停收音或隱藏桌寵。按住桌寵拖曳即可移動位置。

底欄顯示本次的命中次數、桌寵遊戲代幣和上一次命中的時間。每次命中起始獎勵為 128 代幣，短時間連擊最高可達五倍。麥克風音訊只在 Mac 上即時處理。

## 重新編譯

需要 macOS 與 Xcode Command Line Tools。桌寵使用 AppKit 和 AVFoundation，執行時可離線。

執行 `./Scripts/build.sh` 打包，或執行 `./Scripts/check.sh` 檢查拍手判斷、甩鞭動畫的時序和連擊計分。

## 專案結構

- `Sources/` 包含桌寵視窗、像素角色、甩鞭動畫和拍手偵測。
- `Scripts/` 包含編譯與檢查指令，`Tests/` 涵蓋快拍、動畫時序、計分和拖曳。

角色和動畫參考 [The Marketing Interns 的 Instagram Reel](https://www.instagram.com/reel/DgjkuEIAITV/)，並以程式繪製。這是獨立的 macOS 桌寵。
