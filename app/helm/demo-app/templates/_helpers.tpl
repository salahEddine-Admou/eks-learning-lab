{{/* Chart name (allow override). */}}
{{- define "demo-app.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Common labels applied to every resource. */}}
{{- define "demo-app.labels" -}}
app.kubernetes.io/name: {{ include "demo-app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
environment: {{ .Values.env | quote }}
{{- end -}}

{{/* The Secret name the backend reads DB config from. Uses an existing Secret
     if provided, otherwise the one this chart creates. */}}
{{- define "demo-app.dbSecretName" -}}
{{- if .Values.db.existingSecret -}}
{{- .Values.db.existingSecret -}}
{{- else -}}
db-credentials
{{- end -}}
{{- end -}}

{{/* Full image references. */}}
{{- define "demo-app.backendImage" -}}
{{- printf "%s/%s:%s" .Values.image.registry .Values.backend.image.repository (.Values.backend.image.tag | toString) -}}
{{- end -}}

{{- define "demo-app.frontendImage" -}}
{{- printf "%s/%s:%s" .Values.image.registry .Values.frontend.image.repository (.Values.frontend.image.tag | toString) -}}
{{- end -}}
