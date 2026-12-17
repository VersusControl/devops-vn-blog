---
layout: post
title: "External Secrets Bug Lets Hackers Steal Every Secret in Your Cluster"
subtitle: "How one secret store with no identity makes External Secrets Operator send its own token to a stranger, how to check your cluster in five minutes, and how to close it before a fix ships."
date: 2026-12-16
author: Quan Huynh
tags: [kubernetes, security, external-secrets, rbac, cve, devsecops]
image: /assets/images/posts/external-secrets-bug-steal-every-secret/cover.svg
---

Many platform teams give each product team the built-in `edit` role on its own namespace. It is
the standard self-service setup: the team deploys its apps and manages its own config, and the
rest of the cluster stays out of reach. On clusters that run External Secrets Operator, that
`edit` role can be enough to take over the whole cluster.

The flaw is tracked as CVE-2026-130877, with a CVSS score of 9.9 (Critical). A user who may create
a *secret store* (a small object that tells the operator where to fetch secrets and how to sign in)
can leave the sign-in identity empty and point the store at a server they run. The operator then
signs in with its own credential and sends it to that server. With the default install, that
credential can read every Secret in the cluster and create a token for any service account. (Both
terms are explained below.)

> **Note:** Status as of December 16, 2026. The CVE names Red Hat's build, External Secrets
> Operator for Red Hat OpenShift. Red Hat lists both of its packages as "Affected", with no fixed
> release yet. The open source project documents the same fallback to the controller's token and
> has [no security advisory](https://github.com/external-secrets/external-secrets/security/advisories) for it; its latest release is v2.15.0. Everything below was tested on
> Kind with Kubernetes v1.37.0 and the upstream Helm chart 2.15.0. Check Red Hat's CVE page before
> you act on the version details.

This post explains how the attack works so you can check and fix your own clusters. It does not
include a working attack. By the end you will be able to:

- explain why a store with no identity leaks the controller's token;
- explain why the built-in `edit` role lets a team user write stores;
- check a cluster for exposure with two read-only scripts;
- fix existing stores and block new ones with an admission policy, and know what each fix costs.

> **Code for this post:** [_resource/external-secrets-token-fallback](https://github.com/VersusControl/devops-vn-blog/tree/main/_resource/external-secrets-token-fallback).
> Two read-only check scripts, the admission policy, and a throwaway lab on Kind (Kubernetes running
> inside Docker containers). The lab scales the
> controller to 0 replicas, so no store is ever processed and no token leaves the cluster.

## What External Secrets Operator Does

Apps need passwords, API keys, and certificates. Kubernetes keeps them in objects called
*Secrets*. Many teams keep the real copies in a separate secret manager, such as HashiCorp Vault
or Akeyless, and want Kubernetes to hold only a synced copy.

![Steps 1 to 3 in the team-a namespace: the team creates the ServiceAccount payments-vault, writes the SecretStore payments (server is where to fetch, serviceAccountRef is who to sign in as) and the ExternalSecret payments-db (secretStoreRef is which store, target is the Secret to create, remoteRef is what to copy)](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-what-you-write.svg)

External Secrets Operator (ESO) does that sync. Its *controller*, the program that does the work,
runs as a Pod in the cluster. Every Pod runs as a *service account*, an identity for programs, and
proves who it is with a *token*: a signed string that the API server checks on every request.

Each team describes its secret manager in a `SecretStore` (one namespace) or a
`ClusterSecretStore` (every namespace). Here is a store that uses Vault's Kubernetes sign-in:

```yaml
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: payments
  namespace: team-a
spec:
  provider:
    vault:
      server: https://vault.example.com
      path: secret
      version: v2
      auth:
        kubernetes:
          mountPath: kubernetes
          role: payments
          serviceAccountRef:        # sign in as this service account
            name: payments-vault
```

*Kubernetes sign-in* works like this: the controller sends Vault a Kubernetes token, Vault asks
the cluster whether the token is valid, and then returns the secrets that token's role allows.
The `serviceAccountRef` field says whose token to send. Here, the controller asks the API server
for a new token for `team-a/payments-vault` that expires after 10 minutes, and sends that one.
Vault only ever sees a token for one small service account in one namespace.

A store only says where and how to sign in. A second object, the `ExternalSecret`, says what to
copy:

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: payments-db
  namespace: team-a
spec:
  refreshInterval: 1h          # read the value again every hour
  secretStoreRef:
    name: payments             # sign in the way the payments store says
    kind: SecretStore
  target:
    name: payments-db          # the Kubernetes Secret to create
  data:
    - secretKey: password      # key inside that Secret
      remoteRef:
        key: payments/db       # path in Vault
        property: password     # field at that path
```

Every hour, the controller follows the `payments` store to sign in to Vault, reads `payments/db`,
and writes the `password` field into the Kubernetes Secret `payments-db`. The app Pod reads that
Secret like any other.

[![External Secrets Operator in eleven steps: in team-a the team 1 creates ServiceAccount payments-vault, 2 writes SecretStore payments (server is where to fetch, serviceAccountRef is who to sign in as), 3 writes ExternalSecret payments-db (secretStoreRef is which store, target is the Secret to create, remoteRef is what to copy); 4 the ESO controller reads both, 5 gets a 10-minute token from the API server that works only for payments-vault, 6 sends it to Vault to log in as role payments, 7 Vault asks the Kubernetes API whether the token is real, 8 Kubernetes answers yes, team-a/payments-vault, 9 Vault checks role payments and returns the password, 10 the controller writes the Kubernetes Secret payments-db, 11 the app Pod reads it; every 1h (refreshInterval) the controller goes back to step 4](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-normal-flow.svg)](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-normal-flow.svg)
*Click the diagram to open it full size.*

## The Fallback That Leaks the Controller's Token

The identity is optional. The [upstream API reference](https://github.com/external-secrets/external-secrets/blob/main/apis/externalsecrets/v1/secretstore_vault_types.go) for the Vault Kubernetes sign-in says the
token comes from `serviceAccountRef`, or from a Secret named in `secretRef`, and: "If one is not
specified, the one bound to the controller will be used." In the [code](https://github.com/external-secrets/external-secrets/blob/main/providers/v1/vault/auth_kubernetes.go), that means the controller
reads the token file Kubernetes mounts into its own Pod and sends it. Akeyless's Kubernetes sign-in has the
same two fields.

Here is the full `reports` store from the lab. It is the same as `payments` above, except that the
`kubernetes` block has no `serviceAccountRef` and no `secretRef`:

```yaml
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: reports
  namespace: team-a
spec:
  provider:
    vault:
      server: https://vault.example.com
      path: secret
      version: v2
      auth:
        kubernetes:
          mountPath: kubernetes
          role: reports
          # no serviceAccountRef and no secretRef:
          # the controller signs in with its own token
```

The API server accepts this store as valid. Nothing warns you that the identity is missing.

![The payments and reports SecretStores side by side as full YAML: payments ends with serviceAccountRef name payments-vault, so the controller sends a short-lived token that only opens Vault role payments; reports stops at role reports with no serviceAccountRef or secretRef, so the controller sends its own token, a master key that reads every Secret and creates any token](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-identity-vs-fallback.svg)

So a store that names neither field makes the controller send its own token, to whatever address
the store gives. On a normal store the address is your Vault server, which is bad enough: Vault
receives a far more powerful token than it needs. On a store written by an attacker, the address
is the attacker's server. An attacker's store looks exactly like `reports`; only the `server`
line changes, to an address they control.

![Four steps: a team user with edit creates an example store, the same YAML as reports but with server https://attacker.example and no identity; the API server saves it unless an admission policy refuses it; the controller sends its own token to attacker.example; the user replays it at the API server and gets cluster admin](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-token-leak.svg)

The attack has four steps, and none of them needs a bug in Kubernetes:

1. A team user with `edit` on one namespace creates a store. The server address points at a
   machine they run, and the sign-in names no identity.
2. The API server checks the user's role. `edit` allows stores (next section), so the store is
   saved.
3. The controller picks up the store, needs to sign in, finds no identity, and sends its own
   token to the address in the store.
4. The user sends that token to the API server. The API server sees the controller's identity
   and allows everything the controller may do.

## Why `edit` Can Write Secret Stores

Kubernetes controls access with roles. A *ClusterRole* is a named list of allowed actions, such as
"create secretstores". A *RoleBinding* grants a ClusterRole to a user or service account inside
one namespace. `edit` and `admin` are ClusterRoles that ship with Kubernetes.

Kubernetes builds `edit` and `admin` from smaller roles. Any ClusterRole labelled
`rbac.authorization.k8s.io/aggregate-to-edit: "true"` is folded into `edit` automatically. This
is called *role aggregation*, and it saves admins from wiring up access for every new resource
type.

![The Helm chart default aggregateToEdit: true creates the ClusterRole external-secrets-edit, which is folded into the built-in edit role; a RoleBinding gives alice edit in team-a, so alice can create SecretStores in team-a](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-role-aggregation.svg)

The upstream Helm chart turns it on by default (`rbac.aggregateToEdit: true` and
`rbac.aggregateToAdmin: true`). On OpenShift, the operator installer, OLM Classic, does the same
for every operator's resources. Red Hat's bulletin RHSB-2026-022 describes this as its own flaw,
CVE-2026-133354, and lists ESO among the affected operators. On OpenShift it matters even more,
because self-service project creation gives the requester `admin` on their project by default.

So the user who may deploy apps in `team-a` may also write a store in `team-a`. That is the only
access the attack needs.

## Why the Controller's Token Means Cluster Admin

The controller has to read and write Secrets in every namespace it serves, so its role is broad.
On the lab cluster with the default chart, the token can:

- list and read every Secret in every namespace: database passwords, cloud keys, TLS keys, and
  the values ESO itself copied in from Vault;
- create a token for any service account in any namespace.

The second one is the step to full control. Most clusters have a service account bound to
`cluster-admin`, the role that can do anything. A token for that account is a cluster-admin
token.

![The controller's token reads every Secret in every namespace, and creates a token for any service account, including one bound to cluster-admin, which gives full control](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-token-to-admin.svg)

NVD shows Red Hat's CVSS score of 9.9 (Critical): network attack, low complexity, low privileges,
and the scope changes from one namespace to the whole cluster. Red Hat's own impact rating is
Important, because the attacker must already have a real account with rights to create these
resources. Both ratings are fair. If every user with `edit` on your cluster is a trusted admin,
your risk is lower. If you hand out namespaces to many teams, contractors, or CI systems, treat it
as Critical.

## Are You Affected?

You are exposed when both of these are true:

1. External Secrets Operator runs in the cluster. The CVE names Red Hat's build, but the upstream
   project has the same fallback and the same default aggregation, so check upstream installs too.
2. Someone you don't fully trust can create or change `SecretStore` or `ClusterSecretStore`
   objects. Usually that is anyone with `edit` or `admin` on any namespace.

A store that already names no identity is a separate problem even without an attacker. The
controller is sending its token to that store's server today.

## Check Your Cluster

Two scripts in the resource folder do the checks. Both only read, and both need `kubectl` and
`jq`. To try them on a throwaway cluster first, run the lab (it also needs Docker, `kind`, and
`helm`). It writes its own kubeconfig, so your current `kubectl` context is not changed:

```sh
cd _resource/external-secrets-token-fallback
./kind-test.sh
export KUBECONFIG="${TMPDIR:-/tmp}/kind-eso-check.kubeconfig"
```

The lab installs chart 2.15.0, scales the controller to 0, gives user `alice` the `edit` role on
`team-a`, and saves two test stores: `payments`, which names its identity, and `reports`, which
doesn't.

### Step 1: Version, roles, and the controller's power

The script answers three questions: which version runs, whether a team user can write stores,
and how much the controller's token may do. It asks the API server "may this user do X?" by
impersonating that user with `kubectl auth can-i --as`, which needs impersonation rights, so run
it as a cluster admin.

Pass a team user and a namespace they edit. On your own cluster, use a real user name and add the
operator's namespace and service account if they differ from `external-secrets`:

```sh
./check-cluster.sh alice team-a
```

```text
== 1. Which version runs? (image tag of each deployment)
external-secrets                  ghcr.io/external-secrets/external-secrets:v2.15.0
external-secrets-cert-controller  ghcr.io/external-secrets/external-secrets:v2.15.0
external-secrets-webhook          ghcr.io/external-secrets/external-secrets:v2.15.0

== 2. May alice write secret stores in team-a?
create secretstores: yes

== 3. Which roles fold into the built-in edit role?
clusterrole.rbac.authorization.k8s.io/external-secrets-edit
clusterrole.rbac.authorization.k8s.io/external-secrets-view
clusterrole.rbac.authorization.k8s.io/system:aggregate-to-edit
clusterrole.rbac.authorization.k8s.io/view

== 4. Who holds edit or admin in a namespace? (each of them can write stores)
team-a  edit  User/alice

== 5. What may the controller's own token do?
list secrets in all namespaces:        yes
create a token for any service account: yes
```

Start with the last check, because it decides how bad a leak would be:

- Check 5: two `yes` answers mean the controller's token is a cluster-admin token in practice.
  This is the default chart.
- Check 2: `yes` for a user who only holds `edit` means aggregation is on. Check 3 shows the
  cause: `external-secrets-edit` is folded into `edit`.
- Check 4: every subject listed can write stores in that namespace. This is your list of
  people and pipelines who could start the attack. The script reads RoleBindings only; anyone
  bound to `edit` or `admin` through a ClusterRoleBinding can write stores in every namespace, so
  review those too.

### Step 2: Find stores that name no identity

This script lists every store that already makes the controller sign in with its own token:

```sh
./find-stores.sh
```

```text
KIND         NAMESPACE  NAME     SERVER
SecretStore  team-a     reports  https://vault.example.com
```

In the lab, `reports` shows up and `payments` doesn't. The script checks Vault and Akeyless stores
and VaultDynamicSecret generators. Read the `SERVER` column first. An address you don't recognize
is an incident, not a misconfiguration (see step 4 of the fix below).

## Fix It

There is no fixed release yet, so the fix is configuration. Do it in this order, because each
step makes the next one safe to switch on.

![Fix in four steps: give every store its own identity; add the admission policy in Audit and Warn mode, then switch to Deny; narrow who can write stores; treat an unknown store as an incident](/assets/images/posts/external-secrets-bug-steal-every-secret/eso-fix-order.svg)

### 1. Give every store its own identity

For each store that `find-stores.sh` lists, create a service account and name it in the store.
The controller then sends that account's short-lived token instead of its own. For the lab's
`reports` store:

```sh
kubectl create serviceaccount reports-vault -n team-a
kubectl patch secretstore reports -n team-a --type=merge \
  -p '{"spec":{"provider":{"vault":{"auth":{"kubernetes":{"serviceAccountRef":{"name":"reports-vault"}}}}}}}'
```

```text
serviceaccount/reports-vault created
secretstore.external-secrets.io/reports patched
```

The full store after the fix. The only change is the `serviceAccountRef` block:

```yaml
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: reports
  namespace: team-a
spec:
  provider:
    vault:
      server: https://vault.example.com
      path: secret
      version: v2
      auth:
        kubernetes:
          mountPath: kubernetes
          role: reports
          serviceAccountRef:        # the controller now sends a token for this account
            name: reports-vault
```

Run `./find-stores.sh` again. Only the header should remain. Before you patch a real store, change
the Vault side first: bind the store's Vault role to the new service account (`team-a/reports-vault`
here) instead of the controller's, and give it only the secrets that store needs. Otherwise Vault
rejects the new token and the store stops syncing.

### 2. Block new stores with no identity

Step 1 cleans up what exists today; nothing stops a user from saving a new bad store tomorrow. An
*admission policy* closes that gap: the API server runs it on every create and update before it
saves the object. Kubernetes has a built-in kind, `ValidatingAdmissionPolicy`, whose rules are
short expressions. A separate *binding* turns the policy on and sets what happens when a rule
fails. The resource folder has a minimal policy that refuses Vault and Akeyless stores with
Kubernetes sign-in and no identity. Here is the Vault rule:

```yaml
validations:
  - expression: >-
      !has(variables.p.vault) || !has(variables.p.vault.auth) ||
      !has(variables.p.vault.auth.kubernetes) ||
      has(variables.p.vault.auth.kubernetes.serviceAccountRef) ||
      has(variables.p.vault.auth.kubernetes.secretRef)
    message: "Vault Kubernetes sign-in must set serviceAccountRef or secretRef (CVE-2026-130877)"
```

The expression passes when the store doesn't use Vault Kubernetes sign-in at all, or when it
names one of the two identity fields. The file contains the policy and its binding, and the
binding starts in `Audit` and `Warn` mode:

```sh
kubectl apply -f store-identity-policy.yaml
```

`Warn` shows a warning to whoever sends a bad store. `Audit` records it in the API server's audit
log, with who sent it, if audit logging is turned on. Nothing is refused yet. In the lab, send a
new store with no identity as `alice`. `--dry-run=server` runs every admission check but never
saves the object:

```sh
kubectl create -f new-store-no-identity.yaml --as=alice --dry-run=server
```

```text
Warning: Validation failed for ValidatingAdmissionPolicy 'eso-store-needs-identity' with binding 'eso-store-needs-identity': Vault Kubernetes sign-in must set serviceAccountRef or secretRef (CVE-2026-130877)
secretstore.external-secrets.io/reports-2 created (server dry run)
```

Leave it in this mode long enough to see what your teams and pipelines send. When nothing
legitimate shows up, switch the binding to `Deny`:

```sh
kubectl patch validatingadmissionpolicybinding eso-store-needs-identity \
  --type=merge -p '{"spec":{"validationActions":["Deny"]}}'
```

Run the same dry run again. It is now refused:

```text
The secretstores "reports-2" is invalid: : ValidatingAdmissionPolicy 'eso-store-needs-identity' with binding 'eso-store-needs-identity' denied request: Vault Kubernetes sign-in must set serviceAccountRef or secretRef (CVE-2026-130877)
```

A store that names its identity still passes:

```sh
kubectl create -f new-store-with-identity.yaml --as=alice --dry-run=server
```

```text
secretstore.external-secrets.io/payments-2 created (server dry run)
```

> **Warning:** The policy only checks creates and updates. A bad store that is already saved stays
> in the cluster, and the controller keeps using it with its own token. That is why step 1 comes
> first. Under `Deny`, any later change to an unfixed store is refused too, even adding a label,
> until someone adds the identity.

This policy is our minimal version, tested on upstream ESO. It covers `SecretStore` and
`ClusterSecretStore` only. On OpenShift, use Red Hat's policy from KCS 7151145, which also covers
generators.

### 3. Narrow who can write stores

Steps 1 and 2 stop bad stores. This step shrinks the list of people who can write stores at all.
On OpenShift, Red Hat's bulletin turns off OLM Classic's role aggregation with one object:

```yaml
apiVersion: operators.coreos.com/v1
kind: OLMConfig
metadata:
  name: cluster
spec:
  features:
    roleAggregation:
      disable: true
```

Red Hat's [KCS 7151145](https://access.redhat.com/solutions/7151145) notes that ESO creates its own aggregated edit role and puts it back on
every reconcile, so this alone doesn't remove store access. Keep the admission policy.

On the upstream chart, set `rbac.aggregateToEdit=false` and `rbac.aggregateToAdmin=false`. Then
grant store access with a separate Role only to the people and pipelines that need it.

### 4. If you find a store you don't recognize

A store that points at an unknown server, created by someone who shouldn't have made it, means
the controller's token may already be out. Treat it as an incident:

- keep the store object and the audit log entries for who created it before you delete anything;
- restart the controller so it gets a fresh token. The token Kubernetes mounts into a Pod is
  bound to that Pod and stops working when the Pod is deleted;
- review what the token could reach: new service account tokens, new RoleBindings or
  ClusterRoleBindings, and Secrets read in the window;
- rotate the secrets that matter most, starting with anything in namespaces you can't rule out.

## The Tradeoffs

Each fix costs something, so choose with your setup in mind:

- A service account per store means more objects and a Vault role per store. It is the better
  design anyway: each store gets only the secrets it needs.
- `Deny` breaks any pipeline or Helm chart that still creates stores with no identity. That is
  why the policy starts in `Audit` and `Warn`.
- Turning off aggregation breaks team self-service. Teams that managed their own stores now
  need a Role granted to them, or a platform team that creates stores for them.
- Dropping the controller's right to create tokens (`rbac.serviceAccountTokenCreate=false` on
  the upstream chart) removes the step from Secret access to cluster admin. But
  `serviceAccountRef` stores need that right: the controller creates their tokens. The
  [chart's values file](https://github.com/external-secrets/external-secrets/blob/main/deploy/charts/external-secrets/values.yaml) says you must then add a Role per service account, limited by `resourceNames`. This is the
  most work, and the strongest fix.

## Summary

- A Vault or Akeyless store with Kubernetes sign-in and no identity makes the ESO controller send
  its own token to the store's server.
- Role aggregation lets anyone with `edit` on a namespace write such a store, and the controller's
  token can read every Secret and create a cluster-admin token.
- `check-cluster.sh` shows who can write stores and what the token may do; `find-stores.sh` finds
  stores that already leak it.
- Fix existing stores first, then add the admission policy in `Audit` and `Warn`, then `Deny`.
- Next step: run the two scripts on every cluster that runs ESO, and watch Red Hat's CVE page for
  the fixed release.

## Resources

- [CVE-2026-130877 at NVD](https://nvd.nist.gov/vuln/detail/CVE-2026-130877)
- [Red Hat CVE page for CVE-2026-130877](https://access.redhat.com/security/cve/CVE-2026-130877)
- [Red Hat bulletin RHSB-2026-022: OLM Classic role aggregation](https://access.redhat.com/security/vulnerabilities/RHSB-2026-022)
- [Red Hat KCS 7151145: mitigation for External Secrets Operator](https://access.redhat.com/solutions/7151145) (Red Hat login required)
- [External Secrets Operator on GitHub](https://github.com/external-secrets/external-secrets)
- [Kubernetes docs: ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)
- Video: Explore CVE #3, "External Secrets Bug Gives Attackers Kubernetes Admin" on the DevOps VN YouTube channel
