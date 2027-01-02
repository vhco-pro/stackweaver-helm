{{/*
The API container's environment as the chart sets it. The Deployment merges it with api.env one
entry per name (stackweaver.env.merge), so the operator's value is the only one for a name both set.
*/}}
{{- define "stackweaver.api.chartEnv" -}}
- name: LOG_LEVEL
  value: info
# AUD-063/070: run the API in production mode so gin release-mode behaviors engage -
# including denying credentialed CORS to localhost origins (production uses configured
# origins, not localhost).
- name: GIN_MODE
  value: release
# ── Server ──
- name: SERVER_HOST
  value: {{ .Values.api.server.host | default "0.0.0.0" | quote }}
- name: SERVER_PORT
  value: {{ .Values.api.port | quote }}
{{- $metrics := .Values.api.metrics | default dict }}
{{- if $metrics.enabled }}
{{- if hasKey .Values.api.env "METRICS_ADDR" }}
{{- fail "api.env.METRICS_ADDR cannot be set with api.metrics.enabled" }}
{{- end }}
{{- if eq (int $metrics.port) (int .Values.api.port) }}
{{- fail "api.metrics.port must differ from api.port" }}
{{- end }}
- name: METRICS_ADDR
  value: {{ printf ":%v" $metrics.port | quote }}
{{- end }}
- name: SERVER_READ_TIMEOUT
  value: {{ .Values.api.server.readTimeout | default "30s" | quote }}
- name: SERVER_WRITE_TIMEOUT
  value: {{ .Values.api.server.writeTimeout | default "30s" | quote }}
# ── Database ──
{{- include "stackweaver.env.database" . | nindent 0 }}
# ── Redis ──
{{- include "stackweaver.env.redis" . | nindent 0 }}
# Wait for Redis before registering the terraform login exchange (platform TLS, D2); the API
# startup probe holds liveness off meanwhile.
- name: REDIS_STARTUP_WAIT
  value: "60s"
# ── Zitadel ──
- name: ZITADEL_ISSUER
  value: {{ include "stackweaver.zitadel.issuer" . | quote }}
- name: ZITADEL_INTERNAL_ADDR
  value: {{ include "stackweaver.zitadel.internalAddr" . | quote }}
# Round 25 hardening (item 15): NOT optional. Required for
# backchannel-logout audience binding (OIDC §2.6 step 4 /
# Round 23 Finding 1), when missing, any Zitadel-signed
# logout_token from any other RP on the same instance can
# terminate sessions in this app. The api will refuse to
# construct the backchannel verifier in production when
# this value is empty (panic on first use).
- name: ZITADEL_API_CLIENT_ID
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.zitadel" . }}
      key: {{ .Values.secrets.zitadel.keys.clientId }}
- name: ZITADEL_API_CLIENT_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.zitadel" . }}
      key: {{ .Values.secrets.zitadel.keys.clientSecret }}
      optional: true
# The login service account's token, the confidential client the API completes browser
# sign-in with, and its secret. NOT optional: zitadel-init writes all three, and the API
# refuses to start in release mode without them, so a pod created before they exist
# waits in CreateContainerConfigError naming the missing key and starts once it
# appears, instead of crash-looping.
- name: ZITADEL_LOGIN_SERVICE_USER_TOKEN
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.zitadel" . }}
      key: {{ .Values.secrets.zitadel.keys.loginServiceUserToken }}
- name: ZITADEL_BFF_CLIENT_ID
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.zitadel" . }}
      key: {{ .Values.secrets.zitadel.keys.bffClientId }}
- name: ZITADEL_BFF_CLIENT_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.zitadel" . }}
      key: {{ .Values.secrets.zitadel.keys.bffClientSecret }}
# ── Auth proxy config (custom login UI, replaces zitadel-login container) ──
- name: STACKWEAVER_NOTIFICATION_MODE
  value: {{ .Values.api.auth.notificationMode | default "email" | quote }}
- name: STACKWEAVER_DEFAULT_REDIRECT_URI
  value: {{ include "stackweaver.signInRedirectURI" . | quote }}
