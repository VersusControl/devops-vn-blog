---
layout: post
title: "The Day We Got Hacked"
series: "Securing Enterprise Applications on AWS with Claude"
series_url: /aws-security-with-claude/
part: 1
date: 2026-12-26
author: Quan Huynh
subtitle: "An attacker came in through our public website. A customer noticed before we did."
tags: [aws, security, claude, devsecops, ecommerce]
image: /assets/images/posts/aws-security-claude-01-the-day-we-got-hacked/cover.svg
---

The email arrived on Sunday morning, between two questions about late deliveries.

"I only ever used this address for your shop," a customer wrote. "Why is it for sale on the
internet, together with everything I bought?"

By Sunday evening we had eleven more emails like it. Our website was running. Every dashboard was
green. And our customer data was for sale.

This is the story of how an attacker got into our platform, starting from nothing but the address of
our website. It's also the reason for this series: we go back to everything we left open, and close it.

> **Note:** Lantern, its people, and this attack are fictional. The weak points are real and common.
> This chapter is a story, so there is nothing to install or run, and it contains no attack
> instructions.

## Our Platform

Lantern is an e-commerce platform. Customers shop on our website, sellers run their stores on it, and
delivery and payment companies connect to it. It runs on AWS, and four of us matter for this story:

- **Hana** runs Lantern.
- **Mai** built the platform on AWS two years ago, in the few weeks before launch.
- **Duc** runs the website, a Node.js server.
- **Linh** looks after the money, including the AWS bill.

Anybody in the world can open our website. That's the point of a shop. A request comes in from the
internet, reaches a *load balancer* that receives all visitors, and goes on to the Node.js server.

Two things were wrong with that path, and we knew about both of them.

The first was that nothing checked the requests. A *web application firewall* (WAF) sits in front of a
website, looks at each request, and can block the ones that look like an attack. We didn't have one.

The second was the server. It ran an old version of Node.js, and the updates had been waiting for
months. Updating meant testing the checkout again, and there was always a sale coming up.

## Friday Night

We put this together later, and [chapter 2](/aws-security-claude-02-the-aws-organization-we-built-fast/)
shows how. Some of the times are our best guess. On the night itself, we knew nothing.

