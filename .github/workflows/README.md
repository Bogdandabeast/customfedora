# GitHub Actions

## Workflows

- `bluebuild` (`build.yml`) — validates the 3 recipes (`bluebuild validate`) and builds/pushes images to GHCR (daily 06:00 UTC). PRs from forks skip signing.
- `docs` (`docs.yml`) — builds the Hugo site (`hugo --minify --source site`, no Node) from `site/` and deploys to GitHub Pages via OIDC. Runs `just docs-e2e` and a non-blocking link check.
- `bluebuild-iso-netinst` (`iso.yml`) — weekly netinst ISO (Sunday 07:00 UTC) built from the `recipe.niri.yml` image on GHCR, uploaded to the `isos` prerelease.
