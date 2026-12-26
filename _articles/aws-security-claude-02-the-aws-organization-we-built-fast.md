---
layout: post
title: "The AWS Organization We Built Fast"
series: "Securing Enterprise Applications on AWS with Claude"
series_url: /aws-security-with-claude/
part: 2
date: 2026-12-26
author: Quan Huynh
subtitle: "We follow the attacker through our five AWS accounts, from the website to the customer data."
tags: [aws, security, control-tower, claude, incident-response]
image: /assets/images/posts/aws-security-claude-02-the-aws-organization-we-built-fast/cover.svg
---

Later on Monday morning, Mai drew five boxes on the whiteboard and gave Duc a red pen.

"You know the website best," she said. "Show us where he went. I'll look for proof in the logs."

"Does he have a name?" asked Linh.

We didn't know it, so we called him Jack. As far as we could tell, he had started with no password, no
key, and no friend inside our company. He had a laptop, probably an AI that did the boring work, and
one thing that every customer has too: the address of our website.

Hana had asked three questions the night before. How did he get in? What did he take? Is he still
here? This chapter is how we looked for the answers.

By the end of it you will be able to:

- explain what each account in a common AWS setup is for;
- follow an attack from a public website to private data;
- tell the difference between something that is recorded and something that somebody notices;
- take a first look at your own accounts with one script.

