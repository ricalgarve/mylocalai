<#
.SYNOPSIS
    Compila as bibliotecas nativas (.so) do llama.cpp para Android (arm64-v8a)
    e atualiza o projeto MyLocal.AI (jniLibs e headers C/C++).

.EXAMPLE
    .\build_llama_so.ps1
    .\build_llama_so.ps1 -CleanBuild
    .\build_llama_so.ps1 -LlamaCppDir "C:\llama\llama.cpp" -Jobs 8
#>

[CmdletBinding()]
param(
    [string]$LlamaCppDir     = "C:\llama\llama.cpp",
    [string]$NdkDir          = "C:\Users\User\AppData\Local\Android\Sdk\ndk\26.1.10909125",
    [string]$CMakeBinDir     = "C:\Users\User\AppData\Local\Android\Sdk\cmake\3.22.1\bin",
    [string]$ProjectDir      = "",
    [string]$AndroidPlatform = "android-26",
    [int]$Jobs               = [Environment]::ProcessorCount,
    [switch]$CleanBuild,
    [switch]$KeepOldRnLlama
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ProjectDir)) {
    if ($PSScriptRoot) {
        $ProjectDir = $PSScriptRoot
    } elseif ($MyInvocation.MyCommand.Path) {
        $ProjectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    } else {
        $ProjectDir = (Get-Location).Path
    }
}

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "=== $Message ===" -ForegroundColor Cyan
}

# 1. Validar caminhos das ferramentas e diretórios
$CMake     = Join-Path $CMakeBinDir "cmake.exe"
$Ninja     = Join-Path $CMakeBinDir "ninja.exe"
$Toolchain = Join-Path $NdkDir "build\cmake\android.toolchain.cmake"
$NdkBinDir = Join-Path $NdkDir "toolchains\llvm\prebuilt\windows-x86_64\bin"
$ClangXX   = Join-Path $NdkBinDir "aarch64-linux-android26-clang++.cmd"
$StripTool = Join-Path $NdkBinDir "llvm-strip.exe"
$LibCppSrc = Join-Path $NdkDir "toolchains\llvm\prebuilt\windows-x86_64\sysroot\usr\lib\aarch64-linux-android\libc++_shared.so"

foreach ($required in @($LlamaCppDir, $CMake, $Ninja, $Toolchain, $ClangXX, $StripTool, $LibCppSrc)) {
    if (-not (Test-Path $required)) {
        throw "Arquivo ou diretório obrigatório não encontrado: $required"
    }
}

$JniLibsDir = Join-Path $ProjectDir "app\src\main\jniLibs\arm64-v8a"
$IncludeDir = Join-Path $ProjectDir "app\src\main\cpp\include"
$BuildRoot  = Join-Path $LlamaCppDir "build-android-arm64"

New-Item -ItemType Directory -Force -Path $JniLibsDir | Out-Null
New-Item -ItemType Directory -Force -Path $IncludeDir | Out-Null
New-Item -ItemType Directory -Force -Path $BuildRoot  | Out-Null

# 2. Definir variantes ARM64-v8a (do hardware mais moderno ao universal)
$Variants = @(
    @{
        Name    = "v8_2_dotprod_i8mm"
        LibName = "libllama_v8_2_dotprod_i8mm.so"
        Arch    = "armv8.2-a+dotprod+i8mm"
        Desc    = "ARMv8.2-A + DotProd + i8mm"
    },
    @{
        Name    = "v8_2_dotprod"
        LibName = "libllama_v8_2_dotprod.so"
        Arch    = "armv8.2-a+dotprod"
        Desc    = "ARMv8.2-A + DotProd"
    },
    @{
        Name    = "v8_2"
        LibName = "libllama_v8_2.so"
        Arch    = "armv8.2-a+fp16"
        Desc    = "ARMv8.2-A + FP16"
    },
    @{
        Name    = "v8"
        LibName = "libllama_v8.so"
        Arch    = "armv8-a"
        Desc    = "ARMv8.0-A Baseline (Universal)"
    }
)

# 3. Limpar .so antigos legados do PocketPAL (librnllama*), salvo se -KeepOldRnLlama for usado
if (-not $KeepOldRnLlama) {
    Write-Step "Removendo binários legados librnllama*.so"
    Get-ChildItem -Path $JniLibsDir -Filter "librnllama*.so" -ErrorAction SilentlyContinue | ForEach-Object {
        Write-Host "  Removendo: $($_.Name)" -ForegroundColor DarkGray
        Remove-Item $_.FullName -Force
    }
}

