{{/*
Chart name (truncated to 63 chars, no trailing dash).
*/}}
{{- define "stackweaver.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Fully qualified release name.
*/}}
{{- define "stackweaver.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Chart label value.
*/}}
{{- define "stackweaver.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Standard labels.
*/}}
{{- define "stackweaver.labels" -}}
helm.sh/chart: {{ include "stackweaver.chart" . }}
{{ include "stackweaver.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | default .Chart.Version | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels.
*/}}
{{- define "stackweaver.selectorLabels" -}}
app.kubernetes.io/name: {{ include "stackweaver.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Service account name.
*/}}
{{- define "stackweaver.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "stackweaver.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
The pull policy of one of Stackweaver's own images, given its image values (tag, pullPolicy): an
explicit pullPolicy wins; otherwise `Always` for the `latest` tag, so a moved tag runs its current
image, and `IfNotPresent` for any other tag.
*/}}
{{- define "stackweaver.imagePullPolicy" -}}
{{- if .pullPolicy -}}
{{- .pullPolicy -}}
{{- else if eq (toString .tag) "latest" -}}
Always
{{- else -}}
IfNotPresent
{{- end -}}
{{- end }}

{{/*
Image pull secrets as YAML.
*/}}
{{- define "stackweaver.imagePullSecrets" -}}
{{- with .Values.global.imagePullSecrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{/* ── Dependency host/port helpers ──────────────────────────────────────── */}}

{{/*
PostgreSQL host, internal K8s DNS when bundled.
*/}}
{{- define "stackweaver.postgresql.host" -}}
{{- if .Values.postgresql.enabled }}
{{- printf "%s-postgresql" (include "stackweaver.fullname" .) }}
{{- else }}
{{- required "postgresql.external.host is required when postgresql.enabled=false" .Values.postgresql.external.host }}
{{- end }}
{{- end }}

{{/*
PostgreSQL port
*/}}
{{- define "stackweaver.postgresql.port" -}}
{{- if .Values.postgresql.enabled }}
{{- 5432 }}
{{- else }}
{{- .Values.postgresql.external.port | default 5432 }}
{{- end }}
{{- end }}

{{/*
PostgreSQL username
*/}}
{{- define "stackweaver.postgresql.username" -}}
{{- if .Values.postgresql.enabled }}
{{- .Values.postgresql.auth.username }}
{{- else }}
{{- .Values.postgresql.external.username | default "stackweaver" }}
{{- end }}
{{- end }}

{{/*
PostgreSQL database
*/}}
{{- define "stackweaver.postgresql.database" -}}
{{- if .Values.postgresql.enabled }}
{{- .Values.postgresql.auth.database }}
{{- else }}
{{- .Values.postgresql.external.database | default "stackweaver" }}
{{- end }}
{{- end }}

{{/*
PostgreSQL SSL mode
*/}}
{{- define "stackweaver.postgresql.sslmode" -}}
{{- if .Values.postgresql.enabled }}
{{- "disable" }}
{{- else }}
{{- .Values.postgresql.external.sslmode | default "verify-full" }}
{{- end }}
{{- end }}

{{/*
Redis host
*/}}
{{- define "stackweaver.redis.host" -}}
{{- if .Values.redis.enabled }}
{{- printf "%s-redis" (include "stackweaver.fullname" .) }}
{{- else }}
{{- required "redis.external.host is required when redis.enabled=false" .Values.redis.external.host }}
{{- end }}
{{- end }}

{{/*
Redis port
*/}}
{{- define "stackweaver.redis.port" -}}
{{- if .Values.redis.enabled }}
{{- 6379 }}
{{- else }}
{{- .Values.redis.external.port | default 6379 }}
{{- end }}
{{- end }}

{{/*
Storage endpoint, auto-resolve for bundled Garage, use values for external.
*/}}
{{- define "stackweaver.storage.endpoint" -}}
{{- if .Values.garage.enabled }}
{{- printf "%s-garage:3900" (include "stackweaver.fullname" .) }}
{{- else }}
{{- required "storage.endpoint is required when garage.enabled=false" .Values.storage.endpoint }}
{{- end }}
{{- end }}

{{/*
The storage backend, "s3" or "azure". It refuses contradictory or missing Azure settings by name.
*/}}
{{- define "stackweaver.storage.backend" -}}
{{- $backend := .Values.storage.backend | default "s3" | toString }}
{{- if not (has $backend (list "s3" "azure")) }}
{{- fail (printf "storage.backend must be s3 or azure, not %q" $backend) }}
{{- end }}
{{- if and (eq $backend "s3") .Values.garage.enabled (eq .Values.storage.auth "pod-identity") }}
{{- fail "storage.auth=pod-identity requires garage.enabled=false and an external S3 endpoint. Use storage.auth=credentials with bundled Garage" }}
{{- end }}
{{- if eq $backend "azure" }}
{{- $_ := required "storage.azure.accountName is required with storage.backend=azure" .Values.storage.azure.accountName }}
{{- $_ = required "storage.bucket is required with storage.backend=azure: it names the container" .Values.storage.bucket }}
{{- with .Values.storage.azure.endpoint }}
{{- $address := urlParse . }}
{{- if or (ne $address.scheme "https") (not $address.hostname) $address.userinfo $address.query $address.fragment (hasSuffix "?" .) }}
{{- fail "storage.azure.endpoint must be an https:// address without credentials, a query or a fragment" }}
{{- end }}
{{- end }}
{{- if .Values.storage.azure.accountKeySecret.name }}
{{- $_ = required "storage.azure.accountKeySecret.key is required: it names the entry of the Secret that holds the account key" .Values.storage.azure.accountKeySecret.key }}
{{- if or .Values.api.serviceAccount.name .Values.api.serviceAccount.annotations }}
{{- fail "storage.azure.accountKeySecret.name selects the account key, and api.serviceAccount selects workload identity: set only one of them" }}
{{- end }}
{{- end }}
{{- end }}
{{- if .Values.storage.serviceAccountAnnotations }}
{{- fail "storage.serviceAccountAnnotations is not read: put the storage role on api.serviceAccount.annotations, which annotates the API's own ServiceAccount" }}
{{- end }}
{{- $backend }}
{{- end }}

{{/*
Non-empty when the API signs in to Azure storage with workload identity: no account key is set.
*/}}
{{- define "stackweaver.storage.workloadIdentity" -}}
{{- if and (eq (include "stackweaver.storage.backend" .) "azure") (not .Values.storage.azure.accountKeySecret.name) }}true{{- end }}
{{- end }}

{{/*
Non-empty when the API and migration Job need their own ServiceAccount for storage access.
*/}}
{{- define "stackweaver.storage.dedicatedServiceAccount" -}}
{{- if or (include "stackweaver.storage.workloadIdentity" .) (and (eq (include "stackweaver.storage.backend" .) "s3") (eq .Values.storage.auth "pod-identity")) }}true{{- end }}
{{- end }}

{{- define "stackweaver.api.serviceAccountName" -}}
{{- $shared := include "stackweaver.serviceAccountName" . }}
{{- if not (include "stackweaver.storage.dedicatedServiceAccount" .) }}
{{- $shared }}
{{- else }}
{{- $name := .Values.api.serviceAccount.name }}
{{- if .Values.serviceAccount.create }}
{{- $name = $name | default (printf "%s-api" (include "stackweaver.fullname" .)) }}
{{- if and (eq (include "stackweaver.storage.backend" .) "s3") (index (.Values.serviceAccount.annotations | default dict) "eks.amazonaws.com/role-arn") }}
{{- fail "serviceAccount.annotations must not set eks.amazonaws.com/role-arn with S3 pod identity: put the storage role on api.serviceAccount.annotations" }}
{{- end }}
{{- if and (include "stackweaver.storage.workloadIdentity" .) (not (index (.Values.api.serviceAccount.annotations | default dict) "azure.workload.identity/client-id")) }}
{{- fail "api.serviceAccount.annotations needs azure.workload.identity/client-id, the client ID of the API's Azure identity. To sign in with an account key instead, set storage.azure.accountKeySecret.name" }}
{{- end }}
{{- else }}
{{- $name = required "api.serviceAccount.name is required with serviceAccount.create=false and storage using pod identity or Azure workload identity: name an existing ServiceAccount for the API alone" $name }}
{{- end }}
{{- if eq $name $shared }}
{{- fail (printf "api.serviceAccount.name must not be the shared ServiceAccount %q: the orchestrator and the frontend would get the API's storage access" $shared) }}
{{- end }}
{{- $name }}
{{- end }}
{{- end }}

{{/*
Garage keeps the bucket list, the keys and the index of every object in its metadata directory, so
the metadata needs a claim as much as the object data does. Both claims are the operator's or both
are the chart's: a StatefulSet cannot gain a volumeClaimTemplate on upgrade. Refusing the render
also leaves the running pod, and any metadata only it holds, untouched.
*/}}
{{- define "stackweaver.garage.validateClaims" -}}
{{- $data := .Values.garage.storage.existingClaim -}}
{{- $meta := .Values.garage.storage.existingMetaClaim -}}
{{- if and $data (not $meta) -}}
{{- fail "garage.storage.existingClaim also needs garage.storage.existingMetaClaim, a second claim for Garage's metadata. If this release already runs with existingClaim, its metadata is only in the running Garage pod: do not restart that pod, and copy the metadata to the new claim first. See 'Upgrading with an existing Garage claim' in the Kubernetes guide" -}}
{{- end -}}
{{- if and $meta (not $data) -}}
{{- fail "garage.storage.existingMetaClaim also needs garage.storage.existingClaim. Leave both empty to let the chart provision the claims" -}}
{{- end -}}
{{- if and $data (eq $data $meta) -}}
{{- fail "garage.storage.existingClaim and garage.storage.existingMetaClaim must name different claims" -}}
{{- end -}}
{{- end -}}

{{/*
Garage layout capacity in bytes, derived from the PVC size so the capacity the node advertises
cannot drift from the disk it actually has. Accepts the Kubernetes quantity suffixes (Ki/Mi/Gi/Ti
and K/M/G/T); a bare number is treated as bytes.
*/}}
{{- define "stackweaver.garage.capacityBytes" -}}
{{- $size := .Values.garage.storage.size | toString -}}
{{- $bytes := 0 -}}
{{- if hasSuffix "Ti" $size -}}
{{- $bytes = mul (atoi (trimSuffix "Ti" $size)) 1099511627776 -}}
{{- else if hasSuffix "Gi" $size -}}
{{- $bytes = mul (atoi (trimSuffix "Gi" $size)) 1073741824 -}}
{{- else if hasSuffix "Mi" $size -}}
{{- $bytes = mul (atoi (trimSuffix "Mi" $size)) 1048576 -}}
{{- else if hasSuffix "Ki" $size -}}
{{- $bytes = mul (atoi (trimSuffix "Ki" $size)) 1024 -}}
{{- else if hasSuffix "T" $size -}}
{{- $bytes = mul (atoi (trimSuffix "T" $size)) 1000000000000 -}}
{{- else if hasSuffix "G" $size -}}
{{- $bytes = mul (atoi (trimSuffix "G" $size)) 1000000000 -}}
{{- else if hasSuffix "M" $size -}}
{{- $bytes = mul (atoi (trimSuffix "M" $size)) 1000000 -}}
{{- else if hasSuffix "K" $size -}}
{{- $bytes = mul (atoi (trimSuffix "K" $size)) 1000 -}}
{{- else -}}
{{- $bytes = atoi $size -}}
{{- end -}}
{{- if le (int64 $bytes) 0 -}}
{{- fail (printf "garage.storage.size %q could not be parsed into a byte count for the cluster layout" $size) -}}
{{- end -}}
{{- $bytes -}}
{{- end }}

{{/*
Storage useSSL, false for bundled Garage, configurable for external.
*/}}
{{- define "stackweaver.storage.useSSL" -}}
{{- if .Values.garage.enabled }}
{{- false }}
{{- else }}
{{- .Values.storage.useSSL | default false }}
{{- end }}
{{- end }}

{{/*
Storage forcePathStyle, true for bundled Garage, configurable for external.
*/}}
{{- define "stackweaver.storage.forcePathStyle" -}}
{{- if .Values.garage.enabled }}
{{- true }}
{{- else }}
{{- .Values.storage.forcePathStyle | default false }}
{{- end }}
{{- end }}

{{/*
Storage region, "garage" for bundled, configurable for external.
*/}}
{{- define "stackweaver.storage.region" -}}
{{- if .Values.garage.enabled }}
{{- "garage" }}
{{- else }}
{{- .Values.storage.region | default "us-east-1" }}
{{- end }}
{{- end }}

{{/* ── Secret reference helpers ──────────────────────────────────────────
     These helpers return the secret name for each component.
     Required secrets fail with a clear error when not set. */}}

{{- define "stackweaver.secrets.postgresql" -}}
{{- .Values.secrets.postgresql.secretName | default (printf "%s-postgresql" (include "stackweaver.fullname" .)) }}
{{- end }}

{{/* The bundled Redis always has a password: the operator's Secret, or the one secrets-init
     generates. An external Redis has one only when secrets.redis.secretName names it. */}}
{{- define "stackweaver.secrets.redis" -}}
{{- if .Values.redis.enabled }}
{{- .Values.secrets.redis.secretName | default (printf "%s-redis" (include "stackweaver.fullname" .)) }}
{{- else }}
{{- .Values.secrets.redis.secretName | default "" }}
{{- end }}
{{- end }}

{{- define "stackweaver.secrets.storage" -}}
{{- .Values.secrets.storage.secretName | default (printf "%s-storage" (include "stackweaver.fullname" .)) }}
{{- end }}

{{- define "stackweaver.secrets.encryption" -}}
{{- .Values.secrets.encryption.secretName | default (printf "%s-encryption" (include "stackweaver.fullname" .)) }}
{{- end }}

{{- define "stackweaver.secrets.zitadel" -}}
{{- .Values.secrets.zitadel.secretName | default (printf "%s-zitadel" (include "stackweaver.fullname" .)) }}
{{- end }}

{{- define "stackweaver.secrets.oidc" -}}
{{- .Values.secrets.oidc.secretName | default (printf "%s-oidc" (include "stackweaver.fullname" .)) }}
{{- end }}

{{- define "stackweaver.secrets.githubApp" -}}
{{- .Values.secrets.githubApp.secretName | default "" }}
{{- end }}

{{/* ── Zitadel URL helpers ───────────────────────────────────────────── */}}

{{/*
Zitadel internal address (for in-cluster gRPC/HTTP calls between services).
*/}}
{{- define "stackweaver.zitadel.internalAddr" -}}
{{- if .Values.zitadel.bundled }}
{{- printf "%s-zitadel:8080" (include "stackweaver.fullname" .) }}
{{- else if .Values.zitadel.external.internalAddr }}
{{- .Values.zitadel.external.internalAddr }}
{{- else }}
{{- required "zitadel.external.issuer is required when zitadel.bundled=false" .Values.zitadel.external.issuer | trimPrefix "https://" | trimPrefix "http://" }}
{{- end }}
{{- end }}

{{/*
Zitadel external issuer URL (browser-reachable). Used by the backend for OIDC
iss-claim validation and surfaced in NOTES; the SPA does no client-side iss
validation, so this is not injected into the frontend env.js.
*/}}
{{/* The domain the bundled Zitadel serves. Its first organization's logins end in "zitadel." and it. */}}
{{- define "stackweaver.zitadel.externalDomain" -}}
{{- .Values.zitadel.config.ExternalDomain | default .Values.ingress.hosts.auth }}
{{- end }}

{{- define "stackweaver.zitadel.issuer" -}}
{{- if .Values.zitadel.bundled }}
{{- $scheme := ternary "https" "http" .Values.ingress.tls.enabled }}
{{- printf "%s://%s" $scheme .Values.ingress.hosts.auth }}
{{- else }}
{{- required "zitadel.external.issuer is required when zitadel.bundled=false" .Values.zitadel.external.issuer }}
{{- end }}
{{- end }}

{{/*
Login UI external base URL (browser-reachable).
Points at the Stackweaver SPA's /login routes, the custom login UI that replaced
the standalone zitadel-login container. Override via zitadel.config.loginUIBaseURL
if the SPA is served from a non-default location.
*/}}
{{- define "stackweaver.loginUI.baseURL" -}}
{{- if .Values.zitadel.config.loginUIBaseURL }}
{{- .Values.zitadel.config.loginUIBaseURL }}
{{- else }}
{{- printf "%s/login" (include "stackweaver.frontend.url" .) }}
{{- end }}
{{- end }}

{{/*
Login UI external origin (scheme://host[:port], no path).
Used for CORS-adjacent configuration that expects an origin, not a full URL.
*/}}
{{- define "stackweaver.loginUI.origin" -}}
{{- if .Values.zitadel.config.loginUIBaseURL }}
{{- $url := urlParse .Values.zitadel.config.loginUIBaseURL }}
{{- printf "%s://%s" $url.scheme $url.host }}
{{- else }}
{{- include "stackweaver.app.url" . }}
{{- end }}
{{- end }}

{{/*
App external origin.
*/}}
{{- define "stackweaver.app.url" -}}
{{- $scheme := ternary "https" "http" .Values.ingress.tls.enabled }}
{{- printf "%s://%s" $scheme .Values.ingress.hosts.app }}
{{- end }}

{{/* Browser-visible URL of the SPA, including its mount. */}}
{{- define "stackweaver.frontend.url" -}}
{{- printf "%s%s" (include "stackweaver.app.url" .) (include "stackweaver.frontend.basePath" .) }}
{{- end }}

{{/*
The VCS settings that the API and the orchestrator share. A value the processes would ignore with a
warning fails the render instead.
*/}}
{{- define "stackweaver.env.vcs" -}}
{{- if not (kindIs "bool" .Values.vcsPolling.enabled) }}
{{- fail "vcsPolling.enabled must be true or false, not a string" }}
{{- end }}
{{- if not (regexMatch "^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$" (toString .Values.vcsPolling.interval)) }}
{{- fail (printf "vcsPolling.interval must be a duration such as 60s or 5m, not %v" .Values.vcsPolling.interval) }}
{{- end }}
- name: STACKWEAVER_VCS_POLLING
  value: {{ ternary "enabled" "disabled" .Values.vcsPolling.enabled | quote }}
- name: STACKWEAVER_VCS_POLL_INTERVAL
  value: {{ .Values.vcsPolling.interval | quote }}
{{- $secret := .Values.secrets.azureDevOps }}
{{- if and .Values.azureDevOps.clientId (not $secret.secretName) }}
{{- fail "azureDevOps.clientId needs secrets.azureDevOps.secretName: create a Secret with the client secret and name it there" }}
{{- end }}
{{- if and $secret.secretName (not .Values.azureDevOps.clientId) }}
{{- fail "secrets.azureDevOps.secretName needs azureDevOps.clientId, the client ID the secret belongs to" }}
{{- end }}
{{- if .Values.azureDevOps.clientId }}
- name: AZURE_DEVOPS_CLIENT_ID
  value: {{ .Values.azureDevOps.clientId | quote }}
- name: AZURE_DEVOPS_CLIENT_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ $secret.secretName }}
      key: {{ $secret.keys.clientSecret }}
{{- with .Values.azureDevOps.tenantId }}
- name: AZURE_DEVOPS_TENANT_ID
  value: {{ . | quote }}
{{- end }}
- name: AZURE_DEVOPS_REDIRECT_URI
  value: {{ .Values.azureDevOps.redirectUri | default (printf "%s/vcs/azure-devops/callback" (include "stackweaver.frontend.url" .)) | quote }}
{{- end }}
{{- end }}

