# Tested scenarios

The release flow from [`release-flow.md`](release-flow.md), tried end to end on `kind`: dev's
bundles track `main`, prod's track team tags, and each DAG shows its team version in the UI.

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

#17 changed `plugins/dbt_team_dag.py`, outside every team folder: no release PR, a new Airflow
image, rolled out to dev then prod with no `tracking_ref` moved. Every DAG got its version tag,
even on old team tags, because the version is read from each checkout's `version.txt`.

## 2. A team's first tag, by hand

Platform and marketing had never released, so both were tagged `v1.0.0` on `main` by hand, after
checking they had no releasable commits or open release PR. From then on every prod bundle tracked
a tag.

## 3. One team releases

`feat(sales): add weekly_revenue` (#18) reached dev at once; prod didn't move. Its release PR
(#20) changed only sales' `version.txt`, `CHANGELOG.md` and the manifest. Merging it created
`sales-v1.1.0`, and only prod's sales `tracking_ref` moved.

## 4. A change outside `teams/`

A `docs:` PR (#19) opened no release PR: `docs/`, `plugins/`, `Dockerfile`, `uv.lock` and the
workflows belong to no team.

## 5. Merged but not released

Marketing's #21 ran in dev, while prod stayed on `marketing-v1.0.0`. Its release PR (#22) stayed
open while sales released 1.1.0, and was merged later. Neither team waited for the other.

## 6. Two changes in one release

Two platform features (#23, #25) merged while platform's release PR (#24) was open. It stayed at
**1.1.0** and listed both: release-please compares with the last release, not the open PR. CI
rebuilt sales' and marketing's models downstream of the changed `stg_orders`.

## 7. Up-to-date branches required

After #25 merged, #26 was blocked until updated with `main` and checked again.

## 8. Spike: shared code imported from each bundle's own checkout

Could the DAG helpers move from the image into `teams/platform/lib/`? Two dev bundles ran the same
DAG, one on a tag with `VERSION = "1"`, one on a branch with `"2"`. Each imported its own version.

- Each bundle version is a full checkout of the repository, at `dag_bundles/<bundle>/versions/<sha>/`.
- Only the DAG folder is on `sys.path`, so the helpers need one `sys.path.insert` line.
- `/opt/airflow/plugins` comes first on `sys.path`, so insert at position 0 while the image still
  has a copy.

## 9. An app DAG in dev: images by content hash

After #28 and #30, `apps.yaml` pushed only `sales/transform`: the common apps' hashes already
existed. The first run failed with `ErrImagePull … 403`: app images weren't on the kind node.
`make airflow-image` in the deploy repo now computes and loads them for every `tracking_ref`.
Then extract → transform → load ran.

## 10. Two release PRs merged one after the other

After sales 1.2.0 (#31) merged, `main` was merged into platform's release PR (#29) by hand. The
manifest conflicted, `main`'s side was kept, and platform's line was lost: `platform-v1.2.0` was
tagged but the manifest stayed at 1.1.0, so release-please proposed 1.2.0 again (#33). Fixed in
#36; prevented by `always-update` (#37). With it, three release PRs merged one at a time with no
manual step.

## 11. Two teams change dbt and apps in parallel

Sales (#46) and marketing (#47) each changed a model and their `transform` app. Each PR built
only its own models into `ci_pr_<n>_<team>`, and its own app image. Each released 1.4.0 on its
own, and each release pushed only its images to prod's registry.

## 12. A fix joins an open release PR

A SQL fix (#50) merged while marketing 1.4.0 (#48) was open. It stayed 1.4.0 and gained a Bug
Fixes section. No image was built.

## 13. Revert unready work before a release

A feature (#51) was reverted (#53) before marketing's release (#52). release-please still listed
both and kept **1.5.0**. A fix (#54) with `Release-As: 1.4.1` in its description made it 1.4.1,
which shipped the fix without the feature. Nothing checks `Release-As`: review it.

## 14. Hotfix branch from a tag

Prod marketing on 1.4.1 needed a fix while `main` held work that couldn't ship.

- release-please on `hotfix/**` failed at first: it reads its config from the branch through the
  API, so the branch must carry its own config (#56). `make hotfix TAG=…` does that.
- The fix PR (#57) ran the usual checks against the hotfix branch.
- Merging its release PR (#58) created `marketing-v1.4.2`. Tags belong to the repository, not
  the branch.

## 15. Back-port a hotfix to `main`

`main`'s manifest still said 1.4.1. The fix was cherry-picked into a PR to `main` (#59) with
`Release-As: 1.4.3`, since 1.4.2 was taken, and `main`'s release (#60) created `marketing-v1.4.3`.

## Not tested yet

- A breaking change in staging, such as a renamed column ([Breaking changes between
  teams](release-flow.md#breaking-changes-between-teams)).
- An app fix on a hotfix branch: needs `ci-build` to trust `hotfix/*`.
- The `hotfix/**` ruleset.
