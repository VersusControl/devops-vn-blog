---
layout: post
title: "Networking for Multiple AWS Accounts"
series: "Banking Infrastructure on Cloud"
series_url: /vikki-banking-infrastructure-on-cloud/
part: 3
date: 2024-07-08
author: Quan Huynh
subtitle: "How to give every AWS account its own network, connect them through one hub, and control every way in and out."
tags: [aws, banking, networking, vpc, transit-gateway]
image: /assets/images/posts/vikki-03-networking/cover.svg
---

A payment service in the workload account needs to call a system in the bank's own data center. On
the first test, nothing arrives. The firewall and the application are both fine. The problem is that
the cloud network and the data center use the same addresses, `10.0.0.0/16`. AWS treats the data
center's address as one of its own, so the request never leaves the cloud network. Translating
addresses between the two sides can work around this, but the clean fix is to rebuild one of the
networks.

A mistake like this is made when the first network is created, and often noticed only months later.
This chapter covers the few network decisions that are expensive to change, and how to get them right
early. By the end you will be able to:

- plan address ranges that don't overlap with each other or with the data center;
- decide whether accounts share one network or each get their own;
- connect many networks through one hub instead of dozens of links;
- send all traffic in and out through places where the bank can check it and block it.

> **Note:** Updated in December 2026, and checked against the AWS documentation. Nothing was
> deployed. Address ranges and names are examples.

## Four Words You Need First

- A *VPC* (virtual private cloud) is a private network inside AWS. Servers, databases, and load
  balancers live in one.
- A *CIDR block* is its range of addresses, written like `10.20.0.0/16`. The number after the slash
  sets the size, and a smaller number means more addresses: `/16` has 65,536, and `/24` has 256.
- A *subnet* is a part of the VPC with its own smaller range. A *public* subnet has a direct route to
  the internet. A *private* one doesn't.
- A *route table* tells the network where to send traffic. Each line, called a *route*, says "for this
  address range, go that way".

## Plan the Addresses First

To connect two networks directly, their address ranges must not overlap. In a bank, that includes
networks outside AWS, such as the data center, the branch offices, and the partners. So before you
create the first VPC, ask the data center team which ranges are already used.

Then reserve one large block for AWS and cut it into pieces by environment and account:

```text
10.64.0.0/10      reserved for AWS (the data center uses other ranges)

10.64.0.0/13      nonprod
  10.64.0.0/16    networking-nonprod
  10.65.0.0/16    workload-nonprod
  10.66.0.0/16    data-nonprod
  ...
10.72.0.0/13      prod
  10.72.0.0/16    networking-prod
  10.73.0.0/16    workload-prod
  ...
10.80.0.0/12      free, for later
10.96.0.0/11      free, for later
```

Now you can tell from an address where it belongs: `10.73.x.x` is always the production workload
account. A firewall can block nonprod from reaching prod with one rule, because each environment is
one block.

Each account gets a `/16`. If it needs several VPCs, such as one for `dev` and one for `uat`, cut the
`/16` into smaller ranges, one per VPC.

To choose the size of each VPC, count what needs an address, and leave room to grow:

- AWS keeps five addresses in every subnet for itself. A `/28` has 16 addresses, and you can use 11.
- An Application Load Balancer spreads web requests over several servers. In each *Availability Zone*
  it uses (a separate group of data centers in one AWS region), it needs a subnet of at least `/27` with
  [eight free addresses](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html).
- On Amazon EKS, the AWS Kubernetes service, every Pod takes an address from the VPC by default. A
  cluster usually needs more addresses than anything else, so give it the largest subnets.

> **Tip:** Avoid `172.17.0.0/16`. Docker uses it by default, and
> [some AWS services do too](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-cidr-blocks.html).

You can add more ranges to a VPC later, but you can't change its first one. Write the plan down, or
manage it with Amazon VPC IPAM, an AWS service that hands out ranges and prevents overlaps.

## One Shared Network, or One per Account?

There are two ways to give a dozen accounts a network.

