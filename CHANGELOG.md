# Changelog

All notable changes to this repository are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.9.0] - 2026-12-17

### Added

- `actions/env-power`: starts and stops the EC2 instances of the `env-schedule` group too, from its `start-ec2-*` and `stop-ec2-*` schedules. Instances start with the databases, before services scale up, and stop after services scale to zero. Every instance is checked together with the databases, so one that cannot be started or stopped fails the run before anything changes. With `wait` on, an instance that does not reach `running` fails the run with its state and state reason. A group without instances behaves as before. For instances the role needs `ec2:DescribeInstances` on `*`, `ec2:StartInstances` and `ec2:StopInstances` on the instances, and `kms:CreateGrant` on the customer-managed key of an encrypted volume.
- `tests/env-power.test.sh` covers instances; `tests/fixtures/aws-stub.sh` answers the EC2 calls.
- `.github/workflows/env-power.yml` calls `actions/env-power` at the commit that reads instance schedules, so callers of the reusable workflow get instances too.

## [0.8.0] - 2026-11-18

### Added

- `actions/release-version`: composite action that resolves a version tag to its commit and refuses it unless the commit is on the default branch or on a protected `release/<name>` branch, so a caller on its default branch can deploy a hotfix tag from a release branch. Inputs `version`, `tag-prefix`, `branch` (default empty, the default branch) and `github-token`; outputs `sha` and `tag`.
- `scripts/release-version.sh` with `tests/release-version.test.sh` (a stub `gh`). CI runs it.

## [0.7.0] - 2026-11-08

### Added

- `actions/env-power`: composite action that assumes the `env-schedule` operator role through OIDC and starts or stops an environment now. It reads the schedules of the group and replays the `start-*` or `stop-*` targets: databases start and become available before services scale up, services scale to zero before databases stop. The state of every database is checked first: one already in the wanted state is left alone, and one in any other state fails the run before any database or service changes.
- `.github/workflows/env-power.yml`: reusable workflow around the action, in the caller's GitHub environment, one run per schedule group at a time. It calls `actions/env-power` at `7456d6f`.
- `scripts/env-power.sh` with `tests/env-power.test.sh`; `tests/fixtures/aws-stub.sh` answers the Scheduler, RDS and ECS calls. CI runs it.
- `examples/caller-env-power.yml`.

## [0.6.0] - 2026-11-07

### Added

- `.github/workflows/terraform.yml`: a `ref` input, default empty, that the gate, plan and apply jobs check out. Empty keeps the old behaviour, the commit that started the run. A caller on a protected branch can now apply a release tag's commit while its OIDC subject stays the branch the role trusts.

## [0.5.0] - 2026-11-07

### Added

- `actions/semver-next`: composite action that works out the next `X.Y.Z` of a commit from the highest version tag reachable from it and the Conventional Commits since. A `!` after the type or a `BREAKING CHANGE:` footer bumps major, a `feat` bumps minor, anything else bumps patch. Merge commit subjects and tags with a suffix (`1.9.1-release`) are ignored; versions compare numerically. Inputs `commit`, `initial-version` (default `0.1.0`) and `tag-prefix` (default empty).
- `.github/workflows/release-tag.yml`: reusable workflow that tags each pushed commit with the version from `semver-next`, through the Git refs API. It refuses anything but a push to a branch, serialises runs per repository and creates nothing when the commit already has a version. It calls `actions/semver-next` at `b6ca439`.
- `actions/release-gate`: composite action that refuses to release a version unless its tag exists, any existing release tag sits on the same commit, GitHub recorded a successful deployment of the commit to a named environment and, optionally, an image tagged with the version exists in ECR. It then creates the release tag (`X.Y.Z-release` by default) on that commit.
- `scripts/semver-next.sh` and `scripts/release-gate.sh`, with `tests/semver-next.test.sh` (temporary Git repositories) and `tests/release-gate.test.sh` (a stub `gh`); `tests/fixtures/aws-stub.sh` answers `ecr describe-images`. CI runs both.
- `examples/caller-release.yml`.

## [0.4.0] - 2026-11-02

### Added

- `actions/lambda-deploy`: composite action that assumes an OIDC role, zips the listed built files and updates the code of an existing Lambda function, then waits for the update. With `skip-if-missing` (default `true`) a function that Terraform has not created yet ends the step with a notice; any other AWS error fails it. File names must be relative and inside `package-directory`.
- `scripts/lambda-deploy.sh` with `tests/lambda-deploy.test.sh` and a stub `aws` in `tests/fixtures/aws-stub.sh`; CI runs it.
- `examples/caller-lambda.yml`.

## [0.3.4] - 2026-10-25

### Fixed

- `actions/terraform-plan`: two plans on one pull request no longer overwrite each other's comment. The comment step edited the last comment of the token's user (`gh pr comment --edit-last`), so a caller that plans two roots, two jobs with the same bot, kept only the plan that finished last. Each comment now ends in a hidden marker, `<!-- d-github-actions:terraform-plan:<key> -->`, and a later plan edits the newest comment by `comment-author` that carries its key, or creates one. A comment by anyone else that copies the marker is never edited.

