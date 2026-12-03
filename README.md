# airflow-monorepo

Several teams' Airflow DAGs, dbt models and apps in one repository, each team released and deployed on its own.

| Team | Released |
|---|---|
| platform | [![platform](https://img.shields.io/github/v/release/georgezefko/airflow-monorepo?filter=platform-v*&label=platform)](https://github.com/georgezefko/airflow-monorepo/releases?q=platform-v&expanded=true) |
| sales | [![sales](https://img.shields.io/github/v/release/georgezefko/airflow-monorepo?filter=sales-v*&label=sales)](https://github.com/georgezefko/airflow-monorepo/releases?q=sales-v&expanded=true) |
| marketing | [![marketing](https://img.shields.io/github/v/release/georgezefko/airflow-monorepo?filter=marketing-v*&label=marketing)](https://github.com/georgezefko/airflow-monorepo/releases?q=marketing-v&expanded=true) |

GitHub marks only one release per repository as "Latest", so the badges show each team's latest release.

## How it works

- **One `main`, one tag per team.** PRs are squash-merged into `main` with conventional titles
  (`feat(sales): …`). [release-please](https://github.com/googleapis/release-please) keeps a release
  PR open per team; merging it creates the team's tag, e.g. `sales-v1.5.0`.
- **One DAG bundle per team.** Airflow 3's `GitDagBundle` checks out this whole repository at a ref
  and reads DAGs from `teams/<team>/dags`. Dev's bundles track `main`; prod's bundles each track
  their team's tag. Promoting a team is one line in the deploy repo.
- **Code comes from git, not the image.** DAGs, dbt models (run with Cosmos), SQL and the shared
  DAG helpers come from the bundle's checkout, so a tag pins all of them. The only images are the
  Airflow image (Airflow, Cosmos, dbt) and the containerised apps, tagged by a hash of their folder.

The rest of this README is a step-by-step tutorial. The reference docs explain each part in depth:

- [How versions are made](docs/release-flow.md): PR titles, release-please, prod, hotfixes
- [What a deployment needs](docs/deployment.md): the image, app images, bundles, environment
- [How CI signs in to GCP](docs/ci-gcp-auth.md) and the [GCP setup commands](docs/gcp-setup.md)
- [Tested scenarios](docs/tested-scenarios.md): what has been tried end to end on `kind`

> This is an experimental setup. It has been tested end to end on a local `kind` cluster, not in
> production. Rollback in prod hasn't been tested yet.

## Tutorial

| Step | You'll have |
|---|---|
| [0. What you need](#0-what-you-need) | Tools and accounts |
| [1. Run it locally](#1-run-it-locally) | Airflow in Docker Compose, running dbt against BigQuery |
| [2. Set up the GitHub repository](#2-set-up-the-github-repository) | Squash merges, PR checks required |
| [3. Let CI reach GCP](#3-let-ci-reach-gcp) | Slim dbt builds on every PR, image pushes from `main` |
| [4. Set up release-please](#4-set-up-release-please) | A release PR per team, and a first tag for each |
| [5. Deploy dev and prod](#5-deploy-dev-and-prod) | Two Airflow instances on Kubernetes, managed by Argo CD |
| [6. Make a change and release it](#6-make-a-change-and-release-it) | A change in dev, then in prod for one team |
| [7. When something goes wrong](#7-when-something-goes-wrong) | Rollback, revert, hotfix |
| [8. Add a team](#8-add-a-team) | A fourth team with its own releases |

Steps 0–1 are enough to try the DAGs. Steps 2–4 set up CI/CD in your own copy. Step 5 needs the
deploy repo and a Kubernetes cluster.

### 0. What you need

- Docker, [uv](https://docs.astral.sh/uv/), `make` and `jq`
- The [`gcloud`](https://cloud.google.com/sdk/docs/install) and [`gh`](https://cli.github.com/) CLIs
- A GCP project with BigQuery for dev, and a second one for prod (step 5). The BigQuery free tier
  is enough: the models read Google's public `thelook_ecommerce` dataset.
- For step 5: the deploy repo, [data-platform-engineering](https://github.com/georgezefko/data-platform-engineering),
  which runs `kind`, Argo CD and Airflow from a DevContainer

If you fork the repository, replace its GCP and GitHub names with yours. They're in the workflows
and in `teams/platform/lib/app_image.py`:

```bash
grep -rn "project-09344e23\|147789725218\|tutorials-demo-prod\|georgezefko" \
  .github/workflows teams/platform/lib
```

### 1. Run it locally

Locally, Airflow runs in Docker Compose with one `LocalDagBundle` per team, reading the mounted
repository. Edits to DAGs and models show up without a rebuild.

**1. Sign in to GCP.** dbt uses your own Application Default Credentials, mounted into the
containers:

```bash
gcloud auth application-default login
```

**2. Create `.env`** from the example and fill in your dev project:

```bash
cp .env.example .env
```

```bash
GCP_PROJECT=your-dev-project
AIRFLOW_UID=50000
DBT_DATASET=dev_yourname   # your own datasets: dev_yourname_staging, dev_yourname_sales, …
```

Set `DBT_DATASET`. Without it, dbt builds into `analytics_*`: the same datasets dev Airflow builds
and CI's slim build reads, so a local run would overwrite them.

**3. Start Airflow, test and run:**

```bash
make up                       # build the image and start Airflow on http://localhost:8080
make test                     # the DAG tests, once per team
make run                      # unpause the DAGs and trigger platform_dbt
make run TRIGGER=sales_dbt    # or trigger another DAG
make dbt-build s=tag:sales    # run dbt build in the container
make down                     # stop, keep Airflow's metadata
```

`platform_dbt` builds the staging models, then updates the `analytics_staging_ready` asset, which
starts `sales_dbt` and `marketing_dbt`. `make help` lists every command.

The app DAGs (`sales_to_postgres`, `marketing_to_postgres`) run pods, so they only run on
Kubernetes (step 5).

### 2. Set up the GitHub repository

The release flow relies on every commit on `main` being one reviewed PR with a conventional title.

**Settings → General → Pull Requests:**

- Allow squash merging only, with the default message "Pull request title and description"
- Turn on "Automatically delete head branches"

**Settings → Rules → Rulesets**, a ruleset for `main`:

- Require a pull request before merging, with squash as the only merge method
- Require status checks: `checks` and `pr-title`
- Turn on "Require branches to be up to date before merging"

The up-to-date rule catches two PRs that pass on their own and break together, at the cost of a
rebase and a CI run each time `main` moves. Why: [Conflicts between
PRs](docs/release-flow.md#conflicts-between-prs).

**PR titles.** The `pr-title` check accepts `type(scope): description`, for example:

```
feat(sales): add daily_revenue            → minor release of sales
fix(marketing): count each event once     → patch release of marketing
feat(platform)!: rename stg_orders.id     → major release of platform
ci: build only the teams that changed     → no release
```

Keep a PR to one team's folder. release-please assigns a commit to a team by the files it
changes, not by its scope, so a PR touching two folders appears in both changelogs. The full list
of types: [PR titles](docs/release-flow.md#1-pr-titles).

### 3. Let CI reach GCP

CI signs in to GCP with Workload Identity Federation: no key is stored in GitHub. Two service
accounts keep the rights apart:

| Service account | Used by | Can do |
|---|---|---|
| `ci-dbt` | PR checks, on any branch | Build in `ci_pr_<n>_*` datasets, read `analytics_*` |
| `ci-build` | Image builds, on `main` only | Push to the `airflow-monorepo` registry |

Run the commands in [GCP setup](docs/gcp-setup.md) once, as a project owner: the identity pool
and provider, both service accounts, and the registry with immutable tags. For prod, create the
same registry in the prod project and give `ci-build` `roles/artifactregistry.writer` on it.

Then check that each workflow works:

| Workflow | Runs on | Does |
|---|---|---|
| `pr.yaml` | Every PR | `dbt parse`, DAG tests, then `dbt build -s state:modified+ --defer` into `ci_pr_<n>_*` |
| `pr-cleanup.yaml` | PR closed | Drops the PR's `ci_pr_<n>_*` datasets |
| `apps.yaml` | PRs and `main` | PRs: builds changed app images. `main`: pushes new tags to dev's registry |
| `build.yaml` | `main`, when `Dockerfile`, `pyproject.toml` or `uv.lock` change | Builds `airflow:<airflow version>-<sha>`, pushes to both registries |

Open a PR that changes a model, for example a column in `teams/sales/dbt/marts/daily_orders.sql`.
The `dbt-build` job should create `ci_pr_<n>_sales` in your dev project, and the dataset should
disappear when you close the PR:

```bash
bq ls --project_id=$GCP_PROJECT | grep ci_pr_
```

PRs from forks get no GCP token, so their `dbt-build` job is skipped.

### 4. Set up release-please

**1. Create a GitHub App.** release-please can't use the built-in `GITHUB_TOKEN`: PRs it opens
with that token don't trigger workflows, so release PRs would never get their required checks.
Follow [The GitHub App](docs/release-flow.md#the-github-app) to create the App (Contents, Issues
and Pull requests: read and write), install it on the repository, and store its credentials:

```bash
gh variable set RELEASE_APP_CLIENT_ID --body <client id>
gh secret set RELEASE_APP_PRIVATE_KEY < ~/Downloads/<app-name>.<date>.private-key.pem
rm ~/Downloads/<app-name>.<date>.private-key.pem
```

**2. Check the config.** [`release-please-config.json`](release-please-config.json) has one
package per team folder. In a fork, set `bootstrap-sha` to your first commit with conventional
titles, and reset [`.release-please-manifest.json`](.release-please-manifest.json) to `1.0.0` for
every team. Keep `"always-update": true`: it rebuilds every open release PR from `main` on each
push, so you never update one by hand.

**3. Tag each team once by hand.** A team that has never merged a release PR has no tag for prod
to point at:

```bash
for team in platform sales marketing; do
  git tag "$team-v1.0.0" origin/main
done
git push origin --tags
```

After that, release-please creates every tag.

**4. Check it.** Merge a PR with a non-releasable title, such as `ci: …`, and watch the Release
workflow:

```bash
gh run watch $(gh run list --workflow release-please.yaml --limit 1 --json databaseId -q '.[0].databaseId')
```

It should pass and open no release PR. A `feat(sales): …` merge should open
`chore(sales): release 1.1.0`.

### 5. Deploy dev and prod

This repository produces code and images. The deploy repo,
[data-platform-engineering](https://github.com/georgezefko/data-platform-engineering), runs a
`kind` cluster with Argo CD, and deploys Airflow dev and prod from the official Helm chart:

| What | Where in the deploy repo |
|---|---|
| Argo CD apps | `argo/apps/airflow-dev-application.yaml`, `argo/apps/airflow-prod-application.yaml` |
| Values for both environments | `apps/airflow-helm/common/values.yaml` |
| Image tag, environment, DAG bundles | `apps/airflow-helm/dev/values.yaml`, `apps/airflow-helm/prod/values.yaml` |

Its [Airflow deployment tutorial](https://github.com/georgezefko/data-platform-engineering/blob/main/tutorials/06-airflow-deployment.md)
has the full steps. In short, from its DevContainer:

```bash
make up                                          # kind, Argo CD and the platform
gcloud auth login                                # lets Docker pull from Artifact Registry
gcloud auth application-default login            # the credentials dbt uses in the cluster
make airflow-image                               # load every image tag in the values into kind
make airflow-secrets                             # credentials and Airflow keys, in dev and prod
make argo-bootstrap APPS="postgres airflow-dev airflow-prod"
make airflow-ui ENV=dev                          # http://127.0.0.1:8081 (prod: ENV=prod, :8082)
```

What this repository needs from a deployment is in [What a deployment needs](docs/deployment.md).
The parts that matter for this flow:

**DAG bundles.** One `GitDagBundle` per team, named after its folder, under
`dagProcessor.dagBundleConfigList`. Dev and prod differ only in `tracking_ref`:

```yaml
# dev
- name: sales
  classpath: airflow.providers.git.bundles.git.GitDagBundle
  kwargs: {repo_url: "https://github.com/georgezefko/airflow-monorepo.git", tracking_ref: main, subdir: teams/sales/dags}

# prod
- name: sales
  classpath: airflow.providers.git.bundles.git.GitDagBundle
  kwargs: {repo_url: "https://github.com/georgezefko/airflow-monorepo.git", tracking_ref: sales-v1.0.0, subdir: teams/sales/dags}
```

Add the same entry for `platform` and `marketing`. A private repository also needs a git
connection (`git_conn_id`) with a read-only token.

**Environment, in each environment's values file:**

| Variable | Dev | Prod |
|---|---|---|
| `GCP_PROJECT` | The dev project | The prod project |
| `APPS_REGISTRY` | Unset (dev's registry) | `us-central1-docker.pkg.dev/<prod project>/airflow-monorepo` |
| `config.platform.version_tag` | `main` | Unset: DAGs show the team's version |

Each environment is its own GCP project with the same dataset names, so dev never touches prod's
tables. App pods also need a bucket for files between steps, a Postgres secret, and, on `kind`,
the credentials secret: see [What app pods need](docs/deployment.md#what-app-pods-need-from-each-environment).

**Images.** Every Airflow component runs the same image, `airflow:<airflow version>-<sha>`. Set
its tag in dev's values, and in prod's once it has run in dev. On `kind`, run `make airflow-image`
in the deploy repo after each change to an image tag or a `tracking_ref`: it loads the Airflow
image and the app images of every ref in the values. GKE pulls them from Artifact Registry.

**Check it.** Open both Airflow UIs. Every DAG has a version tag: `main` in dev, `v1.0.0` in prod.

### 6. Make a change and release it

**1. Open a PR** titled `feat(sales): add weekly_revenue`, changing only `teams/sales/`. The PR
checks build the changed models and everything downstream into `ci_pr_<n>_sales`.

**2. Squash-merge it.** A few minutes later dev's `sales_dbt` has the change, with nothing built
or deployed. If the PR changed an app, `apps.yaml` pushes its new image to dev's registry.

**3. Test it in dev.** If it needs another fix, merge `fix(sales): …`. It joins the same release
PR, and nothing gets a version yet.

**4. Merge the release PR** when the team is ready. release-please opened
`chore(sales): release 1.1.0`, listing every sales change since the last release. Merging it:

- creates the tag `sales-v1.1.0` and its GitHub release;
- updates `teams/sales/version.txt`, `teams/sales/CHANGELOG.md` and the manifest;
- runs `promote.yaml`, which copies the tag's app images from dev's registry to prod's.

**5. Promote it.** Open a PR in the deploy repo that changes one line in
`apps/airflow-helm/prod/values.yaml`:

```yaml
tracking_ref: sales-v1.1.0   # was sales-v1.0.0
```

On `kind`, run `make airflow-image` in the deploy repo after the merge, so the release's app
images are on the node. After Argo CD syncs, prod's sales DAGs show `v1.1.0`. Platform and marketing don't move. The
tables change on prod's next `sales_dbt` run, not at promotion.

Other teams' unreleased work on `main` never ships with a sales release: the release contains
only `teams/sales/`, and prod pins each team separately.

### 7. When something goes wrong

**Roll back first.** Point the team's `tracking_ref` in prod back to its previous tag. Nothing is
built, and the old tag also brings back its app images, as long as the registry still keeps them.
Data doesn't roll back: tables are rebuilt on the next run, but incremental models keep bad rows
until you run them with `--full-refresh`.

**Fix forward on `main`.** Merge `fix(<team>): …` and release it as usual. A released tag never
changes, so the fix gets a new version, e.g. `sales-v1.1.1`.

**Unready work in the way.** A release contains every change in the team's folder since the last
release, and release-please can't leave one out. Revert the unready work first, with a PR titled
`revert(<team>): …`. The release PR still lists the reverted feature and keeps its minor bump, so
set the version in the fix PR's description:

```
Release-As: 1.4.1
```

Squash merges use the description as the commit body, so release-please reads it from `main`.
Nothing checks the number: review it. The work comes back later by reverting the revert.

**Hotfix branch, the exception.** When the unready work can't be reverted:

```bash
make hotfix TAG=marketing-v1.4.1     # creates hotfix/marketing-1.4.x from the tag prod runs
git push -u origin hotfix/marketing-1.4.x
```

Open the fix PR into that branch, merge it, then merge the release PR release-please opens there.
Promote the new tag as usual, and cherry-pick the fix onto `main` in a normal PR. A hotfix can't
change an app, and it never runs in dev. Set up a ruleset for `hotfix/**` like `main`'s first.
Full steps: [Hotfix branch](docs/release-flow.md#hotfix-branch-the-exception).

### 8. Add a team

1. Create `teams/<team>/dags/` and `teams/<team>/dbt/`, and a `teams/<team>/version.txt` with
   `1.0.0`.
2. Add `teams/<team>/dbt` to `model-paths` in [`dbt_project.yml`](dbt_project.yml).
3. Add the team to `packages` in [`release-please-config.json`](release-please-config.json) and
   to [`.release-please-manifest.json`](.release-please-manifest.json).
4. Add the team to the scope list in [`pr-title.yaml`](.github/workflows/pr-title.yaml).
5. Add a `LocalDagBundle` in [`docker-compose.yaml`](docker-compose.yaml), and a `GitDagBundle` in
   each environment's values in the deploy repo.
6. After the PR merges, tag the team once: `git tag <team>-v1.0.0 origin/main`.

The team's DAG runs only its own models, into `analytics_<team>`.

## Known limits

- **CI compares with dev, not prod.** The slim build defers to `main` and dev's tables, not to the
  older releases prod runs.
- **A tag pins code, not data.** Within an environment, teams share tables. A breaking change in
  staging, like a renamed column, goes out in steps: add the new column, release, let the other
  teams switch, then remove the old one.
- **Renamed models fail silently.** dbt doesn't drop the old table, so a team on an old tag keeps
  reading it.
- **Shared helpers reach a team with its next release.** An Airflow or Cosmos upgrade in the image
  must keep working with the helpers in every tag prod still runs.
- **Promotions are manual PRs** in the deploy repo.

More in [Known limits](docs/release-flow.md#known-limits).
