{{/*
The orchestrator container's environment as the chart sets it, merged with orchestrator.env one
entry per name (stackweaver.env.merge).
*/}}
{{- define "stackweaver.orchestrator.chartEnv" -}}
- name: LOG_LEVEL
  value: info
# ── Liveness: the health listener, the stall limit and the start timeout ──
- name: ORCHESTRATOR_HEALTH_PORT
  value: {{ .Values.orchestrator.healthPort | quote }}
{{- if .Values.orchestrator.metrics.enabled }}
{{- range $name := list "ORCHESTRATOR_METRICS_ENABLED" "ORCHESTRATOR_HEALTH_HOST" "ORCHESTRATOR_HEALTH_PORT" }}
{{- if hasKey ($.Values.orchestrator.env | default dict) $name }}
{{- fail (printf "orchestrator.env.%s cannot be set with orchestrator.metrics.enabled" $name) }}
{{- end }}
{{- end }}
- name: ORCHESTRATOR_METRICS_ENABLED
  value: "true"
{{- end }}
- name: ORCHESTRATOR_STALL_AFTER
  value: {{ .Values.orchestrator.stallAfter | quote }}
- name: ORCHESTRATOR_START_TIMEOUT
  value: {{ .Values.orchestrator.startTimeout | quote }}
# ── Database ──
{{- include "stackweaver.env.database" . | nindent 0 }}
# ── Redis ──
{{- include "stackweaver.env.redis" . | nindent 0 }}
# ── Encryption (decrypts VCS connection tokens at rest; must match the API key) ──
{{- include "stackweaver.env.encryption" . | nindent 0 }}
# ── GitHub App (for PR status checks) ──
{{- if .Values.secrets.githubApp.secretName }}
- name: GITHUB_APP_ID
  value: {{ .Values.orchestrator.githubApp.id | quote }}
- name: GITHUB_APP_NAME
  value: {{ .Values.orchestrator.githubApp.name | quote }}
- name: GITHUB_APP_PRIVATE_KEY_PATH
  value: /etc/github-app/private-key.pem
{{- end }}
# ── Web app URL, for the links in pull request statuses and run notifications ──
- name: STACKWEAVER_APP_URL
  value: {{ include "stackweaver.frontend.url" . | quote }}
# ── VCS polling and Azure DevOps (renews a connection's token) ──
{{- include "stackweaver.env.vcs" . | nindent 0 }}
# ── OpenTofu binary sources ──
# Override for air-gapped installs that mirror OpenTofu internally.
{{- if .Values.tofu.releasesUrl }}
- name: TOFU_RELEASES_URL
  value: {{ .Values.tofu.releasesUrl | quote }}
{{- end }}
{{- if .Values.tofu.versionIndexUrl }}
- name: TOFU_VERSION_INDEX_URL
  value: {{ .Values.tofu.versionIndexUrl | quote }}
{{- end }}
{{- end }}