- name: STACKWEAVER_AUTO_SUBMIT_CODE
  value: {{ .Values.api.auth.autoSubmitCode | default false | quote }}
# Forward the external host so Zitadel builds IdP callback URLs against
# the browser-reachable domain instead of the internal service name.
- name: CUSTOM_REQUEST_HEADERS
  value: "x-zitadel-instance-host:{{ .Values.zitadel.config.ExternalDomain | default .Values.ingress.hosts.auth }}"
- name: ZITADEL_WEBHOOK_IDP_SYNC_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.zitadel" . }}
      key: {{ .Values.secrets.zitadel.keys.webhookIdpSyncKey }}
      optional: true
- name: ZITADEL_WEBHOOK_COMPLEMENT_TOKEN_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.zitadel" . }}
      key: {{ .Values.secrets.zitadel.keys.webhookComplementTokenKey }}
      optional: true
# ── Encryption ──
{{- include "stackweaver.env.encryption" . | nindent 0 }}
# ── Storage ──
{{- include "stackweaver.env.storage" . | nindent 0 }}
# App URL, including the path where the SPA serves IdP success and failure pages.
- name: STACKWEAVER_APP_URL
  value: {{ include "stackweaver.frontend.url" . | quote }}
# ── The API's public origin: the OIDC discovery document's issuer and endpoints are
#    built from it, never from a forwarding header, and its host is trusted. A relative
#    API URL is served under the app origin, so it resolves against that ──
{{- if not (hasKey .Values.api.env "STACKWEAVER_PUBLIC_URL") }}
{{- $apiURL := urlParse (include "stackweaver.api.url" .) }}
{{- $appURL := urlParse (include "stackweaver.app.url" .) }}
- name: STACKWEAVER_PUBLIC_URL
  value: {{ printf "%s://%s" ($apiURL.scheme | default $appURL.scheme) ($apiURL.host | default $appURL.host) | quote }}
{{- end }}
# ── Private registry host: the API's public host, which module sources name and a
#    job's registry token is minted for ──
{{- if not (hasKey .Values.api.env "STACKWEAVER_REGISTRY_HOST") }}
- name: STACKWEAVER_REGISTRY_HOST
  value: {{ (urlParse (include "stackweaver.api.url" .)).host | quote }}
{{- end }}
# ── GitHub App ──
{{- if .Values.secrets.githubApp.secretName }}
- name: GITHUB_APP_ID
  value: {{ .Values.api.githubApp.id | quote }}
- name: GITHUB_APP_NAME
  value: {{ .Values.api.githubApp.name | quote }}
- name: GITHUB_APP_PRIVATE_KEY_PATH
  value: /etc/github-app/private-key.pem
- name: GITHUB_WEBHOOK_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ .Values.secrets.githubApp.secretName }}
      key: {{ .Values.secrets.githubApp.keys.webhookSecret }}
      optional: true
# OAuth client of the App: connecting an installation asks the person to authorize
# the App, which confirms they can access the installation.
- name: GITHUB_APP_CLIENT_ID
  value: {{ .Values.api.githubApp.clientId | quote }}
- name: GITHUB_APP_CLIENT_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ .Values.secrets.githubApp.secretName }}
      key: {{ .Values.secrets.githubApp.keys.clientSecret }}
      optional: true
{{- end }}
# ── VCS polling and Azure DevOps ──
{{- include "stackweaver.env.vcs" . | nindent 0 }}
{{- if .Values.azureDevOps.clientId }}
# Only the API receives service hook deliveries.
- name: AZURE_DEVOPS_WEBHOOK_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ .Values.secrets.azureDevOps.secretName }}
      key: {{ .Values.secrets.azureDevOps.keys.webhookSecret }}
      optional: true
{{- end }}
# ── OIDC Workload Identity ──
{{- if hasKey .Values.api.env "OIDC_ISSUER_URL" }}
{{- /* api.env sets it below and wins over oidc.issuerUrl and the public default */}}
{{- else if .Values.oidc.issuerUrl }}
- name: OIDC_ISSUER_URL
  value: {{ .Values.oidc.issuerUrl | quote }}
{{- else if and .Values.ingress.enabled .Values.ingress.public.host .Values.ingress.public.oidcDiscovery }}
# The public Ingress serves the discovery document and JWKS, so the issuer is its origin.
- name: OIDC_ISSUER_URL
  value: {{ include "stackweaver.public.url" . | quote }}
{{- end }}
- name: OIDC_SIGNING_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.oidc" . }}
      key: {{ .Values.secrets.oidc.keys.signingKey }}
      optional: true