# 4. Compilar cada variante como arquivos estáticos (.a) e linkar em um único .so monolítico
foreach ($v in $Variants) {
    $buildDir = Join-Path $BuildRoot $v.Name
    $outSo    = Join-Path $JniLibsDir $v.LibName

    if ($CleanBuild -and (Test-Path $buildDir)) {
        Write-Step "Limpando build anterior: $($v.Name)"
        Remove-Item $buildDir -Recurse -Force
    }

    Write-Step "Configurando CMake para $($v.LibName) ($($v.Desc))"
    & $CMake -S $LlamaCppDir -B $buildDir -G Ninja `
        "-DCMAKE_MAKE_PROGRAM=$Ninja" `
        "-DCMAKE_TOOLCHAIN_FILE=$Toolchain" `
        "-DANDROID_ABI=arm64-v8a" `
        "-DANDROID_PLATFORM=$AndroidPlatform" `
        "-DANDROID_STL=c++_shared" `
        "-DCMAKE_BUILD_TYPE=Release" `
        "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" `
        "-DBUILD_SHARED_LIBS=OFF" `
        "-DLLAMA_BUILD_TESTS=OFF" `
        "-DLLAMA_BUILD_EXAMPLES=OFF" `
        "-DLLAMA_BUILD_TOOLS=OFF" `
        "-DLLAMA_BUILD_SERVER=OFF" `
        "-DLLAMA_BUILD_COMMON=OFF" `
        "-DLLAMA_BUILD_APP=OFF" `
        "-DLLAMA_OPENSSL=OFF" `
        "-DGGML_BUILD_TESTS=OFF" `
        "-DGGML_BUILD_EXAMPLES=OFF" `
        "-DGGML_NATIVE=OFF" `
        "-DGGML_OPENMP=OFF" `
        "-DGGML_LLAMAFILE=OFF" `
        "-DGGML_BACKEND_DL=OFF" `
        "-DGGML_CPU_ARM_ARCH=$($v.Arch)"

    if ($LASTEXITCODE -ne 0) {
        throw "Falha no CMake configure para $($v.Name)"
    }

    Write-Step "Compilando $($v.Name) com $Jobs threads"
    & $CMake --build $buildDir --target llama --config Release -j $Jobs
    if ($LASTEXITCODE -ne 0) {
        throw "Falha na compilação de $($v.Name)"
    }

    # Coletar todas as bibliotecas estáticas geradas (libllama.a, libggml*.a)
    $staticLibs = Get-ChildItem -Path $buildDir -Filter "*.a" -Recurse |
        Where-Object { $_.Name -match "^lib(llama|ggml.*)\.a$" } |
        Sort-Object Name -Unique |
        Select-Object -ExpandProperty FullName

    if (-not $staticLibs -or $staticLibs.Count -eq 0) {
        throw "Nenhuma biblioteca estática (.a) encontrada em $buildDir"
    }

    Write-Step "Linkando biblioteca compartilhada monolítica: $($v.LibName)"
    $linkArgs = @(
        "-shared",
        "-Wl,-soname,$($v.LibName)",
        "-Wl,-z,max-page-size=16384",
        "-Wl,--whole-archive"
    ) + $staticLibs + @(
        "-Wl,--no-whole-archive",
        "-llog",
        "-landroid",
        "-ldl",
        "-lm",
        "-o", $outSo
    )

    & $ClangXX @linkArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Falha ao linkar $($v.LibName)"
    }

    & $StripTool --strip-unneeded $outSo
    if ($LASTEXITCODE -ne 0) {
        throw "Falha ao executar llvm-strip em $($v.LibName)"
    }

    $sizeMB = [Math]::Round((Get-Item $outSo).Length / 1MB, 2)
    Write-Host "  Gerado: $outSo ($sizeMB MB)" -ForegroundColor Green
}

# 5. Copiar libc++_shared.so do mesmo NDK usado na compilação
Write-Step "Copiando libc++_shared.so do NDK"
Copy-Item -Path $LibCppSrc -Destination (Join-Path $JniLibsDir "libc++_shared.so") -Force

# 6. Sincronizar headers C/C++ para app/src/main/cpp/include
Write-Step "Atualizando headers em app/src/main/cpp/include"
$headersToCopy = @(
    (Join-Path $LlamaCppDir "include\llama.h"),
    (Join-Path $LlamaCppDir "include\llama-cpp.h"),
    (Join-Path $LlamaCppDir "ggml\include\ggml.h"),
    (Join-Path $LlamaCppDir "ggml\include\ggml-cpu.h"),
    (Join-Path $LlamaCppDir "ggml\include\ggml-backend.h"),
    (Join-Path $LlamaCppDir "ggml\include\ggml-alloc.h"),
    (Join-Path $LlamaCppDir "ggml\include\ggml-opt.h"),
    (Join-Path $LlamaCppDir "ggml\include\gguf.h")
)

foreach ($h in $headersToCopy) {
    if (Test-Path $h) {
        Copy-Item -Path $h -Destination $IncludeDir -Force
        Write-Host "  Header atualizado: $(Split-Path $h -Leaf)" -ForegroundColor DarkGray
    }
}

Write-Step "Concluído! Resumo de jniLibs/arm64-v8a:"
Get-ChildItem -Path $JniLibsDir -Filter "*.so" |
    Select-Object Name, @{Name="MB"; Expression={[Math]::Round($_.Length / 1MB, 2)}} |
    Format-Table -AutoSize
