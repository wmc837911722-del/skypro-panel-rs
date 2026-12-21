# Skypro Panel RS

这个独立实验取自 [Skypro v0.0.4](https://github.com/tu95/Skypro/tree/v0.0.4) 的界面代码，比较 Swift、仅增加缓存的 Swift 和接入 Rust 后的表现。仓库包含 macOS 与 Windows 11 离线设置面板、复现脚本和脱敏数据。无需安装原应用，不含 Skypro 核心功能。

**最明显的收益出现在批量处理版本号时。** 语言标签加缓存也很有效。模拟日常操作、空闲内存和离屏布局的数据没有显示整体改善，真实交互延迟还需要单独测量。

## 同一台 Mac 上的结果

每项取预热后 8 轮中位数。表中 CPU 为单个进程的用户态与内核态时间之和，单位为毫秒，包含启动和退出。RSS 为进程峰值驻留内存，单位为 MiB。候选版保留 SwiftUI，使用 Rust 处理部分计算，并缓存语言标签。

| 场景 | Swift CPU | 候选 CPU | Swift 峰值 RSS | 候选峰值 RSS |
| --- | ---: | ---: | ---: | ---: |
| 处理版本号 10 万次 | 82.39 | 12.01 | 7.95 | 7.84 |
| 读取偏好标签 4 万次 | 66.56 | 13.05 | 7.94 | 7.91 |
| 组合操作 2.5 万次 | 66.84 | 11.88 | 8.09 | 7.91 |
| 计算窗口位置 30 万次 | 9.51 | 10.08 | 7.78 | 7.83 |
| 隐藏时刷新状态标记 1,000 次 | 4.93 | 3.94 | 8.03 | 8.08 |
| 模拟开关面板 12 次 | 4.11 | 4.16 | 8.12 | 8.09 |
| 空闲 5.5 秒 | 5.09 | 6.15 | 8.03 | 8.08 |
| 独立 SwiftUI 面板离屏布局 | 49.64 | 51.76 | 51.31 | 51.30 |

- [主测试](data/reviewed.csv)按轮交换运行顺序。空闲场景中点各采一次 RSS，中位数为 8.00 和 8.05 MiB。模拟会话使用内存偏好和虚拟屏幕几何数据。状态标记测试会查询固定的测试应用标识，用占位对象模拟已注册的观察者，运行期间请保持该应用状态不变。
- [缓存对照](data/control.csv)另做 9 轮，每轮轮换三种构建的执行顺序。按 Swift、Swift 加缓存、候选版排列，偏好标签 CPU 时间为 62.73、11.42、11.20 ms，版本号处理为 79.40、79.77、11.24 ms。语言标签的主要收益可以通过 Swift 缓存获得。版本号比较也改变了解析算法，数据不能单独衡量语言本身的影响。
- [离屏测试](data/offscreen.csv)给同一套 SwiftUI 视图分别接入两套组件，只创建宿主视图并计算尺寸。两边都得到 372 × 217 点，未测屏幕绘制或人的操作延迟。参照版以独立可执行文件启动，候选版运行应用包中的可执行文件，启动环境差异也可能影响结果。
- 三份 CSV 均保留第 0 轮预热值，统计时排除。字段名中的 `_us`、`_ns`、`_bytes` 分别表示微秒、纳秒和字节。`wall_ns` 是进程经过的实际时间。数据只保留构建类型、场景、轮次、顺序、工作量与性能读数。

## 如何复现

参考环境为 macOS 27.2.1 arm64、Swift 6.4.2 和 Rust 1.100.1。请准备支持 2024 edition 的 Rust 工具链、Python 3.9 或更新版和含 AppKit、SwiftUI 的 macOS SDK，在已登录图形桌面的 Mac 上从仓库根目录执行。

```sh
cargo test --release --locked
bash build.sh
bash mac/build.sh
python3 -B bench/measure.py --rounds 8 --csv .build/peripheral/run.csv
python3 -B bench/control.py
python3 -B bench/offscreen.py
```

`build.sh` 逐项比对两版的语言、版本、窗口定位与状态标记输出。`mac/build.sh` 构建并临时签名 `.build/peripheral/Skypro Panel.app`，随后执行离屏检查。三组新数据分别写入 `.build/peripheral/` 下的 `run.csv`、`control.csv` 和 `offscreen.csv`。重复运行主测试时请使用新的 CSV 文件名。8 轮主测试含约 99 秒空闲等待。

Windows 11 上可使用带 MSVC 构建工具的 Rust 运行 `cargo build --release --locked --bin panel`，程序位于 `target/release/panel.exe`。跨平台构建脚本 `bash windows.sh` 需要 LLVM-MinGW 及 Rust 的 `x86_64-pc-windows-gnullvm` 和 `aarch64-pc-windows-gnullvm` 目标。两种架构仅做交叉编译检查，尚未在 Windows 真机验证。

## 代码与许可

- [Rust 共享逻辑](src/lib.rs)实现语言选择与版本比较。[Swift 桥接](src/swift.rs)提供窗口定位等纯计算接口。macOS 遇到非 ASCII 版本号时沿用 Swift 解析。
- [macOS 面板](mac/Preferences.swift)和 [Windows 面板](src/main.rs)支持中英文切换与离线版本比较。语言偏好分别保存在独立的 macOS 偏好域和当前用户注册表中。
- [Swift 参照实现](bench/Reference.swift)、[状态标记](bench/Badge.swift)及部分 macOS 界面代码取自或改编自 tu95 的 Skypro，基准提交为 `008942dd89137a67cbcd14739206a211481b1d6d`。项目沿用 [MIT 许可](LICENSE)，依赖许可见 [第三方声明](THIRD-PARTY-NOTICES.txt)。
