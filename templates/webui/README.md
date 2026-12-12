# 模块页面模板（webroot）

给需要界面的模块准备的起手式，一对两个文件，**整对拷走**，不要只拷一半。

## 怎么用

1. `index.html` 拷到模块的 `webroot\index.html`（可以多放子目录，但入口页保持叫 `index.html`）
2. `action.sh` 拷到模块根目录，并保持可执行：`chmod 0755 action.sh`
3. 改 `index.html` 里的标题、文案和按钮动作，把 `templates` 里的演示逻辑换成模块自己的

拷完跑一遍模块自己的 `tools\check.ps1`，页面体检那一段会逐条扫这些坑。

## 为什么入口是「操作」按钮

模块管理器（面具、KSU、APatch）的模块列表里那颗「操作」按钮，执行的就是模块根目录的 `action.sh`。这是所有管理器都提供、且不需要用户额外装东西的稳定入口。不另挂 APK、不做桌面快捷方式、不往通知栏塞常驻入口、不托管到外部域名——入口多了用户反而不知道从哪进。

## 为什么用本地 httpd 而不是 file://

Android 7 起，跨应用传 `file://` 会被系统拦下；主流手机浏览器也基本不认 `file://` 地址。直接 `am start` 一个 `file://.../index.html`，绝大多数机器上是「点了没反应」。

所以 `action.sh` 改用管理器自带的 busybox：

```sh
busybox httpd -p 127.0.0.1:18080 -h "$MODDIR/webroot"
am start -a android.intent.action.VIEW -d "http://127.0.0.1:18080/"
```

只监听回环地址，不对外、不需要网络。端口固定 18080，两个模块同时用会打架，后起的那个只影响自己。

## 页面本身的要求

- **单文件、离线自包含**：CSS 和 JS 都内联在 `index.html` 里，不引 CDN、不引外链字体。模块环境可能没网，拉不到资源就是一片空白。
- **进去一指头做完一件事**：从管理器跳到浏览器已经离开了原界面，所以页面不做多页导航、不加转场动画。
- **手机优先**：触摸、视口、安全区、字体膨胀这些在桌面浏览器上都看不出来，模板里的基线已经处理掉，改的时候别把 `viewport-fit=cover`、`-webkit-tap-highlight-color`、`touch-action`、`env(safe-area-inset-*)` 删了。
- **动了只看 `transform` 和 `opacity`**：低端机 WebView 上动宽高、动模糊都会掉帧。

细则见仓库根目录 `发布规范.md` 第一节第 13 条。