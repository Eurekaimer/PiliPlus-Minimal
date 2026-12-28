# 同步 PiliPlus / Upstream maintenance

`origin` 是 [PiliPlus-Minimal](https://github.com/Eurekaimer/PiliPlus-Minimal)，`upstream` 是 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)。先保存自己的改动，在临时分支审查合并，不改写上游历史：

```sh
git fetch upstream
git switch minimal
git switch -c sync-piliplus
git merge --no-ff upstream/main
```

- `pubspec.yaml`、`pubspec.lock`、`lib/scripts/patch.ps1`：上游对 Flutter、material_ui、cupertino_ui 有有序补丁。同步升级 `scripts/limited.sh` 的 SDK 目录、`scripts/prepare_linux.sh` 的官方版本、SHA-256、包版本与补丁顺序。不要直接在共享 SDK 或 pub 缓存运行补丁脚本。
- `linux/CMakeLists.txt`、`linux/runner`、`lib/main.dart`、`lib/services/audio_handler.dart`、`assets/linux`、Linux CI：保留独立应用标识、MPRIS 名称、用户目录和 libgcc_s 链接顺序。不要合回旧的全用户卸载清理逻辑。
- `lib/pages/main`、`lib/pages/rcmd`、`lib/pages/setting`、`lib/router`：核对 GetX 控制器注册、返回栈和键盘焦点。共享播放器、PGC、登录和个人空间不按目录批量删除。
- `lib/http/video.dart` 与 `lib/utils/accounts/api_type.dart`：核对 App 和 Web 请求仍走推荐账号，Desktop 保留独立参数。推荐数据解析、过滤及本地状态通过 `lib/pages/rcmd/controller.dart` 接入。不要将首页偏好下沉到搜索、动态或历史。
- `lib/pages/video`、`lib/plugin/pl_player`：优先合入上游播放修复，检查全屏、媒体按键、关闭页面释放以及进度上报。

依次运行 `./scripts/build_linux.sh`、`./scripts/limited.sh flutter analyze --no-pub`、`./scripts/limited.sh flutter test --no-pub --concurrency=2`。比较已有诊断；勿关闭规则。用隔离的 XDG 数据目录先测游客推荐、三来源切换、重复分页、快速刷新、错误状态和窄窗；再手工扫码验证登录、切换账号、历史同步、普通视频和番剧、弹幕字幕、全屏与返回。确认原版目录未变，再安装。验证后回到 `minimal` 用 `git merge --ff-only sync-piliplus` 接受结果。
