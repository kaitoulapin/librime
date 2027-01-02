# 上游缺陷追踪

本文件记录 Rabbit 分支维护过程中确认的、源自 librime 上游的缺陷。它不是功能差异清单，也不是上游项目的完整缺陷清单。

对照基准：[`rime/librime@4e056fe1`](https://github.com/rime/librime/commit/4e056fe1ee3bf55b92c53835f661919c499e98c2)（1.19.2，上游 master，2027-01-02 核验）。

- 只记录已在上游代码或等价的未启用扩展的对照构建中确认的缺陷。
- 已修复项必须给出 Rabbit 修复提交和对应回归测试；上游合入等价修复后移出本表。
- 未修复项记录触发条件、已观察结果、影响范围及暂缓原因。推测与实测分开。
- 不记录 Rabbit 独有功能、扩展、构建体系问题或本分支引入的回归。

## 已修复，尚未合入上游

以下提交在 Rabbit 主线保留，而对照版本尚无相同修复。未提交 PR 的项目不意味着已经向上游报告。

| 模块 | 缺陷及修复 | 修复提交 | 回归验证 |
| --- | --- | --- | --- |
| 用户词典恢复 | 临时 `.temp` 数据库可能清理不完整，之后被误列为用户词典或重新打开；检查实际清理结果，Windows 对暂时的共享冲突有限重试，并拒绝将临时库作为恢复目标。 | [`f9d4bf10`](https://github.com/kaitoulapin/librime/commit/f9d4bf109581c746fc5639474a49edd9518716b3) | `RimeXbuildRestoreTest.CleansTemporaryDatabase` |
| Windows LevelDB | Windows 的文件替换语义与 LevelDB 预期不一致，已存在目标文件及共享读句柄可能导致文件替换失败；使用支持 POSIX 式替换的 Windows 环境适配并保留失败时的原文件。 | [`fa56b9da`](https://github.com/kaitoulapin/librime/commit/fa56b9da2f0d46e24f9dc9cf950a514cb3ff04fd) | `RimeLevelDbEnvTest.*` |
| 配置部署 | 上游根据版本号将某些同名用户源 YAML 移至 `trash`，包括用户手写版本和旧版本文件；Rabbit 按用户源文件优先处理，不移动或修改原始配置。 | [`8ed24e3b`](https://github.com/kaitoulapin/librime/commit/8ed24e3b1fa1180632d0fe1bb421a3e3f86b3dd5) | `PreservesUserSourceConfigurations` |
| 配置保存 | 写文件失败时可能错误报告成功或丢失待保存状态；检查实际写入结果，允许失败后重试。 | [`553c007a`](https://github.com/kaitoulapin/librime/commit/553c007a6a80f18c24def56e4175c34833760724) | `FailedFileWriteKeepsChanges`、`FailedSaveCanBeRetried` |
| 自动编码 | 非标量编码公式可能被错误解释；跳过无效公式。 | [`35f11e2a`](https://github.com/kaitoulapin/librime/commit/35f11e2ae774fa12428ddbc79f69a2988688afad) | `RimeEncoderTest.SkipNonScalarFormulas` |
| 方案开关 | 缺失或非法标签、选项可能造成开关索引与标签不一致；跳过非法项同时保留原有单选索引。 | [`4d0a6123`](https://github.com/kaitoulapin/librime/commit/4d0a6123993b9fd75852ea651e7cf1770c2c01bf) | `MissingLabelsAndAbbreviationFallback`、`SkipInvalidOptionsWithoutRenumbering` |
| 候选高亮 API | 对不存在的候选执行显式高亮可能被钳制到最后一项，意外改变当前高亮；显式目标必须存在，保留正常翻页的边界钳制行为。 | [`7f5bc0db`](https://github.com/kaitoulapin/librime/commit/7f5bc0dbbd0e094c8cb6b1049e72e15d5b88dc65) | `MissingCandidatesDoNotMoveTheHighlight`、`PagingStillStopsAtTheLastCandidate` |
| 部署器生命周期 | 同一进程重新初始化不同用户配置时，前一用户的安装 ID、同步目录或备份策略可能残留；显式 setup/deployer 初始化重置 profile 状态，空参数初始化保留当前 profile。 | [`02c84f3f`](https://github.com/kaitoulapin/librime/commit/02c84f3f0d7bd51fbb43db8d69944f3fb5e9aea0) | `SetupReplacesProfileAndNullInitReusesIt`、`DirectDeployerInitDoesNotReuseAnotherUser` |

已核验上游合入的修复（如配置编译缓存的文件时间戳精度 [#1328](https://github.com/rime/librime/pull/1328)）不再列为未回流缺陷。

## 已发现，暂缓修复

### 词典构建时 mmap 扩容可能破坏表头

- **发现日期：** 2027-01-02。
- **涉及代码：** `src/rime/dict/mapped_file.h` 中的 `MappedFile::AllocateAlignedBytes()`，以及 `src/rime/dict/table.cc` 中的 `Table` 构建与保存路径。两处文件在上述上游基准中与 Rabbit 一致。
- **已确认复现：** Linux x64 GCC Release，关闭 JS、MessagePack（普通 YAML 路径），使用只有一条词条的表式词典，编码为 `abc`。部署报告成功，但生成的 `smoke.table.bin` 前 32 字节全为零，加载时报 `invalid metadata`（`table.cc:306`）。正常候选未生成，输入回退为原始文本。启用 JS 的构建同样复现；128 条额外夹具词条可以使本次冒烟测试通过。
- **初步定位（尚未通过断点确认）：** 扩容会关闭并重新建立文件映射，但 `Table` 的 `metadata_` 等裸指针可能仍指向原映射。字符串表构建器暂存的写入地址也需审查。RAII 只保证映射资源释放，并不保证所有借用地址跨重新映射有效。
- **影响：** 已证实影响特定小词典的编译产物和其后加载；其他扩容情形是否会导致索引损坏或进程崩溃尚未实证。暂未发现正常输入查询热路径的回归，不影响 JS 接入的独立验证结论。
- **拟修复方案：** 在构建阶段改用类型化文件偏移量，在映射基址变更后重新解析；覆盖所有跨扩容保留的地址。保留现有磁盘格式和查询侧布局，避免给输入热路径增加开销。验证多次强制扩容、Windows/Linux 行为对照及有效产物的字节级等价。
- **暂缓原因：** 构建侧可能有多处持有地址的位置，局部提高预分配容量不是可靠修复；需要单独审计、验证，在当前 JS 插件接入中不混入此项改动。
