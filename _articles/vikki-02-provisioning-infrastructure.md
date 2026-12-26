---
layout: post
title: "Provisioning Infrastructure for Multiple AWS Accounts"
series: "Banking Infrastructure on Cloud"
series_url: /vikki-banking-infrastructure-on-cloud/
part: 2
date: 2024-07-04
author: Quan Huynh
subtitle: "How one pipeline builds a dozen AWS accounts with Terraform: where the code lives, where the state lives, and how it gets in without a stored key."
tags: [aws, banking, terraform, iac, ci-cd, security]
image: /assets/images/posts/vikki-02-provisioning-infrastructure/cover.svg
---

The [last chapter](/vikki-01-aws-account-management/) ended with a dozen empty AWS accounts. Now
someone has to build networks, clusters, and databases in all of them, and keep `nonprod` and
`prod` alike.

Doing this by hand in the console goes wrong quickly. After a few months nobody can say why one
subnet differs between two environments, or who changed it. Another common shortcut is worse: a
pipeline that stores an administrator key for every account. Whoever steals those keys controls
all of the bank's accounts.

This chapter describes a setup that avoids both problems. By the end you will be able to:

- organize Terraform code for many accounts so that one mistake stays small;
- keep Terraform's state safe, shared, and locked;
- let one pipeline build every account with temporary credentials only;
- explain where this design can still hurt you.

> **Note:** Updated in December 2026. The Terraform examples were checked with
> `terraform validate` (Terraform 1.17.1, AWS provider 6.75.0). Nothing was deployed. Account IDs
> and names are examples.

## Why Infrastructure as Code

