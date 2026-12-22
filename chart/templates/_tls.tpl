{{/* ── PostgreSQL and Redis TLS (platform TLS feature, D4) ────────────────── */}}
{{/*
Paths the certificate Secrets mount at, the same in every consumer: the API, the orchestrator,
the API's migration Job, and bundled Zitadel with its database-config step.
*/}}
{{- define "stackweaver.tls.pgCA" -}}/etc/stackweaver/postgres-ca/ca.crt{{- end }}
{{- define "stackweaver.tls.pgCert" -}}/etc/stackweaver/postgres-client/tls.crt{{- end }}
{{- define "stackweaver.tls.pgKey" -}}/etc/stackweaver/postgres-client/tls.key{{- end }}
{{- define "stackweaver.tls.redisCA" -}}/etc/stackweaver/redis-ca/ca.crt{{- end }}
{{- define "stackweaver.tls.redisCert" -}}/etc/stackweaver/redis-client/tls.crt{{- end }}
{{- define "stackweaver.tls.redisKey" -}}/etc/stackweaver/redis-client/tls.key{{- end }}

{{/*
Whether the external PostgreSQL and Redis TLS values apply: a bundled service ignores them.
*/}}
{{- define "stackweaver.tls.pgExternal" -}}
{{- if not .Values.postgresql.enabled }}true{{- end }}
{{- end }}
{{- define "stackweaver.tls.redisExternal" -}}
{{- if not .Values.redis.enabled }}true{{- end }}
{{- end }}
{{- define "stackweaver.tls.redisOn" -}}
{{- if and (include "stackweaver.tls.redisExternal" .) .Values.redis.external.tls.enabled }}true{{- end }}
{{- end }}

{{/*
The PostgreSQL root the matrix gives for the external sslmode: the mounted CA Secret, `system`
for verify-full without one, or nothing.
*/}}
{{- define "stackweaver.tls.pgRoot" -}}
{{- if include "stackweaver.tls.pgExternal" . }}
{{- $ext := .Values.postgresql.external }}
{{- if $ext.rootCertSecret }}
{{- include "stackweaver.tls.pgCA" . }}
{{- else if eq ($ext.sslmode | default "verify-full") "verify-full" }}
{{- "system" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Refuses every PostgreSQL and Redis TLS combination D4 forbids, naming the value. Called once per
render from each consumer; the external values of a bundled service are not checked.
*/}}
{{- define "stackweaver.tls.validate" -}}
{{- if include "stackweaver.tls.pgExternal" . }}
{{- $ext := .Values.postgresql.external }}
{{- $mode := $ext.sslmode | default "verify-full" }}
{{- if not (has $mode (list "disable" "require" "verify-ca" "verify-full")) }}
{{- fail (printf "postgresql.external.sslmode must be disable, require, verify-ca or verify-full, not %q: allow and prefer fall back to plain text" $mode) }}
{{- end }}
{{- if and $ext.rootCertSecret (has $mode (list "disable" "require")) }}
{{- fail (printf "postgresql.external.rootCertSecret is set but sslmode is %s, which checks no CA: use verify-ca or verify-full, or remove rootCertSecret" $mode) }}
{{- end }}
{{- if and (eq $mode "verify-ca") (not $ext.rootCertSecret) }}
{{- fail "postgresql.external.rootCertSecret is required when sslmode is verify-ca" }}
{{- end }}
{{- if and $ext.clientCertSecret (eq $mode "disable") }}
{{- fail "postgresql.external.clientCertSecret is set but sslmode is disable, which sends no certificate: choose a TLS sslmode or remove clientCertSecret" }}
{{- end }}
{{- end }}
{{- if include "stackweaver.tls.redisExternal" . }}
{{- $r := .Values.redis.external }}
{{- if not $r.tls.enabled }}
{{- range $k := list "serverName" "caSecret" "clientCertSecret" }}
{{- if index $r.tls $k }}
{{- fail (printf "redis.external.tls.%s is set but redis.external.tls.enabled is false" $k) }}
{{- end }}
{{- end }}
{{- end }}
{{- if and $r.username (not $.Values.secrets.redis.secretName) }}
{{- fail "redis.external.username needs a password: set secrets.redis.secretName to the Secret holding the user's password" }}
{{- end }}
{{- if and $r.tls.enabled (not $.Values.secrets.redis.secretName) }}
{{- fail "secrets.redis.secretName is required when redis.external.tls.enabled is true: create a Secret with the Redis password and name it here, or set redis.external.tls.enabled=false" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Refuses the environment overrides that switch encryption or choose what it trusts, which the
chart values set (owner decisions of 2026-12-03 and 2026-12-04), and REDIS_PASSWORD while external
Redis TLS is on, and REDIS_HOST and REDIS_PASSWORD with the bundled Redis, whose password belongs to
it alone and is read from one Secret on both sides. Takes a dict: ctx (the root context), map (api or orchestrator), env (the map).
*/}}
{{- define "stackweaver.tls.refuseOverrides" -}}
{{- $ctx := .ctx }}
{{- range $name, $_ := .env }}
{{- if or (hasPrefix "REDIS_TLS" $name) (hasPrefix "DATABASE_SSL" $name) (hasPrefix "PGSSL" $name) (eq $name "PGSERVICE") (eq $name "PGSERVICEFILE") }}
{{- fail (printf "%s.env.%s is not allowed: TLS settings come from the chart's postgresql and redis values" $.map $name) }}
{{- end }}
{{- if and (eq $name "REDIS_PASSWORD") (include "stackweaver.tls.redisOn" $ctx) }}
{{- fail (printf "%s.env.REDIS_PASSWORD is not allowed while redis.external.tls.enabled is true: the chart passes the password from secrets.redis.secretName as REDIS_TLS_PASSWORD" $.map) }}
{{- end }}
{{- if and (eq $name "REDIS_HOST") $ctx.Values.redis.enabled }}
{{- fail (printf "%s.env.REDIS_HOST is not allowed with the bundled Redis: for a Redis of your own, set redis.enabled=false and redis.external.host" $.map) }}
{{- end }}
{{- if and (eq $name "REDIS_PASSWORD") $ctx.Values.redis.enabled }}
{{- fail (printf "%s.env.REDIS_PASSWORD is not allowed with the bundled Redis: put the password in a Secret and name it in secrets.redis.secretName" $.map) }}
{{- end }}
{{- end }}
{{- end }}

