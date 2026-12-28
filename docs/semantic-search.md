# On-Device Semantic Search Architecture

## Overview

Dear provides meaning-based search, related notes, and duplicate hints entirely on each device. Embeddings are computed locally and are **never** synced to CloudKit, sent to any server, or included in backups. "Data Encrypted At Rest" remains strictly true.

## Model Selection

| Client | Runtime | Model | Vector Dim | Download Size | License |
| --- | --- | --- | --- | --- | --- |
| Web | `@huggingface/transformers` (WebGPU / WASM) | `Xenova/all-MiniLM-L6-v2` (quantized `q8`) | 384 | ~23 MB | Apache-2.0 |
| macOS & iOS | Apple `NaturalLanguage` (`NLContextualEmbedding`) | System English/multilingual contextual embedding | 512 | ~65 MB (system-managed) | System framework |

- **Opt-in by default**: Semantic search is **off** by default on all clients. No model is downloaded until the user turns it on in Settings, where the download size is shown.
- **Lazy loading on Web**: `@huggingface/transformers` is loaded via dynamic `import()` only when enabled, keeping the initial web bundle unaffected.
- **Zero third-party native dependencies**: `NLContextualEmbedding` ships with macOS 15 and iOS 18, avoiding a large Swift package dependency. `mlx-swift` remains a documented fallback if a future model requirement outgrows `NLContextualEmbedding`.

## Cross-Client Model Agreement

**Results from different models on different clients do not need to agree.**

Because vectors are strictly device-local and never synced across devices, each client embeds notes and queries in its own vector space. Both `all-MiniLM-L6-v2` and `NLContextualEmbedding` are strong sentence-level semantic encoders, so top-K search results, related notes, and duplicate hints are semantically consistent in practice without requiring identical vector spaces or cross-client vector serialization.

## Storage and Privacy

- **In-memory index**: A library of several thousand notes requires only a few megabytes of `Float32` vectors (e.g. 2,000 notes × 512 dims × 4 bytes ≈ 4 MB). Brute-force cosine similarity over normalized vectors runs in under 1 ms, so a plain in-memory index is preferred over `sqlite-vec`.
- **Local persistence**:
  - **Web**: Persisted in a local IndexedDB database (`dear-semantic-index`), separate from CloudKit sync.
  - **macOS & iOS**: Persisted in `semantic-index.json` inside the app's local Caches directory with `URLResourceValues.isExcludedFromBackup = true`. The file is read in the background the first time semantic search needs it, never at launch. Indexing waits for this read and reuses saved vectors, so launching the app does not embed every note again. During a long indexing pass, partial results become searchable every 100 newly indexed notes.
- **Background queries on macOS & iOS**: Search, related notes, and duplicate hints compare vectors off the main thread, against a copy of the index, so they never wait for an indexing pass. A note's text is checked against the exclusions below only when its score would show it. If that note is excluded, the next matching note takes its place. Embedding also runs in the background through a `@Sendable` closure; a plain closure written on the main actor would run there.
- **No exfiltration**: Neither note text nor computed embeddings are ever transmitted over the network by the semantic search subsystem.

## Invalidation and Filtering

Each cached entry stores `(noteId, contentHash, modelId, vector)`:

1. **Content hash**: A deterministic FNV-1a hash of the note's normalized text (title + stripped markdown body, with front matter and inline base64 images removed). When a note is edited, its hash changes and the entry is re-embedded.
2. **Model version**: If `modelId` changes, stale entries are discarded and recomputed.
3. **Exclusions**: Notes in `_Trash/`, notes in Songs, Lightr, Inspiration, and House, and Kanban and Mind Map boards are skipped, and any existing vectors for them are purged on reconcile. On the web, displayed search results are also limited to the notes allowed by the current view, which leaves integration notes out of general views.

## Similarity Thresholds

- **Meaning search**: Cosine similarity ≥ `0.25`, sorted descending.
- **Related notes**: Top 5 other eligible notes with cosine similarity ≥ `0.35`.
- **Duplicate hint**: Other eligible notes with cosine similarity ≥ `0.85`.
