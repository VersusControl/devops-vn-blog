---
layout: post
title: "AWS Account Management"
series: "Banking Infrastructure on Cloud"
series_url: /vikki-banking-infrastructure-on-cloud/
part: 1
date: 2024-07-02
author: Quan Huynh
subtitle: "Why a bank splits its AWS setup into many accounts, which accounts to create first, and how people sign in to all of them from one place."
tags: [aws, banking, cloud, aws-organizations, security]
image: /assets/images/posts/vikki-01-aws-account-management/cover.svg
---

A small team usually starts with one AWS account. The test servers, the production database, the
build pipeline, and the bill all live in the same place. It works until a developer who should
only touch the test environment deletes something in production, or one leaked key opens
everything at once.

A bank can't accept that risk, so its first design decision is how to split the work across AWS
accounts. This chapter covers that decision. By the end you will be able to:

- explain what an AWS account protects you from, and what it doesn't;
- choose a first set of accounts for a bank or any other regulated system;
- control all of them from one place with AWS Organizations and Control Tower;
- let people sign in once and reach only the accounts they need.

> **Note:** Updated in December 2026. This series describes a reference design for a digital bank,
> based on experience building one. It is not the design of any real bank, and names, account IDs,
> and domains are examples.

## An AWS Account Is a Wall

An *AWS account* is a container for resources such as servers and databases, and the strongest
boundary AWS gives you between two sets of them. By default, a user or server in account A can't
read or change anything in account B. Someone has to allow it on purpose, on both sides.

That wall solves four problems for a bank:

- **Damage stays contained.** A leaked key or a wrong command in the test account can't reach the
  production database, unless someone has opened access between the two.
- **Limits aren't shared.** AWS sets *service quotas* (the maximum number of servers, IP
  addresses, and so on) per account. A load test can't use up the production limit.
- **Access rules get simpler.** "Developers can't enter the production account" is easier to
  check, and to show an auditor, than hundreds of rules inside one shared account.
- **Costs are clear.** Each account has its own line on the bill.

The wall doesn't protect resources from each other inside the same account. A stolen administrator
key for the production account still opens everything in production, so you need careful permissions
there too.

Many accounts also mean more to manage. Networks have to be connected, people need access to
several accounts, and the same security settings have to exist everywhere. The rest of this chapter
shows how to handle access and settings from one place instead of by hand in every account.

## Which Accounts to Create

To decide where something belongs, ask two questions: which environment is it, and what job does it
do?

For environments, two groups are enough to start. *Prod* serves real customers. *Nonprod* holds
everything else, such as development, testing, and staging. For jobs, a bank usually needs these:

| Account | Its job |
|---|---|
| Networking | The only way in and out. All traffic to the internet and to the bank's data center passes here, so it can be checked and logged |
| Workload | Runs the applications, their databases, and caches |
| Operation | Runs the pipelines that build and change the other accounts |
| Observability | Collects metrics, logs, and traces |
| Data | Collects and processes data for reports |

![Five jobs, each with a nonprod and a prod AWS account, plus one log archive and one security account for the whole company](/assets/images/posts/vikki-01-aws-account-management/accounts-map.svg)

Put the two answers together and each account gets a clear name, such as `networking-nonprod`,
`workload-nonprod`, `networking-prod`, and `workload-prod`. Five jobs in two environments make ten
accounts.

Two more accounts exist only once, for the whole company:

- **Log archive** keeps a copy of the audit logs from every account. Almost nobody can enter it, so
  an attacker who takes over a workload account can't erase the traces.
- **Security** (also called audit) is where the security team sees findings, meaning the problems
  that AWS security services detect, from all accounts.

You don't need all twelve accounts on the first day. A smaller team can begin with
`workload-nonprod`, `workload-prod`, and the two company-wide accounts, and split further when a
real reason appears: a different owner, a different level of risk, or a quota that keeps getting in
the way. But keep production separate from the start, because moving a running database to another
account later is hard work.

> **Tip:** A new AWS organization is limited to
> [10 accounts by default](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html).
> The full design in this chapter goes over that, so ask AWS to raise the limit early.

## One Place to Control All of Them

Twelve separate accounts would mean twelve bills and twelve copies of every rule.
[AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_introduction.html)
groups the accounts under one *management account*, which creates the other accounts and pays the
bill for all of them.

