# Tutorial

The whole setup in your own copy: CI, releases, and deploying dev and prod. To just try the DAGs,
the [Quickstart](../README.md#quickstart) is enough.

| Step | You'll have |
|---|---|
| [0. What you need](#0-what-you-need) | Tools and accounts |
| [1. Run it locally](#1-run-it-locally) | Airflow in Docker Compose, running dbt against BigQuery |
| [2. Set up the GitHub repository](#2-set-up-the-github-repository) | Squash merges, PR checks required |
| [3. Let CI reach GCP](#3-let-ci-reach-gcp) | Slim dbt builds on every PR, image pushes from `main` |
| [4. Set up release-please](#4-set-up-release-please) | A release PR per team, and a first tag for each |
| [5. Deploy dev and prod](#5-deploy-dev-and-prod) | Two Airflow instances on `kind`, managed by Argo CD |
| [6. Make a change and release it](#6-make-a-change-and-release-it) | A change in dev, then in prod for one team |
| [7. When something goes wrong](#7-when-something-goes-wrong) | Rollback, revert, hotfix |
| [8. Add a team](#8-add-a-team) | A fourth team with its own releases |

## 0. What you need

- Docker, [uv](https://docs.astral.sh/uv/), `make`, `jq`, and the
  [`gcloud`](https://cloud.google.com/sdk/docs/install) and [`gh`](https://cli.github.com/) CLIs
- Two GCP projects, dev and prod. No account yet? [Create one](gcp-setup.md#0-a-gcp-account-and-projects).
- For step 5, the deploy repo [data-platform-engineering](https://github.com/georgezefko/data-platform-engineering),
  which runs `kind`, Argo CD and Airflow from a DevContainer

In a fork, replace this repository's GCP and GitHub names with yours:

```bash
grep -rn "project-09344e23\|147789725218\|tutorials-demo-prod\|georgezefko" \
  .github/workflows teams/platform/lib
```

## 1. Run it locally

Airflow runs in Docker Compose, with one `LocalDagBundle` per team reading the mounted repository,
so edits show up without a rebuild.

```bash
gcloud auth application-default login   # dbt uses your own credentials
cp .env.example .env                    # set GCP_PROJECT and DBT_DATASET
```

Set `DBT_DATASET` to your own name (`dev_yourname`), or dbt builds into `analytics_*`, the
datasets dev Airflow builds and CI reads.

```bash
make up                       # build and start Airflow on http://localhost:8080
make test                     # the DAG tests
make run                      # unpause the DAGs and trigger platform_dbt
make run TRIGGER=sales_dbt    # or another DAG
make down                     # stop, keep Airflow's metadata
```

`platform_dbt` builds staging, then updates an asset that starts `sales_dbt` and `marketing_dbt`.
The app DAGs run pods, so they only run on Kubernetes (step 5).

## 2. Set up the GitHub repository

**Settings → General → Pull Requests:** squash merging only, with "Pull request title and
description" as the default message, and "Automatically delete head branches" on.

**Settings → Rules → Rulesets**, for `main`: require a pull request (squash only), the `checks`
and `pr-title` status checks, and up-to-date branches.

PR titles are `type(scope): description`, with the team folder as scope:

```
feat(sales): add daily_revenue            → minor release of sales
fix(marketing): count each event once     → patch release of marketing
feat(platform)!: rename stg_orders.id     → major release of platform
ci: build only the teams that changed     → no release
```

Why each setting: [Release flow](release-flow.md#1-pr-titles).

## 3. Let CI reach GCP

Run sections 1–4 of [GCP setup](gcp-setup.md) once, as project owner. They let GitHub Actions sign
in without a key, and create the registries and buckets.

| Workflow | Runs on | Does |
|---|---|---|
| `pr.yaml` | Every PR | `dbt parse`, DAG tests, then the changed models and everything downstream into `ci_pr_<n>_*` |
| `pr-cleanup.yaml` | PR closed | Drops the PR's datasets |
| `apps.yaml` | PRs and `main` | Builds changed app images; on `main`, pushes them to dev's registry |
| `build.yaml` | `main`, when `Dockerfile`, `pyproject.toml` or `uv.lock` change | Builds the Airflow image, pushes it to both registries |

**Check it:** open a PR that changes a model, e.g. `teams/sales/dbt/marts/daily_orders.sql`. A
`ci_pr_<n>_sales` dataset should appear, and disappear when you close the PR:

```bash
bq ls --project_id=$GCP_PROJECT | grep ci_pr_
```

## 4. Set up release-please

1. **Create a GitHub App** and store its credentials, as in [The GitHub App](release-flow.md#the-github-app).
2. **In a fork**, set `bootstrap-sha` in [`release-please-config.json`](../release-please-config.json)
   to your first conventional commit, and reset every team to `1.0.0` in
   [`.release-please-manifest.json`](../.release-please-manifest.json).
3. **Tag each team once**, so prod has something to point at:

```bash
for team in platform sales marketing; do git tag "$team-v1.0.0" origin/main; done
git push origin --tags
```

**Check it:** merge a `ci: …` PR; the Release workflow should pass and open nothing. A
`feat(sales): …` merge should open `chore(sales): release 1.1.0`.

## 5. Deploy dev and prod

The deploy repo runs a `kind` cluster with Argo CD and deploys Airflow dev and prod from the
official Helm chart. Its [Airflow deployment tutorial](https://github.com/georgezefko/data-platform-engineering/blob/main/tutorials/06-airflow-deployment.md)
has the full steps. From its DevContainer:

```bash
make up                                          # kind, Argo CD and the platform
gcloud auth login                                # lets Docker pull from Artifact Registry
gcloud auth application-default login            # dbt's credentials in the cluster
make airflow-image                               # load the images in the values into kind
make airflow-secrets                             # credentials and Airflow keys
make argo-bootstrap APPS="postgres airflow-dev airflow-prod"
make airflow-ui ENV=dev                          # http://127.0.0.1:8081 (prod: ENV=prod, :8082)
```

Each team is a `GitDagBundle`. Dev and prod differ only in `tracking_ref`:

```yaml
- name: sales
  classpath: airflow.providers.git.bundles.git.GitDagBundle
  kwargs: {repo_url: "https://github.com/georgezefko/airflow-monorepo.git", tracking_ref: main, subdir: teams/sales/dags}
  # prod: tracking_ref: sales-v1.0.0
```

The environment variables, secrets and buckets each environment needs are in
[What a deployment needs](deployment.md).

**Check it:** both UIs show every DAG, tagged `main` in dev and `v1.0.0` in prod.

## 6. Make a change and release it

1. **Open a PR** titled `feat(sales): add weekly_revenue`, changing only `teams/sales/`.
2. **Squash-merge it.** Dev's `sales_dbt` has it a few minutes later. A changed app is pushed to
   dev's registry.
3. **Fix it if needed** with `fix(sales): …`. It joins the same release PR.
4. **Merge the release PR**, `chore(sales): release 1.1.0`. That creates `sales-v1.1.0`, updates
   the changelog, and copies the release's app images to prod's registry.
5. **Promote it** with a PR in the deploy repo, in `apps/airflow-helm/prod/values.yaml`:

```yaml
tracking_ref: sales-v1.1.0   # was sales-v1.0.0
```

On `kind`, run `make airflow-image` after the merge. Prod's sales DAGs then show `v1.1.0`, and the
other teams don't move.

## 7. When something goes wrong

- **Roll back first:** point the team's `tracking_ref` back to its previous tag. Its app images
  come back too. Data doesn't: run incremental models with `--full-refresh`.
- **Fix forward:** merge `fix(<team>): …` and release it as a new patch version.
- **Unready work in the way:** revert it with `revert(<team>): …`, and put `Release-As: 1.4.1` in
  the fix PR's description to keep the release a patch.
- **Can't revert it:** a hotfix branch, `make hotfix TAG=<team>-v<version>`.

Details: [Hotfixes and rollbacks](release-flow.md#hotfixes-and-rollbacks).

## 8. Add a team

1. Create `teams/<team>/dags/`, `teams/<team>/dbt/`, and `teams/<team>/version.txt` with `1.0.0`.
2. Add `teams/<team>/dbt` to `model-paths` in [`dbt_project.yml`](../dbt_project.yml).
3. Add the team to [`release-please-config.json`](../release-please-config.json),
   [`.release-please-manifest.json`](../.release-please-manifest.json) and the scopes in
   [`pr-title.yaml`](../.github/workflows/pr-title.yaml).
4. Add a `LocalDagBundle` in [`docker-compose.yaml`](../docker-compose.yaml), and a `GitDagBundle`
   per environment in the deploy repo.
5. After it merges, tag it once: `git tag <team>-v1.0.0 origin/main`.