{{/*
The DATABASE_SSL* certificate variables of the Go processes, after DATABASE_SSLMODE.
*/}}
{{- define "stackweaver.tls.env.database" -}}
{{- if include "stackweaver.tls.pgExternal" . }}
{{- with include "stackweaver.tls.pgRoot" . }}
- name: DATABASE_SSLROOTCERT
  value: {{ . | quote }}
{{- end }}
{{- if .Values.postgresql.external.clientCertSecret }}
- name: DATABASE_SSLCERT
  value: {{ include "stackweaver.tls.pgCert" . | quote }}
- name: DATABASE_SSLKEY
  value: {{ include "stackweaver.tls.pgKey" . | quote }}
{{- end }}
{{- end }}
{{- end }}

{{/*
The libpq variables of Zitadel's database-config step, from the same matrix.
*/}}
{{- define "stackweaver.tls.env.libpq" -}}
{{- if include "stackweaver.tls.pgExternal" . }}
{{- with include "stackweaver.tls.pgRoot" . }}
- name: PGSSLROOTCERT
  value: {{ . | quote }}
{{- end }}
{{- if .Values.postgresql.external.clientCertSecret }}
- name: PGSSLCERT
  value: {{ include "stackweaver.tls.pgCert" . | quote }}
- name: PGSSLKEY
  value: {{ include "stackweaver.tls.pgKey" . | quote }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Secret volumes for the certificate Secrets: read-only, mode 0440 (288), readable by the pod's
fsGroup. Takes a dict: ctx, redis (true to include the Redis Secrets).
*/}}
{{- define "stackweaver.tls.volumes" -}}
{{- $ctx := .ctx }}
{{- if include "stackweaver.tls.pgExternal" $ctx }}
{{- with $ctx.Values.postgresql.external.rootCertSecret }}
- name: postgres-ca
  secret:
    secretName: {{ . }}
    defaultMode: 288
    items:
      - key: ca.crt
        path: ca.crt
{{- end }}
{{- with $ctx.Values.postgresql.external.clientCertSecret }}
- name: postgres-client
  secret:
    secretName: {{ . }}
    defaultMode: 288
    items:
      - key: tls.crt
        path: tls.crt
      - key: tls.key
        path: tls.key
{{- end }}
{{- end }}
{{- if and .redis (include "stackweaver.tls.redisOn" $ctx) }}
{{- with $ctx.Values.redis.external.tls.caSecret }}
- name: redis-ca
  secret:
    secretName: {{ . }}
    defaultMode: 288
    items:
      - key: ca.crt
        path: ca.crt
{{- end }}
{{- with $ctx.Values.redis.external.tls.clientCertSecret }}
- name: redis-client
  secret:
    secretName: {{ . }}
    defaultMode: 288
    items:
      - key: tls.crt
        path: tls.crt
      - key: tls.key
        path: tls.key
{{- end }}
{{- end }}
{{- end }}

{{/* The matching mounts. Takes the same dict. */}}
{{- define "stackweaver.tls.volumeMounts" -}}
{{- $ctx := .ctx }}
{{- if include "stackweaver.tls.pgExternal" $ctx }}
{{- if $ctx.Values.postgresql.external.rootCertSecret }}
- name: postgres-ca
  mountPath: /etc/stackweaver/postgres-ca
  readOnly: true
{{- end }}
{{- if $ctx.Values.postgresql.external.clientCertSecret }}
- name: postgres-client
  mountPath: /etc/stackweaver/postgres-client
  readOnly: true
{{- end }}
{{- end }}
{{- if and .redis (include "stackweaver.tls.redisOn" $ctx) }}
{{- if $ctx.Values.redis.external.tls.caSecret }}
- name: redis-ca
  mountPath: /etc/stackweaver/redis-ca
  readOnly: true
{{- end }}
{{- if $ctx.Values.redis.external.tls.clientCertSecret }}
- name: redis-client
  mountPath: /etc/stackweaver/redis-client
  readOnly: true
{{- end }}
{{- end }}
{{- end }}

{{/*
One entry per environment name: the chart's list without the names the operator's map sets,
then the operator's entries, so a server-side apply sees no duplicate and the operator's value is
the only one. Takes a dict: chart (the chart's env list as YAML), overrides (the operator's map).
*/}}
{{- define "stackweaver.env.merge" -}}
{{- $overrides := .overrides | default dict }}
{{- $out := list }}
{{- range (fromYamlArray .chart) }}
{{- if not (hasKey $overrides .name) }}
{{- $out = append $out . }}
{{- end }}
{{- end }}
{{- range $k := keys $overrides | sortAlpha }}
{{- $out = append $out (dict "name" $k "value" (toString (index $overrides $k))) }}
{{- end }}
{{- /* Written entry by entry, values quoted, so the rendered text matches what the templates wrote. */}}
{{- range $out }}
- name: {{ .name }}
{{- if hasKey . "valueFrom" }}
  valueFrom:
    {{- toYaml .valueFrom | nindent 4 }}
{{- else }}
  value: {{ .value | toString | quote }}
{{- end }}
{{- end }}
{{- end }}
