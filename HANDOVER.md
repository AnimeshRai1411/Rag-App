# Handover Guide

Welcome. This is a working, on-device RAG assistant for iPad. It builds, runs on
a physical iPad, and answers questions about the loaded PDF. This guide gets you
from "just received the folder" to "running it yourself" in the shortest path,
and points out the few sharp edges.

Read `README.md` first for the architecture; this document is the practical
checklist.

---

## 1. First-day checklist

- [ ] Install **Xcode** (the project was last built with Xcode 26).
- [ ] Open `ios_app.xcodeproj`.
- [ ] Confirm the large files are present (they are not in git):
      `ios_app/Qwen.gguf`, `ios_app/nomic-embed.gguf`, the `.a` libraries, and
      `_vendor_build_dirs_moved/`.
- [ ] Connect a physical iPad and select it as the run destination.
- [ ] Build & Run (⌘R).
- [ ] On the iPad, trust the developer certificate:
      **Settings ▸ General ▸ VPN & Device Management ▸ (your cert) ▸ Trust.**
- [ ] Relaunch the app, select the PDF, and ask a question.

---

## 2. Sharp edges (read before you touch things)

**Do not delete or reshuffle these — the build depends on them:**

- `ios_app/*.a`, `ios_app/llama.h`, `ios_app/ggml*.h`, `ios_app/gguf.h`,
  `ios_app/faiss_headers/` — vendored dependencies included by the bridging
  header and header search paths.
- `_vendor_build_dirs_moved/` — prebuilt **Mac** static libraries linked by the
  `phase1_ingest` command-line target. The name is historical; leave it.
- `ios-app-Info.plist` — referenced as the app's `INFOPLIST_FILE`.

**Editing the project file:** always **quit Xcode before editing
`project.pbxproj` by hand.** Xcode watches the file and will overwrite your
changes if it is open.

**The `ios_app/` folder is a synchronized group.** Any file you drop into it is
automatically added to the build. Keep scratch files and notes out of it.

---

## 3. Swapping the language model (the #1 likely request)

Answer accuracy is limited by the small bundled model. To upgrade:

1. Obtain a larger Qwen **GGUF** file (quantised to fit the iPad's memory —
   a Q4 variant around 1–2 GB is a reasonable starting point).
2. Replace `ios_app/Qwen.gguf` with it (keep the filename `Qwen.gguf`).
3. Rebuild and run.

If you change the model family or prompt format, check the ChatML template and
sampler settings in `ios_app/LlamaService.swift`.

---

## 4. Changing the knowledge base (new PDFs)

The app currently ships with **Design of Machine Elements**. To use different
manuals you must (a) build a new FAISS index and (b) bundle it.

1. Edit `phase1_ingest/main.swift` and set:
   - the input PDF folder path,
   - the output folder path,
   - the `nomic-embed.gguf` path.
   **These are currently hardcoded absolute paths and will not work on your
   machine until you change them.**
2. Run the ingest tool (it produces `faiss_index.bin` + `chunks.json`).
3. Copy the output into `faiss_outputs/<Your Manual Name>/` and put the source
   PDF in `pdfs/`.
4. Bump the version marker string in `ContentView.swift`
   (`provisionBundledKnowledgeBase`) so the app re-provisions the new data to
   the device on next launch.

---

## 5. Recent changes (July 2026)

- Chat replies now render markdown (headings, bold, bullets, tables).
- Fixed a rendering glitch where unbalanced `**` markers bolded the rest of a
  line — bold is now only applied when the markers are properly paired.
- Added an on-device chatbot fallback when no PDF is selected.
- The "Source" button previews the actual source PDF page.
- Increased the token budget (`n_ctx = 16384`) for longer, more descriptive
  answers.
- Added a persistent disclaimer under the input bar:
  *"AI responses are generated on-device and can make mistakes. Please
  double-check responses."*
- Swapped the knowledge base from AARUUSH documents to Design of Machine
  Elements.
- Cleaned the workspace: obsolete files moved to `_archive/` (safe to delete).

---

## 6. Who to ask

Prepared by Animesh Rai and Rudraksh Pardhi. If something in the build or the
ingest pipeline is unclear, start with `README.md`, then the inline comments in
`RAGService.swift` and `LlamaService.swift`, which are the two files you will
touch most.

Good luck — it is a solid foundation. Change one thing at a time and rebuild
often.
