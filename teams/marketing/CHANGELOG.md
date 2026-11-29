# Changelog

## [1.4.2](https://github.com/georgezefko/airflow-monorepo/compare/marketing-v1.4.1...marketing-v1.4.2) (2026-11-29)


### Bug Fixes

* **marketing:** leave users without a traffic source out of orders_by_traffic_source ([#57](https://github.com/georgezefko/airflow-monorepo/issues/57)) ([0c1ef1b](https://github.com/georgezefko/airflow-monorepo/commit/0c1ef1badb5ee429747c7e661458eaf9ef0182bd))

## [1.4.1](https://github.com/georgezefko/airflow-monorepo/compare/marketing-v1.4.0...marketing-v1.4.1) (2026-11-29)


### Features

* **marketing:** returned orders per traffic source ([#51](https://github.com/georgezefko/airflow-monorepo/issues/51)) ([7fb69da](https://github.com/georgezefko/airflow-monorepo/commit/7fb69daaec27dbc21eec14e34ea11b4250ae220a))


### Bug Fixes

* **marketing:** stable extract order when traffic sources tie on orders ([#54](https://github.com/georgezefko/airflow-monorepo/issues/54)) ([c0fb51e](https://github.com/georgezefko/airflow-monorepo/commit/c0fb51e20fc449eec20e38268c867b2b4dddacb3))


### Reverts

* **marketing:** returned orders per traffic source ([#53](https://github.com/georgezefko/airflow-monorepo/issues/53)) ([cd5b6d6](https://github.com/georgezefko/airflow-monorepo/commit/cd5b6d6692822b3734cc7b65dceee454ad668b7c))

## [1.4.0](https://github.com/georgezefko/airflow-monorepo/compare/marketing-v1.3.0...marketing-v1.4.0) (2026-11-28)


### Features

* **marketing:** cancelled orders per traffic source, share to two decimals ([#47](https://github.com/georgezefko/airflow-monorepo/issues/47)) ([876c9fa](https://github.com/georgezefko/airflow-monorepo/commit/876c9fa16ddf15d166698c411dc711cff73318e9))


### Bug Fixes

* **marketing:** extract traffic sources ordered by orders ([#50](https://github.com/georgezefko/airflow-monorepo/issues/50)) ([49d421b](https://github.com/georgezefko/airflow-monorepo/commit/49d421b1f70132965e5718e883f0d136fef4e949))

## [1.3.0](https://github.com/georgezefko/airflow-monorepo/compare/marketing-v1.2.0...marketing-v1.3.0) (2026-11-18)


### Features

* **platform:** dev DAGs show "main" instead of a version ([#38](https://github.com/georgezefko/airflow-monorepo/issues/38)) ([e8e1b13](https://github.com/georgezefko/airflow-monorepo/commit/e8e1b13af5d83ca8f557933a396ec4a36bf83aaf))

## [1.2.0](https://github.com/georgezefko/airflow-monorepo/compare/marketing-v1.1.0...marketing-v1.2.0) (2026-11-17)


### Features

* **marketing:** orders per traffic source from BigQuery to Postgres with apps ([#34](https://github.com/georgezefko/airflow-monorepo/issues/34)) ([f9d5d55](https://github.com/georgezefko/airflow-monorepo/commit/f9d5d55a96f1301f259baaa4722b90e1cc5dac30))

## [1.1.0](https://github.com/georgezefko/airflow-monorepo/compare/marketing-v1.0.0...marketing-v1.1.0) (2026-11-16)


### Features

* **marketing:** add orders_per_customer to orders_by_traffic_source ([#21](https://github.com/georgezefko/airflow-monorepo/issues/21)) ([1fe3bd3](https://github.com/georgezefko/airflow-monorepo/commit/1fe3bd395881f8deb6f597647e410674963f0e0e))
