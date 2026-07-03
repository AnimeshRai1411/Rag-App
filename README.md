# iPad Manual Assistant — On-Device RAG App

A fully offline, on-device Retrieval-Augmented Generation (RAG) assistant for
iPad. The user selects one or more PDF manuals; the app answers questions about
them by retrieving the most relevant passages and generating a grounded answer
with a local language model. No network connection or cloud service is required
at runtime — embeddings, vector search, and text generation all run on the
device.

---

## What it does

1. PDFs are split into text chunks and embedded into vectors.
2. The vectors are stored in a FAISS index (built ahead of time on a Mac, or
   on-device).
3. At query time the user's question is embedded, the most similar chunks are
   retrieved from the index, and those chunks plus the question are passed to a
   local Qwen model, which writes an answer that cites its source.
4. If no PDF is selected, the app falls back to a general chatbot mode.

---

## Technology stack

| Layer            | Technology                                             |
|------------------|--------------------------------------------------------|
| UI               | SwiftUI (iPadOS)                                        |
| Persistence      | SwiftData                                              |
| Embeddings       | `nomic-embed` (GGUF, 768-dim, mean-pooled + L2 norm)   |
| Vector search    | FAISS `IndexFlatL2`, bridged via Objective-C++         |
| Text generation  | Qwen (GGUF) via `llama.cpp`                            |
| Inference engine | `llama.cpp` (CPU, on-device)                           |

---

## Repository layout

```
mac_os/
├── README.md                  ← this file
├── HANDOVER.md                ← start here if you are the new intern
├── ios_app.xcodeproj/         ← open this in Xcode
│
├── ios_app/                   ← the iPad app (Swift sources + vendored deps)
│   ├── ios_appApp.swift          app entry point
│   ├── ContentView.swift         main chat UI + lightweight markdown renderer
│   ├── ChatListView.swift        chat / session list
│   ├── RAGService.swift          orchestrates retrieval + prompt building
│   ├── EmbeddingService.swift    nomic-embed embeddings (llama.cpp)
│   ├── FAISSservice.swift        Swift interface to the FAISS index
│   ├── FAISSWrapper.mm / .h      Objective-C++ bridge to FAISS
│   ├── BridgingHeader.h          exposes C/C++ headers to Swift
│   ├── LlamaService.swift        Qwen text generation (llama.cpp)
│   ├── PDFProcessor.swift        PDF text extraction + chunking
│   ├── DatabaseService.swift     SwiftData helpers
│   ├── Models.swift              data models
│   ├── Assets.xcassets           app icons / colours
│   │
│   ├── Qwen.gguf                 language model  (~610 MB, not in git)
│   ├── nomic-embed.gguf          embedding model (~80 MB,  not in git)
│   ├── libllama-ios.a            prebuilt llama.cpp static lib (device)
│   ├── libfaiss-ios.a            prebuilt FAISS static lib (device)
│   ├── libfaiss.a               prebuilt FAISS static lib (Mac, ingest tool)
│   ├── llama.h, ggml*.h, gguf.h  llama.cpp headers
│   └── faiss_headers/            FAISS headers
│
├── phase1_ingest/             ← Mac command-line index builder
│   └── main.swift                reads PDFs → builds a FAISS index
│
├── faiss_outputs/             ← the ACTIVE knowledge base (index + chunks)
│   └── Design of Machine Elements/
│       ├── faiss_index.bin
│       └── chunks.json
├── pdfs/                      ← the ACTIVE source PDF(s)
│   └── Design of Machine Elements.pdf
│
├── ios-app-Info.plist         ← the app's Info.plist (referenced by the build)
├── _vendor_build_dirs_moved/  ← prebuilt Mac static libs for the ingest tool
│                                 (DO NOT delete — linked by phase1_ingest)
├── ios_appTests/ , ios_appUITests/
└── _archive/                  ← obsolete files, safe to delete (see its README)
```

> **Note on `ios_app/`.** The vendored `llama.cpp` / FAISS headers and static
> libraries live alongside the Swift sources because the Xcode target uses a
> *synchronized file-system group* and the bridging header includes those C
> headers by name. They are intentionally not reshuffled into subfolders —
> moving them would change the header search paths and break the build. Treat
> the `.h`, `.a`, and `.gguf` files as read-only dependencies.

---

## Large files are not in git

`.gguf` models, `.a` static libraries, and `.pdf` files are excluded by
`.gitignore` because of their size. They ship with the **folder**, not the
repository. If you clone from git you must copy these back in manually:

- `ios_app/Qwen.gguf`
- `ios_app/nomic-embed.gguf`
- `ios_app/*.a` and `_vendor_build_dirs_moved/`
- `pdfs/` and `faiss_outputs/`

For the handover you are receiving the **whole folder**, so everything is
already present.

---

## Building and running

1. Open `ios_app.xcodeproj` in Xcode.
2. Set the run destination to a **physical iPad** (Product ▸ Destination).
   The simulator is not recommended — the models are large and inference is
   slow without device hardware.
3. Press **Run** (⌘R). The first build takes a while because of the vendored
   libraries.
4. **First launch on a new device:** iOS will refuse to open the app until you
   trust the developer certificate. On the iPad, go to
   **Settings ▸ General ▸ VPN & Device Management**, tap your developer
   certificate, and tap **Trust**. Then relaunch.
5. On first launch the app copies the bundled `faiss_outputs/` and `pdfs/` into
   the app's Documents directory (guarded by a version marker so it re-copies
   when the data changes).

---

## How the knowledge base is built (phase1_ingest)

`phase1_ingest/main.swift` is a Mac command-line tool that reads a folder of
PDFs, chunks and embeds them, and writes a FAISS index to disk. The resulting
`faiss_index.bin` + `chunks.json` are what the app loads.

> ⚠️ **The input/output paths in `main.swift` are hardcoded** (currently to a
> `~/Desktop/AARUUSH` folder). Before running it you must edit those two paths,
> and the `nomic-embed.gguf` path, to match your machine. See HANDOVER.md.

---

## Known limitations

- **Model fidelity.** The bundled Qwen model is small and can occasionally
  garble exact strings (names, codes, e-mail addresses). Swapping in a larger
  GGUF at `ios_app/Qwen.gguf` improves accuracy at the cost of size and speed.
- **Certificate trust** must be redone whenever the signing certificate
  changes.
- **On-device only.** Everything runs locally, so answer quality is bounded by
  what fits and runs on the iPad.
