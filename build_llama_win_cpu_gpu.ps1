<#
.SYNOPSIS
    Compila uma release portátil do llama.cpp para Windows (CPU multi-variante + GPU CUDA),
    com carregamento dinâmico de backends (estilo mozilla-ai/llamafile) e empacotamento em .zip.

.DESCRIPTION
    - Habilita GGML_BACKEND_DL=ON + GGML_CPU_ALL_VARIANTS=ON + GGML_NATIVE=OFF:
      gera múltiplas DLLs de CPU (x64, sse42, avx, avx2, avx512, zen4, etc.) e escolhe
      automaticamente a mais rápida para o processador em tempo de execução.
    - Habilita GGML_CUDA=ON:
      gera ggml-cuda.dll para aceleração em GPU NVIDIA (com fallback automático para CPU
      se não houver GPU disponível ou com -ngl 0).
    - Copia cublas64_*.dll e cublasLt64_*.dll do CUDA Toolkit para que a pasta de release
      seja portátil mesmo em PCs sem o CUDA Toolkit instalado (bastando o driver NVIDIA).
    - Gera pasta de release e arquivo .zip pronto para distribuição.

.EXAMPLE
    .\build_llama_win_cpu_gpu.ps1
    .\build_llama_win_cpu_gpu.ps1 -CudaArch "86-real" -InstallToBin
    .\build_llama_win_cpu_gpu.ps1 -CleanBuild -SkipZip
#>

[CmdletBinding()]
param(
    [string]$LlamaCppDir  = "C:\llama\llama.cpp",
    [string]$OutputDir    = "C:\llama\release-win-cpu-gpu",
    [string]$ZipPath      = "C:\llama\llama-win-cpu-gpu-release.zip",
    [string]$BinInstallDir= "C:\llama\bin\Release",
    [string]$CMakeExe     = "C:\Program Files\CMake\bin\cmake.exe",
    [string]$CudaPath     = "",
    [string]$CudaArch     = "",
    [int]$Jobs            = [Environment]::ProcessorCount,
    [switch]$CleanBuild,
    [switch]$InstallToBin,
    [switch]$SkipZip,
    [switch]$EnableOpenSSL
)

$ErrorActionPreference = "Stop"

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "=== $Message ===" -ForegroundColor Cyan
}

# 1. Resolver caminhos padrão e validar ferramentas
if (-not (Test-Path $CMakeExe)) {
    $cmakeCmd = Get-Command cmake -ErrorAction SilentlyContinue
    if ($cmakeCmd) {
        $CMakeExe = $cmakeCmd.Source
    } else {
        throw "CMake não encontrado em '$CMakeExe' nem no PATH."
    }
}

if ([string]::IsNullOrWhiteSpace($CudaPath)) {
    if ($env:CUDA_PATH -and (Test-Path $env:CUDA_PATH)) {
        $CudaPath = $env:CUDA_PATH
    } else {
        $nvcc = Get-Command nvcc -ErrorAction SilentlyContinue
        if ($nvcc) {
            $CudaPath = Split-Path (Split-Path $nvcc.Source -Parent) -Parent
        }
    }
}

if (-not (Test-Path $LlamaCppDir)) {
    throw "Diretório do llama.cpp não encontrado: $LlamaCppDir"
}

if ([string]::IsNullOrWhiteSpace($CudaPath) -or -not (Test-Path $CudaPath)) {
    throw "CUDA Toolkit não encontrado. Defina -CudaPath ou a variável de ambiente CUDA_PATH."
}

$BuildDir = Join-Path $LlamaCppDir "build-win-cpu-gpu"
if ($CleanBuild -and (Test-Path $BuildDir)) {
    Write-Step "Limpando build anterior: $BuildDir"
    Remove-Item $BuildDir -Recurse -Force
}

# 2. Configurar CMake para Release portátil (CPU dinâmico + GPU CUDA)
Write-Step "Configurando CMake (Portable CPU All-Variants + CUDA)"
Write-Host "  Fonte : $LlamaCppDir"
Write-Host "  Build : $BuildDir"
Write-Host "  CUDA  : $CudaPath"
if ($CudaArch) {
    Write-Host "  Archs : $CudaArch"
} else {
    Write-Host "  Archs : Padrão portátil do llama.cpp (multi-GPU)"
}

$openSslFlag = if ($EnableOpenSSL) { "ON" } else { "OFF" }

