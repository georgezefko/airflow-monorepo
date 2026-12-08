# GCP setup

Every GCP command this project needs. Section 0 is all the [Quickstart](../README.md#quickstart)
needs. Sections 1–3 let CI use GCP without a key ([how it works](ci-gcp-auth.md)). Section 4 is
for deploying dev and prod.

## 0. A GCP account and projects

1. **Sign up** at [cloud.google.com/free](https://cloud.google.com/free). New accounts get a free
   trial credit. A card is needed to verify you, but nothing is charged unless you upgrade to a
   paid account. This project stays well inside the trial: the models read Google's public
   `thelook_ecommerce` dataset.
2. **Install [`gcloud`](https://cloud.google.com/sdk/docs/install)** (it includes `bq`) and sign in:

```bash
gcloud init
```

3. **Create a project and link it to your billing account.** Billing is needed for the buckets and
   registries, and for the BigQuery DML the incremental models use, which the no-card BigQuery
   sandbox doesn't allow.

```bash
gcloud projects create my-airflow-dev               # IDs are global: pick one nobody has
gcloud billing accounts list                        # copy the ACCOUNT_ID
gcloud billing projects link my-airflow-dev --billing-account <ACCOUNT_ID>
gcloud config set project my-airflow-dev
```

4. **Check BigQuery works:**

```bash
bq query --use_legacy_sql=false \
  'select count(*) from `bigquery-public-data.thelook_ecommerce.orders`'
```

For step 5 of the tutorial, create a second project for prod the same way.

## Variables

The sections below use these. Replace them with your own.

```bash
P=project-09344e23-c1cd-49df-a40
PN=147789725218                       # gcloud projects describe $P --format='value(projectNumber)'
REPO=georgezefko/airflow-monorepo
REGION=us-central1
POOL=projects/$PN/locations/global/workloadIdentityPools/github
```

## 1. Trust GitHub (pool and provider)

```bash
gcloud services enable iamcredentials.googleapis.com sts.googleapis.com --project $P

gcloud iam workload-identity-pools create github --location global --project $P
gcloud iam workload-identity-pools providers create-oidc github \
  --location global --workload-identity-pool github --project $P \
  --issuer-uri https://token.actions.githubusercontent.com \
  --attribute-mapping "google.subject=assertion.sub,attribute.repository=assertion.repository" \
  --attribute-condition "assertion.repository=='$REPO'"
```

Without `--attribute-condition`, any GitHub repository could sign in.

## 2. `ci-dbt`: dbt builds for PRs

```bash
SA=ci-dbt@$P.iam.gserviceaccount.com

gcloud iam service-accounts create ci-dbt --project $P --display-name "CI dbt builds"

gcloud projects add-iam-policy-binding $P --member serviceAccount:$SA --role roles/bigquery.user
gcloud projects add-iam-policy-binding $P --member serviceAccount:$SA --role roles/bigquery.dataViewer

# Any run from this repository, on any branch
gcloud iam service-accounts add-iam-policy-binding $SA --project $P \
  --role roles/iam.workloadIdentityUser \
  --member "principalSet://iam.googleapis.com/$POOL/attribute.repository/$REPO"
```

## 3. `ci-build`: images from `main`

```bash
SA=ci-build@$P.iam.gserviceaccount.com

gcloud services enable artifactregistry.googleapis.com --project $P

gcloud artifacts repositories create airflow-monorepo --project $P --location $REGION \
  --repository-format docker --immutable-tags

gcloud iam service-accounts create ci-build --project $P --display-name "CI image builds"

gcloud artifacts repositories add-iam-policy-binding airflow-monorepo --project $P --location $REGION \
  --member serviceAccount:$SA --role roles/artifactregistry.writer

# The subject GitHub puts in this repository's tokens, e.g. repo:georgezefko@46191927/airflow-monorepo@1443457357
SUB_PREFIX=$(gh api repos/$REPO/actions/oidc/customization/sub -q .sub_claim_prefix)

# Only runs on main. Keep the braces: in zsh, "$SUB_PREFIX:ref" applies the :r modifier
gcloud iam service-accounts add-iam-policy-binding $SA --project $P \
  --role roles/iam.workloadIdentityUser \
  --member "principal://iam.googleapis.com/$POOL/subject/${SUB_PREFIX}:ref:refs/heads/main"
```

`ci-dbt` matches every run from the repository (`principalSet://…/attribute.repository/…`);
`ci-build` matches exactly one subject, runs on `main` (`principal://…/subject/…`).

Read the subject prefix from the API: the repository uses GitHub's immutable subject, which
includes the owner and repository IDs, so a binding with the plain name fails with `Permission
'iam.serviceAccounts.getAccessToken' denied`. If `build.yaml` ever sets `environment:`, the subject
ends in `:environment:<name>` instead, and this binding must change.

## 4. Dev and prod: buckets and the prod registry

Each environment is its own project, with two buckets: `-airflow-logs` for task logs (30 days)
and `-airflow-data` for files between app pods (7 days). Prod also gets its own registry, which
`ci-build` pushes to.

```bash
DEV=$P
PROD=tutorials-demo-prod

for p in $DEV $PROD; do
  gcloud services enable bigquery.googleapis.com storage.googleapis.com artifactregistry.googleapis.com --project $p
  for b in logs:30 data:7; do
    name=${b%%:*} days=${b##*:}
    gcloud storage buckets create gs://$p-airflow-$name --project=$p --location=US --uniform-bucket-level-access
    echo "{\"rule\":[{\"action\":{\"type\":\"Delete\"},\"condition\":{\"age\":$days}}]}" > /tmp/lifecycle.json
    gcloud storage buckets update gs://$p-airflow-$name --lifecycle-file=/tmp/lifecycle.json
  done
done

gcloud artifacts repositories create airflow-monorepo --project $PROD --location $REGION \
  --repository-format docker --immutable-tags
gcloud artifacts repositories add-iam-policy-binding airflow-monorepo --project $PROD --location $REGION \
  --member serviceAccount:ci-build@$DEV.iam.gserviceaccount.com --role roles/artifactregistry.writer
```

On `kind`, the cluster uses your own credentials, so your account needs access to both projects.
As their owner you have it.

## Checking the setup

```bash
# Provider: ACTIVE, with the repository condition
gcloud iam workload-identity-pools providers describe github \
  --location global --workload-identity-pool github --project $P \
  --format='yaml(state,attributeCondition)'

# Who may act as each service account
for sa in ci-dbt ci-build; do
  gcloud iam service-accounts get-iam-policy $sa@$P.iam.gserviceaccount.com --project $P \
    --format='value(bindings.role,bindings.members)'
done

# Project roles (ci-dbt: bigquery.user and dataViewer; ci-build: none)
gcloud projects get-iam-policy $P --flatten='bindings[].members' \
  --filter='bindings.members:ci-' --format='table(bindings.members,bindings.role)'

# Images pushed so far
gcloud artifacts docker images list $REGION-docker.pkg.dev/$P/airflow-monorepo --include-tags
```

The workflows use these with `google-github-actions/auth`, given the provider path and a service
account email. Neither is a secret.
