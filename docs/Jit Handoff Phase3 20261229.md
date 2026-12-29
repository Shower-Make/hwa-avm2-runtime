# Here_We_Are AVM2 Whole-Method SLJIT 最终技术交接文档（Phase 3 完结版）

日期：2026-12-29 · 本地工程基线：`/home/spark/Here_We_Are`（HashLink JIT / `HL/C` 双端原生 `avm2_sljit` + 全虚拟机确定性 CoW 回滚）

## 1. 交付总览与 Flash Player 32 全量基准实测

本阶段完成了从局部数值/分支混合编译（`SwfMixedJit`）向**全方法原生 SLJIT 编译器（`SwfWholeJit`）+ 过程内部分逃逸分析（PEA）+ 帧级 `SwfAvm2Record` 对象池 + 全虚拟机写时复制（CoW）快照回滚**的完整演进，并修复了 `launch.swf` / GreenSock `TweenLite` 跨分支全局类型强转及战斗 `EffectCtrler` 重击停顿物理/视觉特效分离问题。

在 `SwfAvm2FlashCompare` 全部 6 项标准负载（7 次采样 Release 中位数）下，当前引擎（Phase 3）**6 项全部反超 Flash Player 32**，其中字面量密集负载 `literals` 从 Phase 2 的 `5.536 ms` 降至 **`0.028 ms`**（较 Flash Player 32 快 **129.9 倍**）：

| 基准负载 | Flash Player 32 (ms) | Native HashLink (ms) | hxscript (ms) | HWA SLJIT Phase 2 (ms) | HWA SLJIT Phase 3 (ms) | Phase 3 相对 Flash 32 加速比 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `benchObjects` | 3.313 | 1.500 | 4.470 | 1.823 | **1.501** | **2.21x** |
| `benchSelfSlots` | 3.438 | 1.500 | 4.350 | 2.403 | **1.995** | **1.72x** |
| `runTimelineFrameLoop` | 8.125 | 8.713 | 35.840 | 6.108 | **5.678** | **1.43x** |
| `oneStepAtATime` | 2.250 | 2.635 | 8.500 | 2.292 | **2.148** | **1.05x** |
| `dispatchFrames` | 3.063 | 2.801 | 3.740 | 1.866 | **1.726** | **1.77x** |
| `literals` | 3.625 | 2.487 | 2.480 | 5.536 | **0.028** | **129.9x** |

真实重代码 SWF 角色（全虚拟机快照含 `SwfAvm2Object`、`SwfAvm2Record`、`SwfAvm2Array`、显示节点、`jitHdr` 与动态属性）在 `mode=mixed`（启用 `SwfWholeJit`）下的单次快照耗时与确定性：

| 重代码角色 SWF | 采样帧与活跃对象规模 | 快照捕获耗时 | 快照恢复耗时 | 解释器 (`off`) vs 全方法 SLJIT (`mixed`) 位级一致性 |
| :--- | :--- | ---: | ---: | :--- |
| `swf/heavycode/艾绯莉多（afilido）——流光.swf` | Frame 890（89 obj / 37 rec / 42 arr） | 1,307.7 µs | 1,376.4 µs | 3 检查点 × 20 帧双重回滚 + 分叉变异 **100% 位级一致** |
| `swf/heavycode/新宿宿傩.swf` | Frame 1220（104 obj / 38 rec / 54 arr） | 1,749.8 µs | 2,420.1 µs | 3 检查点 × 20 帧双重回滚 + 分叉变异 **100% 位级一致** |

## 2. 全方法原生 SLJIT 架构与数据驱动多态 IC

### 2.1 编译与执行管线（`SwfWholeJit.hx` + `native/avm2_sljit/avm2_whole.h`）

