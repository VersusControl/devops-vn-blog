---
layout: page
title: "Securing Enterprise Applications on AWS with Claude"
permalink: /aws-security-with-claude/
cover: /assets/images/series/aws-security-with-claude.svg
---

Lantern is a fictional e-commerce platform. Customers shop on its website, sellers run their stores
on it, and delivery and payment companies connect to it. It has run on AWS for two years, in five
accounts. To launch on time, the team put some security work on a list called "later".

Then the platform was hacked. An attacker came in through the public website, an old Node.js server
with no firewall in front of it, and copied the customer data. Nobody on the team noticed. A customer
did.

This series follows the team as they retrace the attack, step by step. Then they close one gap at a
time, and at the end they face the same attack again.

AWS services protect the accounts. Claude, with read-only access, helps explain what the team has and
what an alert means. A person makes every change.

## The team

- **Mai** built the platform on AWS and wrote the "later" list.
- **Duc** runs the website, a Node.js server whose updates had waited for months.
- **Linh** looks after the money and asks what every new service costs.
- **Hana** runs Lantern and wants to know how this could happen.
- **Jack** is the name the team gave to the attacker.

## Who it's for

Anyone who has used AWS a little, enough to know what a server and an account are. You don't need to
be a security specialist.

## What you need

Chapter 1 is a story, so there is nothing to install. Chapter 2 has one read-only script that needs
the AWS CLI. When a chapter has console steps or commands, you can try
them in your own AWS account. It will tell you what each one does and what it may cost.

## Series

1. [The Day We Got Hacked](/aws-security-claude-01-the-day-we-got-hacked/): An attacker came in through our public website. A customer noticed before we did.
2. [The AWS Organization We Built Fast](/aws-security-claude-02-the-aws-organization-we-built-fast/): We follow the attacker through our five AWS accounts, from the website to the customer data.
3. The Security We Left Off (*coming soon*): Find the gaps with Claude and read-only access.
4. The Website We Left Exposed (*coming soon*): Protect a public Node.js server with AWS WAF and Amazon Inspector.
5. The Alarm We Never Turned On (*coming soon*): Detect attacks with Amazon GuardDuty.
6. The Server That Could Do Everything (*coming soon*): Cut permissions down with IAM Access Analyzer.
7. The Logs We Can't Lose (*coming soon*): Protect the evidence with CloudTrail and Config.
8. The Limits We Never Set (*coming soon*): Block risky actions with Control Tower and SCPs.
9. The Customer Data We Left Open (*coming soon*): Lock it down with S3, KMS, Secrets Manager, and Macie.
10. The API We Never Tested (*coming soon*): Protect API Gateway, then test it with AWS Continuum.
11. The Alerts We Never Saw (*coming soon*): Bring them together in AWS Security Hub.
12. The Bill We Were Afraid Of (*coming soon*): What AWS security really costs, and how to keep it low.
13. The Attack We Catch This Time (*coming soon*): Investigate and respond with Claude.
