---
layout: post
title: "Kubernetes Cross-Cluster Communication"
series: "Banking Infrastructure on Cloud"
series_url: /vikki-banking-infrastructure-on-cloud/
part: 5
date: 2024-08-03
author: Quan Huynh
subtitle: "How an application in one cluster calls a service in another account by name, over a private and encrypted path."
tags: [aws, banking, kubernetes, istio, gateway-api, dns]
image: /assets/images/posts/vikki-05-kubernetes-cross-cluster-communication/cover.svg
---

A payment fails, and the team wants to see where. They need its *trace*, the record of each step the
request took. The payment application runs in the workload account, but traces are collected in the
observability account. Those are two different clusters, in two different networks.

An engineer finds the address of the Pod that collects the traces and puts it into the application's
configuration. It works until the evening, when the Pod is replaced and gets a new address. The next
idea is to give the collector a public address. That would open a path from the internet to the bank's
internal data.

This chapter builds a private path instead. By the end you will be able to:

- explain why Pods in different clusters shouldn't call each other by address;
- give each cluster one private entrance with the Gateway API;
- give services names that every account can use, and that nobody outside can;
- follow one request across two accounts, and check each step when it fails.

> **Note:** Updated in December 2026. The YAML was checked against the Kubernetes API with Gateway API
> 1.7, but nothing was deployed to AWS. Names and domains are examples.

## Inside One Cluster, It's Easy

Pods come and go, and each new Pod gets a new address. So inside a cluster, nobody calls a Pod
directly. They call a *Service*, a fixed name in front of a group of Pods. An application calls
`http://trace-collector:4318`, and Kubernetes finds a healthy Pod behind that name.

That name works only inside its own cluster. If an application in another cluster asks for
`trace-collector`, the name isn't found.

To call a service in another cluster, you need three things:

1. A network path between the two clusters. The Transit Gateway from
   [chapter 3](/vikki-03-networking/) provides it.
2. An entrance to the other cluster that stays the same when Pods are replaced.
3. A name that leads to the entrance.

The next two sections add the entrance and the name.

## One Private Entrance per Cluster

You could give every service its own load balancer. With fifty services, you would pay for fifty load
balancers and look after all of them. This design has one entrance per cluster, which passes each
request to the right service:

![Callers in other accounts reach an internal Network Load Balancer, then the Istio gateway owned by the platform team; HTTPRoutes owned by application teams send each request to a service](/assets/images/posts/vikki-05-kubernetes-cross-cluster-communication/private-entrance.svg)

