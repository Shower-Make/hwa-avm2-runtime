<#
.SYNOPSIS
    HWA AVM2 Runtime (Windows x64) 一键原生编译、回归验证与发行打包脚本。

.DESCRIPTION
    1. 自动调用 native\avm2_sljit\rebuild_win64_hdll.bat 使用本机 MSVC (cl.exe) 或 MinGW-w64 (gcc.exe)
       编译 Windows x64 原生 SLJIT 插件 avm2_sljit.hdll（若传入 -SkipNativeBuild 则直接使用仓库内置预编译版本），
       并校验 PE32+ x86_64 头签名。
    2. 自动编译并运行 HashLink 核心回归测试套件（验证 SLJIT 原生后端激活与 WholeJIT / 回滚断言 100% 通过）。
    3. 在 dist\ 目录生成两个干净的 Windows 发行包与 SHA256 校验清单：
       - dist\hwa-avm2-runtime-win64-v<version>.zip    （完整运行时源码 + Win64 avm2_sljit.hdll + 文档 + 测试）
       - dist\hwa-avm2-runtime-haxelib-v<version>.zip  （可直接通过 `haxelib install` 安装的标准 Haxelib 包）
       - dist\SHA256SUMS.txt

.PARAMETER SkipNativeBuild
    跳过 C 层重新编译，直接使用当前已有的 Win64 avm2_sljit.hdll 进行测试与打包。

.PARAMETER SkipTests
    跳过运行 HashLink 测试套件，直接打包。

.PARAMETER FullAudit
    除常规 6 套核心测试外，额外运行 6054 项差分模糊与 600 帧 GGPO 回滚压测套件及 Flash 对比基准。

.PARAMETER InstallToHl
    将编译产出的 Win64 avm2_sljit.hdll 同步复制一份到本机 hl.exe 所在目录。

.PARAMETER SyncTarget
    可选：将最新 avm2_sljit.hdll 自动同步复制到指定的宿主工程目录（例如本地 Here_We_Are 根目录）。

.PARAMETER OutDir
    打包输出目录，默认为仓库根目录下的 dist。