> **Note:** Lantern, its people, and Jack are fictional, and this chapter contains no attack commands.
> The script was tested on December 26, 2026 against
> [AWS Emulator](https://github.com/aws/aws-emulator) 1.0.1395, not against a real AWS account.

> **Code for this chapter:**
> [_resource/aws-security-with-claude/02-first-look](https://github.com/VersusControl/devops-vn-blog/tree/main/_resource/aws-security-with-claude/02-first-look)

## The Five Boxes

An *AWS account* is a separate space with its own servers, data, and permissions. *AWS Organizations*
groups many accounts under one company, and *Control Tower* sets up that structure for you, with
shared logging and sign-in. We have five:

| Account | What it's for |
| --- | --- |
| Management | Control Tower and the bill. It controls the others. |
| Log archive | Copies of the activity logs from every account. |
| Audit | Meant for security work. Nobody has used it yet. |
| Application | The shop: the website, the orders, the payments. |
| Data | Customers, addresses, orders, and sellers' payouts. |

![Our five AWS accounts. Visitors enter the application account through the website, a load balancer and a Node.js server on EC2. The app and partners enter through API Gateway. The application account may enter the data account.](/assets/images/posts/aws-security-claude-02-the-aws-organization-we-built-fast/five-accounts.svg)

Two doors lead in from the internet, and both are in the application account. One is the website, a
Node.js server behind a load balancer. The other is the API that the mobile app and partners use. He came in through the website. The API gets its own
chapter later.

> **Note:** AWS has since renamed two of these. From Control Tower landing zone 4.0, the docs call log
> archive the *CloudTrail administrator account* and audit the
> [*Config aggregator account*](https://docs.aws.amazon.com/controltower/latest/userguide/special-accounts.html).
> Our setup is older, so this series keeps the short names.

## Where Jack Went

Duc started at the website and drew a red line. At each step, Mai searched our logs. Sometimes she
found proof. Sometimes there was nothing to find, and we had to work it out from what came next.

![Jack's path in eight steps, from strange requests to copying the customer data. Steps 4 to 7 are written down, step 6 is blocked, and nobody is told about any step.](/assets/images/posts/aws-security-claude-02-the-aws-organization-we-built-fast/eight-steps.svg)

**1. He tested the website.** The load balancer keeps a simple count of requests, and the count went
up on Friday around 9 p.m. Who sent them, and what was in them? We can't say, because we never turned
on its detailed logs. With no *web application firewall* (WAF) in front, nothing had checked the
requests or stopped them.

**2. He used the old Node.js server.** The website's program had crashed and restarted several times
that evening. Together with the
[bug in our old version](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability),
that's the most likely way in. We think that after one of those restarts, he was running his own
program on our server.

Duc looked at the board for a while. "I'd been putting off the updates for months," he said.

**3. He took the server's identity.** Our website needs to talk to other AWS services, so its server
has a *role*, a set of permissions that AWS gives it. With the role come temporary credentials, which
any program on the server can ask for. Jack's program asked too. AWS doesn't record that.

**4. He tried what the role could do.** Here Mai found the first real proof. Around 10 p.m., our web
server's role was suddenly used from an address outside AWS, and it asked for things a website never
needs. Before launch, something hadn't worked, so Mai had given the role far more than necessary, and
then it worked. Jack found out that our website was allowed to manage users.

**5. He made his own key.** The server's credentials expire after some hours. So he picked
`ci-deploy`, an old user that nobody remembered, and created an *access key* for it. An access key
works like a password for programs, and it doesn't expire. From then on, he no longer needed the
website.

"So on Sunday, when I replaced the server," said Duc, "he could still get in?"

"Until I switched off that key, two hours later," said Mai.

**6. He tried to turn off the logs.** This is the only thing that failed. Control Tower doesn't let
anybody in the application account switch off its activity logs. Those were the logs Mai was reading
now.

**7. He entered the data account.** Our shop has to read customer data, so the data account lets the
application account in. We had set it up to trust the whole account, not only the one role that needs
the data. `ci-deploy` belonged to that account too, and nobody had ever limited what it could do.

**8. He copied the customer data.** The files are in S3, the AWS storage service. Mai could see that
he had entered the data account at 11:20 p.m. She couldn't see which files he had opened.

Duc put down the pen. The red line went from one side of the board to the other.

## What Did We See That Night?

Mai drew a table with two questions for each step. Did AWS write it down? And was anybody told?

The first question is mostly about *CloudTrail*, the AWS service that records who did what in an
account. Control Tower had switched it on for all five accounts.

| Step | Written down? | Anybody told? |
| --- | --- | --- |
| 1. Strange requests | No. The load balancer counted them, but detailed logs are [off by default](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-access-logs.html). | No |
| 2. The Node.js bug | No. It happens inside the server, where CloudTrail can't see. | No |
| 3. The server's identity | No. The server is allowed to ask for it. | No |
| 4. Trying the permissions | Yes | No |
| 5. A new key | Yes | No |
| 6. Turning off the logs | Yes, and it was blocked. | No |
| 7. Into the data account | Yes | No |
| 8. Copying the data | No. CloudTrail [doesn't record file reads](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/logging-data-events-with-cloudtrail.html) unless you turn that on. | No |

Linh counted the last column. "Zero," she said. "We noticed zero of eight."

Two things in that table bothered Mai more than the zero:

- **Step 6 was the best clue, and nobody saw it.** When somebody tries to turn off the logs and is
  refused, a person should hear about it right away. For us, it was one line in a file that nobody
  opened until Monday. On Friday at that moment, the customer data was still safe.
- **Step 8 left no record.** That's why we have to write to every customer, and not only to the ones
  whose data he took. Apart from the twelve who wrote to us, we don't know who they are.

So we have two different problems. Some things were recorded and nobody looked. Other things weren't
recorded at all. They need different fixes, and buying one product doesn't solve both.

## Hana's Three Questions

By the afternoon, we could answer her, as far as an answer existed:

- **How did he get in?** Through the public website: an old Node.js server with no WAF in front of it.
- **What did he take?** Customer data, because some of it is for sale. We can't say how much he
  copied, so we have to assume all of it.
- **Is he still here?** The server is new, his key is switched off, and we found no other new keys or
  users. We believe he's gone. But we were also sure on Saturday that everything was fine.

"I don't want to hear 'we believe' again," said Hana. "What would have stopped him?"

Mai pointed at the red line. "Most of these steps needed an earlier one. If we had stopped him early
enough, he wouldn't have reached the data."

A WAF would have made step 1 harder, and kept a record of what he tried. The update would have
closed step 2. A smaller role would have stopped him at step 4, even after everything before it had
gone wrong. Any one of these can fail, so this series adds several chances to stop Jack, and several
to notice him.

From now on, every chapter ends with the same count: how many of the eight steps would we notice? It
starts at 0 of 8.

## Take a First Look at Your Own Accounts

You've seen our whiteboard. Now look at your own accounts. This script asks six questions about one
account:

- Which load balancers are open to the internet, and does each have a WAF?
- Which servers have a public address?
- Is *GuardDuty* on? It watches for signs of an attack.
- Is *Security Hub CSPM* on? It collects security findings in one place.
- Is there an *IAM Access Analyzer*? It checks who can reach your resources. (IAM is the AWS service
  for users, roles, and permissions.)
- Which access keys still work?

It only reads. The one exception is that it asks AWS to prepare a *credential report*, a list of users
and their keys, which changes nothing in the account. These questions are free of charge.

You need the AWS CLI and a sign-in with read access. From a copy of this blog's repository, run:

```sh
cd _resource/aws-security-with-claude/02-first-look
./first-look.sh
```

It first prints the account it's looking at, so you can check that you're in the right one. If we had
run it in our application account on that Friday afternoon, the rest would have looked like this:

```text
== Which load balancers are open to the internet, and is a WAF in front?
website: NO WAF

== Which servers have a public address?
none

== Is anything watching for attacks? (GuardDuty)
OFF: not enabled in this Region

== Is there one place for security findings? (Security Hub CSPM)
OFF: not enabled in this Region

== Is anything checking who can reach our resources? (IAM Access Analyzer)
OFF: no analyzer in this Region

== Which access keys still work? (user, created, last used)
ci-deploy 2024-11-18T09:12:44+00:00 N/A
```

Read it the way Jack would have. The website has nothing in front of it, and nothing is watching behind it.
The last line is an old user whose key was never used (`N/A`) and still works.

A few hints for your own result:

- **Start with the account that runs your public website,** then repeat it in the others. Apart from
  the access keys, the answers are for one *Region*, the AWS location your command line is set to.
- **`UNKNOWN` isn't the same as `OFF`.** It means your sign-in wasn't allowed to ask. Find somebody who
  is.
- **It doesn't show every door.** API Gateway, CloudFront, and public storage buckets aren't in it. The
  next chapter makes the complete list.

> **Warning:** Did you find an old key? Don't delete it yet. *Deactivate* it, wait a few days to see
> whether something breaks, and then delete it. A deactivated key can be switched back on, and a
> deleted one can't.

## Summary

- Jack started with only the address of our public website. No WAF, an old server, a role that could
  do too much, and a forgotten user took him the rest of the way.
- Separate accounts help, but only if the access between them is small. Our data account trusted the
  whole application account.
- AWS recorded four of the eight steps, and blocked one of those four. Nobody was told about any of
  them.
- Stopping an attacker at one step can protect the data. Noticing him early gives you time to do it.

The website has a new server now, and the updates that had waited for months took Duc one evening. There's
still no WAF in front of it, and we don't know what else we left open. In the
[next chapter](/aws-security-with-claude/), Claude gets read-only access to all five accounts and
helps us write the full list, starting with everything that's open to the internet.
