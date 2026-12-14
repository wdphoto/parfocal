# Rex feedback drafts · 2026-12-13

Task #29. For the maintainer to post, not submitted. Superlogical community
statuses below are not release commitments. Recheck the threads before posting.

**New request: conditional or batched split resize.** Searches for “resize”
with “revision” and “batch” found no matching request. API 31 lists only
single-divider `session.resize_pane`, without a precondition.

> Our vertical accordion checks the current layout before each resize.
> A focus change or user drag can still land between that read and the
> write. Could resize_pane accept an expected revision and reject stale
> calls without modifying the split? An atomic list of divider ratios
> against a single revision would also avoid intermediate layouts.

**Reply to existing threads instead of opening duplicates:**

- [Accordion layouts](https://discord.com/channels/1546797889009881158/1572745972956790894) · active.
  “We use independent vertical terminal stacks. Please keep column widths,
  inactive columns and a full-width bottom bar fixed. In a 720p window two
  panes here yielded 27 and 8 text rows; five yielded 7 and four neighbors
  of 4 rows. A minimum in rows matters more than a fixed percentage.”
- [Server metadata](https://discord.com/channels/1546797889009881158/1575169151876735006) · active;
  [Mac metadata](https://discord.com/channels/1546797889009881158/1567398197318389813) · deferred.
  “Can extensions keep namespaced per-window state across client crashes,
  with explicit lifetime and access rules? We currently need a local journal.”
- [Plugin distribution](https://discord.com/channels/1546797889009881158/1562521573263540255) · deferred;
  [config hash](https://discord.com/channels/1546797889009881158/1581156354687500439) · active.
  “Documenting a supported module layout and reload dependency tracking
  would let users install and update without custom loader scripts.”
  Use plain sibling `require` meanwhile.
- [Originating app window](https://discord.com/channels/1546797889009881158/1577901051254804610) · active.
  “Could actions identify the originating native window unambiguously
  for optional frame presets? A session tab ID alone is not enough.”