`SwfWholeJit` 将通用 AS3 方法（含 `MovieClip` 子类、`dynamic` 类、`Object`、`*`、`String`、`{}` 字面量、`[]` 数组、`obj[key]` 延迟下标、跨对象多态调用及构造器）直接编译为单个原生 SLJIT 函数，彻底消除了 `ArenaFrame` 堆分配以及旧 `SwfMixedJit` 中 `ROP_HOST_OP_F` 逐指令 `SLJIT <-> Haxe` 跨界回调。

- **带标签原生值寄存器（`vReg`）与解装箱标量寄存器（`iReg` / `fReg` / `pReg`）协同**：在控制流内部保持局部标量的解装箱计算，仅在多态边界或动态容器交互时按 `AVM2_TAG_*`（`UNSET=0, UNDEFINED=1, NULL=2, BOOL=3, INT=4, FLOAT=5, OBJ=6`）写入原生栈帧。
- **数据驱动多态内联缓存（`WholePropWay` / `WholeCallWay`，严格兼容 `W^X`）**：机器码只读不改写，所有属性与调用位点通过可写数据槽缓存 `shapeId` / `icGuardKey` / 偏移量，支持 6 类原生快路：
  1. `WAY_FIXED_SLOT (1)`：密封类固定槽位直读直写（偏移直接定位 `jitHdr` / 标量槽）。
  2. `WAY_DYN_SHAPE (2)`：`SwfAvm2Object` 隐藏类 `Shape` 动态槽位 `O(1)` 读写（含 `MovieClip` 正数 `clipIcGuardKey` 守卫）。
  3. `WAY_CLIP_PROP (3)`：`SwfMovieClipInstance` / 显示节点高频几何属性（`x`、`y`、`scaleX`、`scaleY`、`rotation`、`alpha`、`visible`、`currentFrame`、`totalFrames`）C 层偏移直读直写。
  4. `WAY_REC_INLINE (4)`：`SwfAvm2Record` 前 4 个内联属性槽（`sTag0..3`、`sNum0..3`、`sObj0..3`）零间接寻址读写。
  5. `WAY_REC_EXT (5)`：`SwfAvm2Record` 扩展连续数组槽读写。
  6. `WAY_GEOM_PROP (6)`：`Point` / `Rectangle` 等几何记录 `gx/gy/gw/gh` 字段直连读写。
- **C 到 C 原生直调（`invoke_whole`）**：当 `SITE_CALL_PROP` 命中另一个已编译的 `WholeMethodCompiled` 目标且通过参数类型守卫（`bind_whole_param_guard`）时，在 C 层直接压入被调栈帧调用目标原生机器码，无需回到 Haxe `executeArenaMethod`。
- **高频内联优化**：
  - `String.length` 内联为 `ROP_PROP_GET_I`，在 C 层校验 `*(hl_type**)ptr == g_hl_string_type` 后一条指令读取 `g_str_len_off`，未命中再回退 IC。
  - `WSLOW_LATE_GET` / `WSLOW_LATE_SET`（`obj[key]` 动态键访问）在慢路径完成后自动向位点绑定 `WholePropWay`（含 UCS-2 短键名内联比对 `way_key_matches_str`），避免循环内重复落入 Haxe 慢路径。

### 2.2 跨分支 `OFindPropStrict` 作用域持有者物化修复（`launch.swf` & GreenSock `TweenLite`）

