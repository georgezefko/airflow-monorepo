# Tested scenarios

The release flow from [`release-flow.md`](release-flow.md), tried end to end on `kind`. Dev's
bundles track `main`, and prod's bundles track team tags. Each DAG shows its team version as a tag
(`v1.1.0`), which is how each result was checked in the UI.

| # | Scenario | PRs | Result |
|---|---|---|---|
| 1 | Shared code ships in the image | #17 | New image, no tag moved |
| 2 | A team's first tag, by hand | none | `platform-v1.0.0`, `marketing-v1.0.0` |
| 3 | One team releases | #18, #20 | Prod sales on `sales-v1.1.0`, others unchanged |
| 4 | A change outside `teams/` | #19 | No release PR |
| 5 | Merged but not released | #21, #22 | Dev has it, prod doesn't, until the release |
| 6 | Two changes in one release | #23, #25, #24 | One release PR, 1.1.0, both changes |
| 7 | Up-to-date branches required | #25, #26 | Second PR blocked until updated |
| 8 | Spike: shared code imported from each bundle's own checkout | none (branch `spike/platform-lib`) | Each bundle got its own ref's version |
| 9 | An app DAG in dev: images by content hash | #28, #30 | Only changed apps pushed; kind needs the app images loaded |
| 10 | Two release PRs merged one after the other | #31, #29, #33, #36, #37 | Hand-merged manifest broke a release; `always-update` prevents it |
| 11 | Two teams change dbt and apps in parallel | #46, #47, #49, #48 | Each PR built only its team; both released 1.4.0 on their own |
| 12 | A fix joins an open release PR | #50, #48 | Still 1.4.0, now with Bug Fixes |
| 13 | Revert unready work before a release | #51, #53, #54, #52 | Feature and revert both listed; `Release-As` made it 1.4.1 |
| 14 | Hotfix branch from a tag | #55, #56, #57, #58 | `marketing-v1.4.2` from `hotfix/marketing-1.4.x`, `main`'s work left out |
| 15 | Back-port a hotfix to `main` | #59, #60 | `marketing-v1.4.3` from `main`, not the taken 1.4.2 |

## 1. Shared code ships in the image