{{/*
API external URL.
*/}}
{{- define "stackweaver.api.url" -}}
{{- if (index .Values.frontend.env "VITE_API_URL") }}
{{- index .Values.frontend.env "VITE_API_URL" }}
{{- else }}
{{- printf "%s/api/v2" (include "stackweaver.app.url" .) }}
{{- end }}
{{- end }}

{{/*
Where Zitadel returns the browser after sign-in: the SPA's callback page, whose code the API
redeems as the confidential BFF client.
*/}}
{{- define "stackweaver.signInRedirectURI" -}}
{{- printf "%s/auth/callback" (include "stackweaver.frontend.url" .) }}
{{- end }}

{{/* ── Ingress annotation helpers ─────────────────────────────────────── */}}

{{/*
App ingress annotations, provider presets + global + per-ingress overrides.
Usage: {{- include "stackweaver.ingress.appAnnotations" . | nindent 4 }}
*/}}
{{- define "stackweaver.ingress.appAnnotations" -}}
{{- if eq .Values.ingress.provider "community-nginx" }}
nginx.ingress.kubernetes.io/use-regex: "true"
nginx.ingress.kubernetes.io/proxy-body-size: "100m"
nginx.ingress.kubernetes.io/proxy-read-timeout: "3600"
nginx.ingress.kubernetes.io/proxy-send-timeout: "3600"
{{- else if eq .Values.ingress.provider "nginx-inc" }}
nginx.org/client-max-body-size: "100m"
nginx.org/proxy-read-timeout: "3600s"
nginx.org/proxy-send-timeout: "3600s"
{{- else if eq .Values.ingress.provider "traefik" }}
{{- /* Traefik uses middleware CRDs for timeouts and body size; no annotations needed */}}
{{- end }}
{{- with .Values.ingress.annotations }}
{{ toYaml . }}
{{- end }}
{{- with .Values.ingress.appAnnotations }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
Auth ingress annotations, provider presets + global + per-ingress overrides.
Usage: {{- include "stackweaver.ingress.authAnnotations" . | nindent 4 }}
*/}}
{{- define "stackweaver.ingress.authAnnotations" -}}
{{- if eq .Values.ingress.provider "community-nginx" }}
nginx.ingress.kubernetes.io/use-regex: "true"
nginx.ingress.kubernetes.io/backend-protocol: "HTTP"
nginx.ingress.kubernetes.io/proxy-body-size: "10m"
{{- else if eq .Values.ingress.provider "nginx-inc" }}
nginx.org/path-regex: "case_sensitive"
nginx.org/client-max-body-size: "10m"
{{- else if eq .Values.ingress.provider "traefik" }}
{{- /* Traefik uses middleware CRDs; no annotations needed */}}
{{- end }}
{{- with .Values.ingress.annotations }}
{{ toYaml . }}
{{- end }}
{{- with .Values.ingress.authAnnotations }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
Public ingress annotations: the global ingress annotations merged with ingress.public.annotations,
which win on a shared key.
The public Ingress routes Exact paths only, so it needs no provider preset.
*/}}
{{- define "stackweaver.ingress.publicAnnotations" -}}
{{- $merged := mergeOverwrite (deepCopy (.Values.ingress.annotations | default dict)) (deepCopy (.Values.ingress.public.annotations | default dict)) }}
{{- with $merged }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
Origin of the public host (ingress.public.host), the base Azure DevOps webhooks are registered
on and, with ingress.public.oidcDiscovery, the default workload identity issuer.
*/}}
{{- define "stackweaver.public.url" -}}
{{- $scheme := ternary "https" "http" .Values.ingress.tls.enabled }}
{{- printf "%s://%s" $scheme .Values.ingress.public.host }}
{{- end }}

