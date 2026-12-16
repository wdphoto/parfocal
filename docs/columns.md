# Independent columns — 2026-12-12

> Historical notes. The full-width bottom bar has a reported issue.
> See [current layout support](layout-contract.md).

The foreground controller binds to one session, window, tiled layer and ordered
set of columns. It accepts horizontal splits separating vertical subtrees,
optionally above one full-width bottom terminal. This bottom divider is
structural, not part of any stack. Other horizontal splits inside vertical
columns are not supported. Block order and split identities are checked
against the original snapshot. A changed tree stops strict timed fixtures;
the [toggle](toggle.md) instead rechecks compatible changes.
Parfocal never reconstructs it.

Each column is keyed by its first block. A focus transition plans only that
column. Before each divider write a fresh view must match the expected
revision, focus, owner and previous ratio. A stale plan is discarded, not
replayed. Writes are serial, not atomic. Expiry restores only split IDs still
at the ratio last written by this controller. A manually moved divider loses
its restoration claim, without affecting restoration of its neighbors.

## Adaptive policy

With `minimum_rows > 0`, read each owned terminal size in the active column.
For N terminals with T total rows, estimate available layout space as T + 4N.
Reserve minimum_rows + 4 + margin units per neighbor. Four rows approximate
terminal chrome; margin is half the surplus per pane, capped at one row.
See the [stack sweeps](motion.md) for tight four-pane layouts. Cap the focus
share at the remaining fraction. Skip expansion if it cannot exceed an equal
share. Unowned sizes are not used. This policy is opt-in and focus-driven;
resizing a window alone does not trigger continuous corrections.

In one early run the newly split right column reported 24/23/37 rows before
settling. The controller now compares each measurement with its share of the
split tree (two-row tolerance), retries inconsistent samples up to three
times after 80, 160 and 320 ms, then skips that transition. This cannot guarantee
any particular height on other clients, fonts or asynchronous redraws.

## Visible regression tests

Use the same isolated desktop and dependencies as [workload tests](workloads.md).
Run sequentially; each creates and removes its own visible Rex window.

```sh
python3 -B tests/columns.py CLIENT
python3 -B tests/columns.py CLIENT short
python3 -B tests/workloads.py CLIENT pi 100 adaptive short
```

Two three-pane columns with opposite nesting orders: A / (B / C) and
(D / E) / F. Focus sequence A, E, B, F, C, D, A, D, then 41 rapid cross-column
switches. Verified the inactive subtree and horizontal divider were unchanged
at each isolated step, the burst settled on B, and expiry restored the full
original layout. A separate run moved the B/C divider to 47% by hand via the
API and verified selective restoration.

| Window | Requested | Observed expanded / neighbor / neighbor |
| --- | --- | --- |
| Tall | 80%, minimum 6 | 55–56 / 7–8 / 7–8 rows |
| Short | 80%, minimum 6 | 18 / 7 / 7 rows |

Two-pane offline Pi in the short window: adaptive 29/7 instead of the fixed
31/5. Draft insertion passed; 593/593 numbered stream lines recovered. This
is not a six-pane active-agent stress test or a guarantee of pixel stability.
