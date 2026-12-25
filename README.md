<p align="center"><img src="assets/mark.png" width="88" alt="笔记长图"></p>

# NoteShot · 笔记长图

把 Markdown 变成一张可以直接粘进笔记的 PNG 长图。适合保存跨屏的回答、数学推导和表格。

## 使用

1. 复制 Markdown，切回「笔记长图」。应用会读取新复制的文本，沿用上次的排版设置。
2. 点击正文原地修改，点击空白处结束编辑。拖动图片左右边缘调整宽度，靠近 540、720、960 时自动吸附。
3. 看到「已复制图片」后，在笔记里按 ⌘V 粘贴。也可以在预览时按回车键打开隔空投送。

支持经典、Claude、蓝墨、速记四种主题，可调整字号，选择白底、黑底或透明背景。透明预览中的棋盘格不会写入图片。

**剪贴板提示**　应用切到前台时会检查剪贴板。生成成功后，图片会替换原来的剪贴板文本。请事先保存需要保留的原文。排版和图片生成均在本机完成。

## 构建

运行需要 macOS 26 或更高版本。构建时请使用带 macOS 27 SDK 的 Xcode 或命令行工具。

```sh
git clone https://github.com/JackyguoSH/NoteShot.git
cd NoteShot
./build.sh
open outputs/笔记长图.app
```

构建脚本使用本机临时签名，未经过 Apple 公证。下载的应用可能被 macOS 拦截，可从源码自行构建。

## 项目结构

- `main.swift` 负责原生窗口、剪贴板、图片生成和隔空投送。
- `assets/index.html` 和 `assets/themes.css` 负责内容排版与主题。
- `assets/inline.js` 和 `assets/tables.js` 负责原地编辑和表格识别。

应用内置 [markdown-it](assets/Markdown-LICENSE) 和 [KaTeX](assets/KaTeX-LICENSE)，无需另装 npm 依赖。
