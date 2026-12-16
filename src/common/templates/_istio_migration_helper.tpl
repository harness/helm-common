{{/*
Print migration suggestions for nginx snippets that have no generic Istio translation.
Does NOT auto-translate or execute the snippets.
*/}}
{{- define "harnesscommon.v2.printIstioGatewayAPIMigrationSuggestions" }}
{{- $ := .ctx }}
{{- $routeName := .routeName }}
{{- $annotations := .annotations }}
{{- if dig "istio" "gatewayAPI" "enabled" false $.Values.global -}}
{{- $suggestions := list }}
{{- $annotation := "nginx.ingress.kubernetes.io/configuration-snippet" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- if regexMatch "proxy_set_header" $value }}
    {{- $_ := set $suggestion "config" (printf "# Detected: %s\n# Manual translation required for nginx config.\n# If setting headers, use:\n\ningress:\n  objects:\n    - name: \"%s\"\n      istioGatewayAPI:\n        requestHeaders:\n          set:\n            - name: \"X-Header-Name\"\n              value: \"header-value\"" (trim $value) $routeName) }}
  {{- else }}
    {{- $_ := set $suggestion "config" (printf "# Detected: %s\n# Manual translation required - arbitrary nginx snippets are not supported.\n# Use an Istio HTTPRoute or EnvoyFilter equivalent." (trim $value)) }}
  {{- end }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}
{{- $annotation = "nginx.ingress.kubernetes.io/server-snippet" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- $_ := set $suggestion "config" (printf "# Detected: %s\n# Manual translation required for nginx config.\n# For request timeouts, use the supported annotations:\n\ningress:\n  objects:\n    - name: \"%s\"\n      annotations:\n        nginx.ingress.kubernetes.io/proxy-read-timeout: \"3600\"\n        nginx.ingress.kubernetes.io/proxy-send-timeout: \"3600\"\n\n# Other directives require an explicit Istio HTTPRoute or EnvoyFilter equivalent." (trim $value) $routeName) }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}
{{- if $suggestions }}
---
# ========================================================================
# ISTIO GATEWAY API MIGRATION SUGGESTION for route: {{ $routeName }}
# ========================================================================
# The following nginx-ingress annotations were detected:
#
{{- range $idx, $suggestion := $suggestions }}
# {{ add $idx 1 }}. {{ $suggestion.annotation }}: {{ $suggestion.value | quote }}
#    To use with Istio Gateway API, add to your values.yaml:
#
{{ $suggestion.config | nindent 1 | replace "\n" "\n#    " | trimSuffix "#    " }}
#
{{- end }}
# These snippets are not applied automatically. Review and translate them explicitly.
# ========================================================================
{{- end }}
{{- end }}
{{- end }}