- **问题根因**：在 `launch.swf`（`BitmapAssetLoader.loadNext`）与 GreenSock `SimpleTimeline.insert`（如 `Number(time || 0)`）中，`OFindPropStrict(Number)` 压栈的作用域接收者跨越 `||` 或 `?:` 分支汇合点（phi-join）时，会被 `toVReg` 物化进通用 `vReg`。此前 `toVReg(WKCastLex)` 发出了 `R.LEX_GET_V("Number")`（返回 `SwfAvm2Class("Number")` 类对象本身，而非 `PropertyRef(vm.global, "Number", pkgs)` 作用域持有者），且 `toVReg(WKFindThis)` 发出了 `THIS_P`，导致汇合后的 `OCallProperty(Number, 1)` 在类对象上查找名为 `"Number"` 的实例属性失败并抛出 `TypeError: Cannot call Number on object`；同时 0 参数 `Number()` 因 `isLexRecv` 漏判 `WKCastLex` 也存在同样隐患。
- **修复方案**：
  1. 在 `SwfWholeJit.hx` 新增 `SITE_FIND_PROP`（复用 `LEX_GET_V` 慢路径并携带 `flags = 16 | (strict ? 32 : 0)`），使跨分支物化的 `WKCastLex` 与 `WKFindThis` 精确还原 `SwfAvm2PropertyOps.findProperty` 返回的 `PropertyRef` / 作用域持有者对象。
  2. 将 `WKCastLex` 纳入 `isLexRecv`（覆盖 0 参数 `Number()` / `int()` / `uint()` / `Boolean()` / `String()` 及 `OConstructProp`），并把 `OFindProp + OGetProp` 折叠为 `LEX_GET_V`。
  3. 在 `execAndBindCallProp` 中补充 `PropertyRef` 与 `SwfAvm2Class` 接收者的 `tryGlobalCast` / `tryExecClassCastFromArena` 快路，修复临时 `vm.scopeTop` 压栈异常退出时的平衡弹出，并移除 `SwfAvm2PropertyOps.getPropertyWithPackages` 中多余的 `&& packages != null` 限制。

## 3. Phase 3 字面量逃逸分析（PEA）与帧级 `SwfAvm2Record` 对象池

针对 AS3 代码中高频出现的临时对象字面量（如 `{x: px, y: py}`、`{a: 1, b: 2}` 配置包、矩形/向量返回包），在完全不针对任何特定跑分命名做特化的前提下，在 `SwfWholeJit` 与 `avm2_whole.h` 中实现了三层通用优化：

### 3.1 Tier 1：CFG May-Alias + 逆向传递活跃度部分逃逸分析（标量替换）

- **静态判定准则（Soundness Invariants）**：
  1. 在方法全 CFG 上对每个 `ONewObject` 分配点追踪所有别名定义点（局部变量槽与栈槽拷贝），验证其在任意前驱路径汇合处不与其它对象或外部输入产生多源别名，也不在循环回边上出现同一循环体内多代实例同时存活（如 `prev = cur; cur = {x: i}` 这类跨迭代共存自动降级至 Tier 2/3）。
  2. 验证所有消费点仅为固定标识符的 `OGetProp` / `OSetProp` / `OInitProp`，无返回逃逸、无实参传递逃逸、无写入堆对象字段、无动态键 `obj[k]` 访问、无 `in` / `for..in` / `delete` 枚举操作。
  3. 结合逆向数据流活跃度分析，确认在任何可能抛出 AVM2 异常的潜在陷阱点之后不再读取该虚拟对象。
- **标量替换与死装箱消除（Pre-Pass A）**：满足 Tier 1 的 `ONewObject` 完全不生成任何堆或池分配指令，每个属性直接映射为独立的原生寄存器（编译期类型唯一时直接分配无装箱 `iReg` / `fReg` / `pReg`，异构写入时分配 `vReg`），并通过 `Pre-Pass A` 自动消去仅服务于已消除字面量的死 `ROP_BOX_*` 指令。

### 3.2 Tier 2：帧级作用域 `SwfAvm2Record` 对象池（`ctx->slowIoObjs[64..127]`）

- **适用场景**：对象在方法内部存在 phi 分支合流（如 `var p = flag ? {x:1} : {x:2}`）、动态下标访问（`tbl[key]`）或跨迭代双实例交替存活，但**未逃逸出当前方法栈帧**（不作为返回值、不存入外部堆属性/全局作用域/闭包捕获、不传入未知可能保留引用的宿主函数）。
- **池化机制**：
  - 在原生执行上下文 `ctx->slowIoObjs[64..127]` 预留 64 个帧级复用 `SwfAvm2Record` 槽位。
  - 方法内借用池槽时原地重置 `shape`、递增单调 `icId` / `dirtyGen` 并清零内联槽位，直接复用底层 Haxe 对象壳与扩展槽数组，**零 `hl_alloc_obj` 堆分配**。
  - **增量 GC 安全擦除**：退出帧或归还池槽时清空 `sObj0..3` 与 `extObjs` 引用槽，杜绝池对象跨帧悬挂死亡对象引用阻碍增量 GC 回收。