Accounts are sorted into *organizational units* (OUs), which work like folders. A rule attached to
an OU applies to every account inside it. Our bank uses three: Security for the log archive
and security accounts, Infrastructure for networking, operation, and observability, and Workloads
for the applications and data, split into nonprod and prod.

![Management account above the Security, Infrastructure and Workloads OUs, with an SCP on Workloads that applies to its nonprod and prod accounts](/assets/images/posts/vikki-01-aws-account-management/organization.svg)

The most useful kind of rule is a *service control policy* (SCP). An SCP sets the outer limit of
what an account can do. In the diagram, one SCP on the Workloads OU covers all four accounts below
it.

For example, AWS CloudTrail records who did what in an account, and a *trail* is the setting that
saves those records. This SCP stops anyone in the accounts from stopping or deleting a trail:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ProtectAuditLog",
      "Effect": "Deny",
      "Action": [
        "cloudtrail:StopLogging",
        "cloudtrail:DeleteTrail",
        "cloudtrail:UpdateTrail",
        "cloudtrail:PutEventSelectors"
      ],
      "Resource": "*"
    }
  ]
}
```

An administrator inside the account gets "access denied" for these actions, and so does the
*root user*, the all-powerful login tied to the account's email address. An SCP never gives
permissions, though. People still need a normal permission for everything they do.

> **Warning:** SCPs don't apply to the management account itself. Keep it almost empty: no
> applications, no databases, and as few people as possible. Whoever controls it controls every
> other account.

### Where Control Tower Fits

You can build this structure by hand, or let
[AWS Control Tower](https://docs.aws.amazon.com/controltower/latest/userguide/what-is-control-tower.html)
build the base for you. It sets up a *landing zone*: a ready-made organization with logging, sign-in,
and a set of security rules that it calls *controls*. It also creates new accounts from a template
and warns you when someone changes an account away from the standard, which AWS calls *drift*.

The tradeoff is freedom. Control Tower expects things to be done its way, and an organization that
already has many accounts needs planning before it can move in. For a new setup, start with
Control Tower. For an old one, first check what it would change.

## Sign In Once, Reach the Right Accounts

An engineer may need three accounts, and an auditor may need read-only access to all of them. If you
create a separate user with a password in every account, some of those users will be forgotten, and
they keep working after the person has left.

[AWS IAM Identity Center](https://docs.aws.amazon.com/singlesignon/latest/userguide/what-is.html)
solves this with one sign-in page for all accounts. It has three parts:

- A person or group, usually from the directory the bank already uses for its staff.
- A *permission set*, which is a named list of what someone may do, such as `ReadOnly` or
  `Developer`.
- An *assignment*, which connects the two to an account. In the diagram, the group `payments-team`
  has two: `Developer` in `workload-nonprod` and `ReadOnly` in `workload-prod`.

![payments-team signs in once to IAM Identity Center and gets Developer in workload-nonprod and ReadOnly in workload-prod, with temporary credentials](/assets/images/posts/vikki-01-aws-account-management/identity-center.svg)

After signing in, the engineer sees only the accounts assigned to them and picks one. AWS then hands
out temporary credentials. They expire after one hour by default, and you can extend that to twelve.
No account holds a separate password or a long-lived access key that could leak.

When someone leaves the bank, you disable one person in one place, and they can't sign in to any
account. Credentials they already have can keep working until they expire, which is a good reason to
keep that time short.

## Common Mistakes

- **Running applications in the management account.** It's the one account your SCPs can't protect.
- **Creating accounts by team name.** Teams get renamed and merged. Jobs such as networking and
  data change far less.
- **Keeping old IAM users "just in case".** Every leftover user with an access key gives an
  attacker a way around Identity Center.
- **Forgetting the root user.** Every account has its own, not only the management account. Protect
  it with multi-factor authentication (MFA) and don't use it for daily work.

## Summary

- An AWS account limits how far a mistake or a stolen key can spread.
- Split accounts by environment and by job, and keep production separate from the start.
- AWS Organizations groups the accounts, and SCPs set limits that even an account administrator
  can't cross.
- Control Tower builds the base of this structure, as long as you accept its way of doing things.
- IAM Identity Center gives each person one sign-in and only the accounts they need.

New accounts start almost empty. The [next chapter](/vikki-02-provisioning-infrastructure/) shows
how to build infrastructure in them with Terraform, run from the Operation account.
