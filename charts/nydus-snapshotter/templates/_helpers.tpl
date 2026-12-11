{{/* vim: set filetype=mustache: */}}
{{/*
Expand the name of the chart.
*/}}
{{- define "nydus-snapshotter.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Allow the release namespace to be overridden for multi-namespace deployments in combined charts.
*/}}
{{- define "nydus-snapshotter.namespace" -}}
{{- default .Release.Namespace .Values.namespaceOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "nydus-snapshotter.fullname" -}}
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
Return the name of the post-delete hook objects. The fullname is cut first, so the name and the
job-name label Kubernetes derives from it stay within 63 characters.
*/}}
{{- define "nydus-snapshotter.uninstall.fullname" -}}
{{- printf "%s-uninstall" (include "nydus-snapshotter.fullname" . | trunc 53 | trimSuffix "-") -}}
{{- end -}}

{{/*
Return the proper image name, the tag defaulting to the chart appVersion
{{ include "nydus-snapshotter.images.image" ( dict "imageRoot" .Values.path.to.the.image "global" .Values.global "chart" .Chart ) }}
*/}}
{{- define "nydus-snapshotter.images.image" -}}
{{- $registryName := .imageRoot.registry -}}
{{- $repositoryName := .imageRoot.repository -}}
{{- $separator := ":" -}}
{{- $termination := .imageRoot.tag | default .chart.AppVersion | toString -}}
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
Return the proper image name (for the nydus-snapshotter installer image)
*/}}
{{- define "nydus-snapshotter.image" -}}
{{- include "nydus-snapshotter.images.image" ( dict "imageRoot" .Values.image "global" .Values.global "chart" .Chart ) -}}
{{- end -}}

{{/*
Return the ConfigMap key of the hosts.toml of a certs.d host. ConfigMap keys allow only
alphanumerics, '-', '_' and '.', so any other character of the host, such as the ':' before
a port, becomes '_'. The volume items map the key back to certs.d/<host>/hosts.toml.
{{ include "nydus-snapshotter.certs.key" "registry.example.com:5000" }}
*/}}
{{- define "nydus-snapshotter.certs.key" -}}
{{- regexReplaceAll "[^-._a-zA-Z0-9]" . "_" -}}.hosts.toml
{{- end -}}