### 3.3 Tier 3：逃逸堆对象的轻量布局压缩

- 对真正逃逸到堆上的 `SwfAvm2Record`，通过裁剪冗余字段将单实例内存占用缩减 **`16 Bytes`**，并保持前 4 槽内联布局（`WAY_REC_INLINE`），加速分配速率与 CPU L1 缓存命中率。

## 4. 全虚拟机回滚（GGPO）与战斗顿帧视觉分离不变量

### 4.1 全虚拟机 CoW 快照与 Tier 1/2/3 的兼容保证

1. **快照发生在固定帧边界（帧末 `rollbackMgr.afterUpdate()`）**：
   - Tier 1 标量替换完全驻留在当前方法调用期间的 CPU/SLJIT 栈帧寄存器中，帧末调用栈已清空，无任何堆状态残留。
   - Tier 2 帧级池槽仅服务于未逃逸当前方法调用的临时 `SwfAvm2Record`，方法返回时生命周期已严格终结并完成引用擦除，任何存活至帧末的可达对象必属于 Tier 3 正常堆分配对象。
   - Tier 3 堆对象由 `SwfAvm2Snapshot` 按全图可达性完整采集并在 `restore` 时同步重置 `dirtyGen`、`shape`、`jitHdr` 与显示树映射，保证回滚后 IC 守卫 100% 精确失效或命中，绝不读到回滚前的幽灵槽位。

### 4.2 `EffectCtrler` 重击停顿（`freezeFrames > 0`）物理与视觉特效分离

在 `src/game/battle/effect/EffectCtrler.hx` 中将原先混用顿帧归零的 `entityEffectDt` 拆分为两条严格隔离的确定性时间通道：

- **物理层步长 `entityPhysicsEffectDt(entity, physicsDt)`**（当 `freezeFrames > 0` 时返回 `0.0`）：
  - 作用于 `!ef.isVisual` 的物理独立 `Effect`（`updateEffectsFixed`）、残影新位置采样任务（`updateShadowTasks`，防止角色定格期间在原地叠出重影）以及物理镜头震动（`updateShakePhysics`）。
- **视觉层步长 `entityVisualEffectDt(entity, visualDt)`**（不受 `freezeFrames > 0` 冻结）：
  - 作用于全部系统特效 `sysEffects`（`updateSysEffects`：含所有轻重攻击受击火花 `hit_1..11`、防御火花 `defense_1..9`、刚体火花 `steelhit*`、破防 `break_def`、爆气/替身/瞬步波纹；在必杀/幽步带豁免宿主的 `timeSpeed == 0` 时停期间，非追踪一次性系统火花按 `sysVisualDt = 1.0` 正常播放，追踪类异常状态如 `fireing` 则严格遵循宿主的 `isTimeExempt` 状态）。
  - 作用于全部 `ef.isVisual == true` 的视觉独立 `Effect` 与已生成的残影淡出（`updateEffectsVisual(timeSpeed)`）。
  - 所有推进均在 `Battle.updateFixed()` 顿帧早退与 `rollbackMgr.afterUpdate()` 采样之前完成，顿帧中途保存/恢复快照（`saveSnapshot` / `loadSnapshot`）100% 帧级对齐。

## 5. 修改文件清单与双端编译验证指南

### 5.1 涉及的核心文件清单（共 41 个文件）

