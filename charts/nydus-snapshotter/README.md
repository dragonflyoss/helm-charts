# Nydus Snapshotter Helm Chart

[![Artifact Hub](https://img.shields.io/endpoint?url=https://artifacthub.io/badge/repository/dragonfly)](https://artifacthub.io/packages/search?repo=dragonfly)

Installs the [Nydus](https://github.com/dragonflyoss/nydus) v3 snapshotter on every node of a Kubernetes cluster.

## TL;DR

```shell
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install --create-namespace --namespace dragonfly-system nydus-snapshotter dragonfly/nydus-snapshotter
```

Then point containerd at the snapshotter on every node, see [Configure containerd](#configure-containerd).

## Introduction

`nydus-snapshotter` is a containerd proxy snapshotter for Nydus v3 images. It skips downloading nydus data
layers, starts one `nydus fuse` daemon per image under the configured cgroup manager (`systemd` by default,
or `cgroupfs`), and gives each container an overlay rootfs on top of the FUSE mount. Plain OCI images run
beside them like on containerd's overlay snapshotter. The design is in [docs/snapshotter.md](https://github.com/dragonflyoss/nydus/blob/main/docs/snapshotter.md).

The snapshotter runs as the host systemd unit `nydus-snapshotter-v3.service`,
ordered before `containerd.service`, never in a Pod: with containerd's snapshotter set to `nydus`, its own
Pod would need the snapshotter to start. This chart deploys a DaemonSet whose Pod runs
`nydus-snapshotter install` on every node. It

- copies `nydus-snapshotter`, `nydus` and the unit from its image, and `/etc/nydus-snapshotter/` from its ConfigMap,
  to the host, enables the unit and restarts the snapshotter when its binary, unit file or a non-hot-reloaded config
  key changed. Running containers and nydus daemons are unaffected by a restart.
- keeps `/etc/nydus-snapshotter/` in sync with the ConfigMap every `config.watch_interval`, without a
  restart, and `/run/nydus-snapshotter/kubernetes/` with its service account token for `config.keychain.kube_secret`
  every `config.installer.sync_interval`. An invalid `config.yaml` is never copied to the host.
- with `config.installer.node_label.enable`, labels its node `d7y.io/nydus-snapshotter=true` while the snapshotter
  serves and the node's containerd has loaded it, see [Schedule Pods](#schedule-pods).
- never edits containerd's config, never restarts containerd and has no `preStop` hook, so deleting the Pod
  never stops or uninstalls the snapshotter.

## Prerequisites

- Kubernetes cluster 1.20+
- Helm v3.8.0+
- Nodes running systemd 240 or newer on unified cgroup v2 (and Linux 5.7+ when `config.cgroup.manager` is `cgroupfs`) and containerd 1.6 or 2.x, with `/dev/fuse`

## Installation Guide

### Install the chart

```shell
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install --create-namespace --namespace dragonfly-system nydus-snapshotter dragonfly/nydus-snapshotter
```

Check a node with `systemctl status nydus-snapshotter-v3.service`.

### Configure containerd

Once the snapshotter is active on a node, drain it, merge the snippet for its containerd version into
`/etc/containerd/config.toml` and restart containerd.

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

`exports.root` lets kubelet's imagefs eviction find the snapshotter's filesystem, and
`disable_snapshot_annotations = false` passes the image reference and layer annotations the snapshotter needs.

- A node pointed at the snapshotter before it is installed there cannot start the installer Pod, so new
  nodes join with overlayfs first or carry the unit in their image.
- containerd keys snapshot metadata by plugin name, so a node that ran the v2 nydus snapshotter is drained or
  reimaged, never reconfigured in place.
- Add `config.cgroup.memory_max`, the memory of every nydus daemon, to kubelet's `systemReserved`. The daemons
  run outside `kubepods.slice`, so without it kubelet evicts Pods for memory they do not use.

### Schedule Pods

A Pod that needs Nydus images must land on a node where they work. With `config.installer.node_label.enable`
the installer keeps a label on its node while both hold:

```text
snapshotter SERVING ──┐
                      ├─▶ both ─▶ d7y.io/nydus-snapshotter=true
containerd loaded it ─┘   else ─▶ label removed
installer Pod stops ────────────▶ label kept
helm uninstall ─────────────────▶ label removed by a hook
```

Select the label in a Pod, or in the `scheduling.nodeSelector` of a RuntimeClass:

```yaml
nodeSelector:
  d7y.io/nydus-snapshotter: "true"
```

- A node gets the label up to one `config.installer.sync_interval` after its containerd was restarted with the
  snippet above, and loses it on a check that fails, for example while containerd restarts, until the next
  check passes.
- It renders a ClusterRole with `get` and `patch` on every node, because RBAC cannot narrow nodes to the Pod's
  own.
- A Pod that is deleted or rolled keeps the label, and its successor takes it over, so a rollout never takes
  the label from a node. A DaemonSet that selects the label would lose its Pods there otherwise.
- `helm uninstall` runs a post-delete hook Job that removes the label from every node, with
  `nydus-snapshotter uninstall` and a ServiceAccount of its own that may `list` and `patch` nodes. `--no-hooks`
  skips it.
- An upgrade that disables `config.installer.node_label.enable` runs no hook, so the label stays. Remove it
  with `kubectl label nodes --all d7y.io/nydus-snapshotter-`.

## Installation

### Install with custom configuration

Create the `values.yaml` configuration file. `config` is `/etc/nydus-snapshotter/config.yaml` as the snapshotter
reads it, so its keys are snake_case. This example reads registry credentials from labelled
`kubernetes.io/dockerconfigjson` secrets, reads blobs through Dragonfly, labels the nodes and trusts a private
registry.

```yaml
config:
  keychain:
    kube_secret:
      enable: true
      label_selector: app=registry-credential
  nydusd:
    config:
      backend:
        config:
          dragonfly:
            scheduler_endpoint: http://<dragonfly-scheduler-host>:8002
  installer:
    registries:
      enable: true
    node_label:
      enable: true
certs:
  registry.example.com:5000: |
    server = "https://registry.example.com:5000"
    ca = "/etc/ssl/certs/registry-ca.pem"
```

`config.keychain.kube_secret.enable` renders a ClusterRole with `list` and `watch` on every secret in the
cluster, because RBAC cannot narrow secrets by type or label, and every node holds the token. Nydus daemons
run on the host, so the node resolves and reaches `scheduler_endpoint`, usually without the cluster DNS.

Install nydus-snapshotter chart with release name `nydus-snapshotter`:

```shell
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install --create-namespace --namespace dragonfly-system nydus-snapshotter dragonfly/nydus-snapshotter -f values.yaml
```

### Upgrade from 0.x

Chart 1.0.0+ replaces the v2 snapshotter of chart 0.x, which ran in the Pod and edited containerd's config.
Never `helm upgrade` a 0.x release: the values are incompatible, and the upgrade fails on the immutable
DaemonSet selector after it has replaced the ConfigMap. Uninstall the 0.x release, drain or reimage its nodes,
then install this chart.

## Uninstall

Uninstall the `nydus-snapshotter` release, which leaves the snapshotter running on every node by design. With
`config.installer.node_label.enable` its post-delete hook removes the node label:

```shell
helm delete nydus-snapshotter --namespace dragonfly-system
```

Then on each node drain it, revert containerd's config, restart containerd, and stop the snapshotter and its
daemons:

```shell
systemctl disable --now nydus-snapshotter-v3.service
systemctl stop system-nydusd.slice                                     # when config.cgroup.manager is systemd
# cat /sys/fs/cgroup/nydusd/*/cgroup.procs 2>/dev/null | xargs -r kill # when config.cgroup.manager is cgroupfs
```

and remove the paths listed in [docs/snapshotter.md](https://github.com/dragonflyoss/nydus/blob/main/docs/snapshotter.md#paths).

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Pod affinity. |
| certs | object | `{}` | containerd hosts.toml files keyed by registry host, installed with config.installer.registries.enable to <host>/hosts.toml in config.registry.config_path, by default /etc/nydus-snapshotter/certs.d. Only server, ca and skip_verify apply, [host] mirrors are ignored and client certificates are rejected. A ca path is a host path. A host removed here stays on the node. |
| config.cgroup.cpus | int | `4` | CPU limit of the parent cgroup in cores, 0 for no limit. |
| config.cgroup.daemon.cpus | int | `1` | CPU limit of each nydus daemon in cores, 0 for no limit. |
| config.cgroup.daemon.memory_high | string | `"1GiB"` | memory.high of each nydus daemon, 0 for no limit. A daemon has no memory.max, because an OOM kill breaks every container on its image. |
| config.cgroup.manager | string | `"systemd"` | Cgroup manager for nydus daemon and preheat processes, one of systemd or cgroupfs. Changing manager or parent requires draining the node before restarting the snapshotter. |
| config.cgroup.memory_high | string | `"6GiB"` | memory.high of the parent cgroup, 0 for no limit. |
| config.cgroup.memory_max | string | `"8GiB"` | memory.max of the parent cgroup, the total of every nydus daemon, 0 for no limit. Add it to kubelet's systemReserved. |
| config.cgroup.parent | string | `"system-nydusd.slice"` | Parent cgroup holding the total budget below: a systemd slice name (e.g. system-nydusd.slice) with systemd, or an absolute cgroup v2 path (e.g. /nydusd) with cgroupfs. |
| config.containerd.addr | string | `"/run/containerd/containerd.sock"` | Host socket of containerd. A preheat asks it for the layers of an image, and the installer whether it has loaded the snapshotter. |
| config.gc.interval | string | `"15m"` | Interval of the blob cache GC. |
| config.gc.policy.blob_ttl | string | `"720h"` | Evict blobs unused for longer than this. |
| config.gc.policy.disk_high_threshold_percent | int | `80` | Disk usage percent that starts evicting the least recently used blobs. |
| config.gc.policy.disk_low_threshold_percent | int | `60` | Disk usage percent eviction stops at. |
| config.gc.policy.disk_threshold | string | `"0"` | Capacity the disk thresholds apply to, 0 for the whole filesystem of the cache. |
| config.installer.node_label.enable | bool | `false` | Label a node d7y.io/nydus-snapshotter=true while its snapshotter serves and its containerd has loaded it, for Pods and RuntimeClasses to select, and remove the label on a check that fails. It renders a ClusterRole with get and patch on every node, as RBAC cannot narrow nodes to the Pod's own, and mounts the service account token. A Pod that stops keeps the label, and a post-delete hook Job removes it from every node on helm uninstall. Disabling it again leaves the label, which kubectl label nodes --all d7y.io/nydus-snapshotter- removes. |
| config.installer.registries.enable | bool | `false` | Install certs to config.registry.config_path on every node, by default /etc/nydus-snapshotter/certs.d. Without it a node keeps the certs.d it has, and certs must be empty. |
| config.installer.sync_interval | string | `"1m"` | How often the installer copies its service account token to /run/nydus-snapshotter/kubernetes/ with config.keychain.kube_secret.enable and checks the node label. It stays well within the hour the token lives. |
| config.keychain.docker_config.path | string | `""` | Host path of a docker config.json with registry credentials. Empty follows kubelet's search order, /var/lib/kubelet/config.json, /root/.docker/config.json then /.docker/config.json. Only auths is read. |
| config.keychain.kube_secret.enable | bool | `false` | Read registry credentials from kubernetes.io/dockerconfigjson secrets in all namespaces. It renders a ClusterRole with list and watch on every secret in the cluster, as RBAC cannot narrow secrets by type or label, and mounts the service account token the installer copies to the host. |
| config.keychain.kube_secret.label_selector | string | `""` | Label selector narrowing the watched secrets, e.g. app=registry-credential. Empty watches every dockerconfigjson secret. |
| config.log.level | string | `"info"` | Log level of the snapshotter, one of trace, debug, info, warn or error. |
| config.metrics.addr | string | `"127.0.0.1:4010"` | Address of /metrics in the host network namespace, empty to disable. |
| config.nydusd.config.backend.config.dragonfly.max_retries | int | `1` | Retries of an on-demand read on the next seed peer, at most 3. |
| config.nydusd.config.backend.config.dragonfly.request_read_timeout | string | `"5s"` | Longest wait of an on-demand read for a seed peer before it falls back to the registry. |
| config.nydusd.config.backend.config.dragonfly.request_timeout | string | `"1m"` | Timeout of each request through the seed peers, its body included. |
| config.nydusd.config.backend.config.dragonfly.scheduler_endpoint | string | `""` | Dragonfly scheduler address with the scheme, e.g. http://<dragonfly-scheduler-host>:8002, to read blobs through Dragonfly seed peers. Daemons run on the host, so the node resolves and reaches it, usually without the cluster DNS. Empty reads from the registry directly. |
| config.nydusd.config.backend.config.fallback.max_retries | int | `0` | Retries of a fallback request. |
| config.nydusd.config.backend.config.fallback.rate_limit | int | `1` | Rate of the fallback requests, in requests per second, at least 1. |
| config.nydusd.config.backend.config.fallback.request_read_timeout | string | `"5s"` | Longest wait for the connection, the response and each part of its body of a fallback request. |
| config.nydusd.config.backend.config.fallback.request_timeout | string | `"1m"` | Timeout of a request an on-demand read falls back to the registry with, when Dragonfly or the proxy cannot serve it. |
| config.nydusd.config.backend.config.http.max_retries | int | `3` | Retries of a request to the registry. |
| config.nydusd.config.backend.config.http.proxy.addr | string | `""` | HTTP forward proxy of every registry request with its scheme, e.g. http://<proxy-host>:3128, empty to connect to the registry. Not used with Dragonfly. |
| config.nydusd.config.backend.config.http.request_read_timeout | string | `"5s"` | Longest wait for the connection, the response and each part of its body. |
| config.nydusd.config.backend.config.http.request_timeout | string | `"1m"` | Timeout of a request to the registry, its body included. |
| config.nydusd.config.prefetch.concurrent_blob_count | int | `4` | Number of blobs prefetched at once. |
| config.nydusd.config.prefetch.concurrent_request_count | int | `4` | Number of concurrent backend read requests per blob during prefetch. |
| config.nydusd.config.prefetch.delay | string | `"10s"` | Delay of the prefetch after the mount, so it does not slow down containers starting on the host, 0s for no delay. The ondemand blob and on-demand reads are never delayed. |
| config.nydusd.config.prefetch.request_timeout | string | `"1h"` | Timeout of prefetching one whole blob. |
| config.nydusd.config.prefetch.retry_interval | string | `"6h"` | A failed prefetch read is sent once more after this long to twice it. |
| config.nydusd.config.prefetch.scope | string | `"auto"` | Default prefetch scope, one of none, ondemand, all or auto. The containerd.io/snapshot/nydus-prefetch label of an image overrides it. |
| config.nydusd.config.storage.dir | string | `""` | Host directory of the blob cache the daemons share, empty for /var/lib/nydus-snapshotter/cache. |
| config.nydusd.config.storage.fetch_size | int | `2097152` | Compressed bytes one on-demand read covers, 0 for the missed chunk group alone. |
| config.nydusd.config.storage.skip_verify_checksums | bool | `false` | Skip the crc32c check of decoded chunk groups. |
| config.nydusd.log.level | string | `"info"` | Log level of every nydus daemon, one of trace, debug, info, warn or error. A daemon writes rolling logs under /var/lib/nydus-snapshotter/nydusd/<chain ID>/log/. |
| config.nydusd.mount_timeout | string | `"10s"` | Bound of a daemon start and mount wait. |
| config.nydusd.watchdog_timeout | string | `"3m"` | How long the snapshotter waits for the WATCHDOG=1 keep-alive of a nydus daemon before it takes the daemon for stuck and stops it, which breaks the containers on its image, 0 to disable (otherwise >= 30s). The keep-alive only proves the process still runs, so a slow registry never trips it. |
| config.preheat.max_concurrent_images | int | `1` | Maximum images preheated at once; further requests fail with ResourceExhausted. A preheat downloads every blob of an image containerd has pulled, started over the gRPC socket by PreheatImage; each one downloads config.nydusd.config.prefetch.concurrent_blob_count blobs at once. |
| config.watch_interval | string | `"10s"` | How often the installer copies ConfigMap changes to /etc/nydus-snapshotter/ on the host and the snapshotter polls /etc/nydus-snapshotter/config.yaml for hot-reloaded changes. Must be a positive duration; changing it restarts the snapshotter. |
| daemonsetAnnotations | object | `{}` | DaemonSet annotations. |
| fullnameOverride | string | `""` | Override the fully qualified release name used in resource names. |
| global.imagePullSecrets | list | `[]` | Global image pull secrets, as a list of references by name, e.g. `[{name: regcred}]`. |
| global.imageRegistry | string | `""` | Global image registry, used by the image when set. |
| global.nodeSelector | object | `{}` | Global node selector, used when nodeSelector is empty. |
| image.digest | string | `""` | Image digest. |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy. |
| image.pullSecrets | list | `[]` (defaults to global.imagePullSecrets). | Image pull secrets, as a list of references by name. |
| image.registry | string | `"docker.io"` | Image registry. |
| image.repository | string | `"dragonflyoss/nydus-snapshotter"` | Image repository. The image carries the nydus-snapshotter and nydus binaries, the systemd unit and the default config the installer copies to the host. |
| image.tag | string | `""` (defaults to the chart appVersion). | Image tag, a nydus release tag. |
| livenessProbe.failureThreshold | int | `2` | Failure threshold before the container is restarted. |
| livenessProbe.initialDelaySeconds | int | `15` | Initial delay before the first probe. |
| livenessProbe.periodSeconds | int | `10` | Period (in seconds) between probe attempts. |
| livenessProbe.successThreshold | int | `1` | Success threshold for liveness probe. Must be 1 for liveness probes. |
| livenessProbe.timeoutSeconds | int | `3` | Probe timeout (in seconds). |
| minReadySeconds | int | `30` | Seconds a new Pod has to stay ready before the rollout counts it as available. |
| nameOverride | string | `""` | Override the chart name used in resource names. |
| namespaceOverride | string | `""` | Override the namespace the resources are installed into. |
| nodeSelector | object | `{}` (defaults to global.nodeSelector). | Node labels for pod assignment. |
| podAnnotations | object | `{}` | Pod annotations. |
| podLabels | object | `{}` | Pod labels. |
| priorityClassName | string | `"system-node-critical"` | Pod priority class name. The nodes depend on the snapshotter, so the installer is critical to them. |
| readinessProbe.failureThreshold | int | `2` | Failure threshold before the container is marked as not ready. |
| readinessProbe.initialDelaySeconds | int | `10` | Initial delay before the first probe. |
| readinessProbe.periodSeconds | int | `10` | Period (in seconds) between probe attempts. |
| readinessProbe.successThreshold | int | `1` | Success threshold for readiness probe. |
| readinessProbe.timeoutSeconds | int | `3` | Probe timeout (in seconds). |
| resources | object | `{"requests":{"cpu":"10m","memory":"32Mi"}}` | Container resource requests and limits. |
| terminationGracePeriodSeconds | string | `nil` | Seconds the Pod is given to terminate gracefully. |
| tolerations | list | `[{"operator":"Exists"}]` | List of node taints to tolerate. The default tolerates every taint, so every node gets the snapshotter. |
| uninstall.tolerations | list | `[]` | List of node taints the post-delete hook Job tolerates, which removes the node label on helm uninstall. It runs on any one node, so set it only where every node is tainted, and never to tolerate every taint as the DaemonSet does, or the Job could be bound to a node that is not ready. |
| updateStrategy | object | `{"rollingUpdate":{"maxUnavailable":"10%"},"type":"RollingUpdate"}` | DaemonSet update strategy. An updated Pod restarts its node's snapshotter only when the binary, unit file or a non-hot-reloaded config key changed; running containers and nydus daemons are unaffected. |
