{{/*
NetworkPolicy helpers for platform pods (#1226) and launcher jobs.
Spec: docs/internal/plans/infrastructure/helm-deploy/platform-network-policies.md (D1).
*/}}

{{/* DNS egress rules. Match OpenShift DNS on its pod port. */}}
{{- define "stackweaver.netpol.dnsEgress" -}}
- to:
    - namespaceSelector: {}
      podSelector:
        matchLabels:
          k8s-app: kube-dns
  ports:
    - { protocol: UDP, port: 53 }
    - { protocol: TCP, port: 53 }
- to:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: openshift-dns
  ports:
    - { protocol: UDP, port: 5353 }
    - { protocol: TCP, port: 5353 }
{{- end }}

{{/* The long-running components the default-deny policy selects, as a list. */}}
{{- define "stackweaver.netpol.longRunning" -}}
{{- list "frontend" "api" "orchestrator" "launcher" "postgresql" "redis" "garage" "zitadel" | toJson }}
{{- end }}

{{/* The clients an inClusterDependencies entry may name, as a list. */}}
{{- define "stackweaver.netpol.dependencyClients" -}}
{{- list "api" "orchestrator" "zitadel" "launcher" | toJson }}
{{- end }}

{{/*
Fails unless obj is a map whose keys are all in allowed. Takes a dict: path, obj, allowed.
*/}}
{{- define "stackweaver.netpol.checkKeys" -}}
{{- if not (kindIs "map" .obj) }}
{{- fail (printf "%s must be a map" .path) }}
{{- end }}
{{- range $k := keys .obj | sortAlpha }}
{{- if not (has $k $.allowed) }}
{{- fail (printf "%s.%s is not allowed: %s holds only %s" $.path $k $.path (join ", " $.allowed)) }}
{{- end }}
{{- end }}
{{- end }}

{{/*
A label selector: matchLabels and matchExpressions only, at least one of them non-empty, and each
expression holding key, operator and values only. Takes a dict: path, obj.
*/}}
{{- define "stackweaver.netpol.checkSelector" -}}
{{- include "stackweaver.netpol.checkKeys" (dict "path" .path "obj" .obj "allowed" (list "matchLabels" "matchExpressions")) }}
{{- if not (or .obj.matchLabels .obj.matchExpressions) }}
{{- fail (printf "%s needs a non-empty matchLabels or matchExpressions: an empty selector matches everything" .path) }}
{{- end }}
{{- with .obj.matchLabels }}
{{- if not (kindIs "map" .) }}
{{- fail (printf "%s.matchLabels must be a map" $.path) }}
{{- end }}
{{- end }}
{{- with .obj.matchExpressions }}
{{- if not (kindIs "slice" .) }}
{{- fail (printf "%s.matchExpressions must be a list" $.path) }}
{{- end }}
{{- range $i, $e := . }}
{{- include "stackweaver.netpol.checkKeys" (dict "path" (printf "%s.matchExpressions[%d]" $.path $i) "obj" $e "allowed" (list "key" "operator" "values")) }}
{{- end }}
{{- end }}
{{- end }}

{{/*
A NetworkPolicy peer: podSelector, namespaceSelector or ipBlock, each checked; never empty.
Takes a dict: path, obj.
*/}}
{{- define "stackweaver.netpol.checkPeer" -}}
{{- include "stackweaver.netpol.checkKeys" (dict "path" .path "obj" .obj "allowed" (list "podSelector" "namespaceSelector" "ipBlock")) }}
{{- if not .obj }}
{{- fail (printf "%s is empty: a peer names a podSelector, a namespaceSelector or an ipBlock" .path) }}
{{- end }}
{{- range $k := list "podSelector" "namespaceSelector" }}
{{- if hasKey $.obj $k }}
{{- include "stackweaver.netpol.checkSelector" (dict "path" (printf "%s.%s" $.path $k) "obj" (index $.obj $k)) }}
{{- end }}
{{- end }}
{{- if hasKey .obj "ipBlock" }}
{{- include "stackweaver.netpol.checkKeys" (dict "path" (printf "%s.ipBlock" .path) "obj" .obj.ipBlock "allowed" (list "cidr" "except")) }}
{{- if not .obj.ipBlock.cidr }}
{{- fail (printf "%s.ipBlock needs a cidr" .path) }}
{{- end }}
{{- end }}
{{- end }}

