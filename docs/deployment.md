# What a deployment needs from this repo

This repo produces code and images; the deploy repo
([data-platform-engineering](https://github.com/georgezefko/data-platform-engineering)) runs them
with Helm and Argo CD. This page is the contract between the two.

## The image

| | |
|---|---|
| Image | `us-central1-docker.pkg.dev/<project>/airflow-monorepo/airflow:<airflow version>-<short sha>`, e.g. `airflow:3.3.2-385e98c`, pushed to dev's and prod's registry |
| Built by | [`build.yaml`](../.github/workflows/build.yaml), when `Dockerfile`, `.dockerignore`, `pyproject.toml` or `uv.lock` change on `main` |
| Contains | Airflow, Cosmos, and the dbt CLI pinned by `uv.lock` (`/home/airflow/dbt-venv/bin/dbt`). No team code: it comes from the DAG bundles |

Every Airflow component and task pod runs this image. Tags are never overwritten.

On `kind`, load images into the cluster (`make airflow-image` in the deploy repo) instead of
pulling: a registry token lasts an hour, so a pull secret breaks when a pod restarts. GKE pulls
directly with Workload Identity.

## App images

Each folder with a `Dockerfile` under `teams/<team>/apps/` is one image, run by a DAG as a pod.

| | |
|---|---|
| Image | `…/airflow-monorepo/<team>/<path>:<hash>`, e.g. `…/platform/common/bq-extract:0226adca3b6a`. DAGs take the registry from `APPS_REGISTRY` |
| Tag | A hash of the app folder ([`app_image.py`](../teams/platform/lib/app_image.py)): same code, same tag |
| Built by | [`apps.yaml`](../.github/workflows/apps.yaml): PRs check that apps build, `main` pushes new tags to dev's registry. A team release copies its images to prod's ([`promote.yaml`](../.github/workflows/promote.yaml)) |
| List them | `python3 teams/platform/lib/app_image.py` |

The DAG computes the tag from its own checkout, so a team on an old tag runs that tag's images.
PRs can't push images; to try an app on `kind` before merging, build it locally and `kind load` it.

| App | Does | Arguments |
|---|---|---|
| `common/bq-extract` | Runs a BigQuery query, writes parquet | `--sql`, `--out` (gs:// or a path). Env: `GCP_PROJECT` |
| `common/pg-load` | Replaces a Postgres table's rows with parquet, in one transaction. Creates the database if missing, then runs `--ddl` | `--in`, `--table schema.table`, `--ddl`. Env: `PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`, `PGDATABASE` |

The query and DDL come from the team's DAG, so changing them is a team release with no image build.

### What app pods need from each environment

DAGs run apps with [`app_task`](../teams/platform/lib/app_task.py), one `KubernetesPodOperator`
each, in Airflow's namespace.

| What | Value | Why |
|---|---|---|
| Bucket | `gs://<project>-airflow-data`, files deleted after 7 days ([GCP setup](gcp-setup.md#4-dev-and-prod-buckets-and-the-prod-registry)) | Each step is its own pod: extract writes parquet, transform and load read it |
| `config.apps.data_folder` | `gs://<project>-airflow-data/dev` (`/prod` in prod) | Each run writes to `<data_folder>/<dag_id>/<run_id>/` |
| Secret `analytics-postgres` | `PGHOST`, `PGUSER`, `PGPASSWORD`, `PGDATABASE` | For `pg-load` |
| Secret `airflow-gcp-adc` | The credentials Airflow already mounts | `kind` only |

```bash
kubectl create secret generic analytics-postgres -n develop \
  --from-literal=PGHOST=postgres.develop.svc.cluster.local --from-literal=PGUSER=postgres \
  --from-literal=PGPASSWORD=postgres --from-literal=PGDATABASE=analytics_dev
```

In prod: namespace `prod`, `PGDATABASE=analytics_prod`.

## DAG bundles

One `GitDagBundle` per team, in `config.dag_processor.dag_bundle_config_list`:

```json
[
  {"name": "platform", "classpath": "airflow.providers.git.bundles.git.GitDagBundle",
   "kwargs": {"repo_url": "https://github.com/georgezefko/airflow-monorepo.git",
              "tracking_ref": "main", "subdir": "teams/platform/dags"}},
  {"name": "sales", "...": "same, with teams/sales/dags"},
  {"name": "marketing", "...": "same, with teams/marketing/dags"}
]
```

- `name` must be the team folder name.
- `tracking_ref` is `main` in dev and the team's tag in prod, e.g. `sales-v1.0.1`.
- The bundle checks out the whole repository; `subdir` only says where the DAG files are.
- A private repository needs a git connection (`git_conn_id`) with a read-only token.

## Environment

Set in each environment's values file (Helm replaces `env` lists instead of merging them):

| Variable | Value |
|---|---|
| `GCP_PROJECT` | The environment's project. Needed by `profiles.yml`, also while DAGs are parsed: bundles have no `.env` |
| `GOOGLE_APPLICATION_CREDENTIALS` | Path of the mounted credentials file, `kind` only |
| `APPS_REGISTRY` | Prod's app registry, e.g. `us-central1-docker.pkg.dev/tutorials-demo-prod/airflow-monorepo`. Unset in dev |

In dev only, `config.platform.version_tag: main`, so DAGs show `main` instead of the last
release's version.

Datasets have the same names in every environment (`analytics_staging`, `analytics_sales`, …):
each environment is its own GCP project.

## BigQuery credentials

On `kind`, a Secret holds your Application Default Credentials (`gcloud auth
application-default login`), mounted into every pod, with `GOOGLE_APPLICATION_CREDENTIALS`
pointing at it. On GKE, Workload Identity binds Airflow's service account to a GCP one. dbt's
`method: oauth` picks up either.

## Task logs

Task pods are deleted when they finish, so without remote logging the UI can't show their logs.
Send them to the logs bucket ([GCP setup](gcp-setup.md#4-dev-and-prod-buckets-and-the-prod-registry)),
one folder per environment:

```yaml
config:
  logging:
    remote_logging: "True"
    remote_base_log_folder: gs://<project>-airflow-logs/dev   # /prod in prod
```

No connection is needed: the GCS handler uses the same credentials as dbt. Changing the config
restarts every component, and on `kind` a few failed startup probes are normal.

## What changes per release

| Event | Change in the deploy repo |
|---|---|
| Merge to `main` | Nothing: dev tracks `main`. On `kind`, `make airflow-image` if an app changed |
| New Airflow image | Dev's image tag, then prod's |
| A team releases, e.g. `sales-v1.0.2` | Prod: that team's `tracking_ref` |
| Rollback | Prod: the team's `tracking_ref` → its previous tag |