# ── Browser sessions ──
- name: STACKWEAVER_SESSION_IDLE_TIMEOUT
  value: {{ .Values.api.session.idleTimeout | quote }}
- name: STACKWEAVER_SESSION_MAX_LIFETIME
  value: {{ .Values.api.session.maxLifetime | quote }}
- name: STACKWEAVER_SESSION_LIVENESS_INTERVAL
  value: {{ .Values.api.session.livenessInterval | quote }}
# ── CORS ──
{{- if .Values.api.corsExtraOrigins }}
- name: CORS_EXTRA_ORIGINS
  value: {{ .Values.api.corsExtraOrigins | quote }}
{{- end }}
{{- include "stackweaver.api.checkedEnv" . | nindent 0 }}
# ── Hosted launchers ──
# The secret the hosted launchers register with (#933); the API upserts it as the
# hosted registration key.
- name: STACKWEAVER_HOSTED_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ include "stackweaver.secrets.hosted" . }}
      key: {{ .Values.secrets.hosted.keys.secret }}
# ── Platform administration ──
# The declared platform administrators: the explicit list, or else the bundled
# Zitadel's bootstrap admin, whose email the API matches at sign-in. An external
# Zitadel has no bootstrap human the chart knows about.
{{- with .Values.platform.admins }}
- name: STACKWEAVER_PLATFORM_ADMINS
  value: {{ join "," . | quote }}
{{- end }}
{{- if .Values.zitadel.bundled }}
- name: ZITADEL_ADMIN_USERNAME
  value: {{ .Values.zitadel.init.adminUsername | quote }}
{{- end }}
{{- if and .Values.platform.organizationCreation (ne .Values.platform.organizationCreation "everyone") }}
- name: STACKWEAVER_ORGANIZATION_CREATION
  value: {{ .Values.platform.organizationCreation | quote }}
{{- end }}
{{- if and .Values.platform.welcomeVariant (ne .Values.platform.welcomeVariant "rotate") }}
- name: STACKWEAVER_WELCOME_VARIANT
  value: {{ .Values.platform.welcomeVariant | quote }}
{{- end }}
# ── OpenTofu binary sources ──
# Override for air-gapped installs that mirror OpenTofu internally.
{{- if .Values.tofu.releasesUrl }}
- name: TOFU_RELEASES_URL
  value: {{ .Values.tofu.releasesUrl | quote }}
{{- end }}
{{- if .Values.tofu.defaultVersion }}
- name: TOFU_DEFAULT_VERSION
  value: {{ .Values.tofu.defaultVersion | quote }}
{{- end }}
{{- if .Values.tofu.versionIndexUrl }}
- name: TOFU_VERSION_INDEX_URL
  value: {{ .Values.tofu.versionIndexUrl | quote }}
{{- end }}
{{- if and (include "stackweaver.customCA.enabled" .) (not (hasKey .Values.api.env "STACKWEAVER_JOB_CA_FILE")) }}
# The install's custom CA, handed to job pods in their mirror block: a job pod mounts
# nothing of the chart's, so this is how it trusts an internal registry or mirror.
- name: STACKWEAVER_JOB_CA_FILE
  value: /etc/ssl/certs/custom-ca.crt
{{- end }}
{{- if and .Values.ingress.enabled .Values.ingress.public.host (not (hasKey .Values.api.env "STACKWEAVER_WEBHOOK_BASE_URL")) }}
# ── Azure DevOps service hooks are registered on the public host, the one Azure
#    DevOps can reach ──
- name: STACKWEAVER_WEBHOOK_BASE_URL
  value: {{ include "stackweaver.public.url" . | quote }}
{{- end }}
{{- end }}

