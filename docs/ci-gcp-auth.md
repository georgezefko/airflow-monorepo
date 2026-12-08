# How CI signs in to GCP

CI builds the models a PR changes in BigQuery, so GitHub Actions has to sign in to GCP. Instead of
a service account key stored as a secret (our organisation blocks creating them, and they leak), we
use **Workload Identity Federation**: GCP accepts the short-lived token GitHub gives each workflow
run, from this repository only. Nothing secret is stored.

Diagram: [`diagrams/ci-gcp-auth.drawio`](diagrams/ci-gcp-auth.drawio). Commands:
[`gcp-setup.md`](gcp-setup.md).

## How it works

1. The job asks GitHub for a signed token (`permissions: id-token: write`), which names the
   repository and branch.
2. Google checks it through the `github` provider: signed by GitHub, and from
   `georgezefko/airflow-monorepo`.
3. Google exchanges it for an hour-long access token of a service account.
4. `google-github-actions/auth` writes it to a credentials file; dbt (`method: oauth`) and
   `docker login` use it.

## Two service accounts

| Service account | Who may use it | Roles |
|---|---|---|
| `ci-dbt` | Any run from this repository, including PR branches | `bigquery.user` (build and drop `ci_pr_<n>_*`), `bigquery.dataViewer` (read `analytics_*` for `--defer`) |
| `ci-build` | Runs on `main` only | `artifactregistry.writer` on the `airflow-monorepo` registries |

A PR can edit its workflow, so it must never be able to push an image that later gets deployed.
That's why pushing has its own account that only `main` can use, and the registry's tags can't be
overwritten. `ci-dbt` can't change `analytics_*` either.

## Limits

- **PRs from forks get no token**, so their `dbt-build` job is skipped.
- **Rights apply to the whole project.** `dataViewer` reads every dataset in it. Grant it on the
  `analytics_*` datasets only for tighter control.
