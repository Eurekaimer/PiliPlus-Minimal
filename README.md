# PiliPlus Minimal

[中文](README.md) | [English](README.en.md)

**A minimalist, desktop-focused fork of [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus).**  
面向 Linux / Wayland（niri / Noctalia）的极简、键盘优先哔哩哔哩第三方桌面客户端。

> 内部 Dart 包名暂保留 `PiliPlus` 以降低上游同步冲突；Linux 二进制名、Application ID、MPRIS 名称与 XDG 数据/缓存/日志目录均已独立为 `piliplus-minimal` / `icu.eurekaimer.PiliPlusMinimal`，与原版 PiliPlus 完全隔离共存，不会读取或覆盖原版账号凭证、历史数据库或配置。

---

## 与上游的关系 / Upstream Relationship

- **Upstream**: [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)
- **Fork**: [Eurekaimer/PiliPlus-Minimal](https://github.com/Eurekaimer/PiliPlus-Minimal)
- 保留上游许可证（GNU GPL v3）、贡献历史、账号/鉴权体系、视频与 PGC 播放链路及 `media_kit` / `mpv` 硬件解码能力。
- 面向桌面使用重构主壳层、视频详情布局、键盘导航与推荐处理引擎，并清理无引用的非核心页面与依赖。同步上游步骤见 [docs/UPSTREAM.md](docs/UPSTREAM.md)。

---

## 性能对比 / Performance vs Official PiliPlus

在相同宿主机（CachyOS / niri Wayland、Intel Raptor Lake-P + Iris Xe VA-API、16 GiB RAM、Flutter 3.50.4 Release、隔离 XDG 目录、游客态、956px 窗宽）下与未经修改的官方上游基线（`efea12f90`）实测对比：

![PiliPlus vs PiliPlus Minimal Performance Comparison](docs/performance_comparison.png)

| 指标 | 官方 PiliPlus | PiliPlus Minimal | 变化 |
|---|---:|---:|---:|
| Release 构建时间（cgroup 限额 `-j1`） | 131 s | **94 s** | **-28.2%** |
| 构建峰值内存（`memory.peak`） | 2,667 MiB | **2,441 MiB** | **-8.5%** |
| `libapp.so`（Dart AOT） | 25.84 MiB | **24.24 MiB** | **-6.2%** |
| Release 安装包体积 | 48.28 MiB | **46.67 MiB** | **-3.3%** |
| 冷启动首帧映射（Wayland） | 770 ms | **657 ms**（热缓存 534 ms） | **-14.7%** |
| 启动静置 CPU（t = 16.7 s） | 12.8% | **6.5%** | **-49.2%** |
| 推荐首页加载后内存（RSS / PSS） | 422.7 / 291.7 MiB | **319.1 / 192.2 MiB** | **-34.1% PSS** |
| 视频播放（VA-API 硬解，RSS / PSS） | 506.1 / 370.9 MiB | **440.6 / 297.8 MiB** | **-19.7% PSS** |
| 全屏播放（`1920×1200`，RSS / PSS） | 498.2 / 363.0 MiB | **440.1 / 295.3 MiB** | **-18.6% PSS** |
| 二次播放退出静置（RSS / PSS） | 480.1 / 343.0 MiB | **414.7 / 272.0 MiB** | **-20.7% PSS** |

完整测试方法、VA-API 硬解与关闭释放记录、以及尚未验证项见 [docs/PERFORMANCE.md](docs/PERFORMANCE.md)。

---

## 功能取舍 / Features

### 已保留（核心功能）
- **主导航**：推荐、关注动态、稍后再看、收藏夹、观看历史、账号登录/切换/退出、精简设置。
- **视频与番剧**：清晰度/倍速/音量/字幕/弹幕/评论/回复、点赞投币收藏、合集与分 P、相关推荐、搜索视频与 UP 主、UP 主主页、PGC 番剧详情与播放、URL/BV 打开、播放进度同步与 `mpv` `hwdec=auto` 硬解。
- **桌面重构**：左侧自适应侧边栏（窄窗 `< 840px` 自动折叠并记住状态）、常驻搜索顶栏（搜索结果直接嵌入左侧，支持综合/直播/用户/番剧标签）、**左右分屏播放**（`Ctrl+\` 或顶栏按钮开启，右侧持续播放视频或直播且支持拖拽分隔条，左侧不打断地继续主页浏览与搜索）、动态 16:9 网格卡片、宽屏视频详情页（`>= 960px`）与极简浅/深/跟随系统配色。

### 已移除 / 已隐藏
- **已删除源码与路由**：热门、每周必看、入站必刷、排行榜、直播浏览专区（含直播分区/搜索）、番剧/影视独立浏览标签页、私信与消息中心（回复/@/赞/系统消息/私信会话）、Bubble 活动页、动态话题推荐等 82 个文件，并移除 `flutter_sortable_wrap`、`json_annotation`、`package_info_plus` 直接依赖。
- **已隐藏入口（保留共享底层）**：离线缓存/下载（仅隐藏入口，因与播放器和本地引入耦合）、直播间/热搜/DLNA（保留共享组件及原有测试兼容）、Linux 端关闭自动更新弹窗与未读轮询。

---

## 推荐系统说明 / Recommendation System

- **三种来源**：保留 App（新安装默认）、Web、Desktop（与 Web 保持独立参数），保留旧配置迁移；支持登录账号推荐或切换为匿名游客推荐，按账号严格隔离本地记录。
- **三种模式**：
  1. **原始推荐**：保留上游排序，仅应用明确屏蔽规则与基础去重。
  2. **过滤推荐（默认）**：支持隐藏直播/广告/已观看（同步历史 + 本地记录 + 播放进度）、字面关键词黑名单、安全正则子集过滤、屏蔽 UID（优先于已关注豁免）、分区过滤、最短/最长时长限制；同批次/会话/24h/7d 可配置去重（基于真实视口可见曝光，非接口预拉即计为已看）。
  3. **个性化增强（默认关闭）**：纯 Dart 确定性本地重排，结合原始序、手动兴趣词/分区/UP 权重、多样性惩罚与本地负反馈，仅重排新候选视频，无兴趣配置不改变原序。
- **反馈与配置**：右键菜单严格区分本地隐藏/负反馈与显式提交给服务端的“不感兴趣”；推荐设置支持无凭证 JSON 白名单导入/导出、清空记录与恢复默认；具备 `generation` 防乱序保护与空页最多补 2 页（限流即停）。

---

## Linux 构建、安装与卸载 / Build & Install

### 系统依赖（CachyOS / Arch Linux）
需要 systemd 用户会话与 cgroup v2（CPU/内存/swap 控制器），以及 `git`、`curl`、`xz`、`clang`、`cmake`、`ninja`、`pkgconf`、`gtk3`、`webkit2gtk-4.1`、`alsa-lib`、`mpv`、`imagemagick`（推荐安装 `desktop-file-utils` 与中日韩系统字体）。

### 构建与本地安装（无需 sudo）

```sh
./scripts/build_linux.sh
./scripts/install_linux.sh
```

构建脚本会自动在 `${XDG_CACHE_HOME:-~/.cache}/piliplus-minimal-sdk/3.50.4` 准备独立的 Flutter 3.50.4 与上游补丁（不修改系统共享 SDK/pub 缓存），并通过 `systemd-run --user --scope` 强制施加 **3 GiB high / 4 GiB max / 256 MiB swap / 150% CPU / Ninja `-j1`** 资源上限（可用内存不足 6 GiB 时自动推迟）。

### 启动与卸载

```sh
~/.local/bin/piliplus-minimal          # 命令行启动（不依赖源码目录）
# 或在 Noctalia 启动器中搜索 "PiliPlus Minimal"

./scripts/uninstall_linux.sh           # 卸载程序与桌面项，保留用户配置与登录数据
./scripts/uninstall_linux.sh --purge   # 同时清理本应用独有的 XDG 数据与缓存目录
```

安装路径：
- 程序目录：`~/.local/opt/piliplus-minimal`
- 命令行入口：`~/.local/bin/piliplus-minimal`
- Desktop Entry：`${XDG_DATA_HOME:-~/.local/share}/applications/icu.eurekaimer.PiliPlusMinimal.desktop`
- 图标：`${XDG_DATA_HOME:-~/.local/share}/icons/hicolor/256x256/apps/icu.eurekaimer.PiliPlusMinimal.png`

---

## 键盘快捷键 / Keyboard Shortcuts

所有单字母快捷键在输入框聚焦或中文输入法组合态（IME composing）时自动禁用。

| 场景 | 快捷键 |
|---|---|
| 全局桌面 | `/`、`Ctrl+K` 聚焦搜索；`Ctrl+\` 开关左右分屏；`Ctrl+,` 打开设置；`Tab` / `Shift+Tab` 循环切换 Vim 模式（`滚屏` / `选卡` / `侧栏` / `播放`）；`Esc`、`Alt+Left` 退出全屏 / 退出选择模式 / 返回 |
| Vim 滚屏（默认，覆盖全部页面） | `j` / `k`（或上下方向键，支持长按）平滑滚屏；`Ctrl+D` / `Ctrl+U` 半页滚动；`g g` 返回顶部；`Shift+G` 跳至底部；`r` 刷新推荐 |
| Vim 选择（`Tab` 进入 `选卡`/`侧栏`） | `j` / `k` / `h` / `l` 或方向键移动高亮；`Enter` 打开；`w` 加入稍后再看；`Esc` 回到滚屏 |
| 播放器（视频与直播均支持） | `Shift+W`、`F12`、`f` 全屏；`Esc` 退出全屏/画中画；`Space` 播放/暂停；`m` 静音；`d` 切换弹幕；`Left` / `Right` 快退/快进；`Up` / `Down` 调节音量 |

---

## 已知限制 / Known Limits

- 部分推荐来源返回字段不完整（如分区、发布时间、关注标记），过滤器与重排器会自动降级处理。
- 第三方客户端推荐结果受登录状态、限流与上游接口变更影响，不保证与官方手机端完全一致。
- 硬件解码效果取决于系统 mpv / VA-API / 显卡驱动配置；当前仅在 Intel Iris Xe + Wayland 实测通过，NVIDIA 独立显卡环境保留 `hwdec=auto` 降级路径。

---

## 署名与许可 / Credits & License

本项目基于 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)，保留上游及 [PiliPalaX](https://github.com/orz12/PiliPalaX)、[PiliPala](https://github.com/guozhigq/pilipala) 署名，感谢 [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)、[flutter_meedu_videoplayer](https://github.com/zezo357/flutter_meedu_videoplayer)、[media-kit](https://github.com/media-kit/media-kit)、[dio](https://github.com/cfug/dio)。遵循 [GNU GPL v3](LICENSE) 开源许可。

上游声明：此项目（PiliPlus）是个人为了兴趣而开发，仅用于学习和测试，请于下载后24小时内删除。所用 API 皆从官方网站收集，不提供任何破解内容。
