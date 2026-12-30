# Timing ocean calculations · 计算与检索耗时

[Reproduce the Node.js run / Node 复算命令](../scripts/measure_ocean.md) · [Workbench timing / 工作台计时](../scripts/measure_workbench.py)

These are single-machine measurements during 0.3.1 preparation on Windows x64 with 16 logical processors, Node.js 24.21.0 and MoonBit 1.0.0-rc3 release builds. No device identifiers are needed. The measurement script reads the checkout version, which still reported 0.3.0 for this run. Medians in milliseconds depend on the machine, runtime, load and inputs. See the linked method for warm-up, repetition and equality checks.

以下结果取自 0.3.1 准备期间的一次实测，当时模块版本字段仍为 0.3.0。使用 Windows x64、16 个逻辑处理器、Node.js 24.21.0 和 MoonBit 1.0.0-rc3 发布构建。表中均为毫秒中位数。运行环境、数据和负载都会改变结果。脚本同时输出正确性核验和分位数。

## Water and workers · 水柱和计算线程

Run the [pinned observations commands](../scripts/measure_ocean.md) before timing. Both backends process the same 1,734 levels, 3,072 batches per backend in six processes. The solve-only medians exclude copying input and reading results. Worker tests use chunks of 257 rows. Repeated analyses use 12 calls per method.

按[固定数据命令](../scripts/measure_ocean.md)准备九份观测和北大西洋三站断面。两后端每批输入同样的 1,734 层，六个进程合计各 3,072 批。Worker 每块处理 257 行。图集及断面每种方法各重复 12 次。

| Operation / 操作 | First method / 方法一 | Second method / 方法二 |
|---|---:|---:|
| Solve only / 仅计算 | JS 0.578 | Wasm GC 0.423 |
| Include input and readback / 含传入与读回 | JS 0.684 | Wasm GC 0.552 |
| Two Wasm GC Workers / 两个线程 | New each time / 每次新建 30.819 | Reused / 复用 1.203 |
| Two Workers with backend checks / 双后端复核 | New / 新建 39.803 | Reused / 复用 2.199 |
| Nine files / 九文件 | Reopen atlas / 重开图集 151.278 | Reuse / 复用 16.369 |
| Transect / 三站断面 | Reopen / 重开 142.426 | Reuse / 复用 5.182 |

## Catalog · 目录

To add a local [GDAC index](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz), save it as `_build/ar_index_global_prof.txt.gz` and run the command below after preparing the two inputs. The live index changes. This run used 3,464,276 records and 321,937,918 decompressed bytes, SHA-256 `9e801d04fbe4373d80e51046d974b0ea8c08e4e6d31c39f46afba61eea9db481`. A different digest gives a new measurement. Use the small tracked example in the guide for a stable check. The moving index is not included in the repository.

```sh
node scripts/measure_ocean.mjs --science --transect --index _build/ar_index_global_prof.txt.gz
```

| Filter / 筛选 | Scan / 扫描 | Grid / 网格 | Block cache / 分块缓存 |
|---|---:|---:|---:|
| First float / 首个浮标 | 2,521 | 1,867 | 1.34 |
| Direction / 升降方向 | 2,611 | 1,800 | 2,730 |
| Nearest / 邻近检索 | 2,776 | 3.95 | 20.89 |

Three repeats per method after a first query. Building the grid took 5.13 s. Building the block cache took 6.67 s, reopening it 63 ms. For the first float the cache read 12,180 payload bytes. The direction filter read 321,937,452 and ran slower than a scan. A controlled insert, replacement and deletion took 71 ms to apply incrementally versus 6,505 ms for a complete rebuild. The 364-byte patch reproduced the edited cache. These are logical reads from in-memory blobs. Network and physical disk throughput are outside the test.

全球目录会更新。本轮使用 3,464,276 条记录，解压后 321,937,918 字节，摘要见上。摘要不同请视作新测量。小型固定样例见[计时说明](../scripts/measure_ocean.md)。首轮查询后每种方法再测三次。建网格用时 5.13 秒，建缓存 6.67 秒，重开缓存 63 毫秒。单浮标只读 12,180 字节载荷，按方向过滤却读了 321,937,452 字节，反而慢于顺序扫描。各增、改、删一条时，增量更新 71 毫秒，全量重建 6,505 毫秒。364 字节的补丁能重放出相同缓存。这里统计内存 Blob 的逻辑读取量。

## Browser · 浏览器

After [building the public workbench](../browser/platform/README.md#构建单页), use Python 3.10+, Playwright and an existing Edge or Chrome with WebGL 2. The first command blocks network access. The second requests the profile as soon as the page signals readiness, during the opening camera movement. `--site` selects the live site instead. Each repetition starts a fresh browser context, with one browser process shared across repetitions.

```sh
python scripts/measure_workbench.py --runs 10
python scripts/measure_workbench.py --early --cpu 4 --runs 3
```

In three early-interaction trials in headless Edge 159 with hardware WebGL, a 1440 × 900 viewport and 4× CPU throttling, the median time to the ready signal was 1.89 s. The profile took a further 5.93 s **including the end of the camera movement**. Median ray selection, pause and saved experiment replay were 343, 79 and 181 ms. All three replays matched station, parameters, rays and charts. No WebGL clears occurred in each 1.5 s idle window after pausing. The heap metric covers JavaScript in the page target only. Browser automation and the host GPU affect these timings. Three trials give little information about the upper tail.

工作台计时需已有的 Playwright、Edge 或 Chrome 和 WebGL 2。第一条命令强制离线。第二条在页面发出就绪信号后立即切换剖面。另加 `--site` 可测在线版。每轮使用新的上下文，共用浏览器进程。三次无头 Edge 159、硬件 WebGL、1440 × 900、CPU 四倍降速测试中，就绪中位数为 1.89 秒。切至剖面并等镜头移动结束另需 5.93 秒，包含开场动画。切至声线、暂停、打开实验的中位数分别为 343、79、181 毫秒。三次恢复的站位、参数、声线与图表均一致。暂停稳定后观察 1.5 秒，三次均无 WebGL 清屏。堆内存仅统计网页目标的 JavaScript。三次试验不能说明所有低配置设备的表现。
