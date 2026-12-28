# Performance & Resource Benchmark

![PiliPlus vs PiliPlus Minimal Benchmark](performance_comparison.png)

## 1. 测试环境 / Test Environment

- **OS / Kernel**: CachyOS (Arch Linux), Linux `7.4.0-6-cachyos`
- **Desktop / Wayland**: `niri` + Noctalia Shell (Wayland)
- **Hardware (Actual Laptop)**: Intel Raptor Lake-P + Intel Iris Xe Graphics (VA-API `/usr/lib/dri/iHD_drv_video.so`), 15.33 GiB RAM + 15.3 GiB zram swap
- **Toolchain**: Flutter `3.50.4` / Dart `3.14.4` (isolated SDK under `${XDG_CACHE_HOME:-~/.cache}/piliplus-minimal-sdk/3.50.4`)
- **Build cgroup Limits (`scripts/limited.sh`)**: `MemoryHigh=3G` (`3221225472`), `MemoryMax=4G` (`4294967296`), `MemorySwapMax=256M` (`268435456`), `CPUQuota=150%` (`150000 100000`), Ninja `-j1`, minimum free RAM gate `MemAvailable >= 6 GiB`
- **Runtime Test Conditions**: Both Official PiliPlus (upstream `efea12f90`, unmodified baseline snapshot) and PiliPlus Minimal built in `--release` mode, launched with isolated `XDG_DATA_HOME` / `XDG_CACHE_HOME` / `XDG_CONFIG_HOME`, guest mode (not logged in), 956px window width (and 720px narrow check), playing public video `BV1ys411472E` (`p=1` & `p=2`) via `app_links` / CLI open.

---

## 2. 构建与产物对比 / Build & Artifact Comparison

| Metric | Official PiliPlus (Baseline) | PiliPlus Minimal | Delta |
|---|---:|---:|---:|
| Release Build Time (cgroup limited, `-j1`) | 131 s (127 s + 4 s) | 94 s | **-28.2%** (-37 s) |
| Build Peak Memory (cgroup `memory.peak`) | 2,667 MiB (2,796,707,840 B) | 2,441 MiB (2,559,500,288 B) | **-8.5%** (-226 MiB) |
| Build Swap Usage | 0 B | 0 B | 0 B |
| Release Bundle Total | 48.28 MiB (50,624,277 B) | 46.67 MiB (48,936,944 B) | **-3.3%** (-1.61 MiB) |
| `lib/libapp.so` (Dart AOT snapshot) | 25.84 MiB (27,100,120 B) | 24.24 MiB (25,412,568 B) | **-6.2%** (-1.61 MiB) |
| `lib/libflutter_linux_gtk.so` | 16.64 MiB (17,451,064 B) | 16.64 MiB (17,451,064 B) | 0 |
| `lib/` Total | 45.98 MiB (48,215,720 B) | 44.37 MiB (46,528,168 B) | **-3.5%** (-1.61 MiB) |
| Executable (`piliplus` vs `piliplus-minimal`) | 35.8 KiB (36,640 B) | 35.9 KiB (36,792 B) | +0.1 KiB |
| `data/flutter_assets` | 1.44 MiB (1,507,037 B) | 1.44 MiB (1,507,104 B) | +67 B |

> 注：构建与运行体积减少主要来自删除 82 个无引用/已裁剪页面文件（热门、排行、直播浏览、番剧独立浏览页、私信/消息中心、Bubble 等）及 `flutter_sortable_wrap` 等依赖后，Dart AOT (`libapp.so`) 净减少 **1.61 MiB**。共享的 `libflutter_linux_gtk.so` (16.64 MiB) 与 `libcnativeapi.so` (2.8 MiB) 为 Flutter Linux 引擎与原生插件固定开销。

---

## 3. 运行时性能对比 / Runtime Comparison (Wayland Release)

