<p align="center"><img src="assets/mark.png" width="88" alt="NoteShot"></p>

# NoteShot

把 Markdown 变成一张可以直接粘进笔记的 PNG 长图。适合保存跨屏的回答、数学推导和表格。

## 使用

1. 复制 Markdown，切回「NoteShot」。应用会读取新复制的文本，沿用上次的排版设置。
2. 点击正文原地修改，点击空白处结束编辑。拖动图片左右边缘调整宽度，靠近 540、720、960 时自动吸附。按住 ⌥ 拖动可临时取消吸附。
3. 看到「已复制图片」后，在笔记里按 ⌘V 粘贴。也可以在预览时按回车键打开隔空投送。

在底栏点选或按住滑动，切换 ChatGPT 和 Claude 两种排版主题，选择白底、黑底或透明背景。macOS 27 及以上支持原生浮起的玻璃滑块。透明预览中的棋盘格不会写入图片。

**剪贴板提示**　应用切到前台时会检查剪贴板。生成成功后，图片会替换原来的剪贴板文本。请事先保存需要保留的原文。排版和图片生成均在本机完成。

## 编辑快捷键

点击正文或按 ⌘E 进入原地编辑，在菜单栏的「格式」里查看快捷键。选中文字再按 ⌘B 可以加粗，再按一次取消。没有选中文字时，光标会放在一对标记之间。按 ⌘Return 或 Esc 完成编辑。

| 快捷键 | 操作 |
| --- | --- |
| ⌘B / ⌘I / ⌘U | 加粗、斜体、下划线 |
| ⇧⌘X / ⌃⌘C | 删除线、行内代码 |
| ⌘K | 插入链接 |
| ⌘1 至 ⌘6 / ⌘0 | 设置标题级别、恢复正文 |
| ⇧⌘7 / ⇧⌘8 / ⇧⌘9 | 有序列表、无序列表、引用 |
| ⌘Z / ⇧⌘Z | 撤销、重做 |

## 构建

运行需要 macOS 26 或更高版本。构建时请使用带 macOS 27 SDK 的 Xcode 或命令行工具。

```sh
git clone https://github.com/JackyguoSH/NoteShot.git
cd NoteShot
./build.sh
open outputs/NoteShot.app
```

构建脚本使用本机临时签名，未经过 Apple 公证。下载的应用可能被 macOS 拦截，可从源码自行构建。

## 项目结构

- `main.swift` 负责原生窗口、剪贴板、图片生成和隔空投送。
- `assets/index.html` 和 `assets/themes.css` 负责内容排版与主题。
- `assets/inline.js` 和 `assets/tables.js` 负责原地编辑和表格识别。

应用内置 [markdown-it](assets/Markdown-LICENSE) 和 [KaTeX](assets/KaTeX-LICENSE)，无需另装 npm 依赖。