{{/* ── Common env-var snippets (reused across deployments) ────────────── */}}

{{/*
Database env vars, shared between api, orchestrator, runner, ansible-runner.
*/}}
{{- define "stackweaver.env.database" -}}
- name: DATABASE_HOST
  value: {{ include "stackweaver.postgresql.host" . | quote }}
- name: DATABASE_PORT
  value: {{ include "stackweaver.postgresql.port" . | quote }}
- name: DATABASE_USER
  value: {{ include "stackweaver.postgresql.username" . | quote }}
- name: DATABASE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.postgresql" . }}
      key: {{ .Values.secrets.postgresql.keys.password }}
- name: DATABASE_NAME
  value: {{ include "stackweaver.postgresql.database" . | quote }}
- name: DATABASE_SSLMODE
  value: {{ include "stackweaver.postgresql.sslmode" . | quote }}
{{- include "stackweaver.tls.env.database" . }}
{{- end }}

{{/*
Redis env vars, shared between api, orchestrator, runner, ansible-runner.
*/}}
{{- define "stackweaver.env.redis" -}}
- name: REDIS_HOST
  value: {{ include "stackweaver.redis.host" . | quote }}
- name: REDIS_PORT
  value: {{ include "stackweaver.redis.port" . | quote }}
{{- $tls := include "stackweaver.tls.redisOn" . }}
{{- if and (include "stackweaver.tls.redisExternal" .) .Values.redis.external.username }}
- name: REDIS_USERNAME
  value: {{ .Values.redis.external.username | quote }}
{{- end }}
{{- if $tls }}
{{- $r := .Values.redis.external.tls }}
- name: REDIS_TLS
  value: "true"
{{- with $r.serverName }}
- name: REDIS_TLS_SERVER_NAME
  value: {{ . | quote }}
{{- end }}
{{- if $r.caSecret }}
- name: REDIS_TLS_CA_FILE
  value: {{ include "stackweaver.tls.redisCA" . | quote }}
{{- end }}
{{- if $r.clientCertSecret }}
- name: REDIS_TLS_CERT_FILE
  value: {{ include "stackweaver.tls.redisCert" . | quote }}
