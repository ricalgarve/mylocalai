# 📚 Guia de Arquitetura, Estrutura de Pastas e Binários Nativos (.so)

Este documento detalha o funcionamento interno do **MyLocal.AI**, a finalidade de cada pasta do repositório, o papel de cada arquivo de biblioteca nativa (`.so`) compilada para Android `arm64-v8a` e os scripts PowerShell para compilar novas versões diretamente a partir do código-fonte do `llama.cpp` (tanto os `.so` do Android quanto a release portátil Windows CPU + GPU).

---

## 📌 Sumário
1. [O que é um arquivo `.so` (Shared Object)?](#1-o-que-é-um-arquivo-so-shared-object)
2. [Estrutura Completa de Pastas do Projeto](#2-estrutura-completa-de-pastas-do-projeto)
3. [Detalhamento de Cada Arquivo `.so` (Android `arm64-v8a`)](#3-detalhamento-de-cada-arquivo-so-android-arm64-v8a)
4. [Como o MyLocal.AI Carrega os `.so` em Tempo de Execução](#4-como-o-mylocalai-carrega-os-so-em-tempo-de-execução)
5. [Como Compilar os `.so` Android com `build_llama_so.ps1`](#5-como-compilar-os-so-android-com-build_llama_sops1)
6. [Como Atualizar o `llama.cpp` e Gerar Release Windows CPU + GPU (`build_llama_win_cpu_gpu.ps1`)](#6-como-atualizar-o-llamacpp-e-gerar-release-windows-cpu--gpu-build_llama_win_cpu_gpups1)

---

## 1. O que é um arquivo `.so` (Shared Object)?

Um arquivo com extensão `.so` (*Shared Object*) é uma **biblioteca compilada em código de máquina nativo** para sistemas operacionais baseados em Linux e Android. 

Ele é o exato equivalente aos arquivos `.dll` do Windows ou `.dylib` do macOS.

### Por que Modelos de Linguagem (LLMs) usam `.so` em vez de Kotlin/Java puro?
- **Desempenho Bruto de CPU:** A máquina virtual do Android (ART / Dalvik) executa bytecode gerenciado. Para operações normais de telas e formulários, isso é ótimo. Porém, a inferência de IA exige bilhões de multiplicações de matrizes por segundo.
- **Instruções Vetoriais de Hardware:** Operações de tensores precisam rodar em instruções especializadas da CPU ARM (como **ARM NEON**, **Dot Product** e **i8mm**). Apenas compiladores C/C++ (como o Clang do Android NDK) conseguem emitir essas instruções de baixo nível diretamente nos núcleos do processador.
- **Ponte JNI:** O Kotlin conversa com esses arquivos nativos através da **JNI (*Java Native Interface*)**, permitindo que o aplicativo tenha a estabilidade e as APIs do Android para a interface e rede, enquanto o motor de cálculo da IA roda com 100% da potência física do processador.

---

## 2. Estrutura Completa de Pastas do Projeto

Abaixo está o mapa de todos os diretórios do projeto e a responsabilidade de cada um:

```text
mylocalai/
├── DOCS/                                # Documentação técnica de arquitetura e desenvolvimento
│   └── ARQUITETURA_E_BINARIOS_SO.md    # Este documento
├── app/                                 # Módulo principal da aplicação Android
│   ├── src/
│   │   └── main/
│   │       ├── AndroidManifest.xml      # Manifesto: permissões (Foreground Service, WakeLock, Internet)
│   │       ├── cpp/                     # Código-fonte nativo em C++ desenvolvido para o MyLocal.AI
│   │       │   ├── CMakeLists.txt       # Script do CMake para compilar a biblioteca llama-jni
│   │       │   ├── llama-jni.cpp        # Ponte JNI: detecta hardware e conecta Kotlin ao C++
│   │       │   └── include/             # Cabeçalhos (.h) da biblioteca GGML / llama.cpp
│   │       │       ├── llama.h          # API principal do llama.cpp (tokenização, modelo, amostragem)
│   │       │       ├── llama-cpp.h      # Helpers C++ opcionais da API llama.cpp
│   │       │       ├── ggml.h           # Estrutura de dados dos tensores e grafos computacionais
│   │       │       ├── gguf.h           # Leitor de arquivos de modelos quantizados .gguf
│   │       │       ├── ggml-cpu.h       # Implementação das operações vetoriais de CPU
│   │       │       ├── ggml-alloc.h     # Alocador estático de memória para tensores
│   │       │       ├── ggml-opt.h       # Utilitários de otimização do GGML
│   │       │       └── ggml-backend.h   # Interface abstrata para backends (CPU, GPU)
│   │       ├── java/com/pocketpal/server/ # Código-fonte em Kotlin
│   │       │   ├── MainActivity.kt      # Controle da tela: tabs, status, seleção de arquivo, logs
│   │       │   ├── LlamaServerService.kt# Foreground Service com WakeLock (mantém servidor ativo 24/7)
│   │       │   ├── HttpApiServer.kt     # Servidor HTTP NanoHTTPD compatível com a API da OpenAI
│   │       │   ├── LlamaEngine.kt       # Singleton Kotlin de controle do ciclo de vida da IA
│   │       │   ├── OpenAiModels.kt      # Classes de modelo de dados Gson (/v1/chat/completions)
│   │       │   └── ChatAdapter.kt       # Adaptador da RecyclerView para o chat nativo na tela
│   │       ├── jniLibs/                 # Bibliotecas C++ pré-compiladas (.so) empacotadas no APK
│   │       │   └── arm64-v8a/           # Binários de 64 bits para processadores ARM modernos
│   │       └── res/                     # Recursos visuais do aplicativo
│   │           ├── layout/              # Telas em XML (activity_main.xml, chat items)
│   │           ├── drawable/            # Estilos visuais, bordas, botões e badges de status
│   │           ├── values/              # Strings, cores de tema escuro e estilos de fonte
│   │           └── mipmap-*/            # Ícones do aplicativo para o launcher do Android
│   └── build.gradle.kts                 # Configuração do módulo app (SDK 34, NDK 26, CMake 3.22, dependências)
├── gradle/wrapper/                      # Gradle Wrapper que baixa a versão correta do Gradle (8.9)
├── build_llama_so.ps1                   # Script PowerShell para compilar os .so arm64-v8a do Android
├── build_llama_win_cpu_gpu.ps1          # Script PowerShell para gerar release Windows portátil (CPU + GPU CUDA)
├── build_and_install.bat                # Script interativo Windows para compilar e instalar via ADB
├── compartilhar_apk.bat                 # Script Windows que inicia servidor web Wi-Fi para download do APK
├── compartilhar_apk.sh                  # Versão em Shell Script para compartilhar no Linux/macOS
├── serve_apk.py                         # Servidor Python com página HTML de download para o celular
├── test_api.bat                         # Script Windows para testar requisições na API HTTP local
├── test_api.sh                          # Script Linux para testar endpoints com curl e jq
├── build.gradle.kts                     # Configuração raiz dos plugins Gradle
├── settings.gradle.kts                  # Declaração dos módulos do projeto
├── gradle.properties                    # Parâmetros de compilação da JVM do Gradle
└── README.md                            # Guia completo do usuário e documentação geral
```

---

## 3. Detalhamento de Cada Arquivo `.so` (Android `arm64-v8a`)

Na pasta [`app/src/main/jniLibs/arm64-v8a/`](file:///c:/Projetos/Kotlin/mylocalai/app/src/main/jniLibs/arm64-v8a) residem as bibliotecas nativas compiladas diretamente a partir do `llama.cpp` oficial (em `C:\llama\llama.cpp`) como `.so` monolíticos (cada variante embute `libllama.a`, `libggml.a`, `libggml-base.a` e `libggml-cpu.a` em um único arquivo):

```text
app/src/main/jniLibs/arm64-v8a/
├── libc++_shared.so
├── libllama_v8.so
├── libllama_v8_2.so
├── libllama_v8_2_dotprod.so
└── libllama_v8_2_dotprod_i8mm.so
```

### Explicação de Cada Binário:

| Biblioteca | Instruções da CPU / Otimização | Descrição e Papel |
| :--- | :--- | :--- |
| **`libllama_v8_2_dotprod_i8mm.so`** | `armv8.2-a+dotprod+i8mm` | **A variante mais potente.** Utiliza instruções vetoriais `i8mm` (multiplicação de matrizes de inteiros de 8 bits em hardware). Acelera fortemente a geração em SoCs modernos (Snapdragon 8 Gen 1/2/3, Dimensity 8000/9000, Google Tensor). |
| **`libllama_v8_2_dotprod.so`** | `armv8.2-a+dotprod` | Otimizada para SoCs que têm produto escalar vetorial acelerado (`asimddp`), mas não possuem `i8mm` (ex: Snapdragon 7xx, 845 e 855). |
| **`libllama_v8_2.so`** | `armv8.2-a+fp16` | Otimizada com instruções de ponto flutuante de 16 bits nativas (`fphp` / `asimdhp`). |
| **`libllama_v8.so`** | `armv8-a` (Baseline ARM NEON) | **Compatibilidade universal.** Não usa nenhuma extensão opcional. Roda em qualquer celular Android de 64 bits. |
| **`libc++_shared.so`** | Runtime C++ do Android NDK 26 | Biblioteca padrão da linguagem C++ (`std::string`, `std::vector`, `std::thread`, exceções) copiada do mesmo NDK usado na compilação. |

---

## 4. Como o MyLocal.AI Carrega os `.so` em Tempo de Execução

Em vez de forçar uma única biblioteca estática que quebraria em aparelhos antigos ou rodaria devagar em celulares modernos, o arquivo [`app/src/main/cpp/llama-jni.cpp`](file:///c:/Projetos/Kotlin/mylocalai/app/src/main/cpp/llama-jni.cpp) adota **Seleção Dinâmica em Tempo de Execução** usando a API padrão do `llama.cpp` (`llama_batch_init`, `llama_batch_free`, `llama_decode`):

```mermaid
flowchart TD
    A[Início do App] --> B[Lê /proc/cpuinfo do Smartphone]
    B --> C{Possui flag 'i8mm'?}
    C -- Sim --> D[Carrega via dlopen: libllama_v8_2_dotprod_i8mm.so]
    C -- Não --> E{Possui flag 'dotprod' / 'asimddp'?}
    E -- Sim --> F[Carrega via dlopen: libllama_v8_2_dotprod.so]
    E -- Não --> G{Possui flag 'fphp' / 'asimdhp'?}
    G -- Sim --> H[Carrega via dlopen: libllama_v8_2.so]
    G -- Não --> I[Carrega via dlopen: libllama_v8.so - Baseline Seguro]
    D --> J[Mapeia Ponteiros de Função dlsym: llama_tokenize, llama_batch_init, llama_decode...]
    F --> J
    H --> J
    I --> J
    J --> K[Servidor e Chat Prontos na Velocidade Máxima do Aparelho]
```

Dessa forma, o mesmo APK instala e roda com a **máxima velocidade possível** tanto em celulares atuais quanto em aparelhos ARM64 antigos.

---

## 5. Como Compilar os `.so` Android com `build_llama_so.ps1`

No `llama.cpp` moderno, compilar diretamente com `-DBUILD_SHARED_LIBS=ON` gera múltiplos `.so` encadeados (`libllama.so` + `libggml.so` + `libggml-base.so` + `libggml-cpu.so`), o que impediria copiar apenas um arquivo por variante.

Por isso, o script [`build_llama_so.ps1`](file:///c:/Projetos/Kotlin/mylocalai/build_llama_so.ps1) automatiza o fluxo correto usando o Android NDK (`26.1.10909125`) e CMake (`3.22.1` + `ninja.exe`):

1. Compila cada uma das 4 arquiteturas ARM64 como bibliotecas estáticas (`-DBUILD_SHARED_LIBS=OFF`, `-DCMAKE_POSITION_INDEPENDENT_CODE=ON`, `-DGGML_CPU_ARM_ARCH=...`, `-DGGML_OPENMP=OFF`, `-DGGML_LLAMAFILE=OFF`).
2. Linka `libllama.a`, `libggml.a`, `libggml-base.a` e `libggml-cpu.a` com `-Wl,--whole-archive` e `-Wl,-z,max-page-size=16384` em um único `.so` monolítico por variante via `aarch64-linux-android26-clang++.cmd`.
3. Executa `llvm-strip.exe --strip-unneeded` para reduzir o tamanho (~4,7 MB cada).
4. Copia `libc++_shared.so` do NDK e sincroniza os cabeçalhos (`llama.h`, `llama-cpp.h`, `ggml*.h`, `gguf.h`) para [`app/src/main/cpp/include/`](file:///c:/Projetos/Kotlin/mylocalai/app/src/main/cpp/include).

### Pré-requisitos (Android `.so`):
- **Código-fonte:** `C:\llama\llama.cpp`
- **Android NDK:** `C:\Users\User\AppData\Local\Android\Sdk\ndk\26.1.10909125`
- **CMake + Ninja:** `C:\Users\User\AppData\Local\Android\Sdk\cmake\3.22.1\bin`

### Como executar:

```powershell
# Compilação incremental (usa cache em C:\llama\llama.cpp\build-android-arm64)
.\build_llama_so.ps1

# Compilação limpa do zero (recomendado após atualizar o llama.cpp com git pull)
.\build_llama_so.ps1 -CleanBuild
```

- **Parâmetros disponíveis do `build_llama_so.ps1`:**
  - `-LlamaCppDir "..."`: diretório do repositório `llama.cpp` (padrão: `C:\llama\llama.cpp`).
  - `-NdkDir "..."`: caminho do Android NDK (padrão: NDK `26.1.10909125`).
  - `-CMakeBinDir "..."`: pasta com `cmake.exe` e `ninja.exe` do SDK (padrão: `3.22.1\bin`).
  - `-ProjectDir "..."`: pasta raiz do projeto Android (padrão: pasta onde está o script).
  - `-AndroidPlatform "..."`: API level alvo (padrão: `android-26`).
  - `-Jobs N`: quantidade de threads paralelas na compilação (padrão: núcleos da CPU).
  - `-CleanBuild`: apaga os diretórios de build anteriores em `build-android-arm64` antes de compilar.
  - `-KeepOldRnLlama`: mantém eventuais arquivos legados `librnllama*.so` na pasta `jniLibs`.

Em seguida, recompile o APK Android e (opcionalmente) sirva na rede Wi-Fi:

```powershell
.\gradlew.bat assembleDebug
# ou para release:
.\gradlew.bat assembleRelease

# Para baixar o APK no celular via Wi-Fi (http://<IP>:8000):
.\compartilhar_apk.bat
```

---

## 6. Como Atualizar o `llama.cpp` e Gerar Release Windows CPU + GPU (`build_llama_win_cpu_gpu.ps1`)

### 6.1. Atualizando o repositório fonte (`C:\llama\llama.cpp`)

Antes de gerar novos binários para Windows ou Android, atualize o código-fonte:

```powershell
cd C:\llama\llama.cpp

# Salva alterações locais antes de atualizar (ou use `git checkout -- .` para descartar)
git stash push -m "local-reqs"
git pull origin master
git stash pop
```

### 6.2. Script de Release Portátil Windows CPU + GPU: `build_llama_win_cpu_gpu.ps1`

O script [`build_llama_win_cpu_gpu.ps1`](file:///c:/Projetos/Kotlin/mylocalai/build_llama_win_cpu_gpu.ps1) gera uma release portátil para Windows nos moldes do `mozilla-ai/llamafile` (binários que funcionam tanto em **CPU** quanto em **GPU NVIDIA**, selecionando automaticamente o melhor backend em tempo de execução).

#### O que o script faz:
1. **Build portátil multi-CPU + GPU CUDA (carregamento dinâmico em runtime):**
   - `-DGGML_NATIVE=OFF`, `-DGGML_BACKEND_DL=ON` e `-DGGML_CPU_ALL_VARIANTS=ON`: gera os plugins `ggml-cpu-*.dll` (`x64`, `sse42`, `sandybridge`, `haswell`, `skylakex`, `alderlake`, `icelake`, `zen4`, etc.) para detectar e usar automaticamente a instrução mais rápida da CPU da máquina onde rodar.
   - `-DGGML_CUDA=ON`: gera `ggml-cuda.dll` (via CUDA Toolkit + Visual Studio) para aceleração na GPU NVIDIA, com fallback automático para CPU caso não exista GPU ou ao passar `-ngl 0`.
2. **Empacotamento estilo Release portátil:**
   - Copia apenas os `.exe` e `.dll` de `Release` (`llama-server.exe`, `llama-cli.exe`, `llama.dll`, `ggml*.dll`, etc.) para `C:\llama\release-win-cpu-gpu`.
   - Inclui `cublas64_*.dll` e `cublasLt64_*.dll` do CUDA Toolkit na mesma pasta (para rodar em qualquer PC Windows que tenha o driver NVIDIA, mesmo sem o CUDA Toolkit instalado).
   - Gera o pacote `C:\llama\llama-win-cpu-gpu-release.zip` pronto para distribuir.

#### Pré-requisitos (Windows CPU + GPU):
- **Código-fonte:** `C:\llama\llama.cpp`
- **Compilador C++:** Visual Studio (`cl.exe` / MSVC — ex.: Visual Studio 18 2026)
- **CUDA Toolkit:** instalado com `nvcc.exe` e `CUDA_PATH` configurado (ex.: `CUDA v13.3`)
- **CMake:** instalado no Windows (ex.: `C:\Program Files\CMake\bin\cmake.exe`)

#### Como executar:

- **Release portátil completa (várias arquiteturas de CPU + várias GPUs NVIDIA):**
  ```powershell
  .\build_llama_win_cpu_gpu.ps1
  ```

- **Build mais rápida focada na sua RTX 3060 (`86-real`) já atualizando `C:\llama\bin\Release`:**
  ```powershell
  .\build_llama_win_cpu_gpu.ps1 -CudaArch "86-real" -InstallToBin
  ```

- **Parâmetros disponíveis do `build_llama_win_cpu_gpu.ps1`:**
  - `-LlamaCppDir "..."`: diretório do `llama.cpp` (padrão: `C:\llama\llama.cpp`).
  - `-OutputDir "..."`: pasta da release montada (padrão: `C:\llama\release-win-cpu-gpu`).
  - `-ZipPath "..."`: caminho do arquivo `.zip` gerado (padrão: `C:\llama\llama-win-cpu-gpu-release.zip`).
  - `-BinInstallDir "..."`: destino usado quando `-InstallToBin` é passado (padrão: `C:\llama\bin\Release`).
  - `-CMakeExe "..."`: caminho do `cmake.exe` (padrão: `C:\Program Files\CMake\bin\cmake.exe`).
  - `-CudaPath "..."`: caminho do CUDA Toolkit (padrão: detectado via `$env:CUDA_PATH` ou `nvcc`).
  - `-CudaArch "..."`: restringe arquiteturas CUDA (ex.: `"86-real"` para RTX 3060).
  - `-Jobs N`: quantidade de threads paralelas (padrão: núcleos da CPU).
  - `-CleanBuild`: limpa o cache `C:\llama\llama.cpp\build-win-cpu-gpu` antes de compilar.
  - `-InstallToBin`: copia os arquivos gerados da release diretamente para `C:\llama\bin\Release`.
  - `-SkipZip`: pula a criação do arquivo `.zip`.
  - `-EnableOpenSSL`: ativa suporte HTTPS/OpenSSL no `llama-server` se houver OpenSSL configurado para CMake.

#### Como testar os binários gerados no Windows:

```powershell
# Usando GPU NVIDIA automaticamente (offload máximo de camadas):
C:\llama\release-win-cpu-gpu\llama-server.exe -m "C:\llama\models\seu-modelo.gguf" -ngl 999

# Forçando execução 100% em CPU (usando a variante AVX/AVX2/AVX-512 detectada automaticamente):
C:\llama\release-win-cpu-gpu\llama-server.exe -m "C:\llama\models\seu-modelo.gguf" -ngl 0
```
