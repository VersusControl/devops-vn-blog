---
layout: post
title: "Kubernetes Infrastructure for Scale"
series: "Banking Infrastructure on Cloud"
series_url: /vikki-banking-infrastructure-on-cloud/
part: 4
date: 2024-07-27
author: Quan Huynh
subtitle: "How to run Kubernetes clusters that grow on salary day, shrink at night, and keep payments running in between."
tags: [aws, banking, kubernetes, eks, karpenter]
image: /assets/images/posts/vikki-04-kubernetes-infrastructure-for-scale/cover.svg
---

On salary day, everybody opens the banking app before lunch. Kubernetes does its job and starts more
copies of the payment service. Then the new copies wait. They have no server to run on, and nobody
planned for one to appear.

The usual reaction is to buy enough servers for the busiest hour and keep them running all month.
That works, but most of those servers have nothing to do for the rest of the month.

This chapter shows a better way: clusters that add servers in minutes and remove them when it's
quiet. By the end you will be able to:

- decide where the clusters go in a multi-account setup;
- explain the two kinds of scaling, and why you need both;
- let Karpenter choose servers that fit the work;
- use cheaper Spot servers without risking a payment.

> **Note:** Updated in December 2026. The YAML was checked against the Kubernetes API and Karpenter
> 1.16, but nothing was deployed to AWS. Names and numbers are examples.

## Four Words You Need First

- A *Pod* is one running copy of an application.
- A *node* is a server that Pods run on. On AWS, it's usually an EC2 instance.
- A *cluster* is a group of nodes managed together by Kubernetes.
- *Amazon EKS* is Kubernetes on AWS. AWS runs the control plane, the part that makes the decisions. You
  are responsible for the nodes, unless you ask AWS to manage them too.

## One Cluster per Account and Environment

[Chapter 1](/vikki-01-aws-account-management/) gave each kind of work its own account. The clusters
follow the same lines: workload, data, observability, and operation each have their own, and nonprod
is separate from prod.

![One Terraform EKS module builds separate EKS clusters in the workload, data, observability, and operation accounts of nonprod and prod](/assets/images/posts/vikki-04-kubernetes-infrastructure-for-scale/clusters-per-account.svg)

The picture is simplified. A nonprod account that holds both `dev` and `uat` has one cluster for each.

One big shared cluster would be cheaper and easier to look after. But a mistake or a break-in there
could reach everything in it, and one upgrade would touch every team on the same night. For a bank,
that risk is too high.

The price of separate clusters is repeated work. Each one needs upgrades, monitoring, and *add-ons*,
the extra software a cluster needs for things like networking and DNS. Terraform makes this
manageable: write one EKS module and use it in every account, in the folder layout from
[chapter 2](/vikki-02-provisioning-infrastructure/). Upgrade nonprod first and prod after it, with
the same code.

If an account runs only a few small services, ask whether it needs Kubernetes at all. Not every
account does.

## Two Kinds of Scaling

When traffic grows, two things have to happen, in this order:

![More traffic starts new Pods; one stays Pending until a new node is added](/assets/images/posts/vikki-04-kubernetes-infrastructure-for-scale/two-kinds-of-scaling.svg)