- name: REDIS_TLS_KEY_FILE
  value: {{ include "stackweaver.tls.redisKey" . | quote }}
{{- end }}
{{- end }}
{{- with include "stackweaver.secrets.redis" . }}
{{- /* With TLS on, only REDIS_TLS_PASSWORD carries the password: an older cached image reads
       only REDIS_PASSWORD, so it never sends the credential in plain text. */}}
- name: {{ if $tls }}REDIS_TLS_PASSWORD{{ else }}REDIS_PASSWORD{{ end }}
  valueFrom:
    secretKeyRef:
      name: {{ . }}
      key: {{ $.Values.secrets.redis.keys.password }}
{{- end }}
{{- end }}

{{/*
Storage env vars, injected into the API alone.
S3 works for both bundled Garage and any external S3 service; when storage.auth=pod-identity,
credential env vars are omitted. Azure gets no S3 setting.
*/}}
{{- define "stackweaver.env.storage" -}}
{{- if eq (include "stackweaver.storage.backend" .) "azure" }}
- name: STORAGE_BACKEND
  value: "azure"
- name: STORAGE_BUCKET
  value: {{ .Values.storage.bucket | quote }}
- name: STORAGE_AZURE_ACCOUNT
  value: {{ .Values.storage.azure.accountName | quote }}
{{- with .Values.storage.azure.endpoint }}
- name: STORAGE_AZURE_ENDPOINT
  value: {{ . | quote }}
{{- end }}
{{- with .Values.storage.azure.accountKeySecret }}
{{- if .name }}
- name: STORAGE_AZURE_ACCOUNT_KEY
  valueFrom:
    secretKeyRef:
      name: {{ .name }}
      key: {{ .key }}
{{- end }}
{{- end }}
{{- else }}
- name: STORAGE_BACKEND
  value: "s3"
- name: STORAGE_ENDPOINT
  value: {{ include "stackweaver.storage.endpoint" . | quote }}
{{- if eq (.Values.storage.auth | default "credentials") "credentials" }}
- name: STORAGE_ACCESS_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.storage" . }}
      key: {{ .Values.secrets.storage.keys.accessKey }}
- name: STORAGE_SECRET_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.storage" . }}
      key: {{ .Values.secrets.storage.keys.secretKey }}
{{- end }}
- name: STORAGE_USE_SSL
  value: {{ include "stackweaver.storage.useSSL" . | quote }}
- name: STORAGE_BUCKET
  value: {{ .Values.storage.bucket | quote }}
- name: STORAGE_REGION
  value: {{ include "stackweaver.storage.region" . | quote }}
- name: STORAGE_FORCE_PATH_STYLE
  value: {{ include "stackweaver.storage.forcePathStyle" . | quote }}
{{- end }}
{{- end }}

{{/*
Encryption key env vars of the API, the orchestrator and the migration Job. The entry of earlier
keys is in the Secret only while the operator replaces the key.
*/}}
{{- define "stackweaver.env.encryption" -}}
- name: ENCRYPTION_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.encryption" . }}
      key: {{ .Values.secrets.encryption.keys.key }}
- name: ENCRYPTION_KEY_PREVIOUS
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.encryption" . }}
      key: {{ .Values.secrets.encryption.keys.previous }}
      optional: true
{{- end }}

{{/* ── Custom CA certificate helpers ──────────────────────────────────── */}}

{{/*
Returns a non-empty string when any custom CA source is configured.
Use as a truthy check: {{- if include "stackweaver.customCA.enabled" . }}
*/}}
{{- define "stackweaver.customCA.enabled" -}}
{{- if or .Values.customCA.existingSecret .Values.customCA.existingConfigMap .Values.customCA.cert }}true{{- end }}
{{- end }}

{{/*
Volume definition for the custom CA, emits nothing when disabled.
Include with nindent inside a volumes: list.
*/}}
{{- define "stackweaver.customCA.volume" -}}
{{- if .Values.customCA.existingSecret }}
- name: custom-ca
  secret:
    secretName: {{ .Values.customCA.existingSecret }}
{{- else if .Values.customCA.existingConfigMap }}
- name: custom-ca
  configMap:
    name: {{ .Values.customCA.existingConfigMap }}
{{- else if .Values.customCA.cert }}
- name: custom-ca
  configMap:
    name: {{ include "stackweaver.fullname" . }}-custom-ca
{{- end }}
{{- end }}

{{/*
VolumeMount for the custom CA, emits nothing when disabled.
Mounted at /etc/ssl/certs/custom-ca.crt via subPath so the system cert
directory is not replaced. Go's crypto/x509 scans /etc/ssl/certs/ on Linux.
Include with nindent inside a volumeMounts: list.
*/}}
{{- define "stackweaver.customCA.volumeMount" -}}
{{- if include "stackweaver.customCA.enabled" . }}
- name: custom-ca
  mountPath: /etc/ssl/certs/custom-ca.crt
  subPath: {{ .Values.customCA.key | default "ca.crt" }}
  readOnly: true
{{- end }}
{{- end }}