![Two options: accounts share the networking account's subnets, or each account has its own VPC connected through a Transit Gateway](/assets/images/posts/vikki-03-networking/shared-or-own.svg)

**One shared network.** The networking account owns the VPCs and shares their subnets with the other
accounts. You manage routes in one place and pay for fewer parts. But a mistake in the shared network
can affect every account. Sharing also works only inside one AWS organization, so moving an account
out later means rebuilding its network.

**One network per account.** Every account has its own VPC, and accounts can reach each other only
where you connect them. There are more parts to manage, but the wall between accounts from
[chapter 1](/vikki-01-aws-account-management/) also covers the network.

This design uses one network per account. Most of the extra work is building the same thing again, and
Terraform modules from [chapter 2](/vikki-02-provisioning-infrastructure/) handle that. For a small
company with two or three accounts, sharing is a reasonable choice.

## The Networking Account: Every Way In and Out

If each account had its own connection to the internet, the bank would have to protect a dozen of
them. So the other accounts have none. All traffic enters and leaves through the networking account of
its environment, `networking-nonprod` or `networking-prod`. A full networking account has four VPCs,
each with one job:

![Networking account with four VPCs: ingress from the internet, egress to the internet, integration for partners, and security with a firewall between networks](/assets/images/posts/vikki-03-networking/networking-account.svg)

- **Ingress VPC**, for traffic coming in from the internet. The public load balancers
  live here. AWS WAF, a *web application firewall*, checks each web request for known attacks before it
  goes on to an application in another account.
- **Egress VPC**, for traffic going out to the internet. Servers in private subnets sometimes need the
  internet, for example to download updates. They go out through a *NAT gateway* here, which allows
  connections that start from the inside but not from the outside. It also gives the traffic a fixed
  public address, so an outside service can allow only that address.
- **Integration VPC**, for partners. Connections to payment networks and other companies end here,
  separate from customer traffic.
- **Security VPC**, for inspection. In production, traffic between networks passes through a firewall
  here before it reaches its destination. You can use AWS Network Firewall or a firewall product the
  bank already knows. (This VPC is in the networking account. It isn't the Security account from
  chapter 1.)

In nonprod, you can start with ingress and egress only. The firewall costs money every hour, even when
nobody is testing.

## Connect Everything Through One Hub

The simplest way to connect two VPCs is *peering*, a direct link between them. It's cheap and fast.
But peering is
[not transitive](https://docs.aws.amazon.com/vpc/latest/peering/vpc-peering-basics.html#transitive-peering):
if A is linked to B, and B to C, then A still can't reach C. Every pair that needs to talk must have
its own link. To connect every VPC to every other one, three VPCs need 3 links, and nine need 36.

An AWS *Transit Gateway* works as a hub. Each VPC connects to it once, through an *attachment*, so
nine VPCs need nine attachments.

![Every VPC attaches once to one Transit Gateway, and the data center reaches it through a Direct Connect gateway](/assets/images/posts/vikki-03-networking/transit-gateway.svg)

A VPC that joins the hub doesn't have to reach every other VPC. The Transit Gateway has its own route
tables, and the bank uses them to decide which networks can talk:

- Nonprod and prod use different route tables, or different Transit Gateways. Neither has a route to
  the other.
- Traffic to the internet goes only to the egress VPC.
- In production, traffic between accounts goes through the security VPC first.

If the hub has no route between two networks, traffic can't pass through it, even if a team opens its
own firewall rules too wide.

> **Tip:** With AWS Network Firewall, you can also
> [attach the firewall straight to the Transit Gateway](https://docs.aws.amazon.com/network-firewall/latest/developerguide/tgw-firewall.html).
> Then you don't need a separate security VPC.

## Connect the Data Center

A bank's cloud nearly always has to reach systems in its own data center. *AWS Direct Connect* is a
private line from the data center to AWS that doesn't use the public internet.

Connect it to the hub, not to a single VPC. On the AWS side, the line connects to a
[*Direct Connect gateway*](https://docs.aws.amazon.com/directconnect/latest/UserGuide/direct-connect-transit-gateways.html),
and that gateway is linked to the Transit Gateway. Every account can then reach the data center, as
long as the route tables allow it.

> **Warning:** An earlier version of this chapter ended the line in the integration VPC. With that
> setup, the data center can reach only that one VPC, because AWS doesn't pass traffic from a private
> line through one VPC into another.

Plan for three things:

- **Time.** Ordering a line can take weeks or months, so start early.
- **Encryption.** Direct Connect doesn't encrypt traffic by default. If the bank's rules require
  encryption, you have to add it.
- **Failure.** Have a second line, or a VPN (an encrypted connection over the internet), as a backup.

## Follow One Request

A customer opens the banking app to check a balance. In production, the request takes this path:

![One request in four steps: WAF in the ingress VPC, the firewall, the application in the workload VPC, then past the firewall again to core banking in the data center](/assets/images/posts/vikki-03-networking/one-request.svg)

1. The request arrives from the internet at the load balancer in the ingress VPC, and AWS WAF checks
   it.
2. It goes to the Transit Gateway, which sends it to the firewall in the security VPC.
3. The firewall allows it, and the Transit Gateway passes it to the application in the workload VPC.
4. The application needs the *core banking system*, which keeps the accounts and balances. Its call
   goes back to the Transit Gateway, past the firewall again, and through the Direct Connect gateway
   into the data center.

When a request fails, check these points in the same order to find where it stopped.

## What This Design Costs You

- **Money.** The Transit Gateway charges by the hour for each attachment, and for each gigabyte. The
  firewall and the NAT gateway also charge by the hour and by the gigabyte. Keep heavy traffic, such as
  an application and its database, inside one VPC. For S3, use a *gateway endpoint*, a free private
  route from the VPC to S3 that avoids the NAT gateway.
- **Speed.** Each extra stop adds a small delay. It adds up when services in different accounts call
  each other many times for one request.
- **Waiting for one team.** Every new connection needs the networking team. Keep the routes in
  Terraform, so other teams can propose a change as a pull request.
- **Shared parts.** If the NAT gateway, the firewall, or a load balancer fails, many applications fail
  with it. Run each of them in at least two Availability Zones.

## Summary

- Collect the address ranges already in use, reserve one block for AWS, and give each environment a
  separate part of it. The first range of a VPC can't be changed.
- Each account gets its own network. Internet traffic enters and leaves only through the networking
  account.
- A Transit Gateway connects all VPCs with one attachment each, and its route tables decide who can
  talk to whom.
- Direct Connect reaches the hub through a Direct Connect gateway, so one line can serve every
  account.

The accounts are now connected. The [next chapter](/vikki-04-kubernetes-infrastructure-for-scale/)
builds the Kubernetes clusters in the workload account and shows how they grow on busy days and
shrink again afterward to save money.
