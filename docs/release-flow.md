# Release flow

How a change goes from a PR to dev, and from dev to prod, with each team releasing on its own
schedule. Diagram: [`diagrams/deploy-flow.drawio`](diagrams/deploy-flow.drawio). What a deployment
needs from this repo: [`deployment.md`](deployment.md).

## The short version

1. **Open a PR with a conventional title**, e.g. `feat(sales): add daily_revenue`.
2. **Squash-merge it.** The PR title becomes the one commit on `main`.
3. **Dev updates by itself.** Dev's DAG bundles track `main`.
4. **release-please keeps a release PR open per team**, e.g. `chore(sales): release 1.5.0`.
5. **Merge it when the team is ready.** That creates the tag `sales-v1.5.0`, and prod's sales
   bundle is pointed at it.

Dev takes every merge, and each team decides when its own code reaches prod.

## Repository layout

Everything a team owns is in one folder, so a team's release covers exactly that folder.

```
dbt_project.yml  profiles.yml   one dbt project, owned by platform
tests/                          DAG rules for every team
teams/
  platform/  dags/  dbt/        staging models, read by every team
             lib/               shared DAG helpers
             apps/common/       shared apps (bq-extract, pg-load)
  sales/     dags/  dbt/        sales_dbt, sales_to_postgres
             apps/transform/    sales' own app
             sql/               queries the app DAG passes to the common apps
  marketing/ dags/  dbt/
```

- **One dbt project, models in team folders.** `ref()` works across teams, and a change to
  `stg_orders` rebuilds sales' and marketing's models in CI. `teams/sales/dbt/` builds into
  `analytics_sales`.
- **One DAG bundle per team.** A git checkout of the whole repository at the team's ref (`main` in
  dev, `sales-v1.5.0` in prod). The DAG runs only its own models (`path:teams/<team>/dbt`) from
  that checkout, so DAGs, models, SQL and helpers all come from one commit.