#>
[CmdletBinding()]
param(
    [switch]$SkipNativeBuild,
    [switch]$SkipTests,
    [switch]$FullAudit,
    [switch]$InstallToHl,
    [string]$SyncTarget = "",
    [string]$OutDir = "dist"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Push-Location $RepoRoot

function Assert-Win64PeDll {
    param([Parameter(Mandatory = $true)][string]$DllPath)
    if (-not (Test-Path -LiteralPath $DllPath)) {
        throw "未找到原生插件文件: $DllPath"
    }
    $bytes = [System.IO.File]::ReadAllBytes($DllPath)
    if ($bytes.Length -lt 256 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
        throw "文件不是有效的 Windows PE 动态库 (缺少 MZ 头，可能是 Linux ELF 文件): $DllPath"
    }
    $peOffset = [System.BitConverter]::ToInt32($bytes, 0x3C)
    if ($peOffset -lt 0 -or ($peOffset + 6) -ge $bytes.Length) {
        throw "无效的 PE Header 偏移: $DllPath"
    }
    if ($bytes[$peOffset] -ne 0x50 -or $bytes[$peOffset + 1] -ne 0x45) {
        throw "缺少 PE\0\0 签名: $DllPath"
    }
    $machine = [System.BitConverter]::ToUInt16($bytes, $peOffset + 4)
    if ($machine -ne 0x8664) {
        throw ("avm2_sljit.hdll 架构不是 x86_64 (0x8664)，当前为 0x{0:X4}: {1}" -f $machine, $DllPath)
    }
}

function Add-FileToZip {
    param(
        [System.IO.Compression.ZipArchive]$Archive,
        [string]$SourcePath,
        [string]$EntryPath
    )
    $normalizedEntry = $EntryPath.Replace('\', '/')
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $Archive,
        $SourcePath,
        $normalizedEntry,
        [System.IO.Compression.CompressionLevel]::Optimal
    ) | Out-Null
}

try {
    $haxelibMeta = Get-Content -LiteralPath (Join-Path $RepoRoot "haxelib.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $Version = [string]$haxelibMeta.version
    if ([string]::IsNullOrWhiteSpace($Version)) { $Version = "0.2.0" }

    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host " HWA AVM2 Runtime v$Version · Windows x64 构建、验证与打包工具" -ForegroundColor Cyan
    Write-Host " 仓库路径: $RepoRoot" -ForegroundColor Cyan
    Write-Host "========================================================================" -ForegroundColor Cyan

    # 1. 构建或校验 Win64 avm2_sljit.hdll
    $jitHdll  = Join-Path $RepoRoot "bin\hl\jit\avm2_sljit.hdll"
    $rootHdll = Join-Path $RepoRoot "avm2_sljit.hdll"
    $winHdll  = Join-Path $RepoRoot "bin\hl\win-x64\avm2_sljit.hdll"

    if (-not $SkipNativeBuild) {
        Write-Host "`n[1/3] 正在编译 Windows x64 原生插件 avm2_sljit.hdll ..." -ForegroundColor Yellow
        $batPath = Join-Path $RepoRoot "native\avm2_sljit\rebuild_win64_hdll.bat"
        & cmd.exe /c "`"$batPath`""
        if ($LASTEXITCODE -ne 0) {
            throw "rebuild_win64_hdll.bat 编译失败 (退出码 $LASTEXITCODE)。若尚无 MSVC/MinGW 环境，可追加 -SkipNativeBuild 使用内置预编译 Win64 hdll。"
        }
    } else {
        Write-Host "`n[1/3] 已指定 -SkipNativeBuild，校验现有 Win64 avm2_sljit.hdll ..." -ForegroundColor Yellow
        if ((-not (Test-Path -LiteralPath $jitHdll)) -and (Test-Path -LiteralPath $winHdll)) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $jitHdll) | Out-Null
            Copy-Item -LiteralPath $winHdll -Destination $jitHdll -Force
        }
        if (Test-Path -LiteralPath $jitHdll) {
            Copy-Item -LiteralPath $jitHdll -Destination $rootHdll -Force
        }
    }

    Assert-Win64PeDll -DllPath $jitHdll
    Assert-Win64PeDll -DllPath $rootHdll
    $hdllSizeKb = [Math]::Round(((Get-Item -LiteralPath $rootHdll).Length / 1KB), 1)
    Write-Host "  [OK] Win64 PE32+ x86_64 avm2_sljit.hdll 校验通过 ($hdllSizeKb KB)" -ForegroundColor Green

    $hlCmd = Get-Command hl.exe -ErrorAction SilentlyContinue
    if ($InstallToHl) {
        if ($null -eq $hlCmd) {
            throw "指定了 -InstallToHl，但在 PATH 中未找到 hl.exe。"
        }
        $hlDir = Split-Path -Parent $hlCmd.Source
        Copy-Item -LiteralPath $rootHdll -Destination (Join-Path $hlDir "avm2_sljit.hdll") -Force
        Write-Host "  [OK] 已同步 avm2_sljit.hdll 至 HashLink 目录: $hlDir" -ForegroundColor Green
    }

    if (-not [string]::IsNullOrWhiteSpace($SyncTarget)) {
        $resolvedTarget = (Resolve-Path -LiteralPath $SyncTarget).Path
        Copy-Item -LiteralPath $rootHdll -Destination (Join-Path $resolvedTarget "avm2_sljit.hdll") -Force
        $targetBinJit = Join-Path $resolvedTarget "bin\hl\jit"
        if (Test-Path -LiteralPath $targetBinJit) {
            Copy-Item -LiteralPath $rootHdll -Destination (Join-Path $targetBinJit "avm2_sljit.hdll") -Force
        }
        Write-Host "  [OK] 已同步 avm2_sljit.hdll 至目标宿主目录: $resolvedTarget" -ForegroundColor Green
    }

    # 2. 运行 HashLink 回归测试套件
    if (-not $SkipTests) {
        Write-Host "`n[2/3] 正在编译并运行 HashLink 回归测试套件 ..." -ForegroundColor Yellow
        if ($null -eq (Get-Command haxe.exe -ErrorAction SilentlyContinue)) {
            throw "在 PATH 中未找到 haxe.exe；请将 Haxe 4.3+ 加入 PATH 或使用 -SkipTests。"
        }
        if ($null -eq $hlCmd) {
            throw "在 PATH 中未找到 hl.exe；请将 HashLink 加入 PATH 或使用 -SkipTests。"
        }

        $suites = @(
            "testing\swf-direct-runtime-jit.hxml",
            "testing\swf-avm2-whole-jit-expansion.hxml",
            "testing\swf-avm2-jit-coverage.hxml",
            "testing\swf-avm2-record-escape-pool.hxml",
            "testing\swf-avm2-full-vm-rollback.hxml",
            "testing\swf-avm2-host-capabilities.hxml"
        )
        if ($FullAudit) {
            $suites += @(
                "testing\swf-avm2-stability-security-audit.hxml",
                "testing\swf-avm2-flash-compare.hxml"
            )
        }

        $builtHlFiles = New-Object System.Collections.Generic.List[string]
        try {
            foreach ($hxml in $suites) {
                $hxmlFull = Join-Path $RepoRoot $hxml
                $hlRel = $null
                foreach ($line in (Get-Content -LiteralPath $hxmlFull)) {
                    if ($line -match '^\s*-hl\s+(.+?)\s*$') {
                        $hlRel = $Matches[1]
                        break
                    }
                }
                if ([string]::IsNullOrWhiteSpace($hlRel)) {
                    throw "无法从 $hxml 解析 -hl 输出路径。"
                }
                $hlOut = Join-Path $RepoRoot ($hlRel.Replace('/', '\'))
                $hlOutDir = Split-Path -Parent $hlOut
                if (-not (Test-Path -LiteralPath $hlOutDir)) {
                    New-Item -ItemType Directory -Force -Path $hlOutDir | Out-Null
                }

                Write-Host "  -> 测试套件: $hxml" -ForegroundColor Cyan
                & haxe.exe $hxml
                if ($LASTEXITCODE -ne 0) {
                    throw "Haxe 编译失败: $hxml (退出码 $LASTEXITCODE)"
                }
                $builtHlFiles.Add($hlOut) | Out-Null

                $outputLines = & hl.exe $hlOut 2>&1
                if ($LASTEXITCODE -ne 0) {
                    $outputLines | ForEach-Object { Write-Host "     $_" }
                    throw "HashLink 测试执行失败: $hxml (退出码 $LASTEXITCODE)"
                }
                if ($hxml -like "*swf-direct-runtime-jit*") {
                    $joined = ($outputLines | Out-String)
                    if ($joined -notmatch '\[ACTIVE-BACKEND\]\s+SLJIT') {
                        $outputLines | ForEach-Object { Write-Host "     $_" }
                        throw "未检测到原生 SLJIT 后端激活 ([ACTIVE-BACKEND] SLJIT)，请检查 avm2_sljit.hdll 加载状态！"
                    }
                }
                $tail = @($outputLines | Select-Object -Last 2)
                foreach ($t in $tail) {
                    Write-Host "     $t" -ForegroundColor DarkGray
                }
            }
            Write-Host "  [OK] 全部 $($suites.Count) 套 HashLink 验证测试 100% 通过！" -ForegroundColor Green
        } finally {
            foreach ($f in $builtHlFiles) {
                if (Test-Path -LiteralPath $f) {
                    Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
                }
            }
        }
    } else {
        Write-Host "`n[2/3] 已指定 -SkipTests，跳过测试运行。" -ForegroundColor Yellow
    }

    # 3. 打包 Windows 发行包与 Haxelib 安装包
    Write-Host "`n[3/3] 正在生成 Windows 发行 ZIP 与 Haxelib 安装包 ..." -ForegroundColor Yellow
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $distPath = if ([System.IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $RepoRoot $OutDir }
    New-Item -ItemType Directory -Force -Path $distPath | Out-Null

    $winZipName     = "hwa-avm2-runtime-win64-v$Version.zip"
    $haxelibZipName = "hwa-avm2-runtime-haxelib-v$Version.zip"
    $winZipPath     = Join-Path $distPath $winZipName
    $haxelibZipPath = Join-Path $distPath $haxelibZipName

    foreach ($zp in @($winZipPath, $haxelibZipPath)) {
        if (Test-Path -LiteralPath $zp) { Remove-Item -LiteralPath $zp -Force }
    }

    $excludeTopDirs = @(".git", "dist", "dump", "build", "__pycache__", ".vscode", ".idea")
    $excludeExts    = @(".hl", ".obj", ".o", ".exp", ".pdb", ".ilk", ".tmp", ".pyc")
    $excludeNames   = @("ssl.hdll", "fmt.hdll", "ui.hdll", "uv.hdll", "mysql.hdll", "sqlite.hdll")

    $allFiles = Get-ChildItem -LiteralPath $RepoRoot -Recurse -File | Where-Object {
        $rel = $_.FullName.Substring($RepoRoot.Length).TrimStart('\', '/')
        $parts = $rel -split '[\\/]'
        $top = $parts[0]
        if ($excludeTopDirs -contains $top) { return $false }
        if ($rel -like "bin\hl\linux-*" -or $rel -like "bin/hl/linux-*") { return $false }
        if ($excludeNames -contains $_.Name) { return $false }
        if ($excludeExts -contains $_.Extension.ToLowerInvariant()) { return $false }
        if ($_.Name.EndsWith("~") -or $_.Name.StartsWith(".tmp")) { return $false }
        return $true
    } | Sort-Object FullName

    # 3a. 完整 Windows 独立包 (顶层目录 hwa-avm2-runtime\)
    $winArchive = [System.IO.Compression.ZipFile]::Open($winZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $allFiles) {
            $rel = $file.FullName.Substring($RepoRoot.Length).TrimStart('\', '/')
            Add-FileToZip -Archive $winArchive -SourcePath $file.FullName -EntryPath ("hwa-avm2-runtime/" + $rel)
        }
    } finally {
        $winArchive.Dispose()
    }

    # 3b. 标准 Haxelib 安装包 (haxelib.json 位于压缩包根目录)
    $haxelibAllowedTop = @("src", "native", "bin", "haxelib.json", "avm2_sljit.hdll", "LICENSE", "THIRD_PARTY_NOTICES.md", "README.md", "MIGRATION.md")
    $hxArchive = [System.IO.Compression.ZipFile]::Open($haxelibZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $allFiles) {
            $rel = $file.FullName.Substring($RepoRoot.Length).TrimStart('\', '/')
            $top = ($rel -split '[\\/]')[0]
            if ($haxelibAllowedTop -contains $top) {
                Add-FileToZip -Archive $hxArchive -SourcePath $file.FullName -EntryPath $rel
            }
        }
    } finally {
        $hxArchive.Dispose()
    }

    # 3c. 生成 SHA-256 校验清单
    $shaLines = @()
    foreach ($zp in @($winZipPath, $haxelibZipPath)) {
        $hash = (Get-FileHash -LiteralPath $zp -Algorithm SHA256).Hash.ToLowerInvariant()
        $item = Get-Item -LiteralPath $zp
        $shaLines += ("{0}  {1}  ({2:N0} bytes)" -f $hash, $item.Name, $item.Length)
    }
    $shaFile = Join-Path $distPath "SHA256SUMS.txt"
    [System.IO.File]::WriteAllLines($shaFile, $shaLines, (New-Object System.Text.UTF8Encoding($false)))

    Write-Host "`n========================================================================" -ForegroundColor Green
    Write-Host " 打包完成！输出目录: $distPath" -ForegroundColor Green
    foreach ($line in $shaLines) {
        Write-Host "   $line" -ForegroundColor White
    }
    Write-Host " Haxelib 本地安装命令: haxelib install `"$haxelibZipPath`"" -ForegroundColor Cyan
    Write-Host "========================================================================" -ForegroundColor Green
} finally {
    Pop-Location
}
