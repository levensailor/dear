---
name: swift-performance-refactor
description: Audits and refactors Swift and SwiftUI code to maximize runtime speed, lower memory footprint, eliminate main-thread blocking, and prevent redundant UI redraws. Use when optimizing Swift performance, fixing laggy scrolling, reducing CPU/memory overhead, or refactoring slow views and async pipelines.
---

# Swift Performance & Efficiency Refactoring Skill

Refactor Swift code for measurable runtime speed, lower memory allocations, and responsive UI rendering while strictly preserving existing behavior and Swift 6 concurrency safety.

## Core Execution Rules
1. **Audit Before Editing:** Identify the specific bottleneck (UI invalidation, main-thread blocking, ARC/heap churn, or O(n²) collection work) before rewriting code.
2. **Preserve Semantics:** Never alter public APIs, visual layout, or business logic unless explicitly required to eliminate a bottleneck.
3. **No Speculative Micro-Optimizations:** Do not add `@inline(always)`, unsafe pointers, or complex caching layers unless fixing a proven hot path.

## 1. SwiftUI Rendering & State Efficiency
- **Migrate to `@Observable`:** Replace legacy `ObservableObject`, `@StateObject`, `@ObservedObject`, and `@Published` with the `@Observable` macro and `@State` so views only track properties actually read inside `body`.
- **Narrow Data Dependencies:** Pass primitive values (`String`, `Bool`, `Int`) or lightweight value slices into child views instead of passing entire models or view models.
- **Keep `body` Pure & Cheap:** Never perform sorting, filtering, date/number formatting, regex, or JSON decoding inside `View.body` or `View.init`. Precompute in the model layer or cache formatted values.
- **Extract Independent Subviews:** Split rapidly updating UI elements (timers, progress bars, text inputs, scroll-driven effects) into separate child `View` structs to isolate view-tree invalidation.
- **Stabilize Collection Identities:** Ensure `ForEach` and `List` use stable, unique model IDs (`Identifiable`). Never use array offsets or inline `UUID()` generation as identifiers.
- **Use Lifecycle-Aware Tasks:** Replace `.onAppear { Task { ... } }` with `.task` or `.task(id:)` so background work automatically cancels when the view disappears or inputs change.

## 2. Concurrency & Main-Thread Protection
- **Offload Heavy Work from `@MainActor`:** Move JSON decoding, image resizing, cryptography, SwiftData/Core Data fetches, and heavy transformations off the main thread using `@concurrent` functions, `Task.detached` (only when inheritance is unwanted), or dedicated `actor` types.
- **Prevent Actor Contention:** Batch state updates before crossing actor boundaries; avoid calling `@MainActor` properties inside tight loops.
- **Use Structured Concurrency:** Replace sequential `await` calls for independent network/disk tasks with `async let` or `withThrowingTaskGroup`.
- **Debounce High-Frequency Events:** Coalesce rapid search queries, scroll offsets, or sensor updates before triggering expensive state mutations.

## 3. Memory, ARC & Swift Compiler Optimizations
- **Prefer Value Types:** Convert reference-type `class` models to `struct` or `enum` when shared mutable identity is unnecessary, eliminating heap allocations and ARC retain/release traffic.
- **Eliminate Dynamic Dispatch:** Mark classes `final` when subclassing is not required, and mark internal helper methods `private` or `fileprivate` to enable compiler devirtualization and inlining.
- **Avoid Existential Overhead:** Replace `any Protocol` with opaque types (`some Protocol`) or generics on hot paths to avoid existential container heap allocations.
- **Fix Retain Cycles:** Audit escaping closures, timers, and delegates for strong `self` captures; apply `[weak self]` where object lifetimes diverge.
- **Optimize Collections & Strings:**
  - Preallocate capacity with `reserveCapacity(_:)` when building arrays/dictionaries of known size.
  - Replace `.filter(...).count` with `.count(where:)`.
  - Replace `.filter(...).first` with `.first(where:)`.
  - Use `Set` instead of `Array` for repeated `.contains(_:)` lookups.
  - Use `.lazy` on large sequence chains when only a prefix or single element is consumed.
  - Use `ContiguousArray` for large arrays of class instances that do not bridge to Objective-C.

## Output Format
When refactoring files, structure your response as:
1. **Bottlenecks Found:** Bullet list of exact performance issues with file/line references.
2. **Applied Optimizations:** Summary of structural changes made and why they reduce CPU, memory, or UI overhead.
3. **Verification:** Note any edge cases, concurrency boundaries, or Instruments templates (e.g., *SwiftUI*, *Time Profiler*, *Allocations*) recommended to verify the improvement.