{{/*
A list of peers; required non-empty unless allowEmpty. Takes a dict: path, obj, allowEmpty.
*/}}
{{- define "stackweaver.netpol.checkPeers" -}}
{{- if not (kindIs "slice" (.obj | default list)) }}
{{- fail (printf "%s must be a list of peers" .path) }}
{{- end }}
{{- if and (not .obj) (not .allowEmpty) }}
{{- fail (printf "%s is missing or empty, which would allow every peer" .path) }}
{{- end }}
{{- range $i, $p := .obj }}
{{- include "stackweaver.netpol.checkPeer" (dict "path" (printf "%s[%d]" $.path $i) "obj" $p) }}
{{- end }}
{{- end }}

{{/*
A non-empty list of port entries, each holding protocol, port and endPort only and naming a port.
Takes a dict: path, obj.
*/}}
{{- define "stackweaver.netpol.checkPorts" -}}
{{- if or (not .obj) (not (kindIs "slice" .obj)) }}
{{- fail (printf "%s is missing or empty, which would allow every port" .path) }}
{{- end }}
{{- range $i, $p := .obj }}
{{- $pp := printf "%s[%d]" $.path $i }}
{{- include "stackweaver.netpol.checkKeys" (dict "path" $pp "obj" $p "allowed" (list "protocol" "port" "endPort")) }}
{{- if or (not (hasKey $p "port")) (eq (toString $p.port) "") (eq (toString $p.port) "<nil>") }}
{{- fail (printf "%s needs a port (a number or a named port), or it would allow every port" $pp) }}
{{- end }}
{{- end }}
{{- end }}

{{/*
An extra rule: the peer list (from or to) and ports, both required. Takes a dict: path, obj, peerKey.
*/}}
{{- define "stackweaver.netpol.checkRule" -}}
{{- include "stackweaver.netpol.checkKeys" (dict "path" .path "obj" .obj "allowed" (list .peerKey "ports")) }}
{{- include "stackweaver.netpol.checkPeers" (dict "path" (printf "%s.%s" .path .peerKey) "obj" (index .obj .peerKey | default list) "allowEmpty" false) }}
{{- include "stackweaver.netpol.checkPorts" (dict "path" (printf "%s.ports" .path) "obj" (.obj.ports | default list)) }}
{{- end }}

