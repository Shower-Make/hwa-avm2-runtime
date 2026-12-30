# 第三方依赖与许可声明（Third-Party Notices）

本文件保留 HWA AVM2 Runtime 及其来源项目 Here_We_Are 的第三方声明。Heaps、游戏资源工具等宿主依赖不属于独立运行时的构建要求。
依据各库所采用的许可证（主要为 MIT），本项目在此保留其原始版权声明与许可文本；
MIT 许可证要求：在分发包含相关代码的软件时，必须随附上述版权声明和本许可文本。

> 说明：MIT 许可证全文见文末「许可证全文」。miniaudio 采用「Public Domain (Unlicense)」
> 或「MIT No Attribution (MIT-0)」二选一，其文本单独列出。

---

## 一、Haxe 库（经 haxelib 的 `-lib` 引入）

| 库 | 用途 | 许可证 | 版权声明 |
|---|---|---|---|
| [Heaps](https://github.com/HeapsIO/heaps) | 游戏引擎（h2d / h3d / hxd 渲染、资源加载） | MIT | Copyright (c) 2013 Nicolas Cannasse |
| [hlsdl](https://github.com/HeapsIO/hlsdl) | Heaps 的 SDL 桌面后端（窗口 / 输入 / 音频） | MIT | Copyright (C) 2015-2018 Haxe Foundation |
| [hscript](https://github.com/HaxeFoundation/hscript) | Haxe 脚本解释器（战斗招式 / 技能脚本） | MIT | Copyright (C) 2008-2017 Haxe Foundation |
| [ldtk-haxe-api](https://github.com/deepnight/ldtk-haxe-api) | LDtk 地图 JSON 的 Haxe 类型定义（`ldtk.Json`） | MIT | Copyright (c) 2020, Sébastien Benard - Deepnight Games |
| [slide](https://github.com/deepnight/slide) | 过渡 / 缓动工具 | MIT | Copyright Sébastien Bénard (Deepnight) |
| [domkit](https://github.com/deepnight/domkit) | UI 布局系统 | MIT | Copyright (c) 2013 Nicolas Cannasse |

## 二、原生 C / C++ 库（随项目 vendored）

| 库 | 位置 | 用途 | 许可证 | 版权声明 |
|---|---|---|---|---|
| [Lua](https://www.lua.org) | `native/lua/lua-5.4.7/` | 地图 / 关卡脚本解释器 | MIT | Copyright © 1994–2023 Lua.org, PUC-Rio |
| [miniaudio](https://github.com/mackron/miniaudio) | `testing/native/miniaudio.h` | 音频播放与采集 | Public Domain (Unlicense) 或 MIT-0 | Copyright 2026 David Reid |

## 三、构建工具链（仅用于构建，不随项目分发二进制）

| 工具 | 用途 | 许可证 |
|---|---|---|
| [Haxe](https://haxe.org) 4.3.7 | 语言编译器 + 标准库 | 标准库 MIT；编译器 GPLv2（仅作为构建工具调用，不重新分发） |
| [HashLink](https://github.com/HaxeFoundation/hashlink) 1.15.0 | Haxe 的目标运行时（VM，产物 `HWA.hl`） | MIT（Haxe Foundation） |

## 四、资源格式与编辑器

| 项目 | 用途 | 许可证 |
|---|---|---|
| [LDtk](https://ldtk.io) | 关卡编辑器；本项目仅使用其导出的 `.ldtk` 数据文件 | MIT（Copyright Sébastien Benard） |

## 五、字体资源说明

- 项目曾引用商业字体（`res/fonts/msyh.ttc` 微软雅黑、`res/fonts/simhei.ttf` 黑体），
  以及由黑体派生的位图字体（`res/fonts/default.fnt` / `default.png`，其 `face="SimHei"`），
  因其字体 / 字形版权不允许随代码库再分发，**均已从版本库中移除**，仅保留在本地。
- 如需公开发布或再分发，请改用开源字体（如
  [Noto Sans SC](https://fonts.google.com/noto) / 思源黑体，SIL OFL 1.1）重新生成位图字体。
- `res/fonts/art.fnt` / `art.png` 为自绘 / 占位字形，不涉及第三方字体版权。

---

## 许可证全文

### MIT License（适用于 Heaps、hlsdl、hscript、ldtk-haxe-api、slide、domkit、Lua、HashLink、LDtk）

```
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

各库对应的版权声明（需随上述许可文本一并保留）：

- Heaps — `Copyright (c) 2013 Nicolas Cannasse`
- hlsdl — `Copyright (C) 2015-2018 Haxe Foundation`
- hscript — `Copyright (C) 2008-2017 Haxe Foundation`
- ldtk-haxe-api — `Copyright (c) 2020, Sébastien Benard - Deepnight Games`
- slide — `Copyright (c) Sébastien Bénard (Deepnight)`
- domkit — `Copyright (c) 2013 Nicolas Cannasse`
- Lua — `Copyright © 1994–2023 Lua.org, PUC-Rio`
- HashLink — `Copyright (c) Haxe Foundation`
- LDtk — `Copyright (c) Sébastien Benard`

### MIT No Attribution（MIT-0，miniaudio 可选项一）

```
MIT No Attribution

Copyright 2026 David Reid

Permission is hereby granted, free of charge, to any person obtaining a copy of this
software and associated documentation files (the "Software"), to deal in the Software
without restriction, including without limitation the rights to use, copy, modify,
merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

miniaudio 的另一个可选项为 **Public Domain（Unlicense）**，见
<https://unlicense.org/>，作者将代码完全奉献至公有领域，无任何限制。

### BSD 2-Clause License（适用于 SLJIT，`native/avm2_sljit/sljit_src/`）

```text
Stack-less Just-In-Time compiler

Copyright Zoltan Herczeg (hzmester@freemail.hu). All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are
permitted provided that the following conditions are met:

  1. Redistributions of source code must retain the above copyright notice, this list of
     conditions and the following disclaimer.

  2. Redistributions in binary form must reproduce the above copyright notice, this list
     of conditions and the following disclaimer in the documentation and/or other materials
     provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDER(S) AND CONTRIBUTORS ``AS IS'' AND ANY
EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES
OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT
SHALL THE COPYRIGHT HOLDER(S) OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT,
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED
TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR
BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN
ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