For years, that entrance was an *Ingress*. It still works, but Kubernetes has
[stopped developing it](https://kubernetes.io/docs/concepts/services-networking/ingress/) and
recommends its successor, the *Gateway API*. The Gateway API also makes it easier to split the work
between teams:

- The platform team owns the `Gateway`: the entrance, its certificate, and which teams may use it.
- Each application team owns its `HTTPRoute`: which requests go to its service.

> **Note:** The Gateway API is not Amazon API Gateway. One is a Kubernetes standard for bringing traffic
> into a cluster. The other is an AWS product for publishing APIs.

The Gateway API only defines the settings. Another program has to read them and handle the traffic.
This design uses
[Istio](https://istio.io/latest/docs/tasks/traffic-management/ingress/gateway-api/), an open source
tool that manages traffic between services. The platform team creates this `Gateway`:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: internal
  namespace: gateways
spec:
  gatewayClassName: istio
  infrastructure:
    annotations:
      service.beta.kubernetes.io/aws-load-balancer-type: external
      service.beta.kubernetes.io/aws-load-balancer-scheme: internal
      service.beta.kubernetes.io/aws-load-balancer-nlb-target-type: ip
  listeners:
    - name: https
      hostname: "*.internal.example.com"
      port: 443
      protocol: HTTPS
      tls:
        mode: Terminate
        certificateRefs:
          - name: internal-example-com
      allowedRoutes:
        namespaces:
          from: Selector
          selector:
            matchLabels:
              shared-gateway: "true"
```

The parts that matter:

- `gatewayClassName: istio` tells Istio to build the entrance. It starts a *proxy*, a program that
  receives requests and passes them on, and creates a Service in front of it.
- The three `annotations` are copied to that Service, and describe its load balancer. `type: external`
  leaves the work to the AWS Load Balancer Controller, which must be installed in the cluster. It
  creates a *Network Load Balancer* (NLB). `target-type: ip` makes the NLB send traffic straight to the
  proxy Pods.
- `scheme: internal` is the most important line for a bank. The NLB gets private addresses only, so
  nobody can reach it from the internet.
- `listeners` says what the entrance accepts: HTTPS on port 443, for any name that ends in
  `.internal.example.com`.
- `tls` sets the certificate, stored in the `gateways` namespace as a Secret called
  `internal-example-com`. `Terminate` means that the gateway decrypts the traffic.
- `allowedRoutes` lets only namespaces with the label `shared-gateway: "true"` use the entrance.

Then the observability team connects its service to the Gateway with an `HTTPRoute`:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: traces
  namespace: tracing
spec:
  parentRefs:
    - name: internal
      namespace: gateways
  hostnames:
    - traces.internal.example.com
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /v1/traces
      backendRefs:
        - name: trace-collector
          port: 4318
```

- `parentRefs` names the Gateway that this route belongs to.
- `hostnames` and `matches` choose the requests: those for `traces.internal.example.com` whose path
  starts with `/v1/traces`. Any other path on that name gets a 404 error.
- `backendRefs` says where they go: the Service `trace-collector`, on port 4318.

The namespace `tracing` needs the label `shared-gateway: "true"`, or the Gateway doesn't accept the
route.

## A Name That Works in Every Account

AWS gives the NLB a long name that you can't choose, and if the NLB is replaced, the name changes.
Applications should use `traces.internal.example.com` instead, which you control.

That name goes into a *private hosted zone* in Amazon Route 53, the AWS DNS service. The zone is a set
of DNS names that can be looked up only from the VPCs you connect to it.

![VPCs in three accounts get an answer from the private hosted zone in the networking account; an outsider asking public DNS gets none](/assets/images/posts/vikki-05-kubernetes-cross-cluster-communication/private-dns.svg)

Chapter 3 put all shared network parts into the networking account, and the zone belongs there too:

1. Create the private zone `internal.example.com` in the networking account.
2. Connect it to the VPC of each account that needs it. For a VPC in another account, the zone's owner
   first has to
   [allow the connection](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/hosted-zone-private-associate-vpcs-different-accounts.html).
   Terraform can do both steps.
3. Add a record that points `traces.internal.example.com` to the NLB.

If you have many VPCs, look at
[Route 53 Profiles](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/profiles.html). They let
you share the same DNS settings with many VPCs and accounts.

> **Warning:** A private name doesn't control access. Any application in the connected networks can
> look it up and try to call the service. The rules for who may call it come later in this chapter.

## Follow One Request

Now the team can get the trace of its failed payment. The workload cluster has its own small collector,
which gathers traces from the applications there. It sends them to
`https://traces.internal.example.com/v1/traces`:

![Five steps from the collector: private zone, Transit Gateway, internal NLB, Istio gateway, trace-collector](/assets/images/posts/vikki-05-kubernetes-cross-cluster-communication/one-trace.svg)

1. The collector in the workload cluster looks up the name. The private zone answers with the NLB's
   private addresses.
2. The request goes through the Transit Gateway to the observability account. In production, it also
   passes the firewall from chapter 3.
3. The NLB passes it to the Istio gateway.
4. The gateway decrypts it, reads the name and the path, and finds the matching route.
5. The request arrives at a Pod behind the Service `trace-collector`.

When that Pod is replaced, the name stays the same, and nobody has to change any configuration.

## When It Doesn't Work

Check the steps in the same order, because each failure looks different:

| What you see | Where to look |
| --- | --- |
| The name isn't found | Is the private zone connected to the caller's VPC? |
| The connection times out | Routes in the VPCs and the Transit Gateway, then the security groups and the firewall. |
| A certificate error | Does the certificate cover this name, and does the caller trust the one who issued it? |
| Error 404 | The gateway was reached, but no route matched. Check the name, the path, and the namespace label. |
| Error 503 | The route matched, but no healthy Pod is behind the Service. |

The first two are usually for the networking team. With the last three, the request got through the
network, so look at the Gateway, the route, and the Pods.

## Decide Who May Call What

So far, any application that can reach the entrance can use it. For a bank, that isn't enough. Add
these one after another:

- **Network rules.** Transit Gateway routes and security groups decide which accounts can reach the
  NLB at all.
- **Encryption.** Encrypt the traffic even though it stays on private networks. HTTPS protects it from
  the caller to the gateway. For the last part, from the gateway to the service, Istio can encrypt it
  too, if the service's Pods are part of Istio.
- **Identity.** The service should know who is calling. The caller can show a certificate or a signed
  token, and the gateway refuses everyone else.

## Other Ways to Connect Clusters

This design suits a bank that already has a Transit Gateway and uses Istio. Two others are worth
knowing:

- [**Amazon VPC Lattice**](https://docs.aws.amazon.com/vpc-lattice/latest/ug/what-is-vpc-lattice.html)
  is an AWS service that connects applications across VPCs and accounts, and it can check the caller
  with IAM. There's less for you to run, and you depend more on AWS.
- **One Istio mesh over several clusters** lets services find each other as if they were in one
  cluster. (A *mesh* is the group of services that Istio manages together.) It also ties the clusters
  together, so a problem in one can affect the others.

Start with the simplest one that does what you need. If only two services have to talk, one private
load balancer and one DNS name are enough.

## Summary

- Don't call a Pod in another cluster by its address, because the address changes. Use a fixed
  entrance and a name.
- Each cluster has one internal load balancer with a Gateway behind it. The platform team owns the
  Gateway, and the application teams own their routes.
- A private hosted zone in the networking account gives services names that work only in the
  connected VPCs.
- Network rules, encryption, and identity checks decide who may call a service and protect the
  traffic.
- When something fails, check the name, the network path, the certificate, the route, and the Pods, in
  that order.

## The Picture So Far

The accounts, the network, and the clusters now work together. This is what the first five chapters
built:

![Terraform and a pipeline build three separate accounts; a Transit Gateway connects the clusters, and private names stay off the internet](/assets/images/posts/vikki-05-kubernetes-cross-cluster-communication/whole-picture.svg)

1. [Separate accounts](/vikki-01-aws-account-management/), so one mistake can't reach everything.
2. [Terraform and a pipeline](/vikki-02-provisioning-infrastructure/), so every change is reviewed and
   can be repeated.
3. [One network hub](/vikki-03-networking/), so all traffic uses paths that the bank controls.
4. [Clusters that grow and shrink](/vikki-04-kubernetes-infrastructure-for-scale/), so salary day works
   and quiet nights are cheap.
5. Private names and entrances, so clusters can call each other without using the public internet.

You don't have to build it all at once. If you're starting today, begin with the accounts and the
address plan. Those two are the hardest to change later, and everything else can grow on top of them.

The next question is how to deploy applications to all these clusters without logging in to each one.
Chapter 6,
[GitOps for Multiple EKS Clusters](https://medium.com/@hmquan08011996/kubernetes-multi-aws-account-management-gitops-for-multiple-eks-clusters-bb7cb1f41bfc),
answers it. It's on Medium for now.
