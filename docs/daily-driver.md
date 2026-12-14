# 0.0.6 — Daily driver

**Open for human testing.** Use the working tree after 0.0.5, not the release tag. The goal is to find what interrupts real work, not to add features. Record the build or commit when retesting a change.

## First session

1. In a low-stakes tab with two or three stacked terminals, note the starting dividers. Run **Parfocal: Toggle Accordion** from the Rex palette.
2. Work normally. Switch between editor, shell and Pi as needed. Notice missed focus, distracting movement, lost context or anything that makes you want to turn it off.
3. Toggle off while the tab is active, tiled, unzoomed and unshared. Did the starting layout return? On another pass, move a divider by hand and check that your edit survives.

## Walkthrough: independent height memory (0.0.6 candidate)

1. Start with the accordion off. Use two columns of stacked panes above a full-width bottom bar. Toggle on and select a pane in each column.
2. Drag the expanded left pane to about 65% of its stack (exclude the bar). Click another left pane, then click back. Both should expand to about 65%, not the default. Try the middle pane in a three-pane stack.
3. Set the right stack to about 55%. Alternate sides and click the bar. Each stack should keep its own preference and last selection. Check that column widths and bar height stay put.
4. Resize the window smaller, then larger. Neighbor row limits may cap expansion; switch panes again with enough space and verify the preferred proportions return.
5. Toggle off. Manually edited dividers should keep their last hand-set ratios; controller-only edits should restore. Toggle on again: expansion should use defaults, not the previous preferences.

## Follow-up sessions

- Try a normal longer work session. Note duration and whether you left Parfocal enabled by choice.
- Try independent columns and a bottom bar. Resize the window and check focus, bar height and column widths. If using the optional presets, check the physical shortcuts and original frame restoration separately.
- Switch tabs, zoom and return. Look for unexpected writes or a stalled accordion.
- With a second real client, follow the [shared-session test](validation.md) in a disposable session. Record a missing second client as untested, not a pass.

## Human notes

No reports yet. Rough observations are welcome, even without a reproduction. Keep the original wording separate from the diagnosis. For each report record:

- **ID / date / build / setup:**
- **What the tester noticed:**
- **Expected behavior and impact:**
- **Decision and reason:** investigate, fix now, defer, or keep current behavior.
- **Evidence / retest:** steps, result, and commit if changed.

## Release review

Review every note. Prioritize lost work, wrong-pane changes and failed restoration over cosmetic issues. Stop testing on affected work if state is at risk. Retest fixes against the original workflow with the reporter. Before tagging, summarize actual usage, unresolved risks and untested scenarios; make an explicit decision on any remaining blockers. Automated checks supplement human reports, not replace them.
