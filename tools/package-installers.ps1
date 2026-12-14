#requires -Version 5.1
<#
.SYNOPSIS
  一键打包 CelesteMusicPlayer 双安装包（框架依赖 + 自包含）并生成 SHA256SUMS.txt。

.DESCRIPTION
  产物（默认输出到仓库根目录 dist\）：
    CelesteMusicPlayer-Setup-<版本>.exe        框架依赖版（体积小，需 .NET 10 + Windows App SDK 运行时）
    CelesteMusicPlayer-Setup-SC-<版本>.exe     自包含版（体积大，无需任何运行时）
    SHA256SUMS.txt                             两个安装包的 SHA-256 清单，随 release 上传，
                                                应用内更新下载后据此校验（见 UpdateChecker）

  版本号默认从 CelesteMusicPlayer.csproj 的 <Version> 读取，也可用 -Version 覆盖。
  需要本机安装 NSIS 3（https://nsis.sourceforge.io/）。

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\package-installers.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\package-installers.ps1 -SkipSelfContained
.NOTES
  GitHub CI 中同样调用本脚本打包并上传 artifact，保证本地与 CI 产物一致。
#>
param(
    [string] $Version = '',
    [string] $OutDir = 'dist',
    [switch] $SkipFrameworkDep,
    [switch] $SkipSelfContained,
    [switch] $SkipPublish
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$mainCsproj = Join-Path $repo 'CelesteMusicPlayer\CelesteMusicPlayer.csproj'
$nsi = Join-Path $repo 'installer\CelesteMusicPlayer.nsi'
$flutterReleaseDir = Join-Path $repo 'ui-flutter\build\windows\x64\runner\Release'
$outDir = if ([System.IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $repo $OutDir }

function Get-Makensis {
    $cmd = Get-Command makensis.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        "${env:ProgramFiles}\NSIS\makensis.exe",
        "${env:ProgramFiles(x86)}\NSIS\makensis.exe",
        "${env:ProgramFiles}\NSIS\Bin\makensis.exe"
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    throw '找不到 makensis.exe，请先安装 NSIS 3：https://nsis.sourceforge.io/'
}

function Merge-FlutterFrontend {
    param([string] $Dir)
    if (-not (Test-Path -LiteralPath (Join-Path $flutterReleaseDir 'celeste_ui.exe'))) {
        Write-Host '  [提示] 未找到 ui-flutter Release 产物，跳过合并 Flutter 前端（CI 纯 .NET 环境兼容）'
        return
    }
    Copy-Item -Path (Join-Path $flutterReleaseDir '*') -Destination $Dir -Recurse -Force
    Write-Host "  [合并] 已将 Flutter Windows Release 前端并入 $Dir"
}

function Remove-PublishNoise {
    param([string] $Dir)
    if (-not (Test-Path -LiteralPath $Dir)) { return }
    # 2026-11-01：两类东西不该进安装包 ——
    #   ① 第三方原生库的调试符号（libSkiaSharp.pdb 单个 84MB，用户拿到毫无用处，占掉半个安装包）；
    #   ② 打包前若有人对产物跑过冒烟，目录里会多出 WebView2 的用户数据（9MB 缓存，绝不能发出去）。
    $removed = 0
    foreach ($pdb in @('libSkiaSharp.pdb')) {
        $f = Join-Path $Dir $pdb
        if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force; $removed++ }
    }
    foreach ($junk in Get-ChildItem -LiteralPath $Dir -Directory -Filter '*.WebView2' -ErrorAction SilentlyContinue) {
        Remove-Item -LiteralPath $junk.FullName -Recurse -Force; $removed++
    }
    if ($removed -gt 0) { Write-Host "  [清理] $Dir 去掉 $removed 项（调试符号 / WebView2 用户数据）" }
}

function Get-ProjectVersion {
    param([string] $Csproj)
    $text = Get-Content -LiteralPath $Csproj -Raw
    $m = [regex]::Match($text, '<Version>([^<]+)</Version>')
    if (-not $m.Success) { throw "无法从 $Csproj 读取 <Version>" }
    return $m.Groups[1].Value.Trim()
}

function Invoke-Step {
    param([string] $Description, [string] $Exe, [string[]] $ArgList)
    Write-Host "==> $Description"
    & $Exe @ArgList
    if ($LASTEXITCODE -ne 0) { throw "$Description 失败（exit=$LASTEXITCODE）：$Exe $($ArgList -join ' ')" }
}

# ---------- 0. 版本号 ----------
if ([string]::IsNullOrWhiteSpace($Version)) { $Version = Get-ProjectVersion $mainCsproj }
Write-Host "版本: $Version"
Write-Host "输出: $outDir"

$makensis = Get-Makensis
$null = New-Item -ItemType Directory -Force -Path $outDir

# ---------- 1. publish 两个变体 ----------
$publishFd = Join-Path $outDir 'publish-fd'
$publishSc = Join-Path $outDir 'publish-sc'
$installers = @()

if (-not $SkipFrameworkDep) {
    if (-not $SkipPublish) {
        # ⚠ 三个 -p 开关一个都不能少（2026-10-15 事故，务必保留）：
        #   Platform=x64       —— 不带会按默认平台发布，与 x64 原生 dll 对不上；
        #   WindowsPackageType=None —— 不带会走 MSIX 打包路径，生成的 .pri 资源索引只有
        #       约 253KB（正常应约 1.6MB），XAML 页面资源整批缺失 → 用户装完启动即失败、
        #       「安装包打不开」。GitHub Actions 上打出来的坏包就是这么来的；
        #   EnableSourceControlManagerQueries=false —— 免得在无 git 环境卡住。
        Invoke-Step 'publish 框架依赖版 (fd)' 'dotnet' @(
            'publish', $mainCsproj, '-c', 'Release', '-r', 'win-x64',
            '-p:Platform=x64',
            '-p:WindowsPackageType=None',
            '-p:EnableSourceControlManagerQueries=false',
            '-o', $publishFd)
    }
    Merge-FlutterFrontend $publishFd
    Remove-PublishNoise $publishFd
    $fdOut = Join-Path $outDir "CelesteMusicPlayer-Setup-$Version.exe"
    Invoke-Step 'makensis 框架依赖安装包' $makensis @(
        "-DAPP_VERSION=$Version",
        "-DPUBLISH_DIR=$publishFd",
        "-DOUTFILE=$fdOut",
        '-DVARIANT=fd',
        $nsi)
    $installers += $fdOut
}

if (-not $SkipSelfContained) {
    if (-not $SkipPublish) {
        Invoke-Step 'publish 自包含版 (sc)' 'dotnet' @(
            'publish', $mainCsproj, '-c', 'Release', '-r', 'win-x64',
            '-p:Platform=x64',
            '-p:WindowsPackageType=None',
            '-p:CelesteSelfContainedDistribute=true',
            '-p:EnableSourceControlManagerQueries=false',
            '-o', $publishSc)
    }
    Merge-FlutterFrontend $publishSc
    Remove-PublishNoise $publishSc
    $scOut = Join-Path $outDir "CelesteMusicPlayer-Setup-SC-$Version.exe"
    Invoke-Step 'makensis 自包含安装包' $makensis @(
        "-DAPP_VERSION=$Version",
        "-DPUBLISH_DIR=$publishSc",
        "-DOUTFILE=$scOut",
        '-DVARIANT=sc',
        $nsi)
    $installers += $scOut
}

# ---------- 1.5 产物体检（2026-10-15 加）：坏包不许出门 ----------
# 事故背景：CI 上 publish 漏了 -p:WindowsPackageType=None，生成的 .pri 只有约 253KB
# （正常约 1.6MB），XAML 页面资源整批缺失 → 用户装完一启动就失败，反馈「安装包打不开」。
# 安装包能装、哈希能算，光看文件大小发现不了，只能靠这两条硬门槛拦住。
function Assert-PublishHealthy {
    param([string] $Dir, [string] $Variant, [bool] $ExpectSelfContained)

    if (-not (Test-Path -LiteralPath $Dir)) { return }

    # ⚠ 2026-11-01 更新：W13 之后项目不再使用 XAML，publish 产物里**没有** .pri 资源索引了
    # （旧的"pri 必须 ≥900KB"判据会误杀每一个正常包）。现在的体检改成：
    #   ① 主程序、依赖清单、网页资源三样必须在；
    #   ② 自包含版必须真的带运行时（coreclr.dll），框架依赖版必须不带 —— 这才是不装坏包的关键。
    $exe = Join-Path $Dir 'CelesteMusicPlayer.exe'
    $deps = Join-Path $Dir 'CelesteMusicPlayer.deps.json'
    $web = Join-Path $Dir 'WebShell\index.html'
    $updater = Join-Path $Dir 'CelesteUpdater.exe'
    foreach ($must in @($exe, $deps, $web, $updater)) {
        if (-not (Test-Path -LiteralPath $must)) { throw "$Variant 产物缺少 $must" }
    }

    $coreclr = Test-Path -LiteralPath (Join-Path $Dir 'coreclr.dll')
    $hostfxr = Test-Path -LiteralPath (Join-Path $Dir 'hostfxr.dll')
    if ($ExpectSelfContained -and -not $coreclr) {
        throw "$Variant 是自包含版，但产物里没有 coreclr.dll —— 多半漏了 -p:CelesteSelfContainedDistribute=true。拒绝打包。"
    }
    if ($ExpectSelfContained -and -not $hostfxr) {
        throw "$Variant 是自包含版，但产物里没有 hostfxr.dll。拒绝打包。"
    }
    if (-not $ExpectSelfContained -and ($coreclr -or $hostfxr)) {
        throw "$Variant 是框架依赖版，但产物里带有 coreclr.dll 或 hostfxr.dll（应该是自包含版编错了）。拒绝打包。"
    }

    $exeLen = (Get-Item -LiteralPath $exe).Length
    $webCount = (Get-ChildItem -LiteralPath (Join-Path $Dir 'WebShell') -File | Measure-Object).Count
    $flutterMerged = Test-Path -LiteralPath (Join-Path $Dir 'celeste_ui.exe')
    Write-Host "  [体检] $Variant 正常：exe $([math]::Round($exeLen / 1KB))KB，网页资源 $webCount 个，运行时=$(if ($coreclr) { '自带' } else { '依赖本机' })，Flutter前端=$(if ($flutterMerged) { '已并入' } else { '未并入' })，更新助手=就绪"
}

if (-not $SkipFrameworkDep) { Assert-PublishHealthy $publishFd '框架依赖版(fd)' $false }
if (-not $SkipSelfContained) { Assert-PublishHealthy $publishSc '自包含版(sc)' $true }

# ---------- 2. SHA256SUMS.txt ----------
$sums = Join-Path $outDir 'SHA256SUMS.txt'
$lines = foreach ($f in $installers) {
    $hash = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $(Split-Path -Leaf $f)"
}
$lines | Set-Content -LiteralPath $sums -Encoding ASCII
Write-Host "==> 已生成 $sums"

# ---------- 3. 摘要 ----------
Write-Host ''
Write-Host '========== 打包完成 =========='
foreach ($f in ($installers + $sums)) {
    $sizeMB = [math]::Round((Get-Item -LiteralPath $f).Length / 1MB, 1)
    Write-Host ("  {0,-50} {1,8} MB" -f (Split-Path -Leaf $f), $sizeMB)
}
Write-Host '提示：蓝奏云上传可对 .exe 再打 7z（LZMA2）压缩；发布到 GitHub Releases 时'
Write-Host '      请将两个 .exe 与 SHA256SUMS.txt 一起上传，应用内更新依赖它们。'