![Friday night, what he did and what we saw. Around 9 p.m. he sends thousands of strange requests, and there is no WAF. Around 9:30 p.m. he finds our old Node.js server. By 10 p.m. he runs his own program on our server. Before midnight he copies the customer data. Each time, all we saw was: Website is up. On Sunday morning, a customer's email says their address is for sale on the internet.](/assets/images/posts/aws-security-claude-01-the-day-we-got-hacked/friday-night.svg)

**Around 9 p.m., somebody started testing our website.** Thousands of strange requests came in:
probably pages that don't exist, forms filled with nonsense, broken data. A customer never does that.
A WAF can block many requests like these, and it keeps a record of them. We had none, so they all went
straight to the server.

**Around 9:30, he found the old server.** In December 2026, the Node.js project had announced
[a serious bug](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability) in
version 26. A specially made request can crash the server, and in some setups it lets the sender run
his own programs on it. The fix was an update. We hadn't installed it.

**By 10 p.m., he was inside.** He was running his own program on our web server. From there, he didn't
need another bug. Our server was allowed to use other parts of our AWS accounts, so now he was too.

**Before midnight, he had the customer data.** Names, addresses, and orders.

It took about three hours. During that time the website never went down, and customers kept buying.

## Saturday

On Saturday, nothing happened. That's the part we still talk about.

Duc looked at the website in the morning, as he always does. It was fast. The number of requests had
gone up on Friday evening, but that happens before every weekend. Nobody got a message, because we
had never set one up. If the customer hadn't written to us on Sunday, we might still not know.

## Sunday

Duc took the web server offline and started a new one with the updated Node.js. Mai went through our
AWS accounts and switched off every access key she didn't recognize. By midnight we thought he was
out. We weren't sure.

Then Hana asked the questions that every customer would ask on Monday.

"How did he get in? What did he take? Is he still here?"

We could answer the first one, more or less. We couldn't answer the other two.

## The List Called "Later"

That night, Mai opened a file she hadn't looked at in two years. She had written it the week before
launch, when we decided what could wait. It was called `later.md`.

![A list called Later with six boxes, none ticked, each with its excuse. Put a firewall in front of the website: after launch. Update the Node.js server: after the next sale. Turn on attack detection: ask Linh about the cost. The server role can do too much: it works, do not touch it. Decide who gets the security alerts: we do not have any yet. Check who can open the customer files: only us, probably.](/assets/images/posts/aws-security-claude-01-the-day-we-got-hacked/later-list.svg)

None of the six lines was ticked.

The first two lines were the way he came in. The others were the reason he got so far, and the reason
nobody noticed. The Node.js bug was new, but keeping that server updated had been on the list since
before launch.

Nobody had ever said "we won't protect the customer data". We had only agreed, six times, to do
something a little later. Then the launch went well, and nobody was responsible for the file anymore.

### "Who Makes Mistakes This Easy?"

Let me step out of the story for a moment, because I know what some of you are thinking. A public
website with no firewall? An update that waits for months? How can a real team make mistakes this
easy?

You're right, they are easy mistakes. But we are human, and we still make them, mostly on busy days
when everything else seems to work. Ours is only one example. There are many other ways in.

Look at Binance, one of the biggest crypto exchanges in the world. It has far more money and far
more security people than we do. In October 2026 it lost about $6.3 billion. The attackers didn't
start with a clever trick against its servers. By
[Binance's own account](https://fortune.com/2026/11/03/binance-hack-details-linkedin/), they
contacted one of its engineers about a new job, took him through two rounds of fake interviews, and
got him to download an "assignment". From his laptop, they went on into the company.

One company is attacked through its website, another through an employee's laptop. Nobody can close
every door, and I won't promise that this series makes you perfectly safe.

What we can do is our best. We can stop leaving open the doors that AWS already lets us close. And
when somebody still gets in, we can make sure we notice early.

## Why Us?

"But who would want to attack us?" asked Duc. "We're not a bank."

For a long time, that was a good argument. Attacking a company like ours took too much work. An
attacker had to study our website, find a way in, learn how our AWS accounts are connected, and then
find the data worth stealing. A skilled person could need days for that, and a bank was a better use
of those days.

AI has changed that. In September 2026, Anthropic
[published a report](https://www.anthropic.com/threat-intelligence-report-september-2026) on
criminals who had misused its AI, Claude. The report describes attackers handing the slow part to AI:
exploring systems, writing the tools, and sorting through what they stole. Some break-ins were
finished in two to three hours, and a single person could work on dozens of victims at once. Retail
companies were among them.

![Before, one attacker spent days on one bank and ignored Lantern; now one attacker with AI needs hours and reaches many stores, Lantern included](/assets/images/posts/aws-security-claude-01-the-day-we-got-hacked/what-changed.svg)

One detail in the report matters more than the speed. None of these attacks relied on a new trick.
The attackers used stolen passwords, systems that hadn't been updated, and services left open to the
internet. That was us: an old server, open to the internet, with nothing in front of it.

## "So Turn Everything On"

That was Hana's first reaction, and many people would say the same. AWS has a security service for
most of the lines on the list. Why not switch them all on tonight?

"What would that cost?" asked Linh.

"And who would read all the alerts?" asked Mai.

We have five AWS accounts, and they can produce hundreds of security messages. Mai had seen that at an
earlier job. For the first week, everybody read them. A month later, people had set up their email to
move them into a folder that nobody opened.

A big company hires a security team for that. We couldn't afford one.

"The attackers in that report used Claude to understand systems they had never seen," Mai said. "We
could use it to understand our own."

## Our Five Rules

First thing on Monday morning, we agreed on five rules. The rest of this series follows them.

1. **One gap at a time.** Each chapter takes one security problem, explains it, and fixes it.
2. **AWS protects the accounts, and Claude helps explain them.** Claude can read the accounts but
   can't change them. A person makes every change.
3. **Every fix needs a clear reason.** It must stop an attacker like this one, or make sure somebody
   notices him. If it does neither, we don't switch it on.
4. **Linh sees the price first.** Each chapter says what its fix costs.
5. **We replay the attack.** At the end of the series, we go through the same Friday night again, step
   by step, and see how far he gets this time.

## Before You Read On

You don't need to be a security specialist for this series. You should have used AWS a little, enough
to know what a server and an account are. When a chapter has console steps or commands, you can try
them in your own account. It will tell you what each one does and what it may cost.

There are three things you can do now:

- **Look at your own public website.** Is there a WAF in front of it? Which version does the server
  run, and when was it last updated?
- **Ask who would notice.** If somebody got in tonight, who would find out, and how? "We'd see it in
  the logs" only counts if you can name the person who reads them.
- **Write your own `later.md`.** List what you skipped and the reason you gave at the time. Tick off
  each line when you fix it.

We still had to answer Hana's other questions. In the
[next chapter](/aws-security-claude-02-the-aws-organization-we-built-fast/), we draw our five AWS
accounts on a whiteboard and follow the attacker, step by step, from the website to the customer data.
