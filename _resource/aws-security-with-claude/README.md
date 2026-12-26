# Securing Enterprise Applications on AWS with Claude

Example code for the series
[Securing Enterprise Applications on AWS with Claude](https://devopsvn.tech/aws-security-with-claude/).

| Folder | Chapter | What it does |
| --- | --- | --- |
| `02-first-look/` | 2. The AWS Organization We Built Fast | `first-look.sh`: read-only questions about one account and one Region: load balancers open to the internet and their WAF, servers with a public address, GuardDuty, Security Hub CSPM, IAM Access Analyzer, and access keys that still work |

Tested on 2026-12-26 with AWS CLI 2.37.7 against [AWS Emulator](https://github.com/aws/aws-emulator)
1.0.1395. Not run against a real AWS account.

The scripts need the AWS CLI and read access. `UNKNOWN` in the output means that your sign-in
isn't allowed to ask, or that the command failed. It doesn't mean `OFF`. `first-look.sh` also asks IAM to prepare a credential
report (`iam:GenerateCredentialReport`), which changes nothing in the account.
