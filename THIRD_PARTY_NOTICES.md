# Third-party code and dependency notices

This file covers third-party code present in this runtime checkout and its declared Haxe library dependency. It does not enumerate the larger set of libraries used by the separate `Here_We_Are` host application.

## Runtime source and direct Haxe dependency

| Source | Use in this repository | Evidence and license |
|---|---|---|
| [Here_We_Are](https://github.com/Shower-Make/Here_We_Are) | Source project lineage from which the generic SWF and AVM2 runtime was separated. It is maintained by the same project publisher and is not a third-party runtime dependency. | Repository `LICENSE` (MIT), `haxelib.json`, and source history. |
| [HaxeFoundation/format](https://github.com/HaxeFoundation/format) | Direct dependency `format` 3.8.0, used for SWF/ABC format support. | `haxelib.json` pins 3.8.0. The installed 3.8.0 package metadata says `BSD`; its source headers carry the Haxe Project Contributors 2008 BSD-style two-condition notice. |

## Vendored source

| Source | Location and use | License evidence |
|---|---|---|
| [SLJIT](https://github.com/zherczeg/sljit) | `native/avm2_sljit/sljit_src/`, the machine-code emitter used by the native AVM2 whole-method JIT. The exact upstream commit is not recorded in this checkout. | The vendored source headers contain Zoltan Herczeg's two-condition BSD redistribution notice. |
| [Igazine/digigun.compress.hx](https://github.com/Igazine/digigun.compress.hx) | Adapted LZMA decoder in `src/swf/vendor/lzma/LzmaAlone.hx`, used to decode ZWS-compressed SWFs. The source comment identifies version 0.3.1. | `src/swf/vendor/LZMA_LICENSE.txt` contains the MIT license and Tamas Sopronyi copyright notice. |

## BSD-style notices

### HaxeFoundation/format

Copyright (c) 2008, The Haxe Project Contributors. SWF and ABC source headers also credit Nicolas Cannasse.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE HAXE PROJECT CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE HAXE PROJECT CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

### SLJIT

Stack-less Just-In-Time compiler. Copyright Zoltan Herczeg (hzmester@freemail.hu). All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDER(S) AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER(S) OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## Binary redistribution

This source repository does not track prebuilt runtime libraries or SWF test fixtures. A distribution that builds or includes the SLJIT native library must retain the SLJIT binary notice above. The `format` library is a build-time dependency and is compiled into the HashLink output by the normal Haxe build. Review the actual shipped artifact set before assembling a release package.

The application host may use additional packages such as Heaps, hlsdl, hscript, and other Haxe libraries. They are not direct dependencies declared by this runtime's `haxelib.json`; see the host repository's own notices for those packages.
