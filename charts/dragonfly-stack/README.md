# Dragonfly Stack Helm Chart

[![Artifact Hub](https://img.shields.io/endpoint?url=https://artifacthub.io/badge/repository/dragonfly)](https://artifacthub.io/packages/search?repo=dragonfly)

Umbrella chart that installs [Dragonfly](https://github.com/dragonflyoss/dragonfly) and the [Nydus](https://github.com/dragonflyoss/nydus) v3 snapshotter as a single release.

## TL;DR

```shell
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install --create-namespace --namespace dragonfly-system dragonfly dragonfly/dragonfly-stack
```

Then connect Nydus to the Dragonfly scheduler and point containerd at the snapshotter on every node, see [Installation Guide](#installation-guide).

## Introduction

`dragonfly-stack` bundles two subcharts into one Helm release and shares `global` image, node selector and storage settings across them:

- **[dragonfly](../dragonfly/README.md)**: deploys Dragonfly scheduler, seed client and client (with optional manager, Valkey, MySQL/PostgreSQL and injector) for P2P image and file distribution. By default, Dragonfly runs without the manager and discovers schedulers through the scheduler headless Service.
- **[nydus-snapshotter](../nydus-snapshotter/README.md)**: deploys an installer DaemonSet that installs `nydus-snapshotter` and `nydus` on every node as the host systemd unit `nydus-snapshotter-v3.service` and keeps `/etc/nydus-snapshotter/` in sync with its ConfigMap. The snapshotter never runs in a Pod and the chart never edits containerd's config or restarts containerd.

Subchart values not overridden in this chart's `values.yaml` inherit the defaults of the pinned subchart versions. Pass any subchart option under `dragonfly.*` or `nydus-snapshotter.*`, and toggle either subchart with `dragonfly.enable` or `nydus-snapshotter.enable`.

## Prerequisites

- Kubernetes cluster 1.20+
- Helm v3.8.0+
- When `nydus-snapshotter.enable` is `true`: nodes running systemd 240 or newer on unified cgroup v2 (and Linux 5.7+ when `nydus-snapshotter.config.cgroup.manager` is `cgroupfs`) and containerd 1.6 or 2.x, with `/dev/fuse`

## Installation Guide

### Install the chart

```shell
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install --create-namespace --namespace dragonfly-system dragonfly dragonfly/dragonfly-stack
```

`nydus-snapshotter` sets `priorityClassName: system-node-critical` by default. Some clusters admit `system-node-critical` Pods outside `kube-system` only with a ResourceQuota for that priority class; on those clusters, set `nydus-snapshotter.namespaceOverride: kube-system` (or add a ResourceQuota in `dragonfly-system`).

Check the Dragonfly Pods with `kubectl -n dragonfly-system get pods` and the snapshotter on a node with `systemctl status nydus-snapshotter-v3.service`.

### Connect Nydus to Dragonfly

Nydus daemons run on the host outside the cluster DNS, so the node must be able to resolve and reach the scheduler address configured in `nydus-snapshotter.config.nydusd.config.backend.config.dragonfly.scheduler_endpoint` (for example an internal load balancer or node-reachable address `http://<dragonfly-scheduler-host>:8002`). When left empty, Nydus reads blobs directly from the registry.

For a quick test cluster where scheduler Pod IPs are reachable from the node, see [INSTALL.md](../../INSTALL.md).

### Configure containerd

Once `nydus-snapshotter-v3.service` is active on a node, drain the node, merge the snippet for its containerd version into `/etc/containerd/config.toml` and restart containerd.

containerd 1.6, config version 2:

```toml
[proxy_plugins.nydus]
  type = "snapshot"
  address = "/run/nydus-snapshotter/nydus-snapshotter.sock"
  [proxy_plugins.nydus.exports]
    root = "/var/lib/nydus-snapshotter"

[plugins."io.containerd.grpc.v1.cri".containerd]
  snapshotter = "nydus"
  disable_snapshot_annotations = false
```

containerd 2.x, config version 3:

```toml
[proxy_plugins.nydus]
  type = "snapshot"
  address = "/run/nydus-snapshotter/nydus-snapshotter.sock"
  [proxy_plugins.nydus.exports]
    root = "/var/lib/nydus-snapshotter"
    enable_remote_snapshot_annotations = "true"

[plugins."io.containerd.cri.v1.images"]
  snapshotter = "nydus"
  disable_snapshot_annotations = false
```

Add `nydus-snapshotter.config.cgroup.memory_max` (`8GiB` by default) to kubelet's `systemReserved`. For containerd caveats, node labeling (`nydus-snapshotter.config.installer.node_label.enable`) and Pod scheduling, see the [nydus-snapshotter chart README](../nydus-snapshotter/README.md).

## Installation

### Install with custom configuration

Create a `values.yaml` file. This example enables the Dragonfly manager backed by external MySQL and Redis, installs the `nydus-snapshotter` DaemonSet into `kube-system`, points Nydus daemons at the Dragonfly scheduler, reads registry credentials from labelled secrets and labels ready nodes:

```yaml
dragonfly:
  manager:
    enable: true

  externalMysql:
    migrate: true
    host: mysql-host
    username: dragonfly
    password: dragonfly
    database: manager
    port: 3306

  externalRedis:
    addrs:
      - redis.example.com:6379
    password: dragonfly

nydus-snapshotter:
  namespaceOverride: kube-system
  config:
    keychain:
      kube_secret:
        enable: true
        label_selector: app=cr-credential
    nydusd:
      config:
        backend:
          config:
            dragonfly:
              scheduler_endpoint: http://<dragonfly-scheduler-host>:8002
    installer:
      node_label:
        enable: true
```

Install `dragonfly-stack` with release name `dragonfly`:

```shell
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install --create-namespace --namespace dragonfly-system dragonfly dragonfly/dragonfly-stack -f values.yaml
```

### Install with an existing manager

Create a `values.yaml` file that points the scheduler and seed client at an existing manager and external Redis:

```yaml
dragonfly:
  scheduler:
    config:
      manager:
        schedulerClusterID: 1

  seedClient:
    config:
      host:
        schedulerClusterID: 1
      seedPeer:
        enable: true
        type: super

  externalManager:
    host: dragonfly-manager.dragonfly-system.svc.cluster.local
    restPort: 8080
    grpcPort: 65003

  externalRedis:
    addrs:
      - redis.example.com:6379
    password: dragonfly

nydus-snapshotter:
  config:
    nydusd:
      config:
        backend:
          config:
            dragonfly:
              scheduler_endpoint: http://<dragonfly-scheduler-host>:8002
```

Install `dragonfly-stack` with release name `dragonfly`:

```shell
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install --create-namespace --namespace dragonfly-system dragonfly dragonfly/dragonfly-stack -f values.yaml
```

### Upgrade from 0.x

Chart 1.0.0 updates `dragonfly` from 1.1.x to 1.11.x and replaces the v2 `nydus-snapshotter` subchart (0.x) with the v3 host installer (1.0.0). Never `helm upgrade` a 0.x release: the values are incompatible, and the `nydus-snapshotter` upgrade fails on the immutable DaemonSet selector. Uninstall the 0.x release, drain or reimage nodes that ran the v2 snapshotter, then install 1.0.0.

## Uninstall

Uninstall the `dragonfly` release:

```shell
helm delete dragonfly --namespace dragonfly-system
```

Uninstalling leaves `nydus-snapshotter-v3.service` running on every node by design (with `nydus-snapshotter.config.installer.node_label.enable`, its post-delete hook removes the node label). On each node, drain it, revert containerd's config, restart containerd, and stop the snapshotter and its daemons:

```shell
systemctl disable --now nydus-snapshotter-v3.service
systemctl stop system-nydusd.slice                                     # when config.cgroup.manager is systemd
# cat /sys/fs/cgroup/nydusd/*/cgroup.procs 2>/dev/null | xargs -r kill # when config.cgroup.manager is cgroupfs
```

and remove the paths listed in [docs/snapshotter.md](https://github.com/dragonflyoss/nydus/blob/main/docs/snapshotter.md#paths).

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| dragonfly.enable | bool | `true` | Deploy the dragonfly subchart. |
| global.imagePullSecrets | list | `[]` | Global image pull secrets, as a list of references by name, e.g. `[{name: regcred}]`. |
| global.imageRegistry | string | `""` | Global image registry, used by every component image that does not set its own. |
| global.nodeSelector | object | `{}` | Global node selector, used by components that do not set their own. |
| global.storageClass | string | `""` | Global StorageClass for persistent volumes. |
| nydus-snapshotter.config.nydusd.config.backend.config.dragonfly.scheduler_endpoint | string | `""` | Dragonfly scheduler address with the scheme, e.g. http://<dragonfly-scheduler-host>:8002, to read blobs through Dragonfly seed peers. Daemons run on the host, so the node resolves and reaches it, usually without the cluster DNS. Empty reads from the registry directly. |
| nydus-snapshotter.enable | bool | `true` | Deploy the nydus-snapshotter subchart. |
| nydus-snapshotter.namespaceOverride | string | `""` | Override the namespace the nydus-snapshotter resources are installed into, e.g. `kube-system` on clusters that restrict `system-node-critical` Pods to it. |

## Chart dependencies

| Repository | Name | Version |
|------------|------|---------|
| https://dragonflyoss.github.io/helm-charts/ | dragonfly | 1.11.1 |
| https://dragonflyoss.github.io/helm-charts/ | nydus-snapshotter | 1.0.0 |
