# Scalability Analysis

- **1–10 concurrent agents**: Verified via unit tests and live Flow runs.
- **50–500 concurrent agents**: Unverified; projected bottlenecks are `MainActor` `TimelineView(.animation)` repaints and SQLite single-writer lock contention.