$cmakeArgs = @(
    "-S", $LlamaCppDir,
    "-B", $BuildDir,
    "-DCMAKE_BUILD_TYPE=Release",
    "-DBUILD_SHARED_LIBS=ON",
    "-DGGML_NATIVE=OFF",
    "-DGGML_BACKEND_DL=ON",
    "-DGGML_CPU_ALL_VARIANTS=ON",
    "-DGGML_CUDA=ON",
    "-DLLAMA_BUILD_TESTS=OFF",
    "-DLLAMA_BUILD_EXAMPLES=OFF",
    "-DLLAMA_BUILD_TOOLS=ON",
    "-DLLAMA_BUILD_SERVER=ON",
    "-DLLAMA_OPENSSL=$openSslFlag",
    "-DCUDAToolkit_ROOT=$CudaPath"
)

if (-not [string]::IsNullOrWhiteSpace($CudaArch)) {
    $cmakeArgs += "-DCMAKE_CUDA_ARCHITECTURES=$CudaArch"
}

& $CMakeExe @cmakeArgs
if ($LASTEXITCODE -ne 0) {
    throw "Falha na configuração do CMake."
}

# 3. Compilar em modo Release
Write-Step "Compilando binários Windows Release (CPU + GPU) com $Jobs threads"
& $CMakeExe --build $BuildDir --config Release -j $Jobs
if ($LASTEXITCODE -ne 0) {
    throw "Falha na compilação do llama.cpp para Windows."
}

# 4. Montar pasta limpa de Release
$BinOutDir = Join-Path $BuildDir "bin\Release"
if (-not (Test-Path $BinOutDir)) {
    $BinOutDir = Join-Path $BuildDir "bin"
}
if (-not (Test-Path (Join-Path $BinOutDir "llama-server.exe"))) {
    throw "Executáveis não encontrados em $BinOutDir"
}

Write-Step "Empacotando Release em $OutputDir"
if (Test-Path $OutputDir) {
    Remove-Item $OutputDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

# Copiar .exe e .dll gerados (sem .pdb/.exp/.lib de desenvolvimento)
Get-ChildItem -Path $BinOutDir -File |
    Where-Object { $_.Extension -in @(".exe", ".dll") } |
    ForEach-Object {
        Copy-Item -Path $_.FullName -Destination $OutputDir -Force
    }

# Copiar cuBLAS runtime DLLs para portabilidade em máquinas sem CUDA Toolkit
$CudaBinCandidates = @(
    (Join-Path $CudaPath "bin\x64"),
    (Join-Path $CudaPath "bin")
)
$copiedCublas = $false
foreach ($cudaBin in $CudaBinCandidates) {
    if (Test-Path $cudaBin) {
        $cublasDlls = Get-ChildItem -Path $cudaBin -Filter "cublas*.dll" -ErrorAction SilentlyContinue
        if ($cublasDlls) {
            foreach ($dll in $cublasDlls) {
                Copy-Item -Path $dll.FullName -Destination $OutputDir -Force
                Write-Host "  Incluída DLL CUDA runtime: $($dll.Name)" -ForegroundColor DarkGray
            }
            $copiedCublas = $true
            break
        }
    }
}
if (-not $copiedCublas) {
    Write-Warning "Não foi possível localizar cublas*.dll em '$CudaPath\bin'. A GPU exigirá o CUDA Toolkit no PATH."
}

# 5. Gerar arquivo .zip da Release
if (-not $SkipZip) {
    Write-Step "Gerando pacote .zip em $ZipPath"
    if (Test-Path $ZipPath) {
        Remove-Item $ZipPath -Force
    }
    Compress-Archive -Path (Join-Path $OutputDir "*") -DestinationPath $ZipPath -CompressionLevel Optimal
    $zipMB = [Math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
    Write-Host "  Zip gerado: $ZipPath ($zipMB MB)" -ForegroundColor Green
}

# 6. Opcional: atualizar C:\llama\bin\Release
if ($InstallToBin) {
    Write-Step "Atualizando $BinInstallDir"
    New-Item -ItemType Directory -Force -Path $BinInstallDir | Out-Null
    Copy-Item -Path (Join-Path $OutputDir "*") -Destination $BinInstallDir -Force
    Write-Host "  Binários instalados em $BinInstallDir" -ForegroundColor Green
}

Write-Step "Concluído! Conteúdo da Release:"
Get-ChildItem -Path $OutputDir |
    Select-Object Name, @{Name="MB"; Expression={[Math]::Round($_.Length / 1MB, 2)}} |
    Format-Table -AutoSize