{{/* The chart-managed Secrets supplied to the bootstrap Job and its Role. */}}
{{- define "stackweaver.secretsInit.specs" -}}
{{- /* The S3 credentials serve the API on S3 and the bundled Garage, which needs them whatever the API uses. */}}
{{- $s3 := and (eq (include "stackweaver.storage.backend" .) "s3") (eq (.Values.storage.auth | default "credentials") "credentials") }}
{{- $secretSpecs := list }}
{{- if not .Values.secrets.postgresql.secretName }}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (include "stackweaver.secrets.postgresql" .)
    "data" (list
      (dict "key" .Values.secrets.postgresql.keys.password "gen" "alnum" "len" 24)
    )) }}
{{- end }}
{{- if and (or .Values.garage.enabled $s3) (not .Values.secrets.storage.secretName) }}
{{/* Garage requires key IDs in GK + 24 hex and 64-hex secret keys. */}}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (include "stackweaver.secrets.storage" .)
    "data" (list
      (dict "key" .Values.secrets.storage.keys.accessKey "gen" "hex" "len" 24 "prefix" "GK")
      (dict "key" .Values.secrets.storage.keys.secretKey "gen" "hex" "len" 64)
    )) }}
{{- end }}
{{- if .Values.garage.enabled }}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (printf "%s-garage" (include "stackweaver.fullname" .))
    "data" (list
      (dict "key" "rpc-secret" "gen" "hex" "len" 64)
      (dict "key" "admin-token" "gen" "alnum" "len" 32)
      (dict "key" "metrics-token" "gen" "alnum" "len" 32)
    )) }}
{{- end }}
{{- if and .Values.redis.enabled (not .Values.secrets.redis.secretName) }}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (include "stackweaver.secrets.redis" .)
    "data" (list
      (dict "key" .Values.secrets.redis.keys.password "gen" "alnum" "len" 32)
    )) }}
{{- end }}
{{- if not .Values.secrets.encryption.secretName }}
{{/* 32-byte key as a 64-char hex string. */}}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (include "stackweaver.secrets.encryption" .)
    "data" (list
      (dict "key" .Values.secrets.encryption.keys.key "gen" "hex" "len" 64)
    )) }}
{{- end }}
{{- if not .Values.secrets.zitadel.secretName }}
{{/* masterkey must be exactly 32 chars; the admin password carries the "!1A"
     suffix so it satisfies Zitadel's complexity policy. The six placeholders
     start empty and are patched later by zitadel-init. */}}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (include "stackweaver.secrets.zitadel" .)
    "data" (list
      (dict "key" .Values.secrets.zitadel.keys.masterkey "gen" "alnum" "len" 32)
      (dict "key" .Values.secrets.zitadel.keys.adminPassword "gen" "alnum" "len" 16 "suffix" "!1A")
      (dict "key" .Values.secrets.zitadel.keys.adminUsername "value" .Values.zitadel.init.adminUsername)
      (dict "key" .Values.secrets.zitadel.keys.clientId "value" "")
      (dict "key" .Values.secrets.zitadel.keys.clientSecret "value" "")
      (dict "key" .Values.secrets.zitadel.keys.loginServiceUserToken "value" "")
      (dict "key" .Values.secrets.zitadel.keys.webhookIdpSyncKey "value" "")
      (dict "key" .Values.secrets.zitadel.keys.webhookComplementTokenKey "value" "")
    )) }}
{{- end }}
{{- if not .Values.secrets.hosted.secretName }}
{{/* The hosted launchers' registration secret: a tfe- token of 64 hex characters, the shape the
     API's key verifier accepts (#933). */}}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (include "stackweaver.secrets.hosted" .)
    "data" (list
      (dict "key" .Values.secrets.hosted.keys.secret "gen" "hex" "len" 64 "prefix" "tfe-")
    )) }}
{{- end }}
{{- if not .Values.secrets.oidc.secretName }}
{{/* RSA-2048 private key (PKCS#1 PEM) shared by api + both runners so
     workload-identity tokens verify against the API's published JWKS. */}}
{{- $secretSpecs = append $secretSpecs (dict
    "name" (include "stackweaver.secrets.oidc" .)
    "data" (list
      (dict "key" .Values.secrets.oidc.keys.signingKey "gen" "rsa-pem" "bits" 2048)
    )) }}
{{- end }}
{{- $secretSpecs | toJson }}
{{- end }}

{{/* Bootstrap RBAC is installed before the Job and cleaned up after a successful hook. */}}
{{- define "stackweaver.secretsInit.rbacAnnotations" -}}
argocd.argoproj.io/hook: PreSync
argocd.argoproj.io/sync-wave: "-5"
argocd.argoproj.io/hook-delete-policy: BeforeHookCreation,HookSucceeded
helm.sh/hook: pre-install,pre-upgrade
helm.sh/hook-weight: "-5"
helm.sh/hook-delete-policy: before-hook-creation,hook-succeeded
{{- end }}

{{/* The frontend's base path: empty, or a clean path such as /stack. The operator sets it; request
     headers never do. */}}
{{- define "stackweaver.frontend.basePath" -}}
{{- $base := .Values.frontend.basePath | default "" | toString -}}
{{- if and $base (not (regexMatch `^(/[A-Za-z0-9_-]+)+$` $base)) }}{{ fail "frontend.basePath must be empty or a clean path such as /stack, with no trailing slash" }}{{ end -}}
{{- /* The app Ingress sends these first path segments to the API (scripts/proxy-api-routes-assert.sh
       keeps the list complete), so a base path under one of them would never reach the frontend. */ -}}
{{- if $base }}{{- $first := index (splitList "/" $base) 1 | lower -}}
{{- if has $first (list "api" "auth" "openapi" "v1" "v2" "health") }}{{ fail (printf "frontend.basePath must not start with /%s: the app Ingress routes that path to the API. Choose another base path, such as /stack" $first) }}{{ end -}}
{{- end -}}
{{- $base -}}
{{- end -}}

{{- define "stackweaver.frontend.settings" -}}
{{- $base := include "stackweaver.frontend.basePath" . -}}
# Generated deployment settings. Mount at /etc/nginx/public-site-settings.conf.
set $sw_base_path {{ $base | quote }};
{{ if $base -}}
if ($uri = {{ $base | quote }}) { return 308 {{ $base }}/; }
rewrite ^{{ $base }}(/.*)$ $1 last;
{{ end -}}
{{- end -}}

{{/* ── Launchers (#933) ─────────────────────────────────────────────── */}}

{{- define "stackweaver.secrets.hosted" -}}
{{- .Values.secrets.hosted.secretName | default (printf "%s-hosted" (include "stackweaver.fullname" .)) }}
{{- end }}

{{/* The launchers' own ServiceAccount, bound to the namespaced Role over the job namespace. */}}
{{- define "stackweaver.launcher.serviceAccountName" -}}
{{- printf "%s-launcher" (include "stackweaver.fullname" .) }}
{{- end }}

{{/* launcher.hostedIdentity needs the Kubernetes driver, which is the only one that runs a job
     as a ServiceAccount, and is refused under strict hosted isolation, which runs every job with
     the platform identity (#1113, D3). Its name must not be blank: the API treats an empty name as
     no hosted binding, so an enabled chart would start without offering one (D4). */}}
{{- define "stackweaver.launcher.hostedIdentityGuard" -}}
{{- if not (.Values.launcher.hostedIdentity.name | default "" | toString | trim) }}
{{- fail "launcher.hostedIdentity.name must not be empty or whitespace-only when launcher.hostedIdentity.enabled is true" }}
{{- end }}
{{- if .Values.launcher.hostedStrict }}
{{- fail "launcher.hostedIdentity.enabled cannot be combined with launcher.hostedStrict: strict hosted isolation runs every job with the platform identity" }}
{{- end }}
{{- if ne .Values.launcher.driver "kubernetes" }}
{{- fail (printf "launcher.hostedIdentity.enabled needs launcher.driver=kubernetes, not %q: workload identity binds a pod's ServiceAccount" .Values.launcher.driver) }}
{{- end }}
{{- end }}

