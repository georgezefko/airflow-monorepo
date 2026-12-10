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

## Quickstart

> For now the Quickstart needs a GCP account, since dbt runs against BigQuery. A local-only
> setup is planned.

You need Docker, `make`, the [`gcloud`](https://cloud.google.com/sdk/docs/install) CLI and a GCP
project with BigQuery. No account yet? [Create one](docs/gcp-setup.md#0-a-gcp-account-and-projects):
the free trial is enough.

```bash
gcloud auth application-default login   # dbt uses your own credentials
cp .env.example .env                    # set GCP_PROJECT and DBT_DATASET
make up                                 # Airflow on http://localhost:8080
make run                                # trigger platform_dbt; sales and marketing follow
```

Set `DBT_DATASET` to your own name, or a local run overwrites the `analytics_*` datasets dev and
CI use. `make help` lists the other commands.

## Docs

- [Tutorial](docs/tutorial.md): the whole setup in your own copy, from CI to dev and prod
- [How versions are made](docs/release-flow.md): PR titles, release-please, prod, hotfixes, known limits
- [What a deployment needs](docs/deployment.md): the image, app images, bundles, environment
- [How CI signs in to GCP](docs/ci-gcp-auth.md) and the [GCP setup commands](docs/gcp-setup.md)
- [Tested scenarios](docs/tested-scenarios.md): what has been tried end to end on `kind`

> This is an experimental setup. It has been tested end to end on a local `kind` cluster, not in
> production.