- **Two kinds of image.** Platform's Airflow image (Airflow, Cosmos, dbt), and one image per app
  in `teams/<team>/apps/`, tagged by a hash of its folder ([`deployment.md`](deployment.md#app-images)).
  No team code is in an image.
- **Files outside `teams/` belong to no release.** They reach prod with each team's next release.

## 1. PR titles

Titles must look like `type(scope): description`, checked by
[`pr-title.yaml`](../.github/workflows/pr-title.yaml).

| Type | Use for | Release |
|---|---|---|
| `feat` | New model, column, DAG or behaviour | Minor: 1.4.0 → 1.5.0 |
| `fix`, `perf`, `revert` | A fix, a cheaper run, an undo | Patch: 1.4.0 → 1.4.1 |
| `feat!`, `fix!` | A breaking change others read, e.g. a renamed column | Major: 1.4.0 → 2.0.0 |
| `refactor`, `docs`, `test`, `ci`, `build`, `chore` | Everything else | None |

The scope is the team folder (`platform`, `sales`, `marketing`), or none for repository-wide
changes. Keep a PR to one team: a PR touching two team folders shows up in both changelogs.

```
feat(sales): add daily_revenue
fix(marketing): count each event once in fct_events
feat(platform)!: rename stg_orders.id to order_id
ci: build only the teams that changed
```

We check PR titles, not every commit: with squash merges only the title reaches `main`, branch
commits can say anything, and a wrong title is fixed by renaming the PR. Checking every commit
(commitlint) also works with release-please, but asks every contributor to follow the rules on
every commit.

## 2. Squash merges

Only squash merges are allowed, with the PR title as the commit title and the description as its
body. The `main` ruleset requires the `checks` and `pr-title` checks and up-to-date branches.

### Conflicts between PRs

Team folders keep conflicts rare: teams don't edit each other's files.

- **Two PRs add columns at the end of the same model.** Both touch the last line. Whoever merges
  second rebases and keeps both.
- **PR A renames a column, PR B uses the old name.** Both pass on their own and break `main`
  together. The up-to-date rule catches it: after A merges, B must rebase and pass CI again.

**Never update a release PR by hand.** Each release PR changes its own line of
`.release-please-manifest.json`. Those lines are adjacent, so merging `main` in by hand
conflicts, and taking one side loses a team's version ([scenario 10](tested-scenarios.md#10-two-release-prs-merged-one-after-the-other)).
`"always-update": true` in the config makes release-please rebuild every open release PR on each
push to `main`, so they're never behind. If a line was lost anyway, set it back in a `chore` PR
and close the duplicate release PR.

## 3. Dev: every merge

Dev's bundles track `main`, so a merge reaches dev a few minutes later with nothing built. Each
DAG run keeps the commit it started with, so moving a ref never mixes two versions in one run.

`build.yaml` builds the Airflow image only when `Dockerfile`, `pyproject.toml` or `uv.lock`
change. Tags can't be overwritten. How CI signs in: [`ci-gcp-auth.md`](ci-gcp-auth.md).

## 4. Release PRs (release-please)

[release-please](https://github.com/googleapis/release-please) runs on every push to `main`. For
each team folder it reads the commits since the team's last tag that changed files there (by
path, not by scope). If any is releasable, it opens or updates the team's release PR, which bumps
`teams/<team>/version.txt` and the manifest and adds to `teams/<team>/CHANGELOG.md`. Merging it
creates the tag and a GitHub release.

| File | Holds |
|---|---|
| [`release-please-config.json`](../release-please-config.json) | One package per team folder, `always-update`, and `bootstrap-sha`: commits before it are ignored |
| [`.release-please-manifest.json`](../.release-please-manifest.json) | Each team's current version |
| [`release-please.yaml`](../.github/workflows/release-please.yaml) | The workflow |

### How the version is chosen

It compares with the team's last release and takes the biggest bump since:

| Team commits since the last release | Release PR |
|---|---|
| `fix: A` | 1.0.0 → **1.0.1** |
| `fix: A`, `fix: B` | still **1.0.1**, both listed |
| …and `feat: C` | **1.1.0** |
| …and `feat!: D` | **2.0.0** |

### Several attempts before a release

A fix that doesn't work in dev never gets a version. Merge another `fix(sales): …`: it joins the
same release PR. Only merging the release PR creates a version. If a fix was wrong rather than
incomplete, `git revert` it first, so the changelog shows what was undone.

### The GitHub App

release-please needs a GitHub App token: PRs opened with the built-in `GITHUB_TOKEN` don't trigger
workflows, so release PRs would never get their required checks.

1. [Create a GitHub App](https://github.com/settings/apps/new) on your account, with the webhook
   off and these repository permissions, read and write: **Contents** (tags, changelogs),
   **Issues** (release PR labels), **Pull requests**.
2. Copy its **Client ID** and generate a private key.
3. Install it on this repository only.
4. Store both, and delete the downloaded key:

```bash
gh variable set RELEASE_APP_CLIENT_ID --body <client id>
gh secret set RELEASE_APP_PRIVATE_KEY < ~/Downloads/<app-name>.<date>.private-key.pem
rm ~/Downloads/<app-name>.<date>.private-key.pem
```

| Error in the Release run | Fix |
|---|---|
| `Not Found` or `Integration not found` | The App isn't installed on the repository |
| `A JSON web token could not be decoded` | Wrong key or Client ID: generate a new key and store it again |
| `Resource not accessible by integration` | A permission is missing; accept the change in the installation's settings |

## 5. Prod: one team at a time

A release builds nothing: the tag is the release. Promoting sales is one line in the deploy repo,
`tracking_ref: sales-v1.5.0`; moving it back is the rollback. Other teams don't move.

Each DAG shows its team's version as a tag (`v1.5.0`), read from `version.txt` in its checkout. Dev
runs `main`, which is usually ahead of the last release, so dev sets
`config.platform.version_tag: main` and shows `main` instead.

**A team's first tag** is made by hand, since prod needs something to point at:

```bash
git tag marketing-v1.0.0 origin/main && git push origin marketing-v1.0.0
```

### Shared code: pinned by each team's tag, or in the image

| Shared code | Ships in | Reaches prod |
|---|---|---|
| DAG helpers (`teams/platform/lib/`) | Every team's checkout | With each team's next release |
| Shared apps (`teams/platform/apps/common/`) | An image, its tag computed from each team's checkout | With each team's next release |
| Airflow, Cosmos, dbt (`Dockerfile`, `uv.lock`) | The Airflow image | When platform changes the image tag, for everyone |

Each team's DAG imports the helpers from its own checkout:

```python
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "teams" / "platform" / "lib"))
from dbt_team_dag import team_dag  # noqa: E402
```

So prod sales on an old tag keeps the helpers it was tested with, and platform can't push a helper
fix to everyone at once. An image upgrade, on the other hand, must work with the helpers in every
tag prod still runs.

Tags `*-v1.1.0` and older import the helpers from the image's old `plugins/` folder, which is gone.
Rolling back that far also needs an older image.

## Hotfixes and rollbacks

Trunk-based: short-lived branches, `main` always releasable, a hotfix branch only for the one case
that needs it.

| Situation | Action |
|---|---|
| Broken in prod | Roll back: move the team's `tracking_ref` to its previous tag |
| A fix is ready | `fix(<team>): …` on `main`, then merge the release PR. Released tags never change, so it's a new patch version |
| The fix needs another try | Another `fix(<team>): …`, it joins the same release PR |
| `main` has team work that can't ship yet | Revert it first, or use a hotfix branch |
| Bad data was written | Roll back, rerun, `--full-refresh` the affected incremental models |

### Rollback and app images

The old tag brings back its app images too. The DAG computes each image's tag by hashing the app
folder in its own checkout, so `sales-v1.1.0` gets the same hash, and the same image, CI pushed
when that code merged. That holds as long as:

- the image is in prod's registry: `promote.yaml` copies a release's images there;
- the registry still keeps it: its cleanup policy is the rollback window;
- on `kind`, it's loaded on the node: run `make airflow-image` in the deploy repo.

To list a tag's images:

```bash
git worktree add /tmp/sales-v1.2.0 sales-v1.2.0 && python3 /tmp/sales-v1.2.0/teams/platform/lib/app_image.py
```

### Hotfix branch (the exception)

For when sales' unreleased work on `main` must not reach prod and can't be reverted:

1. `make hotfix TAG=sales-v1.5.0` creates `hotfix/sales-1.5.x` from the tag, with `main`'s
   workflows and a release-please config listing only sales, with its fixes under **Hotfix** in
   the changelog. Push it.
2. Open a `fix(sales): …` PR into it. The checks run as on `main`; only `fix(sales)`,
   `revert(sales)` and sales' release PR are allowed.
3. Merge it, then merge the release PR release-please opens there. That creates `sales-v1.5.1`.
   Promote it as usual.
4. Cherry-pick the fix onto `main` in a normal PR, with `Release-As: 1.5.2` in its description
   if the next release would be a patch (1.5.1 is taken). Never merge the hotfix branch into `main`.

Limits: SQL and dbt fixes only (images are pushed only from `main`), no dev run, and the fix
lands twice. Set up a `hotfix/**` ruleset like `main`'s first. Keep `main` releasable to avoid it:
small PRs, new models merged with `enabled: false`, new DAGs paused.

### Data doesn't roll back

Tables and views are rebuilt on the next run. Incremental models, such as `fct_events`, keep bad
rows until run with `--full-refresh`.

### Breaking changes between teams

A renamed column in platform's staging breaks the teams that read it. Add the new column, release,
let the other teams switch in their own releases, then remove the old one.

## Known limits

- **No dbt manifest is stored.** Cosmos runs `dbt ls` on each checkout and caches it per version.
  CI runs `dbt parse` on `main` to compare with.
- **CI compares with dev, not prod.** The slim build defers to `main` and dev's `analytics_*`
  tables, not to the older releases prod runs.
- **A tag pins code, not data.** In prod, sales on an old tag reads the staging tables platform's
  current prod release builds.
- **A renamed model fails silently.** dbt doesn't drop the old table, so a team on an old tag
  keeps reading stale data. Drop it only once every team has moved.
- **Shared helpers reach a team with its next release**, while an image upgrade reaches everyone.