{{/* Strict hosted isolation needs the values that keep tenants' jobs apart. None of them has a default
     that fits every cluster, so the operator names each one, or accepts the cluster's own runtime. */}}
{{- define "stackweaver.launcher.hostedStrictGuard" -}}
{{- if .Values.launcher.hostedStrict }}
{{- $launcher := include "stackweaver.launcher.values" . | fromYaml }}
{{- $networkOverride := index $launcher.env "RUNNER_NETWORK_MODE" | default "" | toString | trim }}
{{- if or (eq .Values.launcher.network "host-identity") (eq $networkOverride "host-identity") }}
{{- fail "launcher.hostedStrict needs launcher.network=platform. Remove any host-identity RUNNER_NETWORK_MODE override" }}
{{- end }}
{{- if or (not .Values.launcher.jobNamespace) (eq .Values.launcher.jobNamespace .Release.Namespace) }}
{{- fail (printf "launcher.hostedStrict needs launcher.jobNamespace set to a namespace other than the release namespace %q: job pods run tenant code and must not share the namespace of the platform's own pods and Secrets" .Release.Namespace) }}
{{- end }}
{{- if not .Values.launcher.clusterCIDRs }}
{{- fail "launcher.hostedStrict needs launcher.clusterCIDRs: list every pod and Service range of the cluster, which job pods may not reach, for example --set 'launcher.clusterCIDRs={10.244.0.0/16,10.96.0.0/12}'" }}
{{- end }}
{{- if not (or .Values.launcher.runtimeClassName (eq (toString .Values.launcher.acceptDefaultRuntime) "true")) }}
{{- fail "launcher.hostedStrict needs launcher.runtimeClassName: name a sandboxed runtime such as gvisor or kata, or set launcher.acceptDefaultRuntime=true to run job pods of all organizations under the cluster's default runtime" }}
{{- end }}
{{- if not .Values.networkPolicy.enabled }}
{{- fail "launcher.hostedStrict needs networkPolicy.enabled=true: configure networkPolicy.kubernetesAPI.cidrs and, when ingress is enabled, networkPolicy.ingressFrom" }}
{{- end }}
{{- end }}
{{- end }}

{{/* "true" when the launchers place jobs through the Kubernetes driver, "" for the in-process
     driver. Only the Kubernetes driver calls the Kubernetes API, so only it gets the launcher
     ServiceAccount's token and Role. Any other launcher.driver fails the render. */}}
{{- define "stackweaver.launcher.kubernetesDriver" -}}
{{- $d := .Values.launcher.driver }}
{{- if not (has $d (list "kubernetes" "inprocess")) }}
{{- fail (printf "launcher.driver=%q is not supported by this chart: use kubernetes or inprocess" (toString $d)) }}
{{- end }}
{{- if eq $d "kubernetes" }}true{{ end }}
{{- end }}

{{/* A fresh Kubernetes-driver install defaults to a dedicated job namespace. */}}
{{- define "stackweaver.launcher.jobNamespace" -}}
{{- $ns := .Values.launcher.jobNamespace -}}
{{- if ne .Values.launcher.driver "kubernetes" -}}
{{- $ns | default .Release.Namespace -}}
{{- else -}}
{{- $default := printf "%s-jobs" .Release.Namespace -}}
{{- $suggested := $default -}}
{{- if gt (len $suggested) 63 -}}
{{- $suggested = "sw-jobs" -}}
{{- end -}}
{{- if gt (len ($ns | default $default)) 63 -}}
{{- fail (printf "set launcher.jobNamespace to a shorter name of at most 63 characters, for example launcher.jobNamespace=%s" $suggested) -}}
{{- end -}}
{{- $sameNamespace := and (eq $ns .Release.Namespace) (not .Values.launcher.hostedStrict) (not .Values.networkPolicy.enabled) -}}
{{- if or $sameNamespace (and (not $ns) (or .Release.IsUpgrade (eq (toString .Values.launcher.createJobNamespace) "false"))) -}}
{{- fail (printf "set launcher.jobNamespace=%s and launcher.createJobNamespace=true for a chart-managed namespace. For a namespace you manage, set launcher.jobNamespace to its name and launcher.createJobNamespace=false" $suggested) -}}
{{- end -}}
{{- $ns | default $default -}}
{{- end -}}
{{- end }}

{{/*
The launcher's values, as YAML for fromYaml: image, replicas, maxConcurrentJobs, resources, env,
runEnvPassthrough, podAnnotations, nodeSelector, tolerations, affinity and jobImages. For two minor
releases the runner.* and ansibleRunner.* values of the two-launcher chart are translated onto them
(one-launcher spec, A7, OD6), and NOTES.txt lists each one (stackweaver.launcher.legacyKeys):
runner.image and ansibleRunner.image feed the job images and their pullPolicy the launcher image's,
env, runEnvPassthrough, podAnnotations, nodeSelector and tolerations merge into the launcher's, the
larger replicas and the summed maxConcurrentJobs apply (an unset one at its old default 4), and an
old resources or affinity replaces the launcher's.
*/}}
{{- define "stackweaver.launcher.values" -}}
{{- $l := .Values.launcher -}}
{{- $r := .Values.runner | default dict -}}
{{- $a := .Values.ansibleRunner | default dict -}}
{{- $ri := $r.image | default dict -}}
{{- $ai := $a.image | default dict -}}
{{- $jobImages := dict
      "opentofu" (merge (pick $ri "repository" "tag") (deepCopy $l.jobImages.opentofu))
      "ansible" (merge (pick $ai "repository" "tag") (deepCopy $l.jobImages.ansible)) -}}
{{- $image := deepCopy $l.image -}}
{{- $_ := set $image "pullPolicy" ($ri.pullPolicy | default $ai.pullPolicy | default $l.image.pullPolicy) -}}
{{- $_ = set $image "pullPolicy" (include "stackweaver.imagePullPolicy" $image) -}}
{{- $replicas := max ($l.replicas | int) ($r.replicas | default 0 | int) ($a.replicas | default 0 | int) -}}
{{- $jobs := $l.maxConcurrentJobs | int -}}
{{- if or (hasKey $r "maxConcurrentJobs") (hasKey $a "maxConcurrentJobs") }}
{{- $jobs = add ($r.maxConcurrentJobs | default 4 | int) ($a.maxConcurrentJobs | default 4 | int) -}}
{{- end }}
{{- dict
      "image" $image
      "replicas" $replicas
      "maxConcurrentJobs" $jobs
      "resources" ($r.resources | default $a.resources | default $l.resources)
      "env" (merge (deepCopy ($l.env | default dict)) ($r.env | default dict) ($a.env | default dict))
      "runEnvPassthrough" (concat ($l.runEnvPassthrough | default list) ($r.runEnvPassthrough | default list) ($a.runEnvPassthrough | default list) | uniq)
      "podAnnotations" (merge (deepCopy ($l.podAnnotations | default dict)) ($r.podAnnotations | default dict) ($a.podAnnotations | default dict))
      "nodeSelector" (merge (deepCopy ($l.nodeSelector | default dict)) ($r.nodeSelector | default dict) ($a.nodeSelector | default dict))
      "tolerations" (concat ($l.tolerations | default list) ($r.tolerations | default list) ($a.tolerations | default list))
      "affinity" ($r.affinity | default $a.affinity | default $l.affinity | default dict)
      "jobImages" $jobImages
    | toYaml }}
{{- end }}

{{/*
The runner.* and ansibleRunner.* values a release still sets, one line each with where it went,
for NOTES.txt (OD6); empty when it sets none.
*/}}
{{- define "stackweaver.launcher.legacyKeys" -}}
{{- $to := dict
      "image.repository" "launcher.jobImages.%s.repository"
      "image.tag" "launcher.jobImages.%s.tag"
      "image.pullPolicy" "launcher.image.pullPolicy"
      "replicas" "launcher.replicas (the larger applies)"
      "maxConcurrentJobs" "launcher.maxConcurrentJobs (the two are summed)"
      "resources" "launcher.resources"
      "env" "launcher.env (merged)"
      "runEnvPassthrough" "launcher.runEnvPassthrough (merged)"
      "podAnnotations" "launcher.podAnnotations (merged)"
      "nodeSelector" "launcher.nodeSelector (merged)"
      "tolerations" "launcher.tolerations (appended)"
      "affinity" "launcher.affinity" -}}
{{- range $old, $engine := dict "runner" "opentofu" "ansibleRunner" "ansible" }}
{{- $vals := get $.Values $old | default dict }}
{{- range $key := keys $vals | sortAlpha }}
{{- $v := get $vals $key }}
{{- $subkeys := list $key }}
{{- if and (eq $key "image") (kindIs "map" $v) }}
{{- $subkeys = list }}
{{- range $sub := keys $v | sortAlpha }}
{{- $subkeys = append $subkeys (printf "image.%s" $sub) }}
{{- end }}
{{- end }}
{{- range $subkeys }}
{{- if hasKey $to . }}
{{- $dest := get $to . }}
  {{ $old }}.{{ . }} -> {{ ternary (printf $dest $engine) $dest (contains "%s" $dest) }}
{{- else }}
  {{ $old }}.{{ . }} -> not translated; remove it
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{/* A launcher's extra environment (launcher.env) and its passthrough list, given its values. */}}
{{- define "stackweaver.launcher.extraEnv" -}}
# ── Extra env vars (user overrides) ──
{{- range $key, $value := .env }}
- name: {{ $key | quote }}
  value: {{ $value | quote }}
{{- end }}
# ── Launcher variables handed to jobs beyond the built-in allowlist ──
{{- with .runEnvPassthrough }}
- name: STACKWEAVER_RUN_ENV_PASSTHROUGH
  value: {{ join "," . | quote }}
{{- end }}
{{- end }}