- **Change:** `feat: show team version as a DAG tag` (#17) changed `plugins/dbt_team_dag.py`.
- **What happened:** `plugins/` isn't in any team folder, so release-please opened no release PR.
  `build.yaml` built `airflow:3.3.2-385e98c` (it was `3.3.2-ed27682`).
- **Rollout:** `kind load`, then the new image tag in dev and, once checked there, in prod. No
  `tracking_ref` changed.
- **Check:** after the rollout, every DAG had a version tag, including on the old team tags,
  because the version is read from `version.txt` in each bundle's checkout.

## 2. A team's first tag, by hand

Only `sales-v1.0.1` existed; platform and marketing had never had a release PR merged. Both were
tagged on `main` (`385e98c`) after checking that they had no releasable commits since the
bootstrap and no open release PR. All of prod's bundles then tracked a tag, none a branch.

## 3. One team releases

1. **`feat(sales): add weekly_revenue` (#18), merged.** Dev's `sales_dbt` got the new tasks,
   still `v1.0.1`. Prod didn't change.
2. **release-please opened `chore(sales): release 1.1.0` (#20).** It changed only
   `teams/sales/version.txt`, `teams/sales/CHANGELOG.md` and the manifest.
3. **#20 merged.** That created `sales-v1.1.0`.
4. **Promotion:** only prod's sales `tracking_ref` moved, `sales-v1.0.1` → `sales-v1.1.0`.
   Platform and marketing stayed on `v1.0.0`.

## 4. A change outside `teams/`

`docs: deployment caveats for team versions` (#19) merged without opening a release PR, because
`docs/` belongs to no team. The same goes for `plugins/`, `Dockerfile`, `uv.lock` and the
workflows.

## 5. Merged but not released

1. **`feat(marketing): add orders_per_customer…` (#21), merged.** Dev's
   `orders_by_traffic_source` got the column. Prod's didn't, because prod marketing stayed on
   `marketing-v1.0.0`.
2. **The release PR waited.** `chore(marketing): release 1.1.0` (#22) stayed open while sales was
   already on 1.1.0 in prod. Neither team waited for the other, and sales' release didn't carry
   marketing's work.
3. **Released when ready.** #22 was merged later and created `marketing-v1.1.0`.

## 6. Two changes in one release

1. **`feat(platform): add shipped_at and delivered_at to stg_orders` (#23), merged.**
   release-please opened `chore(platform): release 1.1.0` (#24), which was left open.
2. **`feat(platform): add num_of_item to stg_orders` (#25), merged.** It was branched from `main`
   after #23, because it edits the same lines.
3. **#24 updated itself:** still **1.1.0**, now listing both features. release-please compares
   with the last release, `platform-v1.0.0`, and takes the biggest bump, so it's one release PR
   and one version, not one per merge.
4. **CI on both PRs:** `stg_orders` changed, so the slim build (`state:modified+`) also rebuilt
   sales' and marketing's models downstream in `ci_pr_<n>`.

Both changes only add columns, so sales and marketing on their own tags keep working when
platform's release reaches prod.

## 7. Up-to-date branches required

The `main` ruleset now has "Require branches to be up to date before merging" on. #25 and #26
were open at the same time; after #25 merged, #26 was out of date and had to be updated with
`main` and pass CI again before it could merge. Why: [Conflicts between
PRs](release-flow.md#conflicts-between-prs).

## 8. Spike: shared code imported from each bundle's own checkout

**Question:** can the DAG helpers move out of the image (`plugins/`) into `teams/platform/lib/`,
with each team's DAG importing them from its own bundle checkout?

**Setup:**
- `teams/platform/lib/hello.py` stood in for the helpers: `VERSION = "1"` at tag `spike-v1`, and
  `"2"` on the branch.
- Two temporary dev bundles ran the same DAG: `spike_a` on the tag, `spike_b` on the branch.
- Each DAG tried `import hello` with no setup, then added `<repo root>/teams/platform/lib` to
  `sys.path` and imported it again.

**Result (in the task pods):**

| | spike_a (tag `spike-v1`) | spike_b (branch) |
|---|---|---|
| Import with no setup | Fails: `No module named 'hello'` | Fails |
| `hello_version` | `1` | `2` |
| `hello_file` | `…/dag_bundles/spike_a/versions/b712ed4…/teams/platform/lib/hello.py` | `…/dag_bundles/spike_b/versions/172ecbc…/teams/platform/lib/hello.py` |

**What it shows:**
- **The checkout is the whole repo.** Each bundle version is a full checkout at
  `dag_bundles/<bundle>/versions/<sha>/`, so `teams/platform/lib` is there at the team's own ref.
- **Only the DAG folder is importable.** `sys.path` gets `…/teams/<team>/dags` and not the repo
  root, so the helpers need one path setup line.
- **Versions don't mix.** Two bundles in one cluster import different versions of the same module.
  A team's tag pins the helpers it was tested with.
- **`/opt/airflow/plugins` comes before the bundle on `sys.path`.** While the image still has
  `plugins/dbt_team_dag.py`, the path setup must insert at position 0, or the image's copy wins.
  Remove `plugins/` from the image once the helpers have moved.

## 9. An app DAG in dev: images by content hash

**Did:** merged PR #28 (`bq-extract`, `pg-load`) and PR #30 (`sales_to_postgres`, sales'
`transform`), then triggered `sales_dbt` in dev.

**Saw:**
- `apps.yaml` on `main` skipped `bq-extract` and `pg-load` (`exists: …`, pushed by #28) and pushed
  only `sales/transform`: same code, same tag.
- The first run failed with `ErrImagePull … 403 Forbidden`: the images weren't on the kind node, so
  it tried to pull from Artifact Registry without credentials. `airflow-image.sh` only loaded the
  Airflow image, whose tag is in the values. App tags aren't in any values file, so the script now
  computes them from each `tracking_ref` with that ref's `app_image.py`, from its own clone of the
  repository (the dev container has no monorepo checkout).
- After loading, extract → transform → load ran; the pod spec in the task log shows the image
  tags, `config.apps.data_folder` and the mounted credentials.
- The version chip showed `v1.1.0` while the sales 1.2.0 release PR was open: dev runs `main`, the
  chip is the last release. Dev now shows `main` instead (#38, see
  [release-flow.md](release-flow.md#5-prod-one-team-at-a-time)).

## 10. Two release PRs merged one after the other

**Did:** sales 1.2.0 (#31) and platform 1.2.0 (#29) were open together. #31 merged first, then
`main` was merged into #29 by hand to bring it up to date.

**Saw:** the merge conflicted in `.release-please-manifest.json` (adjacent lines) and kept
`main`'s side. `platform-v1.2.0` was tagged and released, but the manifest stayed at `1.1.0`, so
release-please opened "release 1.2.0" for platform again (#33). Fixed by setting the manifest to
`1.2.0` (#36) and closing #33. Prevention: `always-update` (#37). See [never update release PRs by
hand](release-flow.md#conflicts-between-prs).

**Then, with `always-update` (#37):** #38 changed all three teams, so three release PRs opened
(platform #39, sales #41, marketing #40). Merged one at a time, with nothing done by hand in
between: each PR has only release-please's own commit, the manifest ended at 1.3.0 for every
team, and all three tags exist.

## 11. Two teams change dbt and apps in parallel

- **Change:** `feat(sales): returned orders per day…` (#46) and `feat(marketing): cancelled
  orders per traffic source…` (#47), opened together. Each added a dbt column and changed its
  team's `transform` app (rounding only, so the Postgres tables stayed the same).
- **CI:** each PR built its own app image (not pushed) and its own changed models, into
  `ci_pr_46_sales` and `ci_pr_47_marketing`, next to dev's `analytics_*`.
- **Merging:** the branches had been cut from an out-of-date `main`, so both were blocked until
  updated with `main`; after #46 merged, #47 was blocked again (scenario 7).
- **Release:** release-please opened `chore(sales): release 1.4.0` (#49) and
  `chore(marketing): release 1.4.0` (#48). Each merged on its own and pushed only its release's
  app images to prod's registry (`promote.yaml`).

## 12. A fix joins an open release PR

`fix(marketing): extract traffic sources ordered by orders` (#50), a SQL change, merged while
#48 was open. #48 stayed at **1.4.0** (the feature already set the bump) and gained a Bug Fixes
section. No image was built: the query comes from the team's checkout.

## 13. Revert unready work before a release

1. **`feat(marketing): returned orders per traffic source` (#51), merged.** It opened
   `chore(marketing): release 1.5.0` (#52).
2. **`revert(marketing): …` (#53), merged** (`git revert` of #51's squash commit). release-please
   didn't drop the feature: #52 listed it under Features and the revert under Reverts, still at
   **1.5.0**, though the code was back to `marketing-v1.4.0`'s.
3. **`fix(marketing): stable extract order…` (#54)** with `Release-As: 1.4.1` in the PR
   description. Squash merges use the description as the commit body, and release-please read it
   from there: #52 became **1.4.1**.
4. **#52 merged:** `marketing-v1.4.1` has the fix, and not the feature.

`Release-As` sets the version of that one release, and nothing checks it: a later `feat` before
the release wouldn't raise it.

## 14. Hotfix branch from a tag

The setup: prod on `marketing-v1.4.1` needs a fix, and `main` may hold marketing work that can't
ship. Flow: [Hotfix branch (the exception)](release-flow.md#hotfix-branch-the-exception);
diagram: [`diagrams/hotfix-flow.drawio`](diagrams/hotfix-flow.drawio).

1. **By hand first:** a branch from the tag, a cherry-pick, `version.txt` bumped and the tag pushed
   by hand. It worked, but with no checks, no changelog and no GitHub release; the tag and branch
   were deleted afterwards.
2. **Checks and release-please on `hotfix/**` (#55).** The first push failed: `Missing required
   manifest config`. release-please fetches its config from the branch through the API, so the
   per-team config #55 wrote on the runner was never found.
3. **The branch carries its own config (#56).** `make hotfix TAG=marketing-v1.4.1` creates
   `hotfix/marketing-1.4.x` with one commit: `main`'s workflows (1.4.1 is older than them) and a
   `release-please-config.json` with only marketing. The Release run passed and opened nothing.
4. **Fix PR into the hotfix branch (#57).** `pr-title` (only `fix(marketing)` is allowed there),
   `checks` and `dbt-build` (slim build compared with the hotfix branch) passed; `images` didn't
   run, no app changed.
5. **Release PR into the hotfix branch (#58).** Merging it created `marketing-v1.4.2` and its
   GitHub release, marked Latest. Tags and releases belong to the repository, not to a branch.

## 15. Back-port a hotfix to `main`

`main` didn't know about 1.4.2: its manifest still said 1.4.1, and it had no unreleased
marketing commits. #57's commit was cherry-picked onto a branch from `main`, as
`fix(marketing): …` (#59) with `Release-As: 1.4.3`. Without it, release-please would have proposed
1.4.2, which is taken. `main`'s release PR (#60) was **1.4.3**, and merging it created
`marketing-v1.4.3`. With a `feat` already waiting on
`main`, the release would have been 1.5.0 and needed no `Release-As`.

## Not tested yet

- Platform release 1.1.0 in prod: merge #24, move prod's platform bundle to `platform-v1.1.0`.
- Rollback: move a team's prod `tracking_ref` back to its previous tag. With apps: change sales'
  `transform`, release `sales-v1.3.0`, roll back to `sales-v1.2.0`, and check the task log shows
  the old image tag ([Rollback and app images](release-flow.md#rollback-and-app-images)).
- A breaking change in staging, such as a renamed column (see [Breaking changes between
  teams](release-flow.md#breaking-changes-between-teams)).
- An app fix on a hotfix branch: needs `ci-build` to trust `hotfix/*` (see [Hotfix branch (the
  exception)](release-flow.md#hotfix-branch-the-exception)).
- The `hotfix/**` ruleset (PRs and checks required), not set up yet.
