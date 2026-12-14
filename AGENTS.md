# Parfocal

A tab-scoped accordion for Rex. Expand the focused terminal in each column without disturbing its neighbors’ processes, column widths or bottom bar.

## Tools and starting points

- Rex runs the Lua in `lua/`. Read the [Rex skill](~/.agents/skills/rex/SKILL.md) and check [compatibility](docs/rex-compatibility.md) before relying on beta APIs.
- Use Git and `gh` for PRs, Python 3 for live tests and Swift for the optional Mac window helper.
- Start with [architecture](docs/architecture.md) and [validation](docs/validation.md). Quick offline check: `rex --autostart=false do tests/geometry.lua`. Ask before changing live windows or config.

## Repository visibility and versioning

Keep the GitHub repository **private for all 0.0.x versions**. Only William
Duncan can decide when Parfocal is ready for **0.1.0**, the first public
release. Do not bump to 0.1.0, publish it or make the repository public
without his explicit go-ahead for that action. A milestone, merge, tag or
version number is never permission to publish.

## Workflow

1. Track work and human feedback in Kaiju. Reference the item in the PR; automation is pending.
2. Branch from current `stage` as `feat/<topic>` or `fix/<topic>`. Test and open a PR into `stage`. Record what passed and what still needs human testing.
3. Run the [daily-driver walkthrough](docs/daily-driver.md) on `stage`. Prepare `VERSION` and `CHANGELOG.md` there when ready.
4. Release only by PR from `stage` into `main`. Merge without squashing, tag the merged commit `vX.Y.Z`, push the tag and fast-forward `stage` to `main`.