{{/* launcher.jobImages.pullPolicy as RUNNER_JOB_IMAGE_PULL (OD18). */}}
{{- define "stackweaver.launcher.jobImagePull" -}}
{{- $p := .Values.launcher.jobImages.pullPolicy | default "Always" -}}
{{- $m := dict "Always" "always" "IfNotPresent" "missing" "Never" "never" -}}
{{- if not (hasKey $m $p) }}
{{- fail (printf "launcher.jobImages.pullPolicy=%s is not Always, IfNotPresent or Never" $p) }}
{{- end }}
{{- get $m $p }}
{{- end }}

{{/* The names of the dockerconfigjson Secrets the launcher pulls job images with, as a JSON list:
launcher.jobImages.pullSecrets, else global.imagePullSecrets (OD19, OD26). */}}
{{- define "stackweaver.launcher.registryAuth.secrets" -}}
{{- $names := list -}}
{{- range (.Values.launcher.jobImages.pullSecrets | default .Values.global.imagePullSecrets) }}
{{- if kindIs "string" . }}
{{- $names = append $names . }}
{{- else }}
{{- $names = append $names .name }}
{{- end }}
{{- end }}
{{- $names | toJson }}
{{- end }}

{{/* Where the launcher reads its registry credential: one file per Secret (RUNNER_DOCKER_CONFIG). */}}
{{- define "stackweaver.launcher.registryAuth.path" -}}/etc/stackweaver/registry-auth{{- end }}

{{- define "stackweaver.launcher.registryAuth.volume" -}}
{{- $names := include "stackweaver.launcher.registryAuth.secrets" . | fromJsonArray }}
{{- if $names }}
- name: registry-auth
  projected:
    sources:
      {{- range $names }}
      - secret:
          name: {{ . }}
          items:
            - key: .dockerconfigjson
              path: {{ . }}.json
      {{- end }}
{{- end }}
{{- end }}

{{- define "stackweaver.launcher.registryAuth.volumeMount" -}}
{{- if include "stackweaver.launcher.registryAuth.secrets" . | fromJsonArray }}
- name: registry-auth
  mountPath: {{ include "stackweaver.launcher.registryAuth.path" . }}
  readOnly: true
{{- end }}
{{- end }}

{{/* In assigned mode admission must supply the UID and volume group for every pod. */}}
{{- define "stackweaver.identity.assigned" -}}
{{- $identity := .Values.platformIdentity | default dict -}}
{{- $mode := get $identity "mode" -}}
{{- if eq (toString $mode) "assigned" -}}
true
{{- else if ne (toString $mode) "fixed" -}}
{{- fail (printf "platformIdentity.mode must be fixed or assigned, got %q" (toString $mode)) -}}
{{- end -}}
{{- end }}

{{/* Check all source maps before the legacy merge. Catch padded spellings of reserved names. */}}
{{- define "stackweaver.identity.validate" -}}
{{- $assigned := include "stackweaver.identity.assigned" . -}}
{{- if and $assigned (ne (toString .Values.launcher.jobUID) "1001") -}}
{{- fail "platformIdentity.mode=assigned requires the default launcher.jobUID (1001)" -}}
{{- end -}}
{{- range $component := list "launcher" "runner" "ansibleRunner" -}}
{{- $env := (get $.Values $component | default dict).env | default dict -}}
{{- range $key, $value := $env -}}
{{- $name := trim $key -}}
{{- if has $name (list "RUNNER_JOB_IDENTITY" "RUNNER_JOB_UID") -}}
{{- fail (printf "%s.env.%s conflicts with platformIdentity.mode and launcher.jobUID: use the chart values to set the job identity" $component $name) -}}
{{- end -}}
{{- if and $assigned (eq $name "RUNNER_KUBERNETES_RECOVERY_FILE") ($value | toString | trim) -}}
{{- fail (printf "platformIdentity.mode=assigned cannot use a retained recovery volume configured by %s.env.%s" $component $name) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
The environment every launcher shares: the API it registers with as the deployment's hosted
launcher, the hosted secret, and where and how it places job pods. No database, storage,
Redis, encryption, OIDC signing or VCS app secret: the executor in each job pod fetches what its
job needs from the API with a token for that job alone (AC1).
*/}}
{{- define "stackweaver.env.launcher" -}}
{{- include "stackweaver.identity.validate" . }}
{{- $l := include "stackweaver.launcher.values" . | fromYaml }}
- name: STACKWEAVER_SERVER
  {{- /* Namespace-qualified: job pods in launcher.jobNamespace reach the API on this address too. */}}
  value: {{ printf "http://%s-api.%s.svc:%v" (include "stackweaver.fullname" .) .Release.Namespace .Values.api.port | quote }}
- name: STACKWEAVER_HOSTED
  value: "1"
- name: STACKWEAVER_HOSTED_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.hosted" . }}
      key: {{ .Values.secrets.hosted.keys.secret }}
{{- if .Values.launcher.hostedGroup }}
- name: STACKWEAVER_HOSTED_GROUP
  value: {{ .Values.launcher.hostedGroup | quote }}
{{- end }}
{{- if .Values.launcher.hostedStrict }}
- name: STACKWEAVER_HOSTED_STRICT
  value: "1"
{{- end }}
- name: RUNNER_NAME
  valueFrom:
    fieldRef:
      fieldPath: metadata.name
- name: RUNNER_DRIVER
  value: {{ .Values.launcher.driver | quote }}
{{- /* Each engine's jobs run in that engine's job image (one-launcher spec, A3). */}}
- name: RUNNER_TOFU_IMAGE
  value: "{{ $l.jobImages.opentofu.repository }}:{{ $l.jobImages.opentofu.tag }}"
- name: RUNNER_ANSIBLE_IMAGE
  value: "{{ $l.jobImages.ansible.repository }}:{{ $l.jobImages.ansible.tag }}"
- name: RUNNER_JOB_IMAGE_PULL
  value: {{ include "stackweaver.launcher.jobImagePull" . | quote }}
{{- if include "stackweaver.launcher.registryAuth.secrets" . | fromJsonArray }}
- name: RUNNER_DOCKER_CONFIG
  value: {{ include "stackweaver.launcher.registryAuth.path" . | quote }}
{{- end }}
- name: RUNNER_NETWORK_MODE
  value: {{ .Values.launcher.network | quote }}
- name: RUNNER_JOB_NAMESPACE
  value: {{ include "stackweaver.launcher.jobNamespace" . | quote }}
- name: RUNNER_POD_TEMPLATE_CONFIGMAP
  value: {{ printf "%s-launcher-pod-template" (include "stackweaver.fullname" .) | quote }}
