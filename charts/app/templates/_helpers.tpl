{{- define "app.name" -}}
{{- default .Release.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "app.selectorLabels" -}}
app.kubernetes.io/name: {{ include "app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "app.labels" -}}
{{ include "app.selectorLabels" . }}
app.kubernetes.io/part-of: {{ .Release.Namespace }}
app.kubernetes.io/version: {{ .Values.image.tag | trunc 63 | trimSuffix "-" | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end -}}

{{- define "app.image" -}}
{{- $tag := required "image.tag is required" .Values.image.tag -}}
{{- $repo := required "image.repository is required" .Values.image.repository -}}
{{- if .Values.image.digest -}}
{{ $repo }}:{{ $tag }}@{{ .Values.image.digest }}
{{- else -}}
{{ $repo }}:{{ $tag }}
{{- end -}}
{{- end -}}

{{- define "app.infisical" -}}
{{- $preset := dict -}}
{{- with .Values.environment -}}
{{- with index $.Values.global . -}}
{{- $preset = .infisical | default dict -}}
{{- end -}}
{{- end -}}
{{- $own := .Values.infisical -}}
{{- dict
  "environment" ($own.environment | default $preset.environment)
  "project" ($own.project | default $preset.project)
  "authName" ($own.auth.name | default (dig "auth" "name" "" $preset))
  "authNamespace" ($own.auth.namespace | default (dig "auth" "namespace" "" $preset))
  | toJson -}}
{{- end -}}

{{- define "app.secretName" -}}
{{- .Values.infisical.secretName | default (printf "%s-env" (include "app.name" .)) -}}
{{- end -}}

{{- define "app.secretRefs" -}}
{{- $refs := dict -}}
{{- $own := .Values.infisical.path | default (printf "/%s/%s" .Release.Namespace (include "app.name" .)) -}}
{{- range $name, $value := .Values.env -}}
{{- if kindIs "string" $value -}}
{{- if regexMatch `^\$\{[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*\}$` $value -}}
{{- $parts := splitList "." (trimSuffix "}" (trimPrefix "${" $value)) -}}
{{- if eq (len $parts) 1 -}}
{{- $_ := set $refs $name (dict "path" $own "key" (first $parts)) -}}
{{- else -}}
{{- $_ := set $refs $name (dict "path" (printf "/%s" (join "/" (initial $parts))) "key" (last $parts)) -}}
{{- end -}}
{{- else if contains "${" $value -}}
{{- fail (printf "env.%s: an Infisical reference must be the whole value (${KEY} or ${folder.sub.KEY}); build longer values with $(VAR)" $name) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- toJson $refs -}}
{{- end -}}

{{- define "app.hasSecretRefs" -}}
{{- if ne (include "app.secretRefs" .) "{}" }}true{{ end -}}
{{- end -}}

{{- define "app.hasPreSyncJob" -}}
{{- range $job := .Values.jobs }}
{{- if and $job (eq ($job.hook | default "PreSync") "PreSync") }}true{{ end }}
{{- end -}}
{{- end -}}

{{- define "app.env" -}}
{{- $refs := include "app.secretRefs" . | fromJson -}}
{{- $secret := include "app.secretName" . -}}
{{- range $name, $value := .Values.env }}
{{- if hasKey $refs $name }}
- name: {{ $name }}
  valueFrom:
    secretKeyRef:
      name: {{ $secret }}
      key: {{ $name }}
{{- else if kindIs "map" $value }}
- name: {{ $name }}
{{ toYaml $value | indent 2 }}
{{- end }}
{{- end }}
{{- range $name, $value := .Values.env }}
{{- if not (or (hasKey $refs $name) (kindIs "map" $value)) }}
- name: {{ $name }}
  value: {{ $value | toString | quote }}
{{- end }}
{{- end }}
{{- if and .Values.environment (not (hasKey (.Values.env | default dict) "ENVIRONMENT")) }}
- name: ENVIRONMENT
  value: {{ .Values.environment | quote }}
{{- end }}
{{- if .Values.tracing.enabled }}
{{- $tracing := dict
  "OTEL_EXPORTER_OTLP_ENDPOINT" .Values.tracing.endpoint
  "OTEL_SERVICE_NAME" (include "app.name" .)
  "OTEL_RESOURCE_ATTRIBUTES" (printf "k8s.namespace.name=%s" .Release.Namespace) }}
{{- range $name := keys $tracing | sortAlpha }}
{{- if not (hasKey ($.Values.env | default dict) $name) }}
- name: {{ $name }}
  value: {{ get $tracing $name | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "app.podCommon" -}}
automountServiceAccountToken: {{ .Values.automountServiceAccountToken }}
enableServiceLinks: false
{{- with .Values.imagePullSecrets }}
imagePullSecrets:
{{ toYaml . }}
{{- end }}
{{- with .Values.podSecurityContext }}
securityContext:
{{ toYaml . | indent 2 }}
{{- end }}
{{- with .Values.nodeSelector }}
nodeSelector:
{{ toYaml . | indent 2 }}
{{- end }}
{{- with .Values.tolerations }}
tolerations:
{{ toYaml . }}
{{- end }}
{{- with .Values.affinity }}
affinity:
{{ toYaml . | indent 2 }}
{{- end }}
{{- end -}}

{{- define "app.containerCommon" -}}
image: {{ include "app.image" . | quote }}
imagePullPolicy: {{ .Values.image.pullPolicy }}
{{- if or .Values.env .Values.environment .Values.tracing.enabled }}
env:
{{- include "app.env" . }}
{{- end }}
{{- with .Values.envFrom }}
envFrom:
{{ toYaml . }}
{{- end }}
{{- with .Values.securityContext }}
securityContext:
{{ toYaml . | indent 2 }}
{{- end }}
{{- end -}}