### Added

- `actions/terraform-plan`: inputs `comment-key` (default: `working-directory`) and `comment-author` (default: `github-actions[bot]`).
- `scripts/upsert-pr-comment.sh` with `tests/upsert-pr-comment.test.sh` and fixtures; CI runs it.

### Changed

- `scripts/terraform-plan-comment.sh` takes the comment key as a fourth, required argument and refuses a key outside letters, digits, `.`, `_`, `/` and `-`, so it cannot close the marker.
- `.github/workflows/terraform.yml` calls `actions/terraform-plan` at `23ee8dd` and titles each comment `Terraform plan: <root>`. The other actions stay at `95c26ea`. The README and the examples refer to `v0.3.4`.

## [0.3.3] - 2026-10-24

### Added

- `actions/terraform-plan`: a `refresh` input, default `"true"`, passed to `terraform plan -refresh`.
- `.github/workflows/terraform.yml`: a `plan-refresh` input, default `true`. Callers set it to `false` on pull requests so a plan role without `secretsmanager:GetSecretValue` can still plan a configuration that manages secret versions. The README explains the trade-off.

### Changed

- The workflow calls `actions/terraform-plan` at `277aa2f`, the commit that adds `refresh`. The other actions stay at `95c26ea`. The README and the examples refer to `v0.3.3`.

## [0.3.2] - 2026-10-24

### Fixed

- The Terraform caller example and the README gave the apply job, and the "gate alone" example, fewer permissions than the reusable workflow's `plan` job asks for. GitHub checks all jobs of a called workflow against the calling job, so such a caller ended in `startup_failure` with no logs. Both now grant `id-token`, `contents` and `pull-requests`, and the README explains why.
- The README's release-tag note described the old `@v0.3.0` action references.

## [0.3.1] - 2026-10-24

### Security

- The reusable workflows call their own actions by full commit hash (`95c26ea`, whose `actions/` and `scripts/` are identical to v0.3.0) instead of the `v0.3.0` tag. A moved tag can no longer change the code that runs with a caller's deploy or apply role.

### Changed

- The README and the examples refer to `v0.3.1`. No functional change.

## [0.3.0] - 2026-10-24

### Added

- `actions/terraform-gate`: `terraform fmt`, `terraform validate` per root module, tflint and checkov.
- `actions/terraform-plan`: plan with `-detailed-exitcode`, job summary and a pull request comment edited in place; outputs `result` and `summary`.
- `actions/terraform-apply`: plan and apply in one job; it does not apply the plan a pull request showed.
- `.github/workflows/terraform.yml`: reusable gate, plan and apply workflow. It called the actions at `@v0.3.0`; 0.3.1 pins them by commit hash.
- `scripts/terraform-plan-summary.sh`, `scripts/terraform-plan-comment.sh` with fixture tests.
- `examples/caller-terraform.yml`.

### Changed

- The ECS workflows, examples and README refer to the actions at `v0.3.0` (was `v0.2.1`). No functional change.

## [0.2.1] - 2026-10-23

Repository renamed; references updated; no functional change.

## [0.2.0] - 2026-10-23

### Added

- `.github/workflows/ecs-promote.yml`: build once, scan with Trivy, push by digest, deploy to up to three ordered environments; later environments are gated by GitHub environment protection rules and receive the same digest.
- `actions/ecr-push-image`: push an image archive to ECR and output the digest.
- `actions/promotion-plan`: validates the ordered `environments` input.
- `actions/ecr-build-push`: inputs `push` and `output-path` (build an archive without AWS access), outputs `image-digest` and `image-path`.
- `actions/ecs-deploy`: input `require-digest`.
- `scripts/promotion-plan.sh`, `scripts/check-image-refs.sh` with fixture tests.
- `scripts/check-no-foreign-identifiers.sh`, its hashed deny-list and test; wired into CI and pre-commit.
- `.pre-commit-config.yaml`, `examples/caller-promote.yml`.

### Changed

- Internal references use `@v0.2.0`.
- `actions/ecr-build-push`: `aws-region` and `role-to-assume` are optional because they are only needed when `push` is `"true"`.
- README documents the promotion flow, the deploy gate, per-environment OIDC roles and the reference patterns that were not carried over.

### Migration from v0.1.0

- No change is needed for callers of `ecs-service-deploy.yml`, `ecr-build-push` or `ecs-deploy`: every input, secret and output is unchanged; only the `@v0.1.0` refs move to `@v0.2.0`.
- To promote through several environments, switch to `ecs-promote.yml` (see `examples/caller-promote.yml`). Create one GitHub environment per entry, add required reviewers to all but the first, and one IAM role per environment (`modules/ci-oidc-role` in `d-tf-modules`, trust scoped to repository and environment).
- The first environment's role must be allowed to push to the ECR repositories.

## [0.1.0] - 2026-10-23

### Added

- `actions/ecr-build-push`, `actions/ecs-deploy` and the reusable `ecs-service-deploy.yml` workflow using GitHub OIDC.
- `scripts/rewrite-task-definition.sh` and `scripts/check-deployment.sh` with fixture tests.