*Infrastructure as code* (IaC) means describing the servers, networks, and databases you want in
text files, and letting a tool create them. This series uses [Terraform](https://developer.hashicorp.com/terraform).
AWS CDK, OpenTofu, and Pulumi follow the same idea.

Two commands do most of the work. `terraform plan` compares the code with what exists and lists what
would change. `terraform apply` makes those changes.

For a bank, the main gain is the record. Every change is a pull request that shows who asked for
it, who approved it, and what it changed in the code. An auditor can read that history. CloudTrail
also records changes made in the console, but not why they were made or who approved them.

## How to Organize the Code

Start with two repositories: `nonprod-terraform` and `prod-terraform`. Separate repositories let
you give each its own reviewers and its own pipeline. A developer can merge a change for the test
environment without having any rights over production code.

Inside a repository, the folders follow the accounts:

```text
nonprod-terraform/
├── modules/
│   ├── vpc/
│   └── eks/
├── networking-nonprod/
│   └── dev/
│       └── vpc/
├── workload-nonprod/
│   ├── dev/
│   │   ├── vpc/
│   │   ├── eks/
│   │   └── rds/
│   └── uat/
│       ├── vpc/
│       ├── eks/
│       └── rds/
└── data-nonprod/
    └── ...
```

The path reads like an address: account, environment, then component. The components here are `vpc`
(the private network), `eks` (the Kubernetes cluster), and `rds` (the database). So
`workload-nonprod/dev/rds` is the database of the development environment in the nonprod workload
account. `uat` is the environment for user acceptance testing.

Code that several environments share goes in `modules/`. A *module* is a reusable group of
resources, so `dev` and `uat` can be built from the same source with different sizes.

You run Terraform separately in each of the lowest folders. A mistake in `dev/rds` can break that
database, but that run doesn't manage the network or the cluster. How far a mistake can spread is
called the *blast radius*, and small folders limit it.

The tradeoff is order. The cluster needs the network first, so someone, or the pipeline, has to
apply `vpc` before `eks`. A few well-chosen folders per environment work better than fifty tiny
ones.

## Where Terraform Keeps Its State

Terraform has to remember which real resource belongs to which piece of code. It writes this into a
file called the *state*. If you lose the file, Terraform no longer knows what it built. If two
people write to it at the same moment, it can end up wrong.

So the state doesn't belong on a laptop. It goes into an S3 bucket in the Operation account, the one
that runs the pipelines, with one state file per folder. The setting that tells Terraform where to
keep the state is called a *backend*:

```hcl
terraform {
  required_version = ">= 1.11"

  backend "s3" {
    bucket       = "example-bank-nonprod-tfstate"
    key          = "workload-nonprod/dev/vpc/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

- `key` is the path inside the bucket. Make it match the folder, and nobody has to guess which
  state file belongs to what.
- `encrypt` stores the file encrypted. To use your own key from AWS KMS, the key management service,
  add `kms_key_id` as well.
- `use_lockfile` stops two runs from writing at the same time. The second one gets an error instead
  of a damaged state.

![Three Terraform folders each write their own state file in one S3 bucket in the Operation account, and a second run on the rds folder gets an error because the first run holds the lock](/assets/images/posts/vikki-02-provisioning-infrastructure/terraform-state.svg)

> **Note:** Older setups, including the first version of this article, use a DynamoDB table for the
> lock. Terraform has
> [deprecated that](https://developer.hashicorp.com/terraform/language/backend/s3#state-locking).
> You can set both options while you migrate, then remove `dynamodb_table`.

Treat the state bucket like a password store, because the state can contain database passwords and
other secrets in plain text. Encrypt it with a KMS key, and give access only to the pipeline, not to
every developer. Also turn on S3 versioning, which keeps older copies of each file, so you can go
back if the state gets damaged.

## How One Pipeline Reaches Every Account

The pipeline runs in one place but has to build in many accounts. AWS solves this with *IAM roles*.
A role is a set of permissions without a password. A person or program that is allowed to *assume*
the role gets temporary credentials, which expire by themselves.

The design uses two roles:

1. `terraform-pipeline` in the Operation account. It can only read and write the state and assume
   the second role.
2. `terraform-deploy` in every other account. It can build things there, and only the first role can
   assume it.

Each environment has its own pair. The pipeline of `nonprod-terraform` uses the role in
`operation-nonprod` and can only enter nonprod accounts. Production has a separate pipeline role in
`operation-prod`. A stolen nonprod session can't reach production.

![A GitHub job uses a signed OIDC token to enter the terraform-pipeline role, which assumes terraform-deploy in the networking, workload and data accounts to build there with temporary credentials](/assets/images/posts/vikki-02-provisioning-infrastructure/pipeline-roles.svg)

### Step 1: The Pipeline Proves Who It Is

The pipeline has to assume the first role without a stored key. GitHub Actions and GitLab can both
do this with *OpenID Connect* (OIDC), a standard way for one system to prove an identity to another.
The examples here use GitHub. For each job, GitHub issues a short-lived signed token that says "this
is a job from this repository, for this environment". AWS checks the token and hands out temporary
credentials, so there is no long-lived AWS key in the pipeline.

Every role has a *trust policy*, which says who may assume it. This one, on `terraform-pipeline`,
decides which jobs may enter:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::111111111111:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
          "token.actions.githubusercontent.com:sub": "repo:example-bank/nonprod-terraform:environment:nonprod"
        }
      }
    }
  ]
}
```

`Federated` names GitHub as the issuer of the token, and `aud` checks that the token was made for
AWS. The `sub` line matters most, because it names the one repository and environment that may use
the role. Never leave it out or widen it to `repo:*`. That would open the role to any GitHub
repository in the world.

> **Warning:** Repositories created after July 15, 2026 use a longer format that includes ID
> numbers, such as `repo:example-bank@123456/nonprod-terraform@456789:environment:nonprod`. If the
> pipeline gets "access denied", compare your policy with the
> [current format](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims).

### Step 2: The Pipeline Enters the Target Account

In the workload account, the trust policy of `terraform-deploy` names exactly one caller, the
pipeline role in the Operation account:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::111111111111:role/terraform-pipeline"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
```

Terraform assumes this role itself. Each folder has a *provider* block, which tells Terraform which
region and account to work in:

```hcl
provider "aws" {
  region              = "ap-southeast-1"
  allowed_account_ids = ["222222222222"]

  assume_role {
    role_arn     = "arn:aws:iam::222222222222:role/terraform-deploy"
    session_name = "terraform"
  }
}
```

`role_arn` is the role to assume, and `session_name` is the name that appears in the CloudTrail logs.
`allowed_account_ids` is a safety check. If the role leads to an account that isn't on this list,
Terraform stops instead of building in the wrong place. It can't help if someone copies a folder and
forgets to change both values, so check them in review.

## From Pull Request to Production

With both roles in place, a change takes the same path every time:

![A change goes from pull request to plan, review, merge and apply; the review stops a plan that destroys a database, and production needs a second approval](/assets/images/posts/vikki-02-provisioning-infrastructure/change-path.svg)

1. A developer changes a folder and opens a pull request.
2. The pipeline finds the changed folders and runs `terraform plan` in each.
3. A colleague reviews the code and the plan. "1 to destroy" on a database is a reason to stop.
4. After the merge, the pipeline runs `terraform apply`. For production, a second person approves
   first.

For step 2, one line of shell finds the changed folders:

```sh
git diff --name-only origin/main...HEAD | xargs -n1 dirname | sort -u
```

It lists the files that differ from the `main` branch, keeps only their folder names, and removes
duplicates. If the list includes a folder under `modules/`, plan every folder that uses that module,
because the command can't find those for you.

Many teams use a ready-made GitHub action for this step, which adds a risk. In March 2025,
attackers changed the popular `tj-actions/changed-files` action so that it
[printed the secrets of the pipelines using it](https://nvd.nist.gov/vuln/detail/CVE-2025-30066)
into their logs. A Terraform pipeline can change every account it reaches, so use as few third-party
actions in it as you can. Pin the ones you keep to a full commit hash, because a version tag can be
moved to different code.

## Where This Can Still Hurt You

- **`terraform-deploy` can do a lot.** It has to create roles, networks, and databases. Allow only
  the services each account uses, and protect the pipeline that can assume it as carefully as
  production itself.
- **Long runs can expire.** The pipeline's session lasts
  [one hour by default](https://docs.aws.amazon.com/STS/latest/APIReference/API_AssumeRoleWithWebIdentity.html).
  A large database change can take longer and then fail halfway. You can raise the role's maximum
  session time, but smaller folders are the better fix.
- **A plan also runs code.** `terraform plan` on a pull request executes that branch before anyone
  has reviewed it. Give pull requests their own read-only role, and allow `terraform-deploy` only
  after the merge.
- **Console changes cause drift.** If someone fixes something by hand, the code no longer matches
  the account. Run `terraform plan` every night and report any difference.
- **Some pieces must exist first.** The pipeline can't run without the state bucket and the
  pipeline role. Create them once from a small separate folder, and write down how. Each new
  account also needs its `terraform-deploy` role before the pipeline can enter.

## Summary

- Nonprod and prod have separate repositories. The folders follow the accounts, and each one is
  small enough to limit a mistake.
- The state lives in S3, versioned, encrypted, and locked with `use_lockfile`. Only the pipeline
  reads it.
- The pipeline proves who it is with OIDC, assumes `terraform-pipeline`, and from there assumes
  `terraform-deploy` in the target account. It stores no long-lived AWS key.
- A colleague reviews every plan before the change is applied.

The pipeline can now build in every account, but the networks inside them aren't connected yet. The
[next chapter](/vikki-03-networking/) connects them and decides how traffic enters and leaves the
bank.