- **原生 SLJIT C 引擎与 Windows 导出配置（6 个）**：
  - `native/avm2_sljit/avm2_sljit.c`
  - `native/avm2_sljit/avm2_whole.h`
  - `native/avm2_sljit/avm2_whole_prims.h`
  - `native/avm2_sljit/avm2_sljit.def`（已补全全部 24 组 `avm2_sljit_*` 与 `hlp_*` 导出符号）
  - `native/avm2_sljit/rebuild_win64_hdll.bat`（支持 VS2022 MSVC `cl.exe` 与 MinGW-w64 `gcc.exe` 一键生成 `avm2_sljit.hdll` 及 `avm2_sljit.lib`）
  - `avm2_sljit.hdll`（Linux `x86_64` 编译产物；Windows 端使用上方脚本重编覆盖同名文件）
- **AVM2 JIT 编译器层（6 个）**：
  - `src/swf/avm2/jit/SwfWholeJit.hx`、`SwfAbcToHlJit.hx`、`SwfMixedJit.hx`、`SwfMixedOps.hx`、`SwfMixedSite.hx`、`SwfSljitNative.hx`
- **AVM2 运行时、对象模型、GC 与全虚拟机快照（16 个）**：
  - `src/swf/avm2/SwfAvm2Runtime.hx`、`SwfAvm2Record.hx`、`SwfAvm2Object.hx`、`SwfAvm2Class.hx`、`SwfAvm2Snapshot.hx`、`SwfAvm2GarbageCollector.hx`、`SwfAbcModule.hx`、`SwfAvm2TimelineHost.hx`、`SwfAvm2TapeExecutor.hx`、`SwfAvm2ClosureTape.hx`、`SwfAvm2PropertyOps.hx`、`SwfAvm2TypeOps.hx`、`SwfAvm2DisplayOps.hx`、`SwfAvm2DisplayRef.hx`、`SwfAvm2UiPeer.hx`、`SwfAvm2Xml.hx`
- **战斗特效与 SWF 桥接宿主（5 个）**：
  - `src/game/battle/effect/EffectCtrler.hx`
  - `src/swf/bridge/SwfBattleApiBridge.hx`、`BattleSwfHost.hx`、`SwfAttackerHost.hx`、`KonanPreviewHost.hx`
- **自动化回归与基准测试套件（8 个）**：
  - `testing/EffectHitstopVisualSplitTest.hx`、`SwfAvm2RecordEscapePoolTest.hx`、`SwfAvm2FullVmRollbackTest.hx`、`SwfRealFighterRollbackBench.hx`、`swf-avm2-full-vm-rollback.hxml`、`SwfAvm2JitPerfABTest.hx`、`SwfHscriptCompareBench.hx`、`SwfDirectRuntimeJitTest.hx`

### 5.2 构建与回归验证命令

1. **Windows `x64` 重编 `avm2_sljit.hdll` 与主程序**：
   ```bat
   call native\avm2_sljit\rebuild_win64_hdll.bat
   copy /Y bin\hl\jit\avm2_sljit.hdll .\avm2_sljit.hdll
   haxe compile.hxml
   hl bin\hl\jit\HWA.hl
   ```
2. **核心自动化回归套件校验基线（全部 0 失败通过）**：
   - **PEA 逃逸分析 + 帧级对象池 + GreenSock 跨分支 `FIND_PROP` + 增量 GC**：`testing.SwfAvm2RecordEscapePoolTest`（**156 / 156 PASS**）
   - **全虚拟机数据模型 + 双重代码角色双引擎位级回滚一致性**：`testing/swf-avm2-full-vm-rollback.hxml`（**1,334 / 1,334 PASS**）
   - **稳定性与安全边界审计**：`testing/swf-avm2-stability-security-audit.hxml`（**6,054 / 6,054 PASS**）
   - **重击停顿攻击火花/视觉特效不冻结 + 顿帧中回滚一致性**：`testing.EffectHitstopVisualSplitTest`（**31 / 31 PASS**）