1. **More Pods.** Kubernetes starts more copies of the application. The *Horizontal Pod Autoscaler*
   does this when, for example, CPU use goes over a target. [KEDA](https://keda.sh/) can do it from
   other signals, such as the length of a queue.
2. **More nodes.** If the new Pods don't fit on the existing nodes, they stay in the state `Pending`.
   A node autoscaler sees them and adds a server.

On salary day in the example above, only the first step happened.

Both steps depend on one setting that is easy to skip: *requests*, the CPU and memory you reserve for
each Pod. Kubernetes places Pods by their requests, not by what they really use. If the requests are
too high, you pay for servers that are mostly idle. If they are too low, too many Pods land on one node
and slow each other down. Measure what the application really uses, then set them.

## Let Karpenter Choose the Server

EKS has two well-known node autoscalers.

**Cluster Autoscaler** is the older one. It works with groups of servers, and all servers in a group
should have the [same CPU and memory](https://docs.aws.amazon.com/eks/latest/best-practices/cas.html).
Suppose the group uses servers with 4 CPUs and one waiting Pod needs 1. You get another server with 4
CPUs, and 3 of them stay empty. You can create more groups in different sizes, but then you have more
groups to look after.

**Karpenter** has no groups. It looks at the waiting Pods, adds up what they need, and asks EC2 for a
server that fits. AWS started the project, and it's open source.

![For a Pod that needs 1 CPU, Cluster Autoscaler adds a 4-CPU server with 3 CPUs empty; Karpenter adds a smaller server that fits](/assets/images/posts/vikki-04-kubernetes-infrastructure-for-scale/autoscaler-comparison.svg)

Both can remove nodes that are hardly used. Karpenter can also replace a node with a cheaper one. When
nodes are half empty, it moves the Pods together and removes the nodes that are no longer needed. This
is called *consolidation*.

You tell Karpenter what it may choose from in a *NodePool*. This one suits a nonprod account:

```yaml
apiVersion: karpenter.sh/v1
kind: NodePool
metadata:
  name: general
spec:
  template:
    spec:
      nodeClassRef:
        group: karpenter.k8s.aws
        kind: EC2NodeClass
        name: default
      requirements:
        - key: karpenter.sh/capacity-type
          operator: In
          values: ["spot", "on-demand"]
        - key: karpenter.k8s.aws/instance-category
          operator: In
          values: ["c", "m", "r"]
        - key: karpenter.k8s.aws/instance-generation
          operator: Gt
          values: ["5"]
  disruption:
    consolidationPolicy: WhenEmptyOrUnderutilized
    consolidateAfter: 5m
    budgets:
      - nodes: "10%"
  limits:
    cpu: "200"
```

- `nodeClassRef` points to an `EC2NodeClass`, a second object that holds the AWS details: the machine
  image, the subnets, and the IAM role of the nodes. You have to create it too. It isn't shown here.
- `requirements` lists what is allowed. The wider the choice, the easier it is to find a cheap server.
  - `capacity-type` is how you pay. `on-demand` is the normal price. `spot` is much cheaper, but AWS can
    take the server back. When both are allowed, Karpenter
    [tries Spot first](https://karpenter.sh/docs/concepts/nodepools/).
  - `instance-category` is the server family: `c` has more CPU, `r` has more memory, and `m` is in
    between.
  - `instance-generation` with `Gt` (greater than) `5` allows only generation 6 and newer.
- `consolidationPolicy` lets Karpenter remove nodes that are empty or not well used.
  `consolidateAfter: 5m` makes it wait until no Pod has come or gone on a node for five minutes, so
  nodes don't start and stop all the time.
- `budgets` lets Karpenter remove or replace at most 10% of the nodes at once.
- `limits` stops this pool from growing past about 200 CPUs, so a mistake can't create an endless bill.

One more thing: Karpenter runs as a Pod too, so it can't depend on nodes that it creates itself. Give
it a small, fixed group of nodes, together with other system Pods.

> **Tip:** If you don't want to run Karpenter yourself, look at
> [EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/automode.html). AWS runs Karpenter
> and looks after the nodes for you, and charges a fee for it. A small platform team may find that
> cheaper than its own time.

For a new cluster, choose between Karpenter and Auto Mode. If you already use Cluster Autoscaler and it
works, you don't have to hurry. Move when the wasted servers cost more than the migration.

## Pay Less for the Same Servers

EC2 sells the same server in different ways:

| How you buy | Price | The catch |
| --- | --- | --- |
| On-Demand | Full price | None. Stop whenever you like. |
| Savings Plans | [Up to 72% less](https://aws.amazon.com/savingsplans/compute-pricing/) | You commit to an amount for one or three years. |
| Spot | [Up to 90% less](https://aws.amazon.com/ec2/spot/) | AWS can take the server back with a two-minute warning. |

"Up to" is the best case, so check the prices for your region and server types.

A good order is to let Karpenter remove the waste first, then buy a Savings Plan for what still runs
day and night. If you buy the plan first, you may commit to paying for servers you don't need.

For Spot, ask one question about each job: **what happens if it stops in two minutes?**

![If a job starts again, use Spot; if another copy takes over, test Spot; if it is left half done, use On-Demand](/assets/images/posts/vikki-04-kubernetes-infrastructure-for-scale/spot-or-on-demand.svg)

- **It just starts again.** Tests, image builds, and most nonprod work are like this. Use Spot.
- **Another copy takes over.** A web service with several copies can handle it, if the copies are on
  different servers. Spot is possible, but test it.
- **Something is left half done.** A data migration or an end-of-day calculation can't simply stop.
  Use On-Demand.

In this design, production payments run On-Demand, because the lower price isn't worth the risk of a
failed payment. In the production NodePool, the list of capacity types contains only `on-demand`.

When you use Spot, set up an *interruption queue*, an Amazon SQS queue that receives the two-minute
warnings from AWS. Karpenter reads it and starts a new node while the old one is still running.

## Keep Payments Running While Nodes Come and Go

Nodes now disappear regularly: Karpenter removes them, upgrades replace them, and sometimes hardware
fails. That's fine, as long as an application never has all its copies in one place.

Two settings take care of it. The first spreads the copies over *Availability Zones*, which are separate
groups of data centers in one AWS region. It's the `topologySpreadConstraints` part of this Deployment:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: payments
spec:
  replicas: 3
  selector:
    matchLabels:
      app: payments
  template:
    metadata:
      labels:
        app: payments
    spec:
      topologySpreadConstraints:
        - maxSkew: 1
          topologyKey: topology.kubernetes.io/zone
          whenUnsatisfiable: DoNotSchedule
          labelSelector:
            matchLabels:
              app: payments
      containers:
        - name: payments
          image: example.com/payments:1.4.0
          resources:
            requests:
              cpu: 500m
              memory: 1Gi
            limits:
              memory: 1Gi
```

- `topologyKey` says what to spread over, here the zone. `labelSelector` says which Pods to count.
- `maxSkew: 1` means the number of copies in two zones may differ by one at most. With three zones and
  three copies, each zone gets one.
- `whenUnsatisfiable: DoNotSchedule` makes the rule strict. If the right zone has no room, the new Pod
  waits.
- `requests` reserves half a CPU (`500m`) and 1 GiB of memory for each copy. The memory limit is the most
  a copy may use. If it needs more, Kubernetes stops it and starts it again.

The second setting is a *PodDisruptionBudget*. It says how many copies must keep running while nodes are
being replaced:

```yaml
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: payments
spec:
  minAvailable: 2
  selector:
    matchLabels:
      app: payments
```

![Three payments copies in three Availability Zones; two keep running while one node is replaced](/assets/images/posts/vikki-04-kubernetes-infrastructure-for-scale/spread-and-budget.svg)

`selector` finds the Pods by their label, and `minAvailable: 2` keeps at least two of them running. With
three copies in three zones, Karpenter can replace one node while the other two copies keep serving
customers.

There are limits to know about:

- The budget covers planned work. It can't stop a server from failing or Spot from being taken back.
  Spreading the copies helps there.
- Don't set `minAvailable` to the same number as `replicas`. Then no copy may be moved, and node
  upgrades get stuck.
- The application has to finish its open requests when Kubernetes tells it to stop. By default it has
  30 seconds.

## What to Watch

Set an alert for the first of these, and look at the other three every week:

- **Pods in `Pending` for more than a few minutes.** Karpenter can't find a server, or the pool has
  reached its limit.
- **How much of the reserved CPU is really used.** If it's low, the requests are too high.
- **How close each NodePool is to its limit.** It should have room for the next salary day.
- **Free addresses in the subnets.** Pods use addresses from the VPC, as described in
  [chapter 3](/vikki-03-networking/). When they run out, new Pods can't start, however many servers
  you have.

Test the scaling under heavy load before salary day. New nodes usually need a minute or more to be
ready, so for a peak that you know is coming, raise the minimum number of Pods a few hours earlier.

## Summary

- Each account and environment has its own cluster, built from the same Terraform module.
- Scaling has two parts: more Pods, then more nodes. Both need requests that match real use.
- Karpenter picks servers that fit the waiting Pods and removes the ones that aren't needed. Always
  set a limit.
- Use Spot for work that can start again, and On-Demand for work that can't.
- Spread the copies over zones and set a PodDisruptionBudget, so that nodes can come and go.

The clusters are running and their networks are connected, but an application in one cluster can't yet
find a service in another by its name. In the
[next chapter](/vikki-05-kubernetes-cross-cluster-communication/), it makes that call without
using the public internet.