{{/*
Every refusal of D1. Rendering fails, naming the value, before any policy is written.
*/}}
{{- define "stackweaver.netpol.validate" -}}
{{- $np := .Values.networkPolicy }}
{{- $components := include "stackweaver.netpol.longRunning" . | fromJsonArray }}
{{- if ne (.Values.launcher.driver | toString) "kubernetes" }}
{{- fail (printf "networkPolicy.enabled supports launcher.driver=kubernetes only, not %q: the in-process launcher runs jobs inside the release namespace" (toString .Values.launcher.driver)) }}
{{- end }}
{{- range $name := list "RUNNER_DRIVER" "RUNNER_JOB_NAMESPACE" }}
{{- range $map := list "launcher" "runner" "ansibleRunner" }}
{{- $vals := get $.Values $map | default dict }}
{{- if hasKey ($vals.env | default dict) $name }}
{{- fail (printf "%s.env.%s is not allowed with networkPolicy.enabled: it moves jobs away from the rendered policies" $map $name) }}
{{- end }}
{{- end }}
{{- end }}
{{- if or (not .Values.launcher.jobNamespace) (eq .Values.launcher.jobNamespace .Release.Namespace) }}
{{- fail (printf "networkPolicy.enabled needs launcher.jobNamespace set to a namespace other than the release namespace %q: job code is tenant-controlled and must not share the namespace whose pods the policies trust" .Release.Namespace) }}
{{- end }}
{{- if not .Values.launcher.clusterCIDRs }}
{{- fail "networkPolicy.enabled needs launcher.clusterCIDRs: list every pod and Service range of the cluster" }}
{{- end }}
{{- range .Values.launcher.clusterCIDRs }}
{{- if hasSuffix "/0" (toString .) }}
{{- fail (printf "launcher.clusterCIDRs must not hold %s with networkPolicy.enabled: list the cluster's pod and Service ranges" (toString .)) }}
{{- end }}
{{- end }}
{{- $kapi := $np.kubernetesAPI | default dict }}
{{- if not $kapi.cidrs }}
{{- fail "networkPolicy.kubernetesAPI.cidrs is required with networkPolicy.enabled: list the kubernetes Service's cluster IP and every endpoint address as /32 or /128" }}
{{- end }}
{{- if not (kindIs "slice" $kapi.cidrs) }}
{{- fail "networkPolicy.kubernetesAPI.cidrs must be a list" }}
{{- end }}
{{- if not $kapi.ports }}
{{- fail "networkPolicy.kubernetesAPI.ports must not be empty, which would allow every port" }}
{{- end }}
{{- if not (kindIs "slice" $kapi.ports) }}
{{- fail "networkPolicy.kubernetesAPI.ports must be a list" }}
{{- end }}
{{- if and .Values.ingress.enabled (not $np.ingressFrom) }}
{{- fail "networkPolicy.ingressFrom is required with ingress.enabled: name the pods of every ingress controller that forwards to the release" }}
{{- end }}
{{- include "stackweaver.netpol.checkPeers" (dict "path" "networkPolicy.ingressFrom" "obj" ($np.ingressFrom | default list) "allowEmpty" true) }}
{{- include "stackweaver.netpol.checkPeers" (dict "path" "networkPolicy.apiClients" "obj" ($np.apiClients | default list) "allowEmpty" true) }}
{{- $metrics := .Values.api.metrics | default dict }}
{{- if $metrics.enabled }}
{{- if not $metrics.scrapeFrom }}
{{- fail "api.metrics.scrapeFrom is required with api.metrics.enabled and networkPolicy.enabled" }}
{{- end }}
{{- include "stackweaver.netpol.checkPeers" (dict "path" "api.metrics.scrapeFrom" "obj" $metrics.scrapeFrom "allowEmpty" false) }}
{{- end }}
{{- if hasKey (.Values.orchestrator.env | default dict) "ORCHESTRATOR_METRICS_ENABLED" }}
{{- fail "orchestrator.env.ORCHESTRATOR_METRICS_ENABLED is not allowed with networkPolicy.enabled: use orchestrator.metrics.enabled and orchestrator.metrics.scrapeFrom" }}
{{- end }}
{{- $launcher := include "stackweaver.launcher.values" . | fromYaml }}
{{- if hasKey $launcher.env "RUNNER_METRICS_ENABLED" }}
{{- fail "RUNNER_METRICS_ENABLED in the launcher environment is not allowed with networkPolicy.enabled: use launcher.metrics.enabled and launcher.metrics.scrapeFrom" }}
{{- end }}
{{- range $component := list "orchestrator" "launcher" }}
{{- $metrics := (get $.Values $component).metrics }}
{{- if $metrics.enabled }}
{{- if not $metrics.scrapeFrom }}
{{- fail (printf "%s.metrics.scrapeFrom is required with %s.metrics.enabled and networkPolicy.enabled" $component $component) }}
{{- end }}
{{- include "stackweaver.netpol.checkPeers" (dict "path" (printf "%s.metrics.scrapeFrom" $component) "obj" $metrics.scrapeFrom "allowEmpty" false) }}
{{- end }}
{{- end }}
{{- if not .Values.redis.enabled }}
{{- if not .Values.secrets.redis.secretName }}
{{- fail "secrets.redis.secretName is required with networkPolicy.enabled and external Redis: the policies cannot keep jobs away from an external Redis, so its authentication is the boundary" }}
{{- end }}
{{- if not .Values.redis.external.username }}
{{- fail "redis.external.username is required with networkPolicy.enabled and external Redis: name the application's ACL user, with the default user disabled" }}
{{- end }}
{{- if eq .Values.redis.external.username "default" }}
{{- fail "redis.external.username must not be default with networkPolicy.enabled: disable the default user and name the application's own ACL user" }}
{{- end }}
{{- end }}
{{- range $map := list "api" "orchestrator" }}
{{- $env := (get $.Values $map).env | default dict }}
{{- range $name := list "REDIS_HOST" "REDIS_PORT" "REDIS_USERNAME" "REDIS_PASSWORD" }}
{{- if hasKey $env $name }}
{{- fail (printf "%s.env.%s is not allowed with networkPolicy.enabled: the Redis the processes use comes from the chart's redis values" $map $name) }}
{{- end }}
{{- end }}
{{- end }}
{{- range $kind, $peerKey := dict "extraIngress" "from" "extraEgress" "to" }}
{{- $m := get $np $kind | default dict }}
{{- if not (kindIs "map" $m) }}
{{- fail (printf "networkPolicy.%s must be a map of component to rules" $kind) }}
{{- end }}
{{- range $c := keys $m | sortAlpha }}
{{- if not (has $c $components) }}
{{- fail (printf "networkPolicy.%s.%s is not a component: use one of %s" $kind $c (join ", " $components)) }}
{{- end }}
{{- $rules := get $m $c | default list }}
{{- if not (kindIs "slice" $rules) }}
{{- fail (printf "networkPolicy.%s.%s must be a list of rules" $kind $c) }}
{{- end }}
{{- range $i, $r := $rules }}
{{- include "stackweaver.netpol.checkRule" (dict "path" (printf "networkPolicy.%s.%s[%d]" $kind $c $i) "obj" $r "peerKey" $peerKey) }}
{{- if and (eq $kind "extraIngress") (has $c (list "orchestrator" "launcher")) }}
{{- $values := get $.Values $c }}
{{- if $values.metrics.enabled }}
{{- $healthPort := int $values.healthPort }}
{{- range $p := $r.ports }}
{{- $first := int $p.port }}
{{- $last := int ($p.endPort | default $first) }}
{{- if and (eq ($p.protocol | default "TCP") "TCP") (or (eq (toString $p.port) "health") (and (le $first $healthPort) (ge $last $healthPort))) }}
{{- fail (printf "networkPolicy.extraIngress.%s[%d] covers the health port; use %s.metrics.scrapeFrom" $c $i $c) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- $clients := include "stackweaver.netpol.dependencyClients" . | fromJsonArray }}
{{- $deps := $np.inClusterDependencies | default list }}
{{- if not (kindIs "slice" $deps) }}
{{- fail "networkPolicy.inClusterDependencies must be a list" }}
{{- end }}
{{- range $i, $d := $deps }}
{{- $p := printf "networkPolicy.inClusterDependencies[%d]" $i }}
{{- include "stackweaver.netpol.checkKeys" (dict "path" $p "obj" $d "allowed" (list "name" "clients" "to" "ports")) }}
{{- if not $d.name }}
{{- fail (printf "%s.name is required" $p) }}
{{- end }}
{{- if or (not $d.clients) (not (kindIs "slice" $d.clients)) }}
{{- fail (printf "%s.clients is missing or empty: name one or more of %s" $p (join ", " $clients)) }}
{{- end }}
{{- range $d.clients }}
{{- if not (has (toString .) $clients) }}
{{- fail (printf "%s.clients holds %s, which is not one of %s" $p (toString .) (join ", " $clients)) }}
{{- end }}
{{- end }}
{{- include "stackweaver.netpol.checkPeers" (dict "path" (printf "%s.to" $p) "obj" ($d.to | default list) "allowEmpty" false) }}
{{- include "stackweaver.netpol.checkPorts" (dict "path" (printf "%s.ports" $p) "obj" ($d.ports | default list)) }}
{{- end }}
{{- end }}

{{/* A pod peer for one component of this release: no namespaceSelector, so the release namespace only. */}}
{{- define "stackweaver.netpol.peer" -}}
{{- $ml := include "stackweaver.selectorLabels" .ctx | fromYaml }}
{{- $_ := set $ml "app.kubernetes.io/component" .component }}
{{- dict "podSelector" (dict "matchLabels" $ml) | toJson }}
{{- end }}
