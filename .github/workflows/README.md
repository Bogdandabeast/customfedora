# GitHub Actions

## Workflows

- `bluebuild` (`build.yml`) — validates the recipes in the build matrix (`bluebuild validate`; at the moment only `recipe.niri-cachyos.yml`) and builds/pushes images to GHCR (daily 06:00 UTC). PRs from forks skip signing.
- `docs` (`docs.yml`) — builds the Hugo site (`hugo --minify --source site`, no Node) from `site/` and deploys to GitHub Pages via OIDC. Runs `just docs-e2e` and a non-blocking link check.
