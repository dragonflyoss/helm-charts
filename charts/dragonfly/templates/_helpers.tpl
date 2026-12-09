{{/* vim: set filetype=mustache: */}}
{{/*
Expand the name of the chart.
*/}}
{{- define "dragonfly.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Allow the release namespace to be overridden for multi-namespace deployments in combined charts.
*/}}
{{- define "common.names.namespace" -}}
{{- default .Release.Namespace .Values.namespaceOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "dragonfly.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Create a default fully qualified manager name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "dragonfly.manager.fullname" -}}
{{ template "dragonfly.fullname" . }}-{{ .Values.manager.name }}
{{- end -}}

{{/*
Create a default fully qualified scheduler name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "dragonfly.scheduler.fullname" -}}
{{ template "dragonfly.fullname" . }}-{{ .Values.scheduler.name }}
{{- end -}}

{{/*
Return "true" if a manager is available, either deployed by this chart (manager.enable)
or provided externally (externalManager.host). If neither is configured, the scheduler
and client load the dynamic configuration from the local dynconfig.yaml file mounted as
a ConfigMap instead of fetching it from the manager.
*/}}
{{- define "dragonfly.manager.enable" -}}
{{- if or .Values.manager.enable .Values.externalManager.host -}}
true
{{- end -}}
{{- end -}}

{{/*
Create a default fully qualified client name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "dragonfly.client.fullname" -}}
{{ template "dragonfly.fullname" . }}-{{ .Values.client.name }}
{{- end -}}

{{/*
Create a default fully qualified seed client name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "dragonfly.seedClient.fullname" -}}
{{ template "dragonfly.fullname" . }}-{{ .Values.seedClient.name }}
{{- end -}}

{{/*
Create a default fully qualified dfinit name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "dragonfly.dfinit.fullname" -}}
{{ template "dragonfly.fullname" . }}-dfinit
{{- end -}}

{{/*
Return the proper image name
{{ include "common.images.image" ( dict "imageRoot" .Values.path.to.the.image "global" .Values.global ) }}
*/}}
{{- define "common.images.image" -}}
{{- $registryName := .imageRoot.registry -}}
{{- $repositoryName := .imageRoot.repository -}}
{{- $separator := ":" -}}
{{- $termination := .imageRoot.tag | toString -}}
{{- if .global }}
    {{- if .global.imageRegistry }}
     {{- $registryName = .global.imageRegistry -}}
    {{- end -}}
{{- end -}}
{{- if .imageRoot.digest }}
    {{- $separator = "@" -}}
    {{- $termination = .imageRoot.digest | toString -}}
{{- end -}}
{{- if $registryName }}
    {{- printf "%s/%s%s%s" $registryName $repositoryName $separator $termination -}}
{{- else -}}
    {{- printf "%s%s%s"  $repositoryName $separator $termination -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper image name (for the manager image)
*/}}
{{- define "manager.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.manager.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the scheduler image)
*/}}
{{- define "scheduler.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.scheduler.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the client image)
*/}}
{{- define "client.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.client.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the seedClient image)
*/}}
{{- define "seedClient.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.seedClient.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the client dfinit image)
*/}}
{{- define "client.dfinit.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.client.dfinit.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the manager initContainer image)
*/}}
{{- define "manager.initContainer.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.manager.initContainer.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the scheduler initContainer image)
*/}}
{{- define "scheduler.initContainer.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.scheduler.initContainer.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the client initContainer image)
*/}}
{{- define "client.initContainer.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.client.initContainer.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper image name (for the seedClient initContainer image)
*/}}
{{- define "seedClient.initContainer.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.seedClient.initContainer.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return  the proper Storage Class
{{ include "common.storage.class" ( dict "persistence" .Values.path.to.the.persistence "global" $) }}
*/}}
{{- define "common.storage.class" -}}

{{- $storageClass := .persistence.storageClass -}}
{{- if .global -}}
    {{- if .global.storageClass -}}
        {{- $storageClass = .global.storageClass -}}
    {{- end -}}
{{- end -}}

{{- if $storageClass -}}
  {{- if (eq "-" $storageClass) -}}
      {{- printf "storageClassName: \"\"" -}}
  {{- else }}
      {{- printf "storageClassName: %s" $storageClass -}}
  {{- end -}}
{{- end -}}
{{- end -}}

{{/*
Renders a value that contains template perhaps with scope if the scope is present.
Usage:
{{ include "common.tplvalues.render" ( dict "value" .Values.path.to.the.Value "context" $ ) }}
{{ include "common.tplvalues.render" ( dict "value" .Values.path.to.the.Value "context" $ "scope" $app ) }}
*/}}
{{- define "common.tplvalues.render" -}}
{{- $value := typeIs "string" .value | ternary .value (.value | toYaml) }}
{{- if contains "{{" (toJson .value) }}
  {{- if .scope }}
      {{- tpl (cat "{{- with $.RelativeScope -}}" $value "{{- end }}") (merge (dict "RelativeScope" .scope) .context) }}
  {{- else }}
    {{- tpl $value .context }}
  {{- end }}
{{- else }}
    {{- $value }}
{{- end }}
{{- end -}}

{{/*
Create a default fully qualified injector name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "dragonfly.injector.fullname" -}}
{{ template "dragonfly.fullname" . }}-injector
{{- end -}}

{{/*
Return the proper image name (for the injector image)
*/}}
{{- define "injector.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.injector.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Normalize a dfdaemon download or upload section so server.requestbufferSize is
rendered as server.requestBufferSize (the camelCase key dfdaemon reads).
If server.requestBufferSize is already explicitly set, it takes precedence.
*/}}
{{- define "dragonfly.dfdaemon.requestBufferSize" -}}
{{- $section := deepCopy . -}}
{{- if and (kindIs "map" $section) (hasKey $section "server") (kindIs "map" $section.server) -}}
  {{- $server := $section.server -}}
  {{- if hasKey $server "requestbufferSize" -}}
    {{- if or (not (hasKey $server "requestBufferSize")) (kindIs "invalid" (index $server "requestBufferSize")) -}}
      {{- $_ := set $server "requestBufferSize" (index $server "requestbufferSize") -}}
    {{- end -}}
    {{- $_ := unset $server "requestbufferSize" -}}
  {{- end -}}
{{- end -}}
{{- toYaml $section -}}
{{- end -}}

{{/*
Normalize a dfdaemon scheduler section by dropping enableBackToSource, which
dfdaemon does not define.
*/}}
{{- define "dragonfly.dfdaemon.scheduler" -}}
{{- $scheduler := deepCopy . -}}
{{- if kindIs "map" $scheduler -}}
  {{- $_ := unset $scheduler "enableBackToSource" -}}
{{- end -}}
{{- toYaml $scheduler -}}
{{- end -}}

{{/*
Normalize a dfdaemon storage, health, metrics, or stats section so top-level ip
is rendered under server.ip (where dfdaemon reads it).
If server.ip is already explicitly set, it takes precedence.
*/}}
{{- define "dragonfly.dfdaemon.serverIp" -}}
{{- $section := deepCopy . -}}
{{- if and (kindIs "map" $section) (hasKey $section "ip") -}}
  {{- $server := dict -}}
  {{- if and (hasKey $section "server") (kindIs "map" $section.server) -}}
    {{- $server = $section.server -}}
  {{- end -}}
  {{- if or (not (hasKey $server "ip")) (kindIs "invalid" (index $server "ip")) -}}
    {{- $_ := set $server "ip" (index $section "ip") -}}
  {{- end -}}
  {{- $_ := set $section "server" $server -}}
  {{- $_ := unset $section "ip" -}}
{{- end -}}
{{- toYaml $section -}}
{{- end -}}

{{/*
Normalize a dfdaemon proxy section so top-level ip, caCert, caKey, basicAuth
are rendered under proxy.server.* and top-level cert is rendered under
proxy.registryMirror.cert (where dfdaemon reads them).
Values already set at the native dfdaemon paths take precedence.
*/}}
{{- define "dragonfly.dfdaemon.proxy" -}}
{{- $proxy := deepCopy . -}}
{{- if kindIs "map" $proxy -}}
  {{- range $key := list "basicAuth" "caCert" "caKey" "ip" -}}
    {{- if hasKey $proxy $key -}}
      {{- $server := dict -}}
      {{- if and (hasKey $proxy "server") (kindIs "map" $proxy.server) -}}
        {{- $server = $proxy.server -}}
      {{- end -}}
      {{- if or (not (hasKey $server $key)) (kindIs "invalid" (index $server $key)) -}}
        {{- $_ := set $server $key (index $proxy $key) -}}
      {{- end -}}
      {{- $_ := set $proxy "server" $server -}}
      {{- $_ := unset $proxy $key -}}
    {{- end -}}
  {{- end -}}
  {{- if hasKey $proxy "cert" -}}
    {{- $mirror := dict -}}
    {{- if and (hasKey $proxy "registryMirror") (kindIs "map" $proxy.registryMirror) -}}
      {{- $mirror = $proxy.registryMirror -}}
    {{- end -}}
    {{- if or (not (hasKey $mirror "cert")) (kindIs "invalid" (index $mirror "cert")) -}}
      {{- $_ := set $mirror "cert" (index $proxy "cert") -}}
    {{- end -}}
    {{- $_ := set $proxy "registryMirror" $mirror -}}
    {{- $_ := unset $proxy "cert" -}}
  {{- end -}}
{{- end -}}
{{- toYaml $proxy -}}
{{- end -}}