- name: RUNNER_MANAGE_NETWORK_POLICY
  value: "false"
{{- with .Values.launcher.runtimeClassName }}
- name: RUNNER_RUNTIME_CLASS
  value: {{ . | quote }}
{{- end }}
{{- if include "stackweaver.identity.assigned" . }}
- name: RUNNER_JOB_IDENTITY
  value: "assigned"
{{- else }}
{{- with .Values.launcher.jobUID }}
- name: RUNNER_JOB_UID
  value: {{ . | quote }}
{{- end }}
{{- end }}
{{- with .Values.launcher.keepFailedJobsFor }}
- name: RUNNER_KEEP_FAILED_FOR
  value: {{ . | quote }}
{{- end }}
- name: RUNNER_HEALTH_ADDR
  value: {{ printf ":%v" .Values.launcher.healthPort | quote }}
{{- if .Values.launcher.metrics.enabled }}
{{- range $name := list "RUNNER_METRICS_ENABLED" "RUNNER_HEALTH_ADDR" }}
{{- if hasKey ($l.env | default dict) $name }}
{{- fail (printf "launcher environment entry %s cannot be set with launcher.metrics.enabled" $name) }}
{{- end }}
{{- end }}
- name: RUNNER_METRICS_ENABLED
  value: "true"
{{- end }}
- name: HOME
  value: /tmp
{{- end }}

{{/* The probes every launcher carries (AC75). */}}
{{- define "stackweaver.launcher.probes" -}}
livenessProbe:
  httpGet:
    path: /healthz
    port: health
  periodSeconds: 20
  failureThreshold: 3
readinessProbe:
  httpGet:
    path: /readyz
    port: health
  periodSeconds: 10
  failureThreshold: 6
{{- end }}

{{/*
A launcher Deployment, given a dict: root (the chart's context), name, engine (the in-process
engine label, empty for the Kubernetes-driver launcher), engines (RUNNER_ENGINES, or empty), image,
pullPolicy, tmpSize, and values (stackweaver.launcher.values, with any per-engine overrides).
*/}}
{{- define "stackweaver.launcher.deployment" -}}
{{- $root := .root }}
{{- $l := .values }}
{{- $assigned := include "stackweaver.identity.assigned" $root }}
{{- $needsUserEntry := and $assigned .engine }}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .name }}
  labels:
    {{- include "stackweaver.labels" $root | nindent 4 }}
    app.kubernetes.io/component: launcher
    {{- with .engine }}
    stackweaver.io/launcher-engine: {{ . }}
    {{- end }}
spec:
  replicas: {{ $l.replicas }}
  selector:
    matchLabels:
      {{- include "stackweaver.selectorLabels" $root | nindent 6 }}
      app.kubernetes.io/component: launcher
      {{- with .engine }}
      stackweaver.io/launcher-engine: {{ . }}
      {{- end }}
  template:
    metadata:
      labels:
        {{- include "stackweaver.selectorLabels" $root | nindent 8 }}
        app.kubernetes.io/component: launcher
        {{- with .engine }}
        stackweaver.io/launcher-engine: {{ . }}
        {{- end }}
      {{- with $l.podAnnotations }}
      annotations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
    spec:
      {{- include "stackweaver.imagePullSecrets" $root | nindent 6 }}
      serviceAccountName: {{ include "stackweaver.launcher.serviceAccountName" $root }}
      automountServiceAccountToken: {{ include "stackweaver.launcher.kubernetesDriver" $root | eq "true" }}
      # Outlasts the launcher's drain, so a rollout lets its jobs finish (launcher.terminationGracePeriodSeconds).
      terminationGracePeriodSeconds: {{ $root.Values.launcher.terminationGracePeriodSeconds }}
      securityContext:
        runAsNonRoot: true
        {{- if not $assigned }}
        runAsUser: 1001
        {{- end }}
        seccompProfile:
          type: RuntimeDefault
      {{- if $needsUserEntry }}
      initContainers:
        # OpenSSH needs a passwd entry for the UID assigned to the in-process launcher.
        # Keep the passwd home on the read-only root so jobs cannot leave SSH config there.
        - name: user-entry
          image: {{ .image | quote }}
          imagePullPolicy: {{ .pullPolicy }}
          command: ["/usr/local/bin/stackweaver-launcher", "user-entry", "/user-entry/passwd", "/home/stackweaver"]
          securityContext:
            {{- include "stackweaver.restrictedContainer" . | nindent 12 }}
          resources:
            requests:
              cpu: 10m
              memory: 16Mi
            limits:
              cpu: 50m
              memory: 32Mi
          volumeMounts:
            - name: user-entry
              mountPath: /user-entry
      {{- end }}
      containers:
        - name: launcher
          image: {{ .image | quote }}
          imagePullPolicy: {{ .pullPolicy }}
          securityContext:
            {{- include "stackweaver.restrictedContainer" . | nindent 12 }}
          ports:
            - name: health
              containerPort: {{ $root.Values.launcher.healthPort }}
          env:
            - name: LOG_LEVEL
              value: info
            {{- include "stackweaver.env.launcher" $root | nindent 12 }}
            {{- with .engines }}
            # The engine this launcher's toolchain serves (OD11).
            - name: RUNNER_ENGINES
              value: {{ . | quote }}
            {{- end }}
            - name: RUNNER_MAX_CONCURRENT_JOBS
              value: {{ $l.maxConcurrentJobs | quote }}
            {{- /* The node-local cache lives in /tmp. Job pods do not read it, and an in-process
                   launcher's must leave room for the jobs that work there. */}}
            {{- $env := $l.env | default dict }}
            {{- if and .engine (not (hasKey $env "RUNNER_CACHE_LOCAL_SIZE_LIMIT")) }}
            - name: RUNNER_CACHE_LOCAL_SIZE_LIMIT
              value: 1Gi
            {{- end }}
            {{- if and (not .engine) (not (hasKey $env "RUNNER_CACHE_DIR")) }}
            - name: RUNNER_CACHE_DIR
              value: "off"
            {{- end }}
            {{- include "stackweaver.launcher.extraEnv" $l | nindent 12 }}
          {{- include "stackweaver.launcher.probes" $root | nindent 10 }}
          volumeMounts:
            - name: tmp
              mountPath: /tmp
            {{- if $needsUserEntry }}
            - name: user-entry
              mountPath: /etc/passwd
              subPath: passwd
              readOnly: true
            {{- end }}
            {{- include "stackweaver.launcher.registryAuth.volumeMount" $root | nindent 12 }}
            {{- include "stackweaver.customCA.volumeMount" $root | nindent 12 }}
          resources:
            {{- toYaml $l.resources | nindent 12 }}
      volumes:
        - name: tmp
          emptyDir:
            sizeLimit: {{ .tmpSize }}
        {{- if $needsUserEntry }}
        - name: user-entry
          emptyDir: {}
        {{- end }}
        {{- include "stackweaver.launcher.registryAuth.volume" $root | nindent 8 }}
        {{- include "stackweaver.customCA.volume" $root | nindent 8 }}
      {{- with $l.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $l.affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $l.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
{{- end }}

{{/* ── API pod pieces shared by the Deployment and the migration Job ────── */}}

{{/* The API image reference. */}}
{{- define "stackweaver.api.image" -}}
"{{ .Values.api.image.repository }}:{{ .Values.api.image.tag }}"
{{- end }}

{{/* The API pod's security context. */}}
{{- define "stackweaver.api.podSecurityContext" -}}
runAsNonRoot: true
{{- if not (include "stackweaver.identity.assigned" .) }}
runAsUser: 1001
# Makes the mode-0440 certificate Secrets readable by the container's user.
fsGroup: 1001
{{- end }}
{{- end }}

{{/* Container hardening shared by workloads with different pod-level seccomp settings. */}}
{{- define "stackweaver.restrictedContainer" -}}
readOnlyRootFilesystem: true
allowPrivilegeEscalation: false  # AUD-063
capabilities:
  drop:
    - ALL
{{- end }}

{{/* The API container's security context. */}}
{{- define "stackweaver.api.containerSecurityContext" -}}
{{ include "stackweaver.restrictedContainer" . }}
seccompProfile:
  type: RuntimeDefault
{{- end }}

{{/* The operator's api.env overrides, last in the env list so they win. */}}
{{- define "stackweaver.api.envOverrides" -}}
{{- range $key, $value := .Values.api.env }}
- name: {{ $key }}
  value: {{ $value | quote }}
{{- end }}
{{- end }}