{{/*
Settings that the API refuses to start with when they are wrong. The migration Job gets them too, so it
refuses them before it changes the database.
*/}}
{{- define "stackweaver.api.checkedEnv" -}}
# ── Client address ──
{{- /* An explicit empty string uses the address of the connection for client attribution. */}}
{{- if and .Release.IsUpgrade (kindIs "invalid" .Values.api.trustedProxies) (not (hasKey .Values.api.env "TRUSTED_PROXIES")) }}
{{- fail "set api.trustedProxies to your forwarding proxies' IP addresses or CIDRs, for example --set-string api.trustedProxies=10.42.0.0/16, or use --set-string api.trustedProxies= to use the address of the connection" }}
{{- end }}
{{- if .Values.api.trustedProxies }}
{{- $hops := .Values.api.trustedProxyHops }}
{{- if or (not (regexMatch "^[0-9]+$" (toString $hops))) (lt (int $hops) 1) }}
{{- fail "api.trustedProxyHops must be a whole number of 1 or more: the number of proxies in front of the API" }}
{{- end }}
- name: TRUSTED_PROXIES
  value: {{ .Values.api.trustedProxies | quote }}
- name: TRUSTED_PROXY_HOPS
  value: {{ int $hops | quote }}
{{- end }}
# ── SSO ──
{{- if .Values.sso.enableOidcTeamSync }}
- name: ENABLE_OIDC_TEAM_SYNC
  value: "true"
{{- end }}
{{- if .Values.sso.oidcRemoveFromNonSsoTeams }}
- name: OIDC_REMOVE_FROM_NON_SSO_TEAMS
  value: "true"
{{- end }}
{{- with .Values.sso.groupOrganizations }}
{{- include "stackweaver.sso.groupOrganizations" . }}
{{- else }}
{{- if kindIs "slice" .Values.sso.groupOrganizations }}
{{- fail "sso.groupOrganizations is an empty list: leave it unset (null) to apply every identity provider to every organization, or list at least one provider" }}
{{- end }}
{{- end }}
{{- with .Values.launcher.hostedIdentity }}
{{- if .enabled }}
{{- include "stackweaver.launcher.hostedIdentityGuard" $ }}
# The identity binding hosted capacity offers every organization (#1113, D3).
- name: STACKWEAVER_HOSTED_IDENTITY_NAME
  value: {{ .name | quote }}
- name: STACKWEAVER_HOSTED_IDENTITY_MECHANISM
  value: {{ .mechanism | quote }}
- name: STACKWEAVER_HOSTED_IDENTITY_SERVICE_ACCOUNT
  value: {{ .serviceAccount.name | quote }}
- name: STACKWEAVER_HOSTED_IDENTITY_ANNOTATIONS
  value: {{ .serviceAccount.annotations | default dict | toJson | quote }}
{{- with .azureSubscriptionId }}
- name: STACKWEAVER_HOSTED_IDENTITY_AZURE_SUBSCRIPTION_ID
  value: {{ . | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{/*
OIDC_GROUP_ORGANIZATIONS from sso.groupOrganizations: one provider=organization pair per organization,
comma-separated. An entry without a provider or without organizations fails the render.
*/}}
{{- define "stackweaver.sso.groupOrganizations" -}}
{{- $pairs := list }}
{{- range $i, $entry := . }}
{{- $provider := trim (toString (dig "provider" "" $entry)) }}
{{- if not $provider }}
{{- fail (printf "sso.groupOrganizations[%d] needs a provider: the Zitadel identity provider ID" $i) }}
{{- end }}
{{- $organizations := dig "organizations" list $entry }}
{{- if not $organizations }}
{{- fail (printf "sso.groupOrganizations[%d] (%s) needs at least one organization ID" $i $provider) }}
{{- end }}
{{- range $organizations }}
{{- $organization := trim (toString .) }}
{{- if not $organization }}
{{- fail (printf "sso.groupOrganizations[%d] (%s) has a blank organization ID" $i $provider) }}
{{- end }}
{{- $pairs = append $pairs (printf "%s=%s" $provider $organization) }}
{{- end }}
{{- end }}
- name: OIDC_GROUP_ORGANIZATIONS
  value: {{ join "," $pairs | quote }}
{{- end }}