| Scenario | Official PiliPlus (RSS / PSS) | PiliPlus Minimal (RSS / PSS) | PSS Delta |
|---|---:|---:|---:|
| Cold Start (First Mapped Window) | 770 ms | **657 ms** (warm: 534 ms) | **-14.7%** |
| Startup t=1.7s (`%CPU`) | 311.3 / 192.0 MiB (`51.6%`) | 289.8 / 169.4 MiB (`30.9%`) | **-11.8%** (`-40.1%` CPU) |
| Startup t=16.7s Idle (`%CPU`) | 328.2 / 207.7 MiB (`12.8%`) | 319.1 / 192.2 MiB (`6.5%`) | **-7.5%** (`-49.2%` CPU) |
| Home Feed Loaded (956px) | 422.7 / 291.7 MiB | 319.1 / 192.2 MiB (run 2: 314.8 / 188.1 MiB) | **-34.1%** |
| After 10x Consecutive Refreshes (`r`) | — *(not scripted on baseline)* | 343.6 / 214.3 MiB | Bounded (+22.1 MiB) |
| Narrow Window Resize (720px) | 364.7 / 238.3 MiB | 342.7 / 213.6 MiB | **-10.3%** |
| Video Playing (`BV1ys411472E`, VA-API) | 506.1 / 370.9 MiB | 440.6 / 297.8 MiB | **-19.7%** |
| Fullscreen Playing (`1920×1200`) | 498.2 / 363.0 MiB | 440.1 / 295.3 MiB | **-18.6%** |
| Return Home (after 1st video) | 465.0 / 330.2 MiB | 420.1 / 277.7 MiB | **-15.9%** |
| Second Video Playing (`p=2`) | 466.9 / 332.1 MiB | 454.3 / 311.2 MiB | **-6.3%** |
| Return Home & Settled (after 2nd video) | 480.1 / 343.0 MiB | 414.7 / 272.0 MiB | **-20.7%** |

> 说明：1 MiB = 1024 KiB（表中由 `/proc/<pid>/smaps_rollup` 原始 kB 换算）。原版首次启动先弹出登录页，退出登录页加载游客推荐后测得 `Home Feed Loaded` 291.7 MiB PSS；精简版直接进入游客推荐首页，无更新检查/消息未读轮询/冗余标签初始化，首页 PSS 降低约 **100 MiB (-34.1%)**。

### 硬件解码与播放器生命周期验证

- **解码方式**：保留 `hwdec=auto`（未强制指定后端），实测播放时加载 `/usr/lib/libmpv.so.2.6.0`、`/usr/lib/libva-wayland.so.2.2400.0` 及 `/usr/lib/dri/iHD_drv_video.so`，`/proc/<pid>/fdinfo/*` 中 `drm-engine-video` 持续递增（第 1 个视频至 `2.74 s`，第 2 个视频至 `0.64 s`），确认 Intel Iris Xe VA-API 硬件解码正常生效。
- **关闭释放**：按 `Esc` 退出播放页返回首页后，`drm-engine-video` 立即归零（`0 ns`），PSS 由 `307.9 MiB` 回落至 `277.7 MiB`；第二次播放关闭静置后由 `311.2 MiB` 回落至 `272.0 MiB`，未观察到 GPU 解码句柄泄漏或后台音频残留。
- **全屏复用**：进入/退出全屏（`f` / `Esc`）窗口从 `956×1196` 切至 `1920×1200` 再恢复，播放器通过 `GlobalKey` 复用实例，PSS 波动仅 ~2.5 MiB，无重建闪断。

---

## 4. 已确认的性能瓶颈与尚未验证项

### 已确认瓶颈
1. **Flutter 引擎与插件基线体积**：`libflutter_linux_gtk.so` (16.64 MiB) + `libcnativeapi.so` (2.8 MiB) 约占 bundle 的 40%；剩余 `libapp.so` (24.24 MiB) 中仍包含与播放器/个人空间/搜索耦合的共享页面（如 `live_room`、`download`、`webview`）。
2. **构建期前端编译器内存**：`dart:frontend_server` 在 Release 构建前 40 秒仍占 ~1.9 GiB RSS，因此在 16 GiB 内存笔记本上继续保留 `scripts/limited.sh` 的 3G/4G cgroup 限制与 Ninja `-j1`。
3. **关闭播放器后的 RSS 滞留**：关闭视频页后 PSS 下降 ~30–40 MiB，但 glibc/Skia/mpv 分配器缓存不会立即全部归还操作系统（属正常分配器缓存行为，第二次播放后静置 PSS 未继续攀升）。

### 尚未在当前机器验证的项目
- **NVIDIA RTX 5060 + Wayland 硬解**：当前实测机器为 16 GiB 内存 + Intel Iris Xe 核显，尚未在独立 NVIDIA GPU 宿主机上实测 NVDEC/Vulkan 硬解与降级路径（代码保留 `hwdec=auto`）。
- **扫码登录后的账号个性化推荐与观看历史同步**：本次基准为游客态运行，未注入真实 Cookie/Token，扫码登录、多账号切换、远端观看历史同步及服务端不感兴趣反馈需用户手工扫码后验收。
- **长时运行（数小时）与高分屏（3840×2160）缩放**：本次自动化采样时长约 1–2 分钟、分辨率 `1920×1200`；长期驻留内存曲线与 4K 缩放需日常使用进一步观察。
