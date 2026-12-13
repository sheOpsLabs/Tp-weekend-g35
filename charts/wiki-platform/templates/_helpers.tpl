{{- define "wiki-platform.dbHost" -}}
{{- if .Values.postgresql.enabled -}}
{{ .Release.Name }}-postgresql
{{- else -}}
{{ required "externalDatabase.host est obligatoire si PostgreSQL est desactive" .Values.externalDatabase.host }}
{{- end -}}
{{- end -}}

{{- define "wiki-platform.dbPort" -}}
{{- if .Values.postgresql.enabled -}}
5432
{{- else -}}
{{ .Values.externalDatabase.port }}
{{- end -}}
{{- end -}}

{{- define "wiki-platform.dbUser" -}}
{{- if .Values.postgresql.enabled -}}
{{ .Values.postgresql.auth.username }}
{{- else -}}
{{ .Values.externalDatabase.username }}
{{- end -}}
{{- end -}}

{{- define "wiki-platform.dbName" -}}
{{- if .Values.postgresql.enabled -}}
{{ .Values.postgresql.auth.database }}
{{- else -}}
{{ .Values.externalDatabase.database }}
{{- end -}}
{{- end -}}

{{- define "wiki-platform.dbSecret" -}}
{{- if .Values.postgresql.enabled -}}
{{ required "postgresql.auth.existingSecret est obligatoire" .Values.postgresql.auth.existingSecret }}
{{- else -}}
{{ required "externalDatabase.existingSecret est obligatoire" .Values.externalDatabase.existingSecret }}
{{- end -}}
{{- end -}}

{{- define "wiki-platform.dbSecretKey" -}}
{{- if .Values.postgresql.enabled -}}
{{ .Values.postgresql.auth.secretKey }}
{{- else -}}
{{ .Values.externalDatabase.secretKey }}
{{- end -}}
{{- end -}}
